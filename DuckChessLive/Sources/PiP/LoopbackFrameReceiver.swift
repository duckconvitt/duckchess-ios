import Foundation
import Network

/// Receives compressed JPEG screen frames streamed from DuckChessBroadcastExtension over 127.0.0.1:49877 UDP.
/// Packet format: "DUCK" (4 bytes) + frameId (UInt32 BE) + payloadLen (UInt32 BE) + JPEG bytes.
final class LoopbackFrameReceiver {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.duckchess.live.udprecv", qos: .userInitiated)
    private var onFrame: ((Data) -> Void)?

    func start(onFrame: @escaping (Data) -> Void) {
        stop()
        self.onFrame = onFrame
        guard let port = NWEndpoint.Port(rawValue: 49877) else { return }
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = true

        guard let nw = try? NWListener(using: params, on: port) else { return }
        nw.newConnectionHandler = { [weak self] conn in
            conn.start(queue: self?.queue ?? .main)
            self?.receiveLoop(on: conn)
        }
        nw.start(queue: queue)
        self.listener = nw
    }

    private func receiveLoop(on conn: NWConnection) {
        conn.receiveMessage { [weak self] data, _, _, err in
            if let data = data, data.count > 12 {
                self?.parsePacket(data)
            }
            if err == nil {
                self?.receiveLoop(on: conn)
            }
        }
    }

    private func parsePacket(_ data: Data) {
        let bytes = [UInt8](data.prefix(12))
        guard bytes[0] == 0x44, bytes[1] == 0x55, bytes[2] == 0x43, bytes[3] == 0x4B else { return } // "DUCK"
        let len = (Int(bytes[8]) << 24) | (Int(bytes[9]) << 16) | (Int(bytes[10]) << 8) | Int(bytes[11])
        guard len > 0, data.count >= 12 + len else { return }
        let jpegData = data.subdata(in: 12..<(12 + len))
        onFrame?(jpegData)
    }

    func stop() {
        listener?.cancel()
        listener = nil
        onFrame = nil
    }
}
