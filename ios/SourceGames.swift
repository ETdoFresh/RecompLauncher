import CryptoKit
import UIKit
import UniformTypeIdentifiers

// An interpreter with native pointers is part of the trusted app. Verify the
// exact bytes again at launch, before unpacking anything or invoking the player.
enum SourceGames {
    private enum Failure: Error { case invalid }
    private struct Package: Decodable {
        let repo: String?
        let revision: String?
        let versionName: String?
        let controls: [String]?
        let version: Int
        let id: String
        let title: String
        let sources: [Data]
        let assets: [String: Data]
    }
    static let maxBytes = 128 * 1024 * 1024 + 64
    private static let files = FileManager.default
    private static let directory = URL.applicationSupportDirectory.appendingPathComponent("SourceGames")
    private static let bundled = Bundle.main.bundleURL.appendingPathComponent("SourceGames")
    static let engine = Bundle.main.object(forInfoDictionaryKey: "RLSourcePlayer") as? String
    private static let key: Curve25519.Signing.PublicKey? = {
        guard let path = Bundle.main.url(forResource: "SourceSigner", withExtension: "pub"),
              let data = try? Data(contentsOf: path) else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: data)
    }()

    private static func valid(_ id: String) -> Bool {
        id.wholeMatch(of: #/[a-z0-9][a-z0-9-]{0,62}/#) != nil
    }

    private static func read(_ url: URL) throws -> (Package, Data) {
        let limit = maxBytes
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, (65...limit).contains(size),
              let key else { throw Failure.invalid }
        let bytes = try Data(contentsOf: url)
        let payload = bytes.dropFirst(64)
        guard bytes.count == size, key.isValidSignature(bytes.prefix(64), for: payload) else {
            throw Failure.invalid
        }
        let game = try PropertyListDecoder().decode(Package.self, from: payload)
        guard game.version == 1, valid(game.id), (1...80).contains(game.title.count),
              (1...256).contains(game.sources.count), game.assets.count <= 8192 else { throw Failure.invalid }
        for path in game.assets.keys {
            let parts = path.components(separatedBy: "/")
            guard !path.contains("\0"), !parts.contains(".."), !parts.contains("."), !parts.contains("") else {
                throw Failure.invalid
            }
        }
        return (game, bytes)
    }

    private static func items() -> [[String: Any]] {
        var entries: [String: [String: Any]] = [:]
        for folder in [bundled, directory] {
            let urls = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for url in urls where url.pathExtension == "rlgame" {
                guard let (game, _) = try? read(url), url.lastPathComponent == game.id + ".rlgame" else { continue }
                entries[game.id] = ["id": game.id, "title": game.title, "removable": folder == directory,
                                    "repo": game.repo ?? "", "version": game.versionName ?? ""]
            }
        }
        return entries.keys.sorted().compactMap { entries[$0] }
    }

    private static func play(_ id: String) async throws -> Bool? {
        guard valid(id), let engine else { throw Failure.invalid }
        let name = id + ".rlgame"
        let local = directory.appendingPathComponent(name)
        let url = files.fileExists(atPath: local.path) ? local : bundled.appendingPathComponent(name)
        let (game, bytes) = try read(url)
        guard game.id == id else { throw Failure.invalid }
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let assets = folder.appendingPathComponent("assets")
        try files.createDirectory(at: assets, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        for (index, source) in game.sources.enumerated() {
            try source.write(to: folder.appendingPathComponent("\(index).i"))
        }
        for (path, data) in game.assets {
            let file = assets.appendingPathComponent(path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: .withoutOverwriting)
        }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let cache = URL.cachesDirectory.appendingPathComponent("SourceGames/\(id)")
        try files.createDirectory(at: cache, withIntermediateDirectories: true)
        let config: [String: Any] = ["id": id, "title": game.title, "folder": folder.path,
            "count": game.sources.count, "controls": game.controls ?? [], "cache": cache.appendingPathComponent("\(build)-\(digest).mir").path]
        return await NativePlayer.runSource(engine, config: config)
    }

    static func installVerified(_ file: URL, id: String, repo: String) throws -> [String: Any] {
        guard let (game, bytes) = try? read(file), game.id == id, game.repo == repo else {
            throw CatalogBuild.Problem.invalid
        }
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try bytes.write(to: directory.appendingPathComponent(id + ".rlgame"), options: .atomic)
        return ["installed": true]
    }

    static func handle(_ action: String) async throws -> [String: Any] {
        guard engine != nil, key != nil else { return ["enabled": false] }
        var personal = false
        if action == "importSource" {
            if let url = await PackagePicker.choose() {
                defer { try? files.removeItem(at: url) }
                guard url.pathExtension.lowercased() == "rlgame", let (game, bytes) = try? read(url) else {
                    await PackagePicker.invalidPackage()
                    return ["cancelled": true]
                }
                try files.createDirectory(at: directory, withIntermediateDirectories: true)
                try bytes.write(to: directory.appendingPathComponent(game.id + ".rlgame"), options: .atomic)
                personal = game.repo == nil
            }
        } else if action.hasPrefix("playSource:") {
            guard let played = try await play(String(action.dropFirst("playSource:".count))) else {
                return ["cancelled": true]
            }
            return ["played": played]
        } else if action.hasPrefix("removeSource:") {
            let id = String(action.dropFirst("removeSource:".count))
            guard valid(id), await PackagePicker.confirmRemoval() else { return ["cancelled": true] }
            try files.removeItem(at: directory.appendingPathComponent(id + ".rlgame"))
            try? files.removeItem(at: URL.cachesDirectory.appendingPathComponent("SourceGames/\(id)"))
        }
        return ["enabled": true, "games": items(), "personal": personal]
    }
}

@MainActor
private final class PackagePicker: NSObject, UIDocumentPickerDelegate {
    private static let shared = PackagePicker()
    private var pending: CheckedContinuation<URL?, Never>?

    private static var presenter: UIViewController? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.keyWindow?.rootViewController
    }

    static func choose() async -> URL? {
        guard let root = presenter, root.presentedViewController == nil, shared.pending == nil else { return nil }
        return await withCheckedContinuation { continuation in
            shared.pending = continuation
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
            picker.isModalInPresentation = true
            picker.delegate = shared
            root.present(picker, animated: true)
        }
    }

    static func invalidPackage() {
        guard let root = presenter else { return }
        let alert = UIAlertController(title: "Couldn’t verify game",
            message: "Choose a .rlgame package signed with this launcher’s package key.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        root.present(alert, animated: true)
    }

    static func confirmRemoval() async -> Bool {
        guard let root = presenter, root.presentedViewController == nil else { return false }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: "Remove this package?", message: "Saved games are kept.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in continuation.resume(returning: false) })
            alert.addAction(UIAlertAction(title: "Remove", style: .destructive) { _ in continuation.resume(returning: true) })
            root.present(alert, animated: true)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        pending?.resume(returning: urls.first)
        pending = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        pending?.resume(returning: nil)
        pending = nil
    }
}
