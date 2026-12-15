import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import UIKit

/// Renders a live vector mini-board + EvalBar + Suggestion Arrows + SAN text into a floating
/// iOS Picture-in-Picture window (AVPictureInPictureController + AVSampleBufferDisplayLayer),
/// kept alive in background with silent AVAudioSession when switching to external Chess.com/Lichess.
final class PiPController: NSObject, AVPictureInPictureControllerDelegate {
    private let displayLayer = AVSampleBufferDisplayLayer()
    private var pipController: AVPictureInPictureController?
    private var audioPlayer: AVAudioPlayer?
    private var lastSnapshot: LiveStatusSnapshot = LiveStatusSnapshot()

    var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }
    var isActive: Bool { pipController?.isPictureInPictureActive ?? false }

    func attach(to hostView: UIView) {
        if displayLayer.superlayer == nil {
            displayLayer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
            displayLayer.opacity = 0.01
            displayLayer.videoGravity = .resizeAspect
            hostView.layer.addSublayer(displayLayer)
        }
        if pipController == nil, AVPictureInPictureController.isPictureInPictureSupported() {
            let source = AVPictureInPictureController.ContentSource(
                sampleBufferDisplayLayer: displayLayer,
                playbackDelegate: self
            )
            let ctrl = AVPictureInPictureController(contentSource: source)
            ctrl.delegate = self
            if #available(iOS 14.2, *) {
                ctrl.canStartPictureInPictureAutomaticallyFromInline = true
            }
            self.pipController = ctrl
        }
    }

    func startPiP() {
        guard let ctrl = pipController else { return }
        startSilentAudioKeepAlive()
        renderFrame(snapshot: lastSnapshot)
        if !ctrl.isPictureInPictureActive {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                ctrl.startPictureInPicture()
            }
        }
    }

    func stopPiP() {
        pipController?.stopPictureInPicture()
        stopSilentAudioKeepAlive()
    }

    func update(snapshot: LiveStatusSnapshot) {
        lastSnapshot = snapshot
        if isActive {
            renderFrame(snapshot: snapshot)
        }
    }

    private func renderFrame(snapshot: LiveStatusSnapshot) {
        let width = 420
        let height = 470
        guard let pb = createPixelBuffer(width: width, height: height) else { return }
        CVPixelBufferLockBaseAddress(pb, [])
        defer { CVPixelBufferUnlockBaseAddress(pb, []) }

        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pb)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let ctx = CGContext(
            data: base,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else { return }

        // CoreGraphics origin is bottom-left; flip to top-left UIKit coordinates
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(ctx)
        drawPipCanvas(ctx: ctx, width: CGFloat(width), height: CGFloat(height), snapshot: snapshot)
        UIGraphicsPopContext()

        var formatDesc: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescriptionOut: &formatDesc)
        guard let desc = formatDesc else { return }

        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
            decodeTimeStamp: .invalid
        )
        var sampleBuf: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pb,
            formatDescription: desc,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuf
        )
        guard let sb = sampleBuf else { return }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        displayLayer.enqueue(sb)
    }

    private func drawPipCanvas(ctx: CGContext, width: CGFloat, height: CGFloat, snapshot: LiveStatusSnapshot) {
        UIColor(red: 15/255.0, green: 18/255.0, blue: 13/255.0, alpha: 1.0).setFill()
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        // Top HUD Banner
        let evalTxt = snapshot.analysis?.evaluation?.formatText() ?? "0.0"
        let bestTxt = snapshot.analysis?.bestSan ?? snapshot.analysis?.bestMove ?? "-"
        let title = "🦆 \(evalTxt) · \(bestTxt)"
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.boldSystemFont(ofSize: 22),
            .foregroundColor: UIColor(red: 217/255.0, green: 1.0, blue: 97/255.0, alpha: 1.0)
        ]
        (title as NSString).draw(at: CGPoint(x: 14, y: 10), withAttributes: titleAttrs)

        let evalW: CGFloat = 18
        let gap: CGFloat = 8
        let boardSide = min(width - evalW - gap - 20, height - 54)
        let bx: CGFloat = 10 + evalW + gap
        let by: CGFloat = 46
        let cell = boardSide / 8.0

        // Eval Bar
        let whiteFrac = CGFloat(snapshot.analysis?.evaluation?.whiteFraction() ?? 0.5)
        UIColor(red: 0.15, green: 0.14, blue: 0.13, alpha: 1.0).setFill()
        UIBezierPath(roundedRect: CGRect(x: 10, y: by, width: evalW, height: boardSide), cornerRadius: 4).fill()
        let whiteH = boardSide * whiteFrac
        let wy = snapshot.orientation == "white" ? (by + boardSide - whiteH) : by
        UIColor(red: 0.94, green: 0.95, blue: 0.92, alpha: 1.0).setFill()
        UIBezierPath(roundedRect: CGRect(x: 10, y: wy, width: evalW, height: whiteH), cornerRadius: 3).fill()

        // Mini Board
        let pos = ChessPosition.fromFen("\(snapshot.boardFen) w - - 0 1") ?? ChessPosition.start()
        let light = UIColor(red: 0xEC/255.0, green: 0xEE/255.0, blue: 0xD1/255.0, alpha: 1.0)
        let dark = UIColor(red: 0x77/255.0, green: 0x95/255.0, blue: 0x56/255.0, alpha: 1.0)

        for row in 0..<8 {
            for col in 0..<8 {
                let sq = ChessPosition.visualIndexToSquare(row * 8 + col, orientation: snapshot.orientation)
                let sqRect = CGRect(x: bx + CGFloat(col) * cell, y: by + CGFloat(row) * cell, width: cell, height: cell)
                (((row + col) & 1) == 0 ? light : dark).setFill()
                ctx.fill(sqRect)
                let ch = pos.pieceAt(sq)
                if ch != "." {
                    PieceVectorRenderer.drawPiece(ch, in: sqRect.insetBy(dx: cell * 0.06, dy: cell * 0.06), context: ctx)
                }
            }
        }

        // Top Arrow
        if let top = snapshot.analysis?.suggestions.first, top.move.count >= 4 {
            let chars = Array(top.move)
            let fSq = ChessPosition.parseSquare(String(chars[0...1]))
            let tSq = ChessPosition.parseSquare(String(chars[2...3]))
            if fSq >= 0 && tSq >= 0 {
                let fVis = ChessPosition.squareToVisualIndex(fSq, orientation: snapshot.orientation)
                let tVis = ChessPosition.squareToVisualIndex(tSq, orientation: snapshot.orientation)
                let p1 = CGPoint(x: bx + (CGFloat(fVis % 8) + 0.5) * cell, y: by + (CGFloat(fVis / 8) + 0.5) * cell)
                let p2 = CGPoint(x: bx + (CGFloat(tVis % 8) + 0.5) * cell, y: by + (CGFloat(tVis / 8) + 0.5) * cell)
                let arrowColor = top.category == .brilliant
                    ? UIColor(red: 38/255.0, green: 194/255.0, blue: 163/255.0, alpha: 0.92)
                    : (top.category == .premove
                        ? UIColor(red: 1.0, green: 92/255.0, blue: 85/255.0, alpha: 0.92)
                        : UIColor(red: 217/255.0, green: 1.0, blue: 72/255.0, alpha: 0.92))
                ctx.setStrokeColor(arrowColor.cgColor)
                ctx.setLineWidth(max(4.0, cell * 0.14))
                ctx.setLineCap(.round)
                ctx.move(to: p1)
                ctx.addLine(to: p2)
                ctx.strokePath()
            }
        }
    }

    private func createPixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
        var pb: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &pb)
        return pb
    }

    private func startSilentAudioKeepAlive() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        if audioPlayer != nil {
            audioPlayer?.play()
            return
        }
        // 1-second silent 16-bit PCM WAV in memory
        let sampleRate = 8000
        let dataBytes = sampleRate * 2
        var wav = Data()
        wav.append("RIFF".data(using: .ascii)!)
        wav.append(withUnsafeBytes(of: UInt32(36 + dataBytes).littleEndian) { Data($0) })
        wav.append("WAVEfmt ".data(using: .ascii)!)
        wav.append(withUnsafeBytes(of: UInt32(16).littleEndian) { Data($0) })
        wav.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) })
        wav.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) })
        wav.append(withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { Data($0) })
        wav.append(withUnsafeBytes(of: UInt32(sampleRate * 2).littleEndian) { Data($0) })
        wav.append(withUnsafeBytes(of: UInt16(2).littleEndian) { Data($0) })
        wav.append(withUnsafeBytes(of: UInt16(16).littleEndian) { Data($0) })
        wav.append("data".data(using: .ascii)!)
        wav.append(withUnsafeBytes(of: UInt32(dataBytes).littleEndian) { Data($0) })
        wav.append(Data(count: dataBytes))

        if let player = try? AVAudioPlayer(data: wav) {
            player.numberOfLoops = -1
            player.volume = 0.0
            player.play()
            audioPlayer = player
        }
    }

    private func stopSilentAudioKeepAlive() {
        audioPlayer?.stop()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        stopSilentAudioKeepAlive()
        LiveStateStore.shared.update { $0.isPiPActive = false }
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        LiveStateStore.shared.update { $0.isPiPActive = true }
    }
}

extension PiPController: AVPictureInPictureSampleBufferPlaybackDelegate {
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {}
    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: CMTime(seconds: 36000, preferredTimescale: 1))
    }
    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}
