import CoreGraphics
import Foundation
import Live2DCore

public enum Live2DMood: UInt32, CaseIterable, Identifiable, Codable, Sendable {
    case neutral = 0
    case happy = 1
    case blush = 2
    case surprised = 3
    case wink = 4
    case sleepy = 5
    case owo = 6

    public var id: UInt32 { rawValue }

    public var label: String {
        switch self {
        case .neutral: return "Normal"
        case .happy: return "Happy"
        case .blush: return "Blush"
        case .surprised: return "Surprised"
        case .wink: return "Wink"
        case .sleepy: return "Sleepy"
        case .owo: return "OwO"
        }
    }

    public var symbol: String {
        switch self {
        case .neutral: return "face.smiling"
        case .happy: return "sparkles"
        case .blush: return "heart.fill"
        case .surprised: return "exclamationmark.circle.fill"
        case .wink: return "eye.trianglebadge.exclamationmark"
        case .sleepy: return "moon.zzz.fill"
        case .owo: return "star.circle.fill"
        }
    }
}

public enum Live2DLoadError: LocalizedError {
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}

public final class Live2DModelSession: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: OpaquePointer?
    private var pixelBuffer: [UInt8] = []
    private var bufferWidth: Int = 0
    private var bufferHeight: Int = 0

    public let expressions: [String]
    public let motionGroups: [String]

    public init(model3URL: URL, maxTextureDim: UInt32) throws {
        var errBuf = [CChar](repeating: 0, count: 512)
        let rawHandle = model3URL.path.withCString { cPath in
            live2d_load_model(cPath, maxTextureDim, &errBuf, errBuf.count)
        }
        guard let rawHandle else {
            let msg = String(cString: errBuf)
            throw Live2DLoadError.failed(msg.isEmpty ? "Failed to load Live2D model" : msg)
        }
        self.handle = rawHandle

        let expCount = live2d_expression_count(rawHandle)
        var exps: [String] = []
        exps.reserveCapacity(Int(expCount))
        for i in 0..<expCount {
            var nameBuf = [CChar](repeating: 0, count: 256)
            _ = live2d_expression_name(rawHandle, i, &nameBuf, nameBuf.count)
            exps.append(String(cString: nameBuf))
        }
        self.expressions = exps

        let motCount = live2d_motion_group_count(rawHandle)
        var mots: [String] = []
        mots.reserveCapacity(Int(motCount))
        for i in 0..<motCount {
            var nameBuf = [CChar](repeating: 0, count: 256)
            _ = live2d_motion_group_name(rawHandle, i, &nameBuf, nameBuf.count)
            mots.append(String(cString: nameBuf))
        }
        self.motionGroups = mots
    }

    deinit {
        lock.lock()
        if let handle {
            live2d_destroy(handle)
            self.handle = nil
        }
        lock.unlock()
    }

    public func update(dt: Float) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_update(handle, dt)
    }

    public func renderImage(
        width: Int,
        height: Int,
        scale: Float,
        offsetX: Float,
        offsetY: Float
    ) -> CGImage? {
        guard width > 0, height > 0 else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return nil }

        let byteCount = width * height * 4
        if pixelBuffer.count != byteCount || bufferWidth != width || bufferHeight != height {
            pixelBuffer = [UInt8](repeating: 0, count: byteCount)
            bufferWidth = width
            bufferHeight = height
        }

        pixelBuffer.withUnsafeMutableBufferPointer { ptr in
            live2d_render(
                handle,
                ptr.baseAddress,
                UInt32(width),
                UInt32(height),
                scale,
                offsetX,
                offsetY
            )
        }

        let data = Data(pixelBuffer)
        guard let provider = CGDataProvider(data: data as CFData) else { return nil }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }

    public func setLookAt(x: Float, y: Float) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_set_look_at(handle, x, y)
    }

    public func setTilt(roll: Float, pitch: Float) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_set_tilt(handle, roll, pitch)
    }

    public func triggerTap(normX: Float, normY: Float) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_trigger_tap(handle, normX, normY)
    }

    public func triggerHeadPat(intensity: Float = 0.7) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_trigger_head_pat(handle, intensity)
    }

    public func triggerShake() {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_trigger_shake(handle)
    }

    public func triggerBlink() {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_trigger_blink(handle)
    }

    public func setAutoIdle(_ enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_set_auto_idle(handle, enabled)
    }

    public func setMood(_ mood: Live2DMood) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return }
        live2d_set_mood(handle, mood.rawValue)
    }

    @discardableResult
    public func setExpression(index: Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return false }
        return live2d_set_expression(handle, index)
    }

    @discardableResult
    public func toggleExpression(index: Int32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return false }
        return live2d_toggle_expression(handle, index)
    }

    @discardableResult
    public func playMotionGroup(index: UInt32) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return false }
        return live2d_play_motion_group(handle, index)
    }

    @discardableResult
    public func playRandomMotion() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { return false }
        return live2d_play_random_motion(handle)
    }
}
