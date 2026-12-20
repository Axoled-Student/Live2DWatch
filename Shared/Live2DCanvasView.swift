import CoreMotion
import SwiftUI
#if os(watchOS)
import WatchKit
#else
import UIKit
#endif

public struct StageParticle: Identifiable {
    public let id = UUID()
    public var x: CGFloat
    public var y: CGFloat
    public var vx: CGFloat
    public var vy: CGFloat
    public var symbol: String
    public var color: Color
    public var scale: CGFloat
    public var createdAt: Date
}

@MainActor
public final class Live2DStageController: ObservableObject {
    @Published public private(set) var session: Live2DModelSession?
    @Published public private(set) var loadedModelID: String?
    @Published public private(set) var loadError: String?
    @Published public private(set) var isLoading: Bool = false

    @Published public var selectedMood: Live2DMood = .neutral
    @Published public var activeExpressionIndices: Set<Int> = []
    @Published public var theme: StageTheme = .midnightAura
    @Published public var wristTiltEnabled: Bool = true {
        didSet {
            if !wristTiltEnabled {
                session?.setTilt(roll: 0, pitch: 0)
            }
        }
    }
    @Published public var autoIdleEnabled: Bool = true {
        didSet {
            session?.setAutoIdle(autoIdleEnabled)
        }
    }
    @Published public var zoomScale: Double = 1.05
    @Published public var offsetY: Float = 0.0
    @Published public var particles: [StageParticle] = []
    @Published public var reactionBadge: String? = nil

    private let motionManager = CMMotionManager()
    private var lastShakeAt: Date = .distantPast
    private var lastPatHapticAt: Date = .distantPast

    public init() {}

    public func load(model: ImportedLive2DModel?) {
        guard let model else {
            session = nil
            loadedModelID = nil
            loadError = nil
            return
        }
        if loadedModelID == model.id && session != nil { return }

        isLoading = true
        loadError = nil
        let modelURL = ModelStore.shared.model3URL(for: model)
        let modelID = model.id

        #if os(watchOS)
        let maxTex: UInt32 = 512
        #else
        let maxTex: UInt32 = 1024
        #endif

        Task.detached(priority: .userInitiated) {
            do {
                let loaded = try Live2DModelSession(model3URL: modelURL, maxTextureDim: maxTex)
                await MainActor.run {
                    self.session = loaded
                    self.loadedModelID = modelID
                    self.selectedMood = .neutral
                    self.activeExpressionIndices = []
                    self.isLoading = false
                    loaded.setAutoIdle(self.autoIdleEnabled)
                }
            } catch {
                await MainActor.run {
                    self.session = nil
                    self.loadedModelID = nil
                    self.loadError = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }

    public func startMotionUpdates() {
        guard wristTiltEnabled else {
            stopMotionUpdates()
            return
        }
        #if !targetEnvironment(simulator)
        if motionManager.isDeviceMotionAvailable && !motionManager.isDeviceMotionActive {
            motionManager.deviceMotionUpdateInterval = 1.0 / 25.0
            motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let self, let motion, self.wristTiltEnabled else { return }
                let g = motion.gravity
                let roll = Float(max(-1.0, min(1.0, g.x * 1.4)))
                let pitch = Float(max(-1.0, min(1.0, (g.y + 0.5) * 1.3)))
                self.session?.setTilt(roll: roll, pitch: pitch)

                let acc = motion.userAcceleration
                let mag = sqrt(acc.x * acc.x + acc.y * acc.y + acc.z * acc.z)
                if mag > 1.85 && Date().timeIntervalSince(self.lastShakeAt) > 1.2 {
                    self.lastShakeAt = Date()
                    self.triggerShakeReaction()
                }
            }
        }
        #endif
    }

    public func stopMotionUpdates() {
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        session?.setTilt(roll: 0, pitch: 0)
    }

    public func setMood(_ mood: Live2DMood) {
        selectedMood = mood
        session?.setMood(mood)
        if mood == .owo {
            showBadge("OwO")
            playHaptic(.success)
        } else {
            playHaptic(.click)
        }
    }

    public func toggleExpression(_ index: Int) {
        guard let session else { return }
        let isNowOn = session.toggleExpression(index: Int32(index))
        if isNowOn {
            activeExpressionIndices.insert(index)
        } else {
            activeExpressionIndices.remove(index)
        }
        playHaptic(.click)
    }

    public func clearExpressions() {
        activeExpressionIndices.removeAll()
        session?.toggleExpression(index: -1)
        playHaptic(.click)
    }

    public func randomizeLook() {
        guard let session else { return }
        let total = session.expressions.count
        activeExpressionIndices.removeAll()
        session.toggleExpression(index: -1)
        if total > 0 {
            let pickCount = min(total, Int.random(in: 1...min(3, total)))
            let chosen = Array(0..<total).shuffled().prefix(pickCount)
            for idx in chosen {
                if session.toggleExpression(index: Int32(idx)) {
                    activeExpressionIndices.insert(idx)
                }
            }
        }
        let funMoods: [Live2DMood] = [.happy, .blush, .wink, .owo, .neutral]
        if let mood = funMoods.randomElement() {
            setMood(mood)
        }
        showBadge("🎲")
        playHaptic(.success)
    }

    public func playMotionGroup(_ index: Int) {
        session?.playMotionGroup(index: UInt32(index))
        playHaptic(.click)
    }

    public func triggerRandomAction(in size: CGSize) {
        session?.triggerTap(normX: 0, normY: 0.2)
        spawnParticles(
            at: CGPoint(x: size.width * 0.5, y: size.height * 0.36),
            symbols: ["sparkle", "star.fill", "music.note"],
            color: theme.accentColor,
            count: 5
        )
        showBadge("✨")
        playHaptic(.success)
    }

    public func triggerShakeReaction() {
        session?.triggerShake()
        showBadge("💫")
        playHaptic(.notification)
    }

    public func handleTap(at point: CGPoint, in size: CGSize) {
        let nx = Float((point.x / max(size.width, 1)) * 2.0 - 1.0)
        let ny = Float(1.0 - (point.y / max(size.height, 1)) * 2.0)
        session?.setLookAt(x: nx, y: ny)
        session?.triggerTap(normX: nx, normY: ny)

        let isHead = point.y < size.height * 0.42
        spawnParticles(
            at: point,
            symbols: isHead ? ["heart.fill", "sparkle"] : ["sparkle", "star.fill"],
            color: isHead ? .pink : theme.accentColor,
            count: 4
        )
        showBadge(isHead ? "♡" : "✨")
        playHaptic(.click)
    }

    public func handleDrag(at point: CGPoint, translation: CGSize, in size: CGSize) {
        let nx = Float((point.x / max(size.width, 1)) * 2.0 - 1.0)
        let ny = Float(1.0 - (point.y / max(size.height, 1)) * 2.0)
        session?.setLookAt(x: nx, y: ny)

        // Head-pat detection: rubbing horizontally in the upper 48% of the stage!
        if point.y < size.height * 0.48 && abs(translation.width) > 10 {
            session?.triggerHeadPat(intensity: 0.45)
            if Date().timeIntervalSince(lastPatHapticAt) > 0.28 {
                lastPatHapticAt = Date()
                spawnParticles(
                    at: point,
                    symbols: ["heart.fill"],
                    color: Color(red: 1.0, green: 0.42, blue: 0.68),
                    count: 2
                )
                playHaptic(.click)
            }
        }
    }

    public func handleDragEnd() {
        session?.setLookAt(x: 0, y: 0)
    }

    public func handleDoubleTap() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) {
            #if os(watchOS)
            zoomScale = 1.45
            offsetY = -0.42
            #else
            zoomScale = 1.05
            offsetY = 0.0
            #endif
        }
        session?.triggerBlink()
        playHaptic(.success)
    }

    public func pruneParticles(now: Date) {
        if particles.isEmpty { return }
        particles.removeAll { now.timeIntervalSince($0.createdAt) > 1.0 }
    }

    private func spawnParticles(at point: CGPoint, symbols: [String], color: Color, count: Int) {
        let now = Date()
        for _ in 0..<count {
            let p = StageParticle(
                x: point.x + CGFloat.random(in: -14...14),
                y: point.y + CGFloat.random(in: -10...10),
                vx: CGFloat.random(in: -28...28),
                vy: CGFloat.random(in: -62 ... -26),
                symbol: symbols.randomElement() ?? "sparkle",
                color: color,
                scale: CGFloat.random(in: 0.75...1.25),
                createdAt: now
            )
            particles.append(p)
        }
        if particles.count > 24 {
            particles.removeFirst(particles.count - 24)
        }
    }

    private func showBadge(_ text: String) {
        reactionBadge = text
        Task {
            try? await Task.sleep(nanoseconds: 750_000_000)
            if self.reactionBadge == text {
                self.reactionBadge = nil
            }
        }
    }

    public enum HapticKind {
        case click, success, notification
    }

    public func playHaptic(_ kind: HapticKind) {
        #if os(watchOS)
        let device = WKInterfaceDevice.current()
        switch kind {
        case .click: device.play(.click)
        case .success: device.play(.success)
        case .notification: device.play(.notification)
        }
        #else
        switch kind {
        case .click:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .success:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .notification:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
        #endif
    }
}

private final class Live2DRenderDriver: ObservableObject, @unchecked Sendable {
    @Published var currentFrame: CGImage?
    private let queue = DispatchQueue(label: "app.live2dwatch.render", qos: .userInteractive)
    private let stateLock = NSLock()
    private var isRendering = false
    private var lastTick = Date()

    func requestFrame(
        session: Live2DModelSession,
        width: Int,
        height: Int,
        scale: Float,
        offsetY: Float,
        fallbackDt: Float
    ) {
        stateLock.lock()
        if isRendering {
            stateLock.unlock()
            return
        }
        isRendering = true
        let now = Date()
        let rawDt = Float(now.timeIntervalSince(lastTick))
        lastTick = now
        stateLock.unlock()

        let dt = (rawDt > 0.001 && rawDt < 0.25) ? rawDt : fallbackDt
        queue.async { [weak self] in
            session.update(dt: dt)
            let img = session.renderImage(
                width: width,
                height: height,
                scale: scale,
                offsetX: 0.0,
                offsetY: offsetY
            )
            DispatchQueue.main.async {
                guard let self else { return }
                if let img {
                    self.currentFrame = img
                }
                self.stateLock.lock()
                self.isRendering = false
                self.stateLock.unlock()
            }
        }
    }
}

public struct Live2DCanvasView: View {
    @ObservedObject public var controller: Live2DStageController
    public let renderWidth: Int
    public let renderHeight: Int
    public let frameInterval: TimeInterval

    @StateObject private var driver = Live2DRenderDriver()
    @State private var dragStart: CGPoint?

    public init(
        controller: Live2DStageController,
        renderWidth: Int,
        renderHeight: Int,
        frameInterval: TimeInterval = 1.0 / 30.0
    ) {
        self.controller = controller
        self.renderWidth = renderWidth
        self.renderHeight = renderHeight
        self.frameInterval = frameInterval
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                controller.theme.backgroundView
                    .ignoresSafeArea()

                if let session = controller.session {
                    TimelineView(.periodic(from: .now, by: frameInterval)) { timeline in
                        let now = timeline.date
                        ZStack {
                            if let frameImage = driver.currentFrame {
                                Image(decorative: frameImage, scale: 1.0, orientation: .up)
                                    .interpolation(.medium)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: geo.size.width, height: geo.size.height)
                            }

                            // Floating interactive particles
                            ForEach(controller.particles) { p in
                                let age = max(0, now.timeIntervalSince(p.createdAt))
                                let progress = min(1.0, age / 0.95)
                                Image(systemName: p.symbol)
                                    .font(.system(size: 13 * p.scale, weight: .bold))
                                    .foregroundStyle(p.color)
                                    .shadow(color: p.color.opacity(0.6), radius: 4)
                                    .opacity(1.0 - progress)
                                    .position(
                                        x: p.x + p.vx * age,
                                        y: p.y + p.vy * age
                                    )
                            }
                        }
                        .onChange(of: timeline.date) { _, tick in
                            controller.pruneParticles(now: tick)
                            driver.requestFrame(
                                session: session,
                                width: renderWidth,
                                height: renderHeight,
                                scale: Float(controller.zoomScale),
                                offsetY: controller.offsetY,
                                fallbackDt: Float(frameInterval)
                            )
                        }
                        .onAppear {
                            driver.requestFrame(
                                session: session,
                                width: renderWidth,
                                height: renderHeight,
                                scale: Float(controller.zoomScale),
                                offsetY: controller.offsetY,
                                fallbackDt: Float(frameInterval)
                            )
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                if dragStart == nil { dragStart = value.startLocation }
                                let dist = hypot(value.translation.width, value.translation.height)
                                if dist > 6 {
                                    controller.handleDrag(
                                        at: value.location,
                                        translation: value.translation,
                                        in: geo.size
                                    )
                                }
                            }
                            .onEnded { value in
                                let dist = hypot(value.translation.width, value.translation.height)
                                if dist <= 8 {
                                    controller.handleTap(at: value.location, in: geo.size)
                                } else {
                                    controller.handleDragEnd()
                                }
                                dragStart = nil
                            }
                    )
                    .simultaneousGesture(
                        TapGesture(count: 2).onEnded {
                            controller.handleDoubleTap()
                        }
                    )
                } else if controller.isLoading {
                    VStack(spacing: 8) {
                        ProgressView()
                            .tint(controller.theme.accentColor)
                        Text("Loading Live2D...")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                } else if let err = controller.loadError {
                    VStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                    }
                }
            }
        }
        .onAppear {
            controller.startMotionUpdates()
        }
        .onDisappear {
            controller.stopMotionUpdates()
        }
    }
}
