// Ekstensi siaran ReplayKit Couzee.
// Mengirim gambar layar iPhone ke aplikasi Couzee lewat soket Unix di
// kontainer App Group, memakai format yang dibaca flutter_webrtc
// (FlutterSocketConnectionFrameReader): pesan HTTP berisi JPEG.

import ReplayKit
import CoreImage
import UIKit

private let socketName = "rtc_SSFD"
private let baseGroup = "group.id.couzee.couzee"

/// SideStore dapat menambahkan ID tim ke bundle ID dan App Group.
/// Coba beberapa kemungkinan dan pakai yang benar-benar tersedia.
func couzeeAppGroup() -> String? {
    var candidates: [String] = []
    if let fromPlist = Bundle.main.object(forInfoDictionaryKey: "RTCAppGroupIdentifier") as? String {
        candidates.append(fromPlist)
    }
    if let id = Bundle.main.bundleIdentifier {
        // Ekstensi: <bundle app>.broadcast
        let app = id.hasSuffix(".broadcast") ? String(id.dropLast(".broadcast".count)) : id
        candidates.append("group." + app)
        if app.hasPrefix("id.couzee.couzee.") {
            let team = String(app.dropFirst("id.couzee.couzee.".count))
            candidates.append(baseGroup + "." + team)
        }
    }
    candidates.append(baseGroup)
    for g in candidates where FileManager.default
        .containerURL(forSecurityApplicationGroupIdentifier: g) != nil {
        return g
    }
    return nil
}

final class SocketSender: NSObject, StreamDelegate {
    private let path: String
    private var output: OutputStream?
    private var socketHandle: Int32 = -1
    private(set) var ready = false
    private(set) var everReady = false
    private var pending: Data?
    private var offset = 0
    private let queue = DispatchQueue(label: "couzee.socket")

    init(path: String) { self.path = path }

    func open() -> Bool {
        socketHandle = socket(AF_UNIX, SOCK_STREAM, 0)
        guard socketHandle >= 0 else { return false }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        _ = withUnsafeMutablePointer(to: &addr.sun_path.0) { ptr in
            path.withCString { strncpy(ptr, $0, 104) }
        }
        let result = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(socketHandle, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else { close(socketHandle); return false }
        var readStream: Unmanaged<CFReadStream>?
        var writeStream: Unmanaged<CFWriteStream>?
        CFStreamCreatePairWithSocket(kCFAllocatorDefault, socketHandle, &readStream, &writeStream)
        guard let out = writeStream?.takeRetainedValue() as OutputStream? else { return false }
        readStream?.release()
        out.delegate = self
        out.setProperty(kCFBooleanTrue, forKey: Stream.PropertyKey(kCFStreamPropertyShouldCloseNativeSocket as String))
        output = out
        queue.async {
            out.schedule(in: .current, forMode: .default)
            out.open()
            RunLoop.current.run()
        }
        return true
    }

    func shutdown() {
        output?.close()
        output = nil
        ready = false
    }

    /// Kirim satu bingkai. Bingkai baru dilewati bila yang lama belum terkirim.
    func send(_ data: Data) {
        queue.async { [weak self] in
            guard let self = self, self.pending == nil, self.ready else { return }
            self.pending = data
            self.offset = 0
            self.flush()
        }
    }

    private func flush() {
        guard let out = output, let data = pending, out.hasSpaceAvailable else { return }
        let written = data.withUnsafeBytes { raw -> Int in
            let base = raw.bindMemory(to: UInt8.self).baseAddress!
            return out.write(base + offset, maxLength: data.count - offset)
        }
        if written > 0 { offset += written }
        if offset >= data.count { pending = nil }
    }

    func stream(_ aStream: Stream, handle eventCode: Stream.Event) {
        switch eventCode {
        case .openCompleted: ready = true; everReady = true
        case .hasSpaceAvailable: flush()
        case .errorOccurred, .endEncountered: ready = false
        default: break
        }
    }
}

class SampleHandler: RPBroadcastSampleHandler {
    private var sender: SocketSender?
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var lastSent: CFTimeInterval = 0
    private let minInterval: CFTimeInterval = 1.0 / 15.0 // 15 fps
    private let maxWidth: CGFloat = 960

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        guard let group = couzeeAppGroup(),
              let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else {
            finish("Couzee belum siap. Buka Couzee dulu, lalu coba lagi.")
            return
        }
        let s = SocketSender(path: dir.appendingPathComponent(socketName).path)
        if !s.open() {
            finish("Buka panggilan di Couzee dulu, lalu tekan Bagikan.")
            return
        }
        sender = s
    }

    private func finish(_ message: String) {
        let error = NSError(domain: "Couzee", code: 1,
                            userInfo: [NSLocalizedFailureReasonErrorKey: message])
        finishBroadcastWithError(error)
    }

    override func broadcastFinished() {
        sender?.shutdown()
        sender = nil
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video, let sender = sender else { return }
        if !sender.ready {
            // Couzee menutup sambungan (berhenti berbagi / panggilan selesai).
            if sender.everReady { finish("Berbagi layar sudah berhenti.") ; self.sender = nil }
            return
        }
        let now = CACurrentMediaTime()
        guard now - lastSent >= minInterval else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastSent = now

        var orientation: UInt32 = 0
        if let value = CMGetAttachment(sampleBuffer,
                                       key: RPVideoSampleOrientationKey as CFString,
                                       attachmentModeOut: nil) as? NSNumber {
            orientation = value.uint32Value
        }

        autoreleasepool {
            var image = CIImage(cvPixelBuffer: pixelBuffer)
            let width = image.extent.width
            if width > maxWidth {
                let scale = maxWidth / width
                image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            }
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let jpeg = context.jpegRepresentation(
                    of: image, colorSpace: colorSpace,
                    options: [kCGImageDestinationLossyCompressionQuality as CIImageRepresentationOption: 0.6])
            else { return }

            let w = Int(image.extent.width.rounded())
            let h = Int(image.extent.height.rounded())
            let message = CFHTTPMessageCreateRequest(
                kCFAllocatorDefault, "POST" as CFString,
                URL(string: "http://localhost")! as CFURL, kCFHTTPVersion1_1).takeRetainedValue()
            CFHTTPMessageSetHeaderFieldValue(message, "Content-Length" as CFString, String(jpeg.count) as CFString)
            CFHTTPMessageSetHeaderFieldValue(message, "Buffer-Width" as CFString, String(w) as CFString)
            CFHTTPMessageSetHeaderFieldValue(message, "Buffer-Height" as CFString, String(h) as CFString)
            CFHTTPMessageSetHeaderFieldValue(message, "Buffer-Orientation" as CFString, String(orientation) as CFString)
            CFHTTPMessageSetBody(message, jpeg as CFData)
            if let data = CFHTTPMessageCopySerializedMessage(message)?.takeRetainedValue() as Data? {
                sender.send(data)
            }
        }
    }
}
