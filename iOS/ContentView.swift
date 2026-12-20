import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: ModelStore
    @EnvironmentObject private var sync: WatchSyncManager
    @StateObject private var controller = Live2DStageController()

    @State private var selectedTab: Int = 0
    @State private var pinchStartZoom: Double? = nil

    var body: some View {
        TabView(selection: $selectedTab) {
            stageTab
                .tabItem {
                    Label("Stage", systemImage: "sparkles.tv")
                }
                .tag(0)

            libraryTab
                .tabItem {
                    Label("Library", systemImage: "square.stack.3d.up")
                }
                .tag(1)

            OnlineSearchView(onImported: {
                selectedTab = 0
            })
            .tabItem {
                Label("Import", systemImage: "globe.badge.chevron.backward")
            }
            .tag(2)
        }
        .tint(.cyan)
        .onAppear {
            controller.load(model: store.selectedModel)
        }
        .onChange(of: store.selectedModelID) { _, _ in
            controller.load(model: store.selectedModel)
        }
    }

    // MARK: - Stage Tab

    private var stageTab: some View {
        NavigationStack {
            GeometryReader { geo in
                ZStack {
                    if let model = store.selectedModel {
                        Live2DCanvasView(
                            controller: controller,
                            renderWidth: 420,
                            renderHeight: 520,
                            frameInterval: 1.0 / 30.0
                        )
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { val in
                                    let base = pinchStartZoom ?? controller.zoomScale
                                    if pinchStartZoom == nil {
                                        pinchStartZoom = base
                                    }
                                    controller.zoomScale = max(0.65, min(2.6, base * val))
                                }
                                .onEnded { _ in
                                    pinchStartZoom = nil
                                }
                        )

                        // Floating top status + controls overlay
                        VStack(spacing: 0) {
                            if !sync.statusMessage.isEmpty {
                                Text(sync.statusMessage)
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(.ultraThinMaterial, in: Capsule())
                                    .padding(.top, 8)
                            }

                            if let badge = controller.reactionBadge {
                                Text(badge)
                                    .font(.system(size: 30))
                                    .padding(10)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .padding(.top, 12)
                                    .transition(.scale.combined(with: .opacity))
                            }

                            Spacer()

                            // Bottom Interactive Dock
                            VStack(spacing: 10) {
                                // Interaction hint & quick actions
                                HStack(spacing: 10) {
                                    Button {
                                        controller.triggerRandomAction(in: geo.size)
                                    } label: {
                                        Label("Wave", systemImage: "sparkles")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(.ultraThinMaterial, in: Capsule())
                                    }

                                    Button {
                                        controller.triggerShakeReaction()
                                    } label: {
                                        Label("Dizzy", systemImage: "tornado")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(.ultraThinMaterial, in: Capsule())
                                    }

                                    Button {
                                        Task {
                                            await sync.sendModelToWatch(model)
                                        }
                                    } label: {
                                        Label("Send to Watch", systemImage: "applewatch.radiowaves.left.and.right")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(Color.cyan.opacity(0.28), in: Capsule())
                                            .overlay(Capsule().stroke(Color.cyan.opacity(0.6), lineWidth: 1))
                                    }
                                    .disabled(sync.isTransferring)
                                }

                                // Mood strip
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(Live2DMood.allCases) { mood in
                                            Button {
                                                controller.setMood(mood)
                                            } label: {
                                                Label(mood.label, systemImage: mood.symbol)
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 6)
                                                    .background(
                                                        controller.selectedMood == mood
                                                            ? controller.theme.accentColor.opacity(0.35)
                                                            : Color.white.opacity(0.1),
                                                        in: Capsule()
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                }

                                // Model Outfits, Accessories & Expressions (.exp3.json — stackable!)
                                if let exps = controller.session?.expressions, !exps.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            Button {
                                                controller.clearExpressions()
                                            } label: {
                                                Text("Reset")
                                                    .font(.caption2.weight(.medium))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(
                                                        controller.activeExpressionIndices.isEmpty
                                                            ? Color.white.opacity(0.25)
                                                            : Color.white.opacity(0.08),
                                                        in: Capsule()
                                                    )
                                            }
                                            .buttonStyle(.plain)

                                            Button {
                                                controller.randomizeLook()
                                            } label: {
                                                Label("Mix", systemImage: "dice")
                                                    .font(.caption2.weight(.semibold))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(Color.cyan.opacity(0.24), in: Capsule())
                                            }
                                            .buttonStyle(.plain)

                                            ForEach(Array(exps.enumerated()), id: \.offset) { idx, name in
                                                let active = controller.activeExpressionIndices.contains(idx)
                                                Button {
                                                    controller.toggleExpression(idx)
                                                } label: {
                                                    HStack(spacing: 4) {
                                                        if active {
                                                            Image(systemName: "checkmark")
                                                                .font(.system(size: 9, weight: .bold))
                                                        }
                                                        Text(name)
                                                    }
                                                    .font(.caption2.weight(.medium))
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(
                                                        active
                                                            ? Color.pink.opacity(0.45)
                                                            : Color.white.opacity(0.08),
                                                        in: Capsule()
                                                    )
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.horizontal, 14)
                                    }
                                }

                                // Model Motions (.motion3.json)
                                if let groups = controller.session?.motionGroups, !groups.isEmpty {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 8) {
                                            ForEach(Array(groups.enumerated()), id: \.offset) { idx, name in
                                                Button {
                                                    controller.playMotionGroup(idx)
                                                } label: {
                                                    Label(name, systemImage: "figure.wave")
                                                        .font(.caption2.weight(.medium))
                                                        .padding(.horizontal, 10)
                                                        .padding(.vertical, 5)
                                                        .background(Color.white.opacity(0.1), in: Capsule())
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.horizontal, 14)
                                    }
                                }
                            }
                            .padding(.vertical, 12)
                            .background(
                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.75)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        }
                    } else {
                        emptyStageView
                    }
                }
            }
            .navigationTitle(store.selectedModel?.name ?? "Live2D Watch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Theme", selection: $controller.theme) {
                            ForEach(StageTheme.allCases) { t in
                                Text(t.label).tag(t)
                            }
                        }
                        Toggle("Tilt Physics", isOn: $controller.wristTiltEnabled)
                        Toggle("Auto Idle", isOn: $controller.autoIdleEnabled)
                        Button("Reset Zoom") {
                            controller.handleDoubleTap()
                            pinchStartZoom = nil
                        }
                    } label: {
                        Image(systemName: "paintpalette")
                    }
                }
            }
        }
    }

    private var emptyStageView: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles.tv.fill")
                .font(.system(size: 52))
                .foregroundStyle(.cyan)

            Text("No Live2D Model Imported")
                .font(.title3.bold())

            Text("Import any Live2D Cubism 3/4/5 model from a URL, GitHub search, or local ZIP file, then interact and send it to your Apple Watch.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            Button {
                selectedTab = 2
            } label: {
                Label("Import or Search Online", systemImage: "square.and.arrow.down")
                    .font(.headline)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
        }
    }

    // MARK: - Library Tab

    private var libraryTab: some View {
        NavigationStack {
            List {
                if store.models.isEmpty {
                    ContentUnavailableView(
                        "No Models Yet",
                        systemImage: "square.stack.3d.up.slash",
                        description: Text("Head to the Import tab to download a model online or import a ZIP.")
                    )
                } else {
                    Section("Imported Models (\(store.models.count))") {
                        ForEach(store.models) { model in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(model.name)
                                            .font(.headline)
                                        if store.selectedModelID == model.id {
                                            Text("Active")
                                                .font(.caption2.bold())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(Color.cyan.opacity(0.25), in: Capsule())
                                                .foregroundStyle(.cyan)
                                        }
                                    }
                                    Text(formatBytes(model.sizeBytes))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if let lic = model.licenseNote, !lic.isEmpty {
                                        Text(lic)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                Spacer()

                                Button {
                                    store.selectedModelID = model.id
                                    selectedTab = 0
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title2)
                                        .foregroundStyle(.cyan)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    Task {
                                        await sync.sendModelToWatch(model)
                                    }
                                } label: {
                                    Image(systemName: "applewatch.radiowaves.left.and.right")
                                        .font(.title3)
                                        .foregroundStyle(.white)
                                }
                                .buttonStyle(.plain)
                                .disabled(sync.isTransferring)
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                store.delete(store.models[index])
                            }
                        }
                    }
                }

                if !sync.statusMessage.isEmpty {
                    Section("Apple Watch Sync") {
                        Text(sync.statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Library")
        }
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
