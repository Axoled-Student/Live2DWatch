import SwiftUI
import UniformTypeIdentifiers

struct OnlineSearchView: View {
    @EnvironmentObject private var store: ModelStore
    var onImported: () -> Void

    @State private var urlText: String = ""
    @State private var searchQuery: String = ""
    @State private var searchResults: [GitHubRepoResult] = []
    @State private var isSearching: Bool = false
    @State private var searchError: String? = nil
    @State private var showFileImporter: Bool = false

    var body: some View {
        NavigationStack {
            List {
                if store.isImporting {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                                .tint(.cyan)
                            Text(store.importProgressText.isEmpty ? "Importing model..." : store.importProgressText)
                                .font(.subheadline)
                        }
                    }
                }

                if let err = store.lastError {
                    Section {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .font(.caption)
                    }
                }

                // Direct URL & Local ZIP
                Section("Import by URL or File") {
                    TextField("Paste .zip, GitHub repo, or .model3.json URL", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    Button {
                        let target = urlText
                        Task {
                            await store.importFromURLString(target)
                            if store.lastError == nil {
                                urlText = ""
                                onImported()
                            }
                        }
                    } label: {
                        Label("Download & Import URL", systemImage: "arrow.down.circle.fill")
                    }
                    .disabled(store.isImporting || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Import .zip from Files", systemImage: "folder.badge.plus")
                    }
                    .disabled(store.isImporting)
                }

                // Search GitHub Online for Live2D Models
                Section("Search GitHub Live2D Models") {
                    HStack {
                        TextField("e.g. vtuber, live2d, deepseek, moc3", text: $searchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit {
                                runSearch()
                            }

                        Button("Search") {
                            runSearch()
                        }
                        .disabled(isSearching)
                    }

                    if isSearching {
                        HStack {
                            ProgressView()
                            Text("Searching GitHub...")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else if let searchError {
                        Text(searchError)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    ForEach(searchResults) { repo in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(repo.fullName)
                                    .font(.subheadline.bold())
                                    .lineLimit(1)
                                Spacer()
                                Label("\(repo.stars)", systemImage: "star.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.yellow)
                            }
                            Text(repo.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)

                            HStack {
                                Text(repo.importKind)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.16), in: Capsule())

                                Text(repo.licenseName)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.white.opacity(0.1), in: Capsule())

                                Spacer()

                                Button("Import") {
                                    Task {
                                        await store.importFromURLString(
                                            repo.importURL,
                                            customName: repo.fullName.split(separator: "/").last.map(String.init),
                                            licenseNote: repo.licenseName
                                        )
                                        if store.lastError == nil {
                                            onImported()
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .tint(.cyan)
                                .disabled(store.isImporting)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // Official Live2D Sample Models (fetched online, never bundled)
                Section {
                    ForEach(OnlineSampleModel.officialSamples) { sample in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(sample.name)
                                    .font(.headline)
                                Text(sample.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(sample.license)
                                    .font(.caption2)
                                    .foregroundStyle(.cyan.opacity(0.85))
                            }
                            Spacer()
                            Button("Import") {
                                Task {
                                    await store.importSample(sample)
                                    if store.lastError == nil {
                                        onImported()
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .tint(.cyan)
                            .disabled(store.isImporting)
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("Official Live2D Sample Models (Online)")
                } footer: {
                    Text("Sample models are fetched directly from Live2D/CubismWebSamples on demand and are not bundled inside the app.")
                }
            }
            .navigationTitle("Import Models")
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [UTType.zip],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let url = urls.first {
                    Task {
                        await store.importLocalZip(url: url)
                        if store.lastError == nil {
                            onImported()
                        }
                    }
                }
            }
        }
    }

    private func runSearch() {
        isSearching = true
        searchError = nil
        let q = searchQuery
        Task {
            do {
                let items = try await ModelStore.searchGitHubModels(query: q)
                await MainActor.run {
                    searchResults = items
                    isSearching = false
                }
            } catch {
                await MainActor.run {
                    searchError = error.localizedDescription
                    isSearching = false
                }
            }
        }
    }
}
