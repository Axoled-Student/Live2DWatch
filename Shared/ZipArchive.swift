import Compression
import Foundation

public enum ZipArchiveError: LocalizedError {
    case invalidArchive
    case unsupportedCompression(UInt16)
    case decompressionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArchive: return "Invalid or corrupted ZIP archive."
        case .unsupportedCompression(let method): return "Unsupported ZIP compression method (\(method))."
        case .decompressionFailed(let file): return "Failed to decompress \(file)."
        }
    }
}

public enum ZipArchive {
    /// Extracts a standard ZIP file (stored + raw DEFLATE) into `destination`.
    /// Skips macOS `__MACOSX` junk and oversized Cubism editor project files (`.cmo3`, `.can3`, `.psd`).
    public static func extract(zipURL: URL, to destination: URL) throws {
        let data = try Data(contentsOf: zipURL, options: .mappedIfSafe)
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { throw ZipArchiveError.invalidArchive }

        // Locate End of Central Directory (EOCD) signature 0x06054b50
        let maxSearch = min(bytes.count, 65557)
        var eocdOffset: Int? = nil
        var i = bytes.count - 22
        let lowerBound = bytes.count - maxSearch
        while i >= lowerBound {
            if bytes[i] == 0x50 && bytes[i + 1] == 0x4B && bytes[i + 2] == 0x05 && bytes[i + 3] == 0x06 {
                eocdOffset = i
                break
            }
            i -= 1
        }
        guard let eocd = eocdOffset else { throw ZipArchiveError.invalidArchive }

        let totalEntries = Int(readU16(bytes, eocd + 10))
        let cdOffset = Int(readU32(bytes, eocd + 16))
        guard cdOffset >= 0, cdOffset < bytes.count else { throw ZipArchiveError.invalidArchive }

        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        var cursor = cdOffset
        var totalExtractedBytes: Int = 0
        let maxSingleEntryBytes = 256 * 1024 * 1024
        let maxTotalExtractedBytes = 512 * 1024 * 1024
        for _ in 0..<totalEntries {
            guard cursor + 46 <= bytes.count,
                  bytes[cursor] == 0x50, bytes[cursor + 1] == 0x4B,
                  bytes[cursor + 2] == 0x01, bytes[cursor + 3] == 0x02
            else {
                throw ZipArchiveError.invalidArchive
            }

            let compressionMethod = readU16(bytes, cursor + 10)
            let compressedSize = Int(readU32(bytes, cursor + 20))
            let uncompressedSize = Int(readU32(bytes, cursor + 24))
            let nameLen = Int(readU16(bytes, cursor + 28))
            let extraLen = Int(readU16(bytes, cursor + 30))
            let commentLen = Int(readU16(bytes, cursor + 32))
            let localHeaderOffset = Int(readU32(bytes, cursor + 42))

            guard cursor + 46 + nameLen <= bytes.count else { throw ZipArchiveError.invalidArchive }
            let nameBytes = bytes[(cursor + 46)..<(cursor + 46 + nameLen)]
            let rawName = String(bytes: nameBytes, encoding: .utf8)
                ?? String(bytes: nameBytes, encoding: .isoLatin1)
                ?? ""
            cursor += 46 + nameLen + extraLen + commentLen

            // Sanitize path traversal and skip junk/editor files
            let cleanName = rawName.replacingOccurrences(of: "\\", with: "/")
            if cleanName.isEmpty || cleanName.hasSuffix("/") || cleanName.contains("__MACOSX/") || cleanName.hasPrefix("/") {
                continue
            }
            let components = cleanName.split(separator: "/").filter { $0 != "." && $0 != ".." }
            if components.isEmpty { continue }
            let lower = cleanName.lowercased()
            if lower.hasSuffix(".cmo3") || lower.hasSuffix(".can3") || lower.hasSuffix(".psd") || lower.hasSuffix(".ds_store") {
                continue
            }

            guard localHeaderOffset + 30 <= bytes.count,
                  bytes[localHeaderOffset] == 0x50, bytes[localHeaderOffset + 1] == 0x4B,
                  bytes[localHeaderOffset + 2] == 0x03, bytes[localHeaderOffset + 3] == 0x04
            else {
                throw ZipArchiveError.invalidArchive
            }

            let lhNameLen = Int(readU16(bytes, localHeaderOffset + 26))
            let lhExtraLen = Int(readU16(bytes, localHeaderOffset + 28))
            let dataStart = localHeaderOffset + 30 + lhNameLen + lhExtraLen
            let dataEnd = dataStart + compressedSize
            guard dataStart >= 0, dataEnd <= bytes.count else { throw ZipArchiveError.invalidArchive }

            let outURL = destination.appendingPathComponent(components.joined(separator: "/"))
            try fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)

            guard uncompressedSize >= 0,
                  uncompressedSize <= maxSingleEntryBytes,
                  totalExtractedBytes <= maxTotalExtractedBytes - uncompressedSize
            else {
                throw ZipArchiveError.invalidArchive
            }
            totalExtractedBytes += uncompressedSize

            switch compressionMethod {
            case 0: // Stored
                let slice = Data(bytes[dataStart..<dataEnd])
                try slice.write(to: outURL, options: .atomic)
            case 8: // Raw DEFLATE (COMPRESSION_ZLIB in Apple Compression framework is raw RFC 1951 DEFLATE!)
                if uncompressedSize == 0 {
                    try Data().write(to: outURL, options: .atomic)
                } else {
                    let dstCap = max(uncompressedSize, 64)
                    var outData = Data(count: dstCap)
                    let decodedCount = outData.withUnsafeMutableBytes { dstBuf -> Int in
                        bytes.withUnsafeBytes { srcBuf -> Int in
                            guard let dstPtr = dstBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                                  let srcBase = srcBuf.baseAddress?.assumingMemoryBound(to: UInt8.self)
                            else { return 0 }
                            return compression_decode_buffer(
                                dstPtr,
                                dstCap,
                                srcBase.advanced(by: dataStart),
                                compressedSize,
                                nil,
                                COMPRESSION_ZLIB
                            )
                        }
                    }
                    guard decodedCount > 0 else {
                        throw ZipArchiveError.decompressionFailed(cleanName)
                    }
                    outData.count = decodedCount
                    try outData.write(to: outURL, options: .atomic)
                }
            default:
                throw ZipArchiveError.unsupportedCompression(compressionMethod)
            }
        }
    }

    /// Creates a standard uncompressed (stored) ZIP archive from a directory for fast WatchConnectivity transfer.
    public static func create(from directory: URL, to zipURL: URL) throws {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw ZipArchiveError.invalidArchive
        }

        let basePath = directory.standardizedFileURL.path
        var files: [(relativePath: String, data: Data)] = []
        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { continue }
            let full = fileURL.standardizedFileURL.path
            guard full.hasPrefix(basePath) else { continue }
            var rel = String(full.dropFirst(basePath.count))
            if rel.hasPrefix("/") { rel.removeFirst() }
            let fileData = try Data(contentsOf: fileURL)
            files.append((rel, fileData))
        }

        var archive = Data()
        var centralDir = Data()

        for entry in files {
            let nameData = Data(entry.relativePath.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let localOffset = UInt32(archive.count)

            // Local file header
            appendU32(&archive, 0x04034B50)
            appendU16(&archive, 20)
            appendU16(&archive, 0x0800) // UTF-8
            appendU16(&archive, 0)      // Stored
            appendU16(&archive, 0)
            appendU16(&archive, 0)
            appendU32(&archive, crc)
            appendU32(&archive, size)
            appendU32(&archive, size)
            appendU16(&archive, UInt16(nameData.count))
            appendU16(&archive, 0)
            archive.append(nameData)
            archive.append(entry.data)

            // Central directory header
            appendU32(&centralDir, 0x02014B50)
            appendU16(&centralDir, 20)
            appendU16(&centralDir, 20)
            appendU16(&centralDir, 0x0800)
            appendU16(&centralDir, 0)
            appendU16(&centralDir, 0)
            appendU16(&centralDir, 0)
            appendU32(&centralDir, crc)
            appendU32(&centralDir, size)
            appendU32(&centralDir, size)
            appendU16(&centralDir, UInt16(nameData.count))
            appendU16(&centralDir, 0)
            appendU16(&centralDir, 0)
            appendU16(&centralDir, 0)
            appendU16(&centralDir, 0)
            appendU32(&centralDir, 0)
            appendU32(&centralDir, localOffset)
            centralDir.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDir.count)
        archive.append(centralDir)

        // EOCD
        appendU32(&archive, 0x06054B50)
        appendU16(&archive, 0)
        appendU16(&archive, 0)
        appendU16(&archive, UInt16(files.count))
        appendU16(&archive, UInt16(files.count))
        appendU32(&archive, cdSize)
        appendU32(&archive, cdOffset)
        appendU16(&archive, 0)

        try archive.write(to: zipURL, options: .atomic)
    }

    private static func readU16(_ b: [UInt8], _ o: Int) -> UInt16 {
        UInt16(b[o]) | (UInt16(b[o + 1]) << 8)
    }

    private static func readU32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }

    private static func appendU16(_ d: inout Data, _ v: UInt16) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
    }

    private static func appendU32(_ d: inout Data, _ v: UInt32) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { d.append(contentsOf: $0) }
    }

    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}
