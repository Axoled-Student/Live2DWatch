import Foundation
import ImageIO
import UniformTypeIdentifiers

public struct ImportedLive2DModel: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var relativeModel3Path: String
    public var sourceURL: String?
    public var licenseNote: String?
    public var importedAt: Date
    public var sizeBytes: Int64

    public init(
        id: String,
        name: String,
        relativeModel3Path: String,
        sourceURL: String? = nil,
        licenseNote: String? = nil,
        importedAt: Date = Date(),
        sizeBytes: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.relativeModel3Path = relativeModel3Path
        self.sourceURL = sourceURL
        self.licenseNote = licenseNote
        self.importedAt = importedAt
        self.sizeBytes = sizeBytes
    }
}

public struct OnlineSampleModel: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let license: String
    public let model3URL: String

    public static let officialSamples: [OnlineSampleModel] = [
        OnlineSampleModel(
            id: "hiyori",
            name: "Hiyori",
            subtitle: "Live2D Cubism Sample · Schoolgirl",
            license: "Live2D Free Material License",
            model3URL: "https://raw.githubusercontent.com/Live2D/CubismWebSamples/develop/Samples/Resources/Hiyori/Hiyori.model3.json"
        ),
        OnlineSampleModel(
            id: "mao",
            name: "Mao",
            subtitle: "Live2D Cubism Sample · Mage · 8 Expressions",
            license: "Live2D Free Material License",
            model3URL: "https://raw.githubusercontent.com/Live2D/CubismWebSamples/develop/Samples/Resources/Mao/Mao.model3.json"
        ),
        OnlineSampleModel(
            id: "wanko",
            name: "Wanko",
            subtitle: "Live2D Cubism Sample · Puppy in Bowl",
            license: "Live2D Free Material License",
            model3URL: "https://raw.githubusercontent.com/Live2D/CubismWebSamples/develop/Samples/Resources/Wanko/Wanko.model3.json"
        ),
        OnlineSampleModel(
            id: "haru",
            name: "Haru",
            subtitle: "Live2D Cubism Sample · Classic",
            license: "Live2D Free Material License",
            model3URL: "https://raw.githubusercontent.com/Live2D/CubismWebSamples/develop/Samples/Resources/Haru/Haru.model3.json"
        ),
        OnlineSampleModel(
            id: "natori",
            name: "Natori",
            subtitle: "Live2D Cubism Sample · Butler",
            license: "Live2D Free Material License",
            model3URL: "https://raw.githubusercontent.com/Live2D/CubismWebSamples/develop/Samples/Resources/Natori/Natori.model3.json"
        ),
        OnlineSampleModel(
            id: "rice",
            name: "Rice",
            subtitle: "Live2D Cubism Sample · Alchemist",
            license: "Live2D Free Material License",
            model3URL: "https://raw.githubusercontent.com/Live2D/CubismWebSamples/develop/Samples/Resources/Rice/Rice.model3.json"
        )
    ]
}

public struct GitHubRepoResult: Identifiable, Sendable {
    public let id: Int
    public let fullName: String
    public let description: String
    public let stars: Int
    public let licenseName: String
    public let htmlURL: String
    public let defaultBranch: String
    public let importURL: String
    public let importKind: String
}

public enum ModelImportError: LocalizedError {
    case invalidURL
    case downloadFailed(String)
    case noModel3Found
    case validationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Please enter a valid URL."
        case .downloadFailed(let msg): return "Download failed: \(msg)"
        case .noModel3Found: return "No .model3.json file was found in this package."
        case .validationFailed(let msg): return "Model could not be loaded: \(msg)"
        }
    }
}

@MainActor
public final class ModelStore: ObservableObject {
    public static let shared = ModelStore()

    @Published public private(set) var models: [ImportedLive2DModel] = []
    @Published public var selectedModelID: String? {
        didSet {
            UserDefaults.standard.set(selectedModelID, forKey: "Live2DWatch.selectedModelID")
        }
    }
    @Published public var isImporting: Bool = false
    @Published public var importProgressText: String = ""
    @Published public var lastError: String?

    private let fm = FileManager.default
    private let rootDirectory: URL
    private let indexURL: URL

    public var selectedModel: ImportedLive2DModel? {
        if let id = selectedModelID, let found = models.first(where: { $0.id == id }) {
            return found
        }
        return models.first
    }

    public init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.rootDirectory = docs.appendingPathComponent("Live2DModels", isDirectory: true)
        self.indexURL = rootDirectory.appendingPathComponent("index.json")
        try? fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        self.selectedModelID = UserDefaults.standard.string(forKey: "Live2DWatch.selectedModelID")
        reloadIndex()
    }

    public func modelDirectory(for model: ImportedLive2DModel) -> URL {
        rootDirectory.appendingPathComponent(model.id, isDirectory: true)
    }

    public func model3URL(for model: ImportedLive2DModel) -> URL {
        modelDirectory(for: model).appendingPathComponent(model.relativeModel3Path)
    }

    public func reloadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([ImportedLive2DModel].self, from: data)
        else {
            models = []
            return
        }
        models = decoded.filter { fm.fileExists(atPath: model3URL(for: $0).path) }
        if selectedModelID == nil || !models.contains(where: { $0.id == selectedModelID }) {
            selectedModelID = models.first?.id
        }
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(models) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    public func delete(_ model: ImportedLive2DModel) {
        try? fm.removeItem(at: modelDirectory(for: model))
        models.removeAll { $0.id == model.id }
        if selectedModelID == model.id {
            selectedModelID = models.first?.id
        }
        saveIndex()
    }

    public func importSample(_ sample: OnlineSampleModel) async {
        await importFromURLString(sample.model3URL, customName: sample.name, licenseNote: sample.license)
    }

    public func importFromURLString(
        _ rawInput: String,
        customName: String? = nil,
        licenseNote: String? = nil
    ) async {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let initialURL = URL(string: trimmed) else {
            lastError = ModelImportError.invalidURL.localizedDescription
            return
        }

        isImporting = true
        lastError = nil
        importProgressText = "Preparing download..."
        defer {
            isImporting = false
            importProgressText = ""
        }

        do {
            let normalized = normalizeURL(initialURL)
            let imported: ImportedLive2DModel

            if normalized.path.lowercased().hasSuffix(".model3.json") {
                imported = try await importModel3JSON(
                    url: normalized,
                    customName: customName,
                    licenseNote: licenseNote
                )
            } else if isGitHubRepoRoot(normalized) {
                let zipURL = try await resolveGitHubRepoDownloadURL(repoURL: normalized)
                imported = try await importRemoteZip(
                    url: zipURL,
                    sourceURL: normalized.absoluteString,
                    customName: customName,
                    licenseNote: licenseNote
                )
            } else {
                imported = try await importRemoteZip(
                    url: normalized,
                    sourceURL: normalized.absoluteString,
                    customName: customName,
                    licenseNote: licenseNote
                )
            }

            models.insert(imported, at: 0)
            selectedModelID = imported.id
            saveIndex()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func importLocalZip(
        url: URL,
        customName: String? = nil,
        sourceURL: String? = nil,
        licenseNote: String? = nil
    ) async {
        isImporting = true
        lastError = nil
        importProgressText = "Extracting archive..."
        defer {
            isImporting = false
            importProgressText = ""
        }

        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }

        do {
            let imported = try await Task.detached(priority: .userInitiated) { [rootDirectory] in
                try Self.extractOptimizeAndValidateZip(
                    zipURL: url,
                    rootDirectory: rootDirectory,
                    customName: customName,
                    sourceURL: sourceURL,
                    licenseNote: licenseNote
                )
            }.value

            models.removeAll { $0.id == imported.id }
            models.insert(imported, at: 0)
            selectedModelID = imported.id
            saveIndex()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Creates a watch-optimized ZIP package (textures <= 512px) for WatchConnectivity transfer.
    public func prepareWatchPackage(for model: ImportedLive2DModel) async throws -> URL {
        let srcDir = modelDirectory(for: model)
        return try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let tmpRoot = fm.temporaryDirectory.appendingPathComponent("watch-pkg-\(UUID().uuidString)", isDirectory: true)
            let staging = tmpRoot.appendingPathComponent("model", isDirectory: true)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: staging) }

            try Self.copyDirectoryContents(from: srcDir, to: staging)
            Self.downscalePNGs(in: staging, maxDim: 512)

            let zipOut = tmpRoot.appendingPathComponent("\(model.id).zip")
            try ZipArchive.create(from: staging, to: zipOut)
            return zipOut
        }.value
    }

    // MARK: - Online GitHub Search (Verified Importable Live2D Models Only)

    private struct GitHubRepoItem: Decodable, Sendable {
        struct License: Decodable, Sendable { let spdx_id: String?; let name: String? }
        let id: Int
        let full_name: String
        let description: String?
        let stargazers_count: Int
        let license: License?
        let html_url: String
        let default_branch: String
    }

    private static func fetchGitHubSearchItems(query: String, perPage: Int) async -> [GitHubRepoItem] {
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.github.com/search/repositories?q=\(encoded)&sort=stars&per_page=\(perPage)")
        else {
            return []
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Live2DWatch/1.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, http.statusCode == 200
        else {
            return []
        }

        struct SearchResp: Decodable { let items: [GitHubRepoItem] }
        return (try? JSONDecoder().decode(SearchResp.self, from: data).items) ?? []
    }

    private static func probeReleaseZipViaWeb(fullName: String) async -> String? {
        guard let latestURL = URL(string: "https://github.com/\(fullName)/releases/latest") else {
            return nil
        }
        var req = URLRequest(url: latestURL)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8

        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let finalURL = resp.url?.absoluteString,
              let range = finalURL.range(of: "/releases/tag/")
        else {
            return nil
        }

        let tag = String(finalURL[range.upperBound...])
        guard !tag.isEmpty,
              let assetsURL = URL(string: "https://github.com/\(fullName)/releases/expanded_assets/\(tag)")
        else {
            return nil
        }

        var assetsReq = URLRequest(url: assetsURL)
        assetsReq.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        assetsReq.timeoutInterval = 8

        guard let (htmlData, assetsResp) = try? await URLSession.shared.data(for: assetsReq),
              let http = assetsResp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let html = String(data: htmlData, encoding: .utf8)
        else {
            return nil
        }

        let desktopBinaryKeywords = [
            "macos", "darwin", "osx", "win32", "win64", "windows", "linux",
            "desktop", "setup", "installer", "toolkit", "x86_64", "amd64", "arm64", ".exe", ".dmg"
        ]
        guard let regex = try? NSRegularExpression(pattern: #"href="(/[^"]+/releases/download/[^"]+\.zip)""#) else {
            return nil
        }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        for m in matches where m.numberOfRanges >= 2 {
            let path = nsHTML.substring(with: m.range(at: 1))
            let lower = path.lowercased()
            if !desktopBinaryKeywords.contains(where: { lower.contains($0) }) {
                return "https://github.com\(path)"
            }
        }
        return nil
    }

    private static func probeImportableRepo(_ item: GitHubRepoItem) async -> GitHubRepoResult? {
        let branch = item.default_branch.isEmpty ? "main" : item.default_branch
        let encodedBranch = branch.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? branch
        let repoNameLower = item.full_name.lowercased()
        let descLower = (item.description ?? "").lowercased()

        // 1. Check GitHub web releases first (ZERO GitHub API rate-limit usage!)
        let looksLikeLive2DRepo = repoNameLower.contains("live2d")
            || descLower.contains("model3")
            || descLower.contains("moc3")
            || descLower.contains("皮套")
        if looksLikeLive2DRepo, let releaseZipURL = await probeReleaseZipViaWeb(fullName: item.full_name) {
            return GitHubRepoResult(
                id: item.id,
                fullName: item.full_name,
                description: item.description ?? "Verified Live2D Release ZIP",
                stars: item.stargazers_count,
                licenseName: item.license?.spdx_id ?? item.license?.name ?? "Check repo license",
                htmlURL: item.html_url,
                defaultBranch: branch,
                importURL: releaseZipURL,
                importKind: "Verified ZIP"
            )
        }

        // 2. Otherwise inspect repo git tree for a .model3.json + real binary .moc3 (> 1 KB, not a Git LFS pointer)
        if let treeURL = URL(string: "https://api.github.com/repos/\(item.full_name)/git/trees/\(encodedBranch)?recursive=1") {
            var req = URLRequest(url: treeURL)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("Live2DWatch/1.0", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 8

            struct TreeResp: Decodable {
                struct Node: Decodable { let path: String; let size: Int? }
                let tree: [Node]?
            }

            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let decoded = try? JSONDecoder().decode(TreeResp.self, from: data),
               let nodes = decoded.tree {
                var model3Paths: [String] = []
                var validMocDirs = Set<String>()
                for node in nodes {
                    let lower = node.path.lowercased()
                    if lower.hasSuffix(".model3.json") {
                        model3Paths.append(node.path)
                    } else if lower.hasSuffix(".moc3"), (node.size ?? 0) > 1024 {
                        let dir = (node.path as NSString).deletingLastPathComponent
                        validMocDirs.insert(dir)
                    }
                }
                if let matchedModel3 = model3Paths.first(where: { validMocDirs.contains(($0 as NSString).deletingLastPathComponent) }) {
                    let encodedPath = matchedModel3.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? matchedModel3
                    let rawURL = "https://raw.githubusercontent.com/\(item.full_name)/\(encodedBranch)/\(encodedPath)"
                    return GitHubRepoResult(
                        id: item.id,
                        fullName: item.full_name,
                        description: item.description ?? "Verified Live2D Cubism model",
                        stars: item.stargazers_count,
                        licenseName: item.license?.spdx_id ?? item.license?.name ?? "Check repo license",
                        htmlURL: item.html_url,
                        defaultBranch: branch,
                        importURL: rawURL,
                        importKind: "Verified Model3"
                    )
                }
            }
        }

        return nil
    }

    public static func searchGitHubModels(query: String) async throws -> [GitHubRepoResult] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)

        // Run targeted name search + broad Live2D search in parallel so real model repos
        // like jingshendegege/deepseek-niang-live2d surface ahead of generic AI/MCP apps.
        async let nameMatches: [GitHubRepoItem] = q.isEmpty
            ? []
            : fetchGitHubSearchItems(query: "\(q) live2d in:name", perPage: 8)
        async let broadMatches: [GitHubRepoItem] = fetchGitHubSearchItems(
            query: q.isEmpty ? "live2d model3" : "\(q) live2d",
            perPage: 10
        )

        let combinedRaw = await nameMatches + broadMatches
        var seen = Set<Int>()
        var uniqueCandidates: [GitHubRepoItem] = []
        for item in combinedRaw {
            if seen.insert(item.id).inserted {
                uniqueCandidates.append(item)
            }
            if uniqueCandidates.count >= 14 { break }
        }

        // Verify each candidate in parallel so ONLY actually importable Live2D models are returned.
        return await withTaskGroup(of: (Int, GitHubRepoResult?).self) { group in
            for (idx, item) in uniqueCandidates.enumerated() {
                group.addTask {
                    let verified = await probeImportableRepo(item)
                    return (idx, verified)
                }
            }
            var ordered: [(Int, GitHubRepoResult)] = []
            for await (idx, result) in group {
                if let result {
                    ordered.append((idx, result))
                }
            }
            ordered.sort { $0.0 < $1.0 }
            return ordered.map(\.1)
        }
    }

    // MARK: - Private Download Helpers

    private func normalizeURL(_ url: URL) -> URL {
        // Convert github.com/owner/repo/blob/branch/path -> raw.githubusercontent.com/owner/repo/branch/path
        if url.host?.lowercased() == "github.com" {
            let comps = url.pathComponents
            if comps.count >= 6 && comps[3] == "blob" {
                let owner = comps[1]
                let repo = comps[2]
                let rest = comps[4...].joined(separator: "/")
                if let raw = URL(string: "https://raw.githubusercontent.com/\(owner)/\(repo)/\(rest)") {
                    return raw
                }
            }
        }
        return url
    }

    private func isGitHubRepoRoot(_ url: URL) -> Bool {
        guard url.host?.lowercased() == "github.com" else { return false }
        let comps = url.pathComponents.filter { $0 != "/" }
        return comps.count == 2
    }

    private func resolveGitHubRepoDownloadURL(repoURL: URL) async throws -> URL {
        let comps = repoURL.pathComponents.filter { $0 != "/" }
        let owner = comps[0]
        let repo = comps[1]

        // 1. Check latest release assets for a .zip
        if let relAPI = URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest") {
            var req = URLRequest(url: relAPI)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("Live2DWatch/1.0", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let assets = json["assets"] as? [[String: Any]] {
                for asset in assets {
                    if let name = asset["name"] as? String,
                       name.lowercased().hasSuffix(".zip"),
                       let dl = asset["browser_download_url"] as? String,
                       let dlURL = URL(string: dl) {
                        return dlURL
                    }
                }
            }
        }

        // 2. Fallback to repo archive ZIP using the repository's default_branch
        var defaultBranch = "main"
        if let repoAPI = URL(string: "https://api.github.com/repos/\(owner)/\(repo)") {
            var req = URLRequest(url: repoAPI)
            req.setValue("Live2DWatch/1.0", forHTTPHeaderField: "User-Agent")
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let branch = obj["default_branch"] as? String, !branch.isEmpty {
                defaultBranch = branch
            }
        }
        let encodedBranch = defaultBranch.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? defaultBranch
        if let archiveURL = URL(string: "https://github.com/\(owner)/\(repo)/archive/refs/heads/\(encodedBranch).zip") {
            return archiveURL
        }
        throw ModelImportError.invalidURL
    }

    private func importRemoteZip(
        url: URL,
        sourceURL: String,
        customName: String?,
        licenseNote: String?
    ) async throws -> ImportedLive2DModel {
        importProgressText = "Downloading ZIP..."
        let (tempURL, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ModelImportError.downloadFailed("HTTP \(http.statusCode)")
        }

        importProgressText = "Extracting & optimizing textures..."
        return try await Task.detached(priority: .userInitiated) { [rootDirectory] in
            try Self.extractOptimizeAndValidateZip(
                zipURL: tempURL,
                rootDirectory: rootDirectory,
                customName: customName,
                sourceURL: sourceURL,
                licenseNote: licenseNote
            )
        }.value
    }

    private func importModel3JSON(
        url: URL,
        customName: String?,
        licenseNote: String?
    ) async throws -> ImportedLive2DModel {
        importProgressText = "Fetching model manifest..."
        let (manifestData, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ModelImportError.downloadFailed("HTTP \(http.statusCode)")
        }

        guard let json = try JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
              let fileRefs = json["FileReferences"] as? [String: Any]
        else {
            throw ModelImportError.noModel3Found
        }

        // Collect all relative files referenced by .model3.json
        var relativeFiles = Set<String>()
        if let moc = fileRefs["Moc"] as? String { relativeFiles.insert(moc) }
        if let textures = fileRefs["Textures"] as? [String] { textures.forEach { relativeFiles.insert($0) } }
        if let physics = fileRefs["Physics"] as? String { relativeFiles.insert(physics) }
        if let pose = fileRefs["Pose"] as? String { relativeFiles.insert(pose) }
        if let expressions = fileRefs["Expressions"] as? [[String: Any]] {
            for exp in expressions {
                if let f = exp["File"] as? String { relativeFiles.insert(f) }
            }
        }
        if let motions = fileRefs["Motions"] as? [String: [[String: Any]]] {
            for (_, list) in motions {
                for item in list {
                    if let f = item["File"] as? String { relativeFiles.insert(f) }
                }
            }
        }

        let modelID = UUID().uuidString
        let modelDir = rootDirectory.appendingPathComponent(modelID, isDirectory: true)
        try fm.createDirectory(at: modelDir, withIntermediateDirectories: true)

        let manifestFilename = url.lastPathComponent.isEmpty ? "model.model3.json" : url.lastPathComponent
        let manifestOut = modelDir.appendingPathComponent(manifestFilename)
        do {
            try manifestData.write(to: manifestOut, options: .atomic)

            let baseURL = url.deletingLastPathComponent()
            let canonicalModelDirPath = modelDir.standardizedFileURL.path + "/"
            let fileList = Array(relativeFiles)
            var completed = 0

            for rel in fileList {
                completed += 1
                importProgressText = "Downloading assets (\(completed)/\(fileList.count))..."
                let candidateDest = modelDir.appendingPathComponent(rel).standardizedFileURL
                guard candidateDest.path.hasPrefix(canonicalModelDirPath) else {
                    continue
                }
                guard let assetURL = URL(string: rel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rel, relativeTo: baseURL) else {
                    continue
                }
                if let (data, resp) = try? await URLSession.shared.data(from: assetURL),
                   let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                    try fm.createDirectory(at: candidateDest.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try data.write(to: candidateDest, options: .atomic)
                }
            }
        } catch {
            try? fm.removeItem(at: modelDir)
            throw error
        }

        importProgressText = "Optimizing & validating model..."
        let maxTex: Int = {
            #if os(watchOS)
            return 512
            #else
            return 1024
            #endif
        }()

        return try await Task.detached(priority: .userInitiated) {
            Self.downscalePNGs(in: modelDir, maxDim: maxTex)
            do {
                _ = try Live2DModelSession(model3URL: manifestOut, maxTextureDim: UInt32(maxTex))
            } catch {
                try? FileManager.default.removeItem(at: modelDir)
                throw ModelImportError.validationFailed(error.localizedDescription)
            }
            let inferredName = customName
                ?? manifestFilename
                    .replacingOccurrences(of: ".model3.json", with: "", options: .caseInsensitive)
            let size = Self.directorySize(at: modelDir)
            return ImportedLive2DModel(
                id: modelID,
                name: inferredName,
                relativeModel3Path: manifestFilename,
                sourceURL: url.absoluteString,
                licenseNote: licenseNote,
                importedAt: Date(),
                sizeBytes: size
            )
        }.value
    }

    private nonisolated static func extractOptimizeAndValidateZip(
        zipURL: URL,
        rootDirectory: URL,
        customName: String?,
        sourceURL: String?,
        licenseNote: String?
    ) throws -> ImportedLive2DModel {
        let fm = FileManager.default
        let modelID = UUID().uuidString
        let destDir = rootDirectory.appendingPathComponent(modelID, isDirectory: true)
        try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

        do {
            try ZipArchive.extract(zipURL: zipURL, to: destDir)
            guard let model3FullURL = findFirstModel3JSON(in: destDir) else {
                throw ModelImportError.noModel3Found
            }

            let maxTex: Int = {
                #if os(watchOS)
                return 512
                #else
                return 1024
                #endif
            }()
            downscalePNGs(in: destDir, maxDim: maxTex)

            // Validate by loading once via Live2DCore
            _ = try Live2DModelSession(model3URL: model3FullURL, maxTextureDim: UInt32(maxTex))

            let basePath = destDir.standardizedFileURL.path
            let fullPath = model3FullURL.standardizedFileURL.path
            var rel = fullPath.hasPrefix(basePath) ? String(fullPath.dropFirst(basePath.count)) : model3FullURL.lastPathComponent
            if rel.hasPrefix("/") { rel.removeFirst() }

            let fallbackName = model3FullURL.lastPathComponent
                .replacingOccurrences(of: ".model3.json", with: "", options: .caseInsensitive)
            let size = directorySize(at: destDir)

            return ImportedLive2DModel(
                id: modelID,
                name: customName?.isEmpty == false ? customName! : fallbackName,
                relativeModel3Path: rel,
                sourceURL: sourceURL,
                licenseNote: licenseNote,
                importedAt: Date(),
                sizeBytes: size
            )
        } catch {
            try? fm.removeItem(at: destDir)
            throw error
        }
    }

    private nonisolated static func findFirstModel3JSON(in directory: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return nil }

        for case let url as URL in enumerator {
            if url.lastPathComponent.lowercased().hasSuffix(".model3.json") {
                return url
            }
        }
        return nil
    }

    private nonisolated static func downscalePNGs(in directory: URL, maxDim: Int) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        var pngs: [URL] = []
        for case let url as URL in enumerator {
            if url.pathExtension.lowercased() == "png" {
                pngs.append(url)
            }
        }

        // If a model has many textures, cap a bit tighter to preserve watchOS RAM
        let effectiveMax = pngs.count > 6 ? min(maxDim, 512) : maxDim

        for url in pngs {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                  let w = props[kCGImagePropertyPixelWidth] as? Int,
                  let h = props[kCGImagePropertyPixelHeight] as? Int,
                  max(w, h) > effectiveMax
            else { continue }

            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: effectiveMax,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            guard let thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary),
                  let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { continue }

            CGImageDestinationAddImage(dest, thumb, nil)
            CGImageDestinationFinalize(dest)
        }
    }

    private nonisolated static func copyDirectoryContents(from src: URL, to dst: URL) throws {
        let fm = FileManager.default
        let items = try fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil)
        for item in items {
            let target = dst.appendingPathComponent(item.lastPathComponent)
            try fm.copyItem(at: item, to: target)
        }
    }

    private nonisolated static func directorySize(at url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                total += Int64(size)
            }
        }
        return total
    }
}
