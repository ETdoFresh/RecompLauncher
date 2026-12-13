import Foundation
import Security
import UIKit

// Match the launcher's device approval protocol in docs/LAUNCHER-API.md.
// The web view receives display data only. Approval URLs and credentials stay native.
private enum ServiceError: Error { case invalid, unauthorized, storage }

private final class DirectRequests: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private struct Session: Codable {
    let token: String
    let username: String

    static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Bundle.main.bundleIdentifier!,
         kSecAttrAccount as String: "recomplauncher.com"]
    }

    static func read() throws -> Session? {
        var search = query
        search[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw ServiceError.storage }
        return try JSONDecoder().decode(Session.self, from: data)
    }

    func save() throws {
        var item = Self.query
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = try JSONEncoder().encode(self)
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw ServiceError.storage }
    }

    static func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ServiceError.storage }
    }
}

private typealias Object = [String: Any]

private struct Approval {
    let poll: String
    let url: URL
    let expires: Date
    let interval: Int
}

private actor LauncherService {
    static let shared = LauncherService()
    private let http = URLSession(configuration: .ephemeral, delegate: DirectRequests(), delegateQueue: nil)
    private let site = "https://recomplauncher.com"
    private var approval: Approval?
    private var generation = 0
    private var cache: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("launcher-catalog-v2.json")
    }

    private func fetch(_ request: URLRequest) async throws -> Object {
        let (data, response) = try await http.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw ServiceError.invalid }
        if status == 401 { throw ServiceError.unauthorized }
        guard status == 200, let result = try JSONSerialization.jsonObject(with: data) as? Object,
              result["ok"] as? Bool != false else { throw ServiceError.invalid }
        return result
    }

    private func api(_ action: String, body: Object? = nil, session: Session? = nil) async throws -> Object {
        var request = URLRequest(url: URL(string: "\(site)/api/launcher.php?a=\(action)")!, timeoutInterval: 12)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if let session {
            request.setValue("Bearer " + session.token, forHTTPHeaderField: "Authorization")
            request.setValue(session.token, forHTTPHeaderField: "X-RL-Token")
        }
        return try await fetch(request)
    }

    private func catalog(force: Bool) async throws -> Object {
        let cached = (try? Data(contentsOf: cache)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? Object }
        if !force, let cached, let time = cached["time"] as? Double,
           Date().timeIntervalSince1970 - time < 3600 { return cached }
        do {
            let source = try await fetch(URLRequest(url: URL(string: site + "/pc-catalog.json")!, timeoutInterval: 30))
            guard let apps = source["apps"] as? [Object], !apps.isEmpty else { throw ServiceError.invalid }
            let fields = Set(["id", "name", "game", "origin", "cover", "hero", "blurb", "version",
                              "author", "repo", "tag", "systems", "downloads", "released", "soon", "needs"])
            let compact = apps.map { game in game.filter { fields.contains($0.key) } }
            let result: Object = ["apps": compact, "banner": source["banner"] ?? [],
                                  "origins": source["origins"] ?? [], "time": Date().timeIntervalSince1970]
            try? JSONSerialization.data(withJSONObject: result).write(to: cache, options: .atomic)
            return result
        } catch {
            guard var cached else { throw error }
            cached["offline"] = true
            return cached
        }
    }

    private func account() async throws -> Object {
        guard let session = try Session.read() else { return [:] }
        let current = generation
        var result: Object = ["username": session.username]
        do {
            let me = try await api("me", session: session)
            guard current == generation else { return [:] }
            if let user = me["account"] as? Object, let name = user["username"] as? String {
                result["username"] = name
            }
            let library = try await api("library", session: session)
            result["saved"] = (library["saved"] as? [Object] ?? []).compactMap { $0["id"] as? String }
        } catch ServiceError.unauthorized {
            if current == generation { try Session.clear() }
            return [:]
        } catch {
            result["offline"] = true
        }
        return current == generation ? result : [:]
    }

    private func start() async throws -> Object {
        guard try Session.read() == nil else { return try await account() }
        generation += 1
        let current = generation
        approval = nil
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let reply = try await api("link-start", body: ["device": "RecompLauncher iOS", "os": "ios", "version": version])
        guard current == generation, let poll = reply["poll"] as? String, !poll.isEmpty,
              let address = reply["url"] as? String, let url = URL(string: address),
              url.scheme == "https", url.host == "recomplauncher.com", url.port == nil,
              ["/activate", "/activate.php"].contains(url.path) else { throw ServiceError.invalid }
        let link = Approval(poll: poll, url: url,
                            expires: Date().addingTimeInterval(reply["expires"] as? Double ?? 600),
                            interval: max(2, reply["interval"] as? Int ?? 3))
        approval = link
        return try await open(link)
    }

    private func open(_ link: Approval) async throws -> Object {
        guard await UIApplication.shared.open(link.url) else { throw ServiceError.invalid }
        return ["status": "pending", "interval": link.interval]
    }

    private func poll(_ link: Approval) async throws -> Object {
        let reply = try await api("link-poll", body: ["poll": link.poll])
        guard approval?.poll == link.poll else { return [:] }
        let status = reply["status"] as? String
        if status == "pending" { return ["status": "pending", "interval": link.interval] }
        approval = nil
        if let status, ["expired", "denied"].contains(status) { return ["status": status] }
        guard status == "ok", let token = reply["token"] as? String, !token.isEmpty,
              let user = reply["account"] as? Object, let username = user["username"] as? String,
              !username.isEmpty else { throw ServiceError.invalid }
        try Session(token: token, username: username).save()
        generation += 1
        return try await account()
    }

    private func build(_ id: String) async throws -> Object {
        guard SourceGames.engine != nil else { throw ServiceError.invalid }
        let source = try await catalog(force: false)
        guard let apps = source["apps"] as? [Object],
              let listing = apps.first(where: { $0["id"] as? String == id }),
              let project = CatalogBuild(id: id, listing: listing) else {
            return ["reason": "No source repository is available for this listing."]
        }
        return await project.attempt()
    }

    func run(_ action: String) async throws -> Data {
        let result: Object
        switch action {
        case "list", "refresh":
            var list: Object
            do {
                list = try await catalog(force: action == "refresh")
            } catch {
                guard !NativePlayer.titles.isEmpty else { throw error }
                list = ["apps": [], "origins": [], "banner": [], "offline": true]
            }
            list["players"] = Array(WebPlayers.titles.keys)
            list["nativePlayers"] = NativePlayer.titles
            result = list
        case let command where command.hasPrefix("buildCatalog:"):
            result = try await build(String(command.dropFirst("buildCatalog:".count)))
        case "sources", "importSource":
            result = try await SourceGames.handle(action)
        case let command where command.hasPrefix("playSource:") || command.hasPrefix("removeSource:"):
            result = try await SourceGames.handle(command)
        case "account": result = try await account()
        case "start": result = try await start()
        case "poll", "reopen":
            if let link = approval, link.expires > Date() {
                result = try await (action == "poll" ? poll(link) : open(link))
            } else {
                approval = nil
                result = ["status": "expired"]
            }
        case "cancel", "signout":
            generation += 1
            approval = nil
            if action == "signout", let session = try Session.read() {
                try Session.clear()
                _ = try? await api("signout", body: [:], session: session)
            }
            result = [:]
        default: throw ServiceError.invalid
        }
        return try JSONSerialization.data(withJSONObject: result)
    }
}

@_cdecl("rl_request")
func launcherRequest(_ raw: UnsafePointer<CChar>, _ context: UnsafeMutableRawPointer) {
    let action = String(cString: raw)
    Task {
        do {
            let data = try await LauncherService.shared.run(action)
            data.withUnsafeBytes { bytes in
                rl_response(context, bytes.baseAddress, data.count)
            }
        } catch {
            rl_response(context, nil, 0)
        }
    }
}
