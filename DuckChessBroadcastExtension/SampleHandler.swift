import CoreImage
import CoreMedia
import Darwin
import ReplayKit
import UIKit

/// ReplayKit Broadcast Extension (<15 MB RAM budget, well within Apple's 50 MB extension cap):
/// Downscales YUV 420f/420v or BGRA screen frames to <= 480px JPEG and streams
/// over UDP 127.0.0.1:49877 to DuckChessLive without requiring paid App Groups.
final class SampleHandler: RPBroadcastSampleHandler {
    private let ciContext = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: false])
    private var lastSentTime: CFTimeInterval = 0
    private var frameCounter: UInt32 = 0
    private var sockFd: Int32 = -1
    private var destAddr = sockaddr_in()

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        sockFd = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        if sockFd >= 0 {
            var bufSize: Int32 = 65535
            Darwin.setsockopt(sockFd, SOL_SOCKET, SO_SNDBUF, &bufSize, socklen_t(MemoryLayout<Int32>.size))
            destAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            destAddr.sin_family = sa_family_t(AF_INET)
            destAddr.sin_port = in_port_t(49877).bigEndian
            destAddr.sin_addr.s_addr = inet_addr("127.0.0.1")
        }
    }

    override func broadcastFinished() {
        if sockFd >= 0 {
            Darwin.close(sockFd)
            sockFd = -1
        }
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, sockFd >= 0 else { return }
        let now = CACurrentMediaTime()
        if now - lastSentTime < 0.10 { return } // 10 FPS smooth throttle
        lastSentTime = now

        autoreleasepool {
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            var ciImg = CIImage(cvPixelBuffer: pixelBuffer)
            if let orientNum = CMGetAttachment(sampleBuffer, key: RPVideoSampleOrientationKey as CFString, attachmentModeOut: nil) as? NSNumber,
               let cgOri = CGImagePropertyOrientation(rawValue: orientNum.uint32Value) {
                ciImg = ciImg.oriented(cgOri)
            }

            let extent = ciImg.extent
            guard extent.width > 0, extent.height > 0 else { return }
            let scale = min(1.0, 480.0 / min(extent.width, extent.height))
            let scaled = scale < 1.0 ? ciImg.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : ciImg

            guard let cg = ciContext.createCGImage(scaled, from: scaled.extent) else { return }
            let ui = UIImage(cgImage: cg)
            var jpeg = ui.jpegData(compressionQuality: 0.70)
            if let data = jpeg, data.count > 60_000 {
                jpeg = ui.jpegData(compressionQuality: 0.52)
            }
            guard let finalJpeg = jpeg, finalJpeg.count <= 62_000 else { return }

            frameCounter &+= 1
            var packet = Data(capacity: 12 + finalJpeg.count)
            packet.append(contentsOf: [0x44, 0x55, 0x43, 0x4B]) // "DUCK"
            var fid = frameCounter.bigEndian
            var len = UInt32(finalJpeg.count).bigEndian
            packet.append(Data(bytes: &fid, count: 4))
            packet.append(Data(bytes: &len, count: 4))
            packet.append(finalJpeg)

            packet.withUnsafeBytes { rawPtr in
                guard let base = rawPtr.baseAddress else { return }
                withUnsafePointer(to: &destAddr) { addrPtr in
                    addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                        _ = Darwin.sendto(sockFd, base, packet.count, 0, saPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }
}
