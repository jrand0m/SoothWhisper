import Foundation

public struct IncompleteDownloadError: LocalizedError {
    public let missing: [String]
    public var errorDescription: String? {
        "\(missing.count) model file(s) didn't finish downloading (the connection probably dropped)."
    }
}

/// Verifies a local model folder against the Hugging Face file listing (names + sizes), so a
/// half-finished download is never mistaken for a good one.
public enum HFManifest {
    struct Entry: Decodable { let type: String; let path: String; let size: Int64? }

    public static func expectedFiles(repo: String, folder: String, session: URLSession = .shared) async throws -> [(path: String, size: Int64)] {
        let encoded = folder.split(separator: "/").map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        guard let url = URL(string: "https://huggingface.co/api/models/\(repo)/tree/main/\(encoded)?recursive=1") else { return [] }
        var req = URLRequest(url: url); req.timeoutInterval = 30
        if let t = TokenStore.read() { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "Hugging Face listing returned HTTP \(http.statusCode)"])
        }
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        return entries.filter { $0.type == "file" }.map { ($0.path, $0.size ?? 0) }
    }

    /// - Parameters:
    ///   - localRoot: local directory that mirrors the repo root (contains `folder` inside).
    public static func verify(repo: String, folders: [String], localRoot: URL) async throws {
        var missing: [String] = []
        for folder in folders {
            let files = try await expectedFiles(repo: repo, folder: folder)
            if files.isEmpty { missing.append("\(folder) (not found on server)"); continue }
            for f in files {
                let local = localRoot.appendingPathComponent(f.path)
                let attrs = try? FileManager.default.attributesOfItem(atPath: local.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value
                if size == nil || (f.size > 0 && size != f.size) { missing.append(f.path) }
            }
        }
        if !missing.isEmpty { throw IncompleteDownloadError(missing: missing) }
    }
}
