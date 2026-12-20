import SwiftUI

struct WatchControlSheet: View {
    @EnvironmentObject private var store: ModelStore
    @ObservedObject var controller: Live2DStageController
    @Binding var showClockOverlay: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var urlInput: String = ""
    @State private var searchQuery: String = ""
    @State private var searchResults: [GitHubRepoResult] = []
    @State private var isSearching: Bool = false
    @State private var searchError: String? = nil

    var body: some View {
        NavigationStack {
            List {
                // Quick Interactive Moods (work on any Cubism model!)
                if controller.session != nil {
                    Section("Mood") {
                        ForEach(Live2DMood.allCases) { mood in
                            Button {
                                controller.setMood(mood)
                                dismiss()
                            } label: {
                                HStack {
                                    Label(mood.label, systemImage: mood.symbol)
                                    Spacer()
                                    if controller.selectedMood == mood {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.cyan)
                                    }
                                }
                            }
                        }

                        Button {
                            controller.triggerShakeReaction()
                            dismiss()
                        } label: {
                            Label("Shake / Dizzy", systemImage: "tornado")
                        }
                    }

                    // Model Outfits, Accessories & Expressions (.exp3.json — stackable!)
                    if let exps = controller.session?.expressions, !exps.isEmpty {
                        Section("Outfits & Expressions") {
                            Button {
                                controller.randomizeLook()
                            } label: {
                                Label("Random Mix", systemImage: "dice")
                                    .foregroundStyle(.cyan)
                            }

                            Button {
                                controller.clearExpressions()
                            } label: {
                                HStack {
                                    Text("Reset All")
                                    Spacer()
                                    if controller.activeExpressionIndices.isEmpty {
                                        Image(systemName: "checkmark").foregroundStyle(.cyan)
                                    }
                                }
                            }

                            ForEach(Array(exps.enumerated()), id: \.offset) { idx, name in
                                Button {
                                    controller.toggleExpression(idx)
                                } label: {
                                    HStack {
                                        Text(name)
                                            .lineLimit(1)
                                        Spacer()
                                        if controller.activeExpressionIndices.contains(idx) {
                                            Image(systemName: "checkmark").foregroundStyle(.pink)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Model Motions (.motion3.json)
                    if let groups = controller.session?.motionGroups, !groups.isEmpty {
                        Section("Motions") {
                            ForEach(Array(groups.enumerated()), id: \.offset) { idx, name in
                                Button {
                                    controller.playMotionGroup(idx)
                                    dismiss()
                                } label: {
                                    Label(name, systemImage: "figure.wave")
                                        .lineLimit(1)
                                }
                            }
                        }
                    }

                    // Theme & Settings
                    Section("Stage") {
                        Picker("Theme", selection: $controller.theme) {
                            ForEach(StageTheme.allCases) { t in
                                Text(t.label).tag(t)
                            }
                        }

                        Toggle("Wrist Tilt", isOn: $controller.wristTiltEnabled)
                            .onChange(of: controller.wristTiltEnabled) { _, enabled in
                                if enabled {
                                    controller.startMotionUpdates()
                                } else {
                                    controller.stopMotionUpdates()
                                }
                            }

                        Toggle("Clock", isOn: $showClockOverlay)

                        Toggle("Auto Idle", isOn: $controller.autoIdleEnabled)
                            .onChange(of: controller.autoIdleEnabled) { _, enabled in
                                controller.session?.setAutoIdle(enabled)
                            }

                        Button {
                            controller.handleDoubleTap()
                            dismiss()
                        } label: {
                            Label("Reset Zoom", systemImage: "arrow.counterclockwise")
                        }
                    }
                }

                // Imported Models
                if !store.models.isEmpty {
                    Section("Models") {
                        ForEach(store.models) { model in
                            Button {
                                store.selectedModelID = model.id
                                dismiss()
                            } label: {
                                HStack {
                                    Text(model.name)
                                        .lineLimit(1)
                                    Spacer()
                                    if store.selectedModelID == model.id {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(.cyan)
                                    }
                                }
                            }
                        }
                        .onDelete { offsets in
                            for index in offsets {
                                store.delete(store.models[index])
                            }
                        }
                    }
                }

                // Online Samples (fetched on demand, never bundled)
                Section("Import Online Sample") {
                    ForEach(OnlineSampleModel.officialSamples.prefix(4)) { sample in
                        Button {
                            dismiss()
                            Task {
                                await store.importSample(sample)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(sample.name)
                                    .font(.caption.weight(.semibold))
                                Text(sample.license)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Direct URL import on Watch (no phone needed)
                Section("Import URL") {
                    TextField("ZIP or model3.json URL", text: $urlInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button {
                        let target = urlInput
                        urlInput = ""
                        dismiss()
                        Task {
                            await store.importFromURLString(target)
                        }
                    } label: {
                        Label("Download & Import", systemImage: "arrow.down.circle.fill")
                    }
                    .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                // Standalone GitHub Search directly on Apple Watch
                Section("Search GitHub Models") {
                    TextField("e.g. live2d, deepseek", text: $searchQuery)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        isSearching = true
                        searchError = nil
                        let q = searchQuery
                        Task {
                            do {
                                let res = try await ModelStore.searchGitHubModels(query: q)
                                await MainActor.run {
                                    searchResults = Array(res.prefix(6))
                                    isSearching = false
                                }
                            } catch {
                                await MainActor.run {
                                    searchError = error.localizedDescription
                                    isSearching = false
                                }
                            }
                        }
                    } label: {
                        Label(isSearching ? "Searching..." : "Search", systemImage: "magnifyingglass")
                    }
                    .disabled(isSearching)

                    if let searchError {
                        Text(searchError)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }

                    ForEach(searchResults) { repo in
                        Button {
                            dismiss()
                            Task {
                                await store.importFromURLString(
                                    repo.importURL,
                                    customName: repo.fullName.split(separator: "/").last.map(String.init),
                                    licenseNote: repo.licenseName
                                )
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(repo.fullName)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text("✓ \(repo.importKind) · ★ \(repo.stars)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Live2D")
        }
    }
}
