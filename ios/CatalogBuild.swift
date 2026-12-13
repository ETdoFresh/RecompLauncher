import Foundation

// The native catalog supplies the repository. No web-view URLs or account
// credentials enter the GitHub session. Never run a repository's build scripts.
struct CatalogBuild {
    enum Problem: Error { case unavailable, limit, invalid }
    let id: String
    let repo: String
    let tag: String
    private let session = URLSession(configuration: .ephemeral)

    init?(id: String, listing: [String: Any]) {
        guard let repo = listing["repo"] as? String,
              repo.wholeMatch(of: #/[A-Za-z0-9_-][A-Za-z0-9._-]*\/[A-Za-z0-9_-][A-Za-z0-9._-]*/#) != nil
        else { return nil }
        self.id = id
        self.repo = repo
        let name = listing["tag"] as? String ?? ""
        tag = name.wholeMatch(of: #/[A-Za-z0-9_-][A-Za-z0-9._+-]*/#) == nil ? "" : name
    }

    private func metadata(_ path: String) async throws -> [String: Any]? {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/\(path)") else { throw Problem.invalid }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("RecompLauncher-iOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw Problem.unavailable }
        if http.statusCode == 404 { return nil }
        if [403, 429].contains(http.statusCode) { throw Problem.limit }
        guard http.statusCode == 200, let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw Problem.unavailable }
        return json
    }

    private func package(_ url: URL) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 45)
        request.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
        request.setValue("RecompLauncher-iOS", forHTTPHeaderField: "User-Agent")
        let (file, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem.unavailable }
        return try SourceGames.installVerified(file, id: id, repo: repo)
    }

    func attempt() async -> [String: Any] {
        defer { session.finishTasksAndInvalidate() }
        do {
            let release = try await metadata(tag.isEmpty ? "releases/latest" : "releases/tags/\(tag)")
            let assets = release?["assets"] as? [[String: Any]] ?? []
            let name = id + ".rlgame"
            if let asset = assets.first(where: { $0["name"] as? String == name }),
               let size = asset["size"] as? Int, size <= SourceGames.maxBytes,
               let address = asset["browser_download_url"] as? String,
               let url = URL(string: address), url.scheme == "https", url.host == "github.com",
               url.path.hasPrefix("/\(repo)/releases/download/") {
                return try await package(url)
            }
            let ref = tag.isEmpty ? "HEAD" : tag
            var tree = try await metadata("git/trees/\(ref)?recursive=1")
            if tree == nil && ref != "HEAD" { tree = try await metadata("git/trees/HEAD?recursive=1") }
            guard let tree, let files = tree["tree"] as? [[String: Any]] else {
                return ["reason": "GitHub has no accessible source tree for \(repo)."]
            }
            if let file = files.first(where: { $0["path"] as? String == name }),
               let size = file["size"] as? Int, size <= SourceGames.maxBytes,
               let sha = file["sha"] as? String, sha.wholeMatch(of: #/[0-9a-f]{40}/#) != nil,
               let url = URL(string: "https://api.github.com/repos/\(repo)/git/blobs/\(sha)") {
                return try await package(url)
            }
            let paths = files.compactMap { $0["path"] as? String }
            return ["reason": Self.diagnosis(paths, partial: tree["truncated"] as? Bool == true)]
        } catch Problem.limit {
            return ["reason": "GitHub limited this request. Try again later."]
        } catch Problem.invalid {
            return ["reason": "The package signature or project identity didn’t match."]
        } catch {
            return ["reason": "Couldn’t fetch the project from GitHub. Check your connection and retry."]
        }
    }

    static func diagnosis(_ paths: [String], partial: Bool) -> String {
        let extensions = paths.map { ($0 as NSString).pathExtension.lowercased() }
        let c = extensions.filter { $0 == "c" }.count
        let cpp = extensions.filter { ["cpp","cxx","cc"].contains($0) }.count
        let prefix = partial ? "Partial scan. " : ""
        if cpp > 0 {
            return prefix + "Found \(cpp) C++ and \(c) C files. This compiler supports C only. No signed iOS source package was found."
        }
        if c > 0 {
            return prefix + "Found \(c) C files. This project needs a signed package with its headers, build settings and assets."
        }
        if extensions.contains("rs") { return prefix + "This repository contains Rust. The phone compiler supports C." }
        if extensions.contains("cs") { return prefix + "This repository contains C#. The phone compiler supports C." }
        return prefix + "No C source or signed iOS source package found in the project."
    }
}
