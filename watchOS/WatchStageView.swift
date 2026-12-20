import SwiftUI

struct WatchStageView: View {
    @EnvironmentObject private var store: ModelStore
    @EnvironmentObject private var sync: WatchSyncManager
    @StateObject private var controller = Live2DStageController()

    @State private var showControls = false
    @State private var showClockOverlay = false
    @FocusState private var crownFocused: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if store.selectedModel != nil {
                    Live2DCanvasView(
                        controller: controller,
                        renderWidth: 168,
                        renderHeight: 204,
                        frameInterval: 1.0 / 24.0
                    )
                    .focusable(true)
                    .focused($crownFocused)
                    .digitalCrownRotation(
                        $controller.zoomScale,
                        from: 0.75,
                        through: 2.4,
                        by: 0.05,
                        sensitivity: .medium,
                        isContinuous: false,
                        isHapticFeedbackEnabled: true
                    )

                    // Minimal watch clock overlay
                    if showClockOverlay {
                        VStack {
                            HStack {
                                Spacer()
                                TimelineView(.periodic(from: .now, by: 30)) { context in
                                    Text(context.date, format: .dateTime.hour().minute())
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(.white.opacity(0.88))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(.black.opacity(0.38), in: Capsule())
                                }
                            }
                            .padding(.top, 4)
                            .padding(.trailing, 8)
                            Spacer()
                        }
                        .allowsHitTesting(false)
                    }

                    // Cute floating reaction badge (top-left so it never covers the face)
                    if let badge = controller.reactionBadge {
                        Text(badge)
                            .font(.system(size: 18))
                            .padding(5)
                            .background(.ultraThinMaterial, in: Circle())
                            .transition(.scale.combined(with: .opacity))
                            .position(x: geo.size.width * 0.18, y: geo.size.height * 0.16)
                            .allowsHitTesting(false)
                    }

                    // Compact bottom floating action buttons
                    VStack {
                        Spacer()
                        HStack {
                            Button {
                                showControls = true
                            } label: {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 13, weight: .semibold))
                                    .frame(width: 30, height: 30)
                                    .background(.black.opacity(0.45), in: Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)

                            Spacer()

                            Button {
                                controller.triggerRandomAction(in: geo.size)
                            } label: {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(controller.theme.accentColor)
                                    .frame(width: 30, height: 30)
                                    .background(.black.opacity(0.45), in: Circle())
                                    .overlay(Circle().stroke(.white.opacity(0.18), lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 6)
                    }
                } else {
                    emptyStateView
                }

                if store.isImporting {
                    VStack(spacing: 6) {
                        ProgressView()
                            .tint(.cyan)
                        Text(store.importProgressText.isEmpty ? "Importing..." : store.importProgressText)
                            .font(.caption2)
                            .multilineTextAlignment(.center)
                    }
                    .padding(12)
                    .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .ignoresSafeArea()
        }
        .onAppear {
            controller.theme = .oledBlack
            controller.zoomScale = 1.45
            controller.offsetY = -0.42
            controller.load(model: store.selectedModel)
            crownFocused = true
        }
        .onChange(of: store.selectedModelID) { _, _ in
            controller.load(model: store.selectedModel)
        }
        .sheet(isPresented: $showControls) {
            WatchControlSheet(
                controller: controller,
                showClockOverlay: $showClockOverlay
            )
        }
    }

    private var emptyStateView: some View {
        ScrollView {
            VStack(spacing: 10) {
                Image(systemName: "sparkles.tv.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.cyan)
                    .padding(.top, 16)

                Text("Live2D Watch")
                    .font(.headline)

                Text("Import a model online or send one from the iPhone app.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if let err = store.lastError {
                    Text(err)
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }

                Button {
                    showControls = true
                } label: {
                    Label("Import Model", systemImage: "square.and.arrow.down")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 16)
        }
    }
}
