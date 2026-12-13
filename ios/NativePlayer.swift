import UIKit

// Only frameworks embedded and signed during the app build can supply a player.
// The catalog and web view supply project IDs, never paths or executable code.
final class NativePlayer: NSObject {
    private typealias Entry = @convention(c) (@convention(c) () -> Void) -> Int32
    static let titles = Bundle.main.object(forInfoDictionaryKey: "RLNativePlayers") as? [String: String] ?? [:]
    private typealias Prepare = @convention(c) (UnsafeMutableRawPointer, @convention(c) (Bool) -> Void) -> Void
    private typealias SourcePrepare = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, @convention(c) (Bool) -> Void) -> Void
    private static var sourcePrepares: [String: SourcePrepare] = [:]
    private static var sourceReady: ((Bool) -> Void)?
    private var finished: ((Bool) -> Void)?
    private static var prepares: [String: Prepare] = [:]
    private static var pending: UnsafeMutableRawPointer?
    private static var current: NativePlayer?
    private static var entries: [String: Entry] = [:]
    private let entry: Entry
    private let launcher: UIWindow
    private var completion: ((Bool) -> Void)?

    private init(entry: @escaping Entry, launcher: UIWindow, completion: @escaping (Bool) -> Void) {
        self.entry = entry
        self.launcher = launcher
        self.completion = completion
    }

    private static func resolve(_ name: String) -> Entry? {
        if let cached = entries[name] { return cached }
        guard let directory = Bundle.main.privateFrameworksURL else { return nil }
        let file = directory.appendingPathComponent(name + ".framework").appendingPathComponent(name)
        guard let handle = dlopen(file.path, RTLD_NOW | RTLD_LOCAL) else { return nil }
        guard let symbol = dlsym(handle, "RLRun") else {
            dlclose(handle)
            return nil
        }
        // UIKit classes registered by a framework must live for the life of the process.
        let entry = unsafeBitCast(symbol, to: Entry.self)
        if let prepare = dlsym(handle, "RLPrepare") {
            prepares[name] = unsafeBitCast(prepare, to: Prepare.self)
        }
        if let prepare = dlsym(handle, "RLPrepareSource") {
            sourcePrepares[name] = unsafeBitCast(prepare, to: SourcePrepare.self)
        }
        entries[name] = entry
        return entry
    }

    @MainActor
    static func runSource(_ name: String, config: [String: Any]) async -> Bool? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard current == nil, pending == nil, sourceReady == nil,
              let window = scene?.keyWindow, let root = window.rootViewController,
              root.presentedViewController == nil, let entry = resolve(name),
              let prepare = sourcePrepares[name] else { return false }
        return await withCheckedContinuation { continuation in
            sourceReady = { play in
                guard play else {
                    continuation.resume(returning: nil)
                    return
                }
                // Keep the package's files alive until the game has fully exited.
                let session = NativePlayer(entry: entry, launcher: window) { _ in }
                session.finished = { continuation.resume(returning: $0) }
                current = session
                session.perform(#selector(run), with: nil, afterDelay: 0)
            }
            let package = config as NSDictionary
            withExtendedLifetime(package) {
                prepare(Unmanaged.passUnretained(root).toOpaque(), Unmanaged.passUnretained(package).toOpaque()) { play in
                    let callback = NativePlayer.sourceReady
                    NativePlayer.sourceReady = nil
                    callback?(play)
                }
            }
        }
    }

    static func prepare(id: String, context: UnsafeMutableRawPointer) {
        guard current == nil, pending == nil, sourceReady == nil, let name = titles[id], resolve(name) != nil else {
            rl_complete(context, false)
            return
        }
        guard let prepare = prepares[name] else {
            rl_complete(context, true)
            return
        }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard let root = scene?.keyWindow?.rootViewController, root.presentedViewController == nil else {
            rl_complete(context, false)
            return
        }
        pending = context
        prepare(Unmanaged.passUnretained(root).toOpaque()) { play in
            guard let pending = NativePlayer.pending else { return }
            NativePlayer.pending = nil
            rl_complete(pending, play)
        }
    }

    static func start(name: String, launcher: UIWindow, completion: @escaping (Bool) -> Void) {
        guard current == nil, pending == nil, sourceReady == nil, let entry = resolve(name) else {
            completion(false)
            return
        }
        let session = NativePlayer(entry: entry, launcher: launcher, completion: completion)
        current = session
        // SDL pumps the main run loop. Start after the dispatch callback has returned.
        session.perform(#selector(run), with: nil, afterDelay: 0)
    }

    private func complete(_ success: Bool) {
        completion?(success)
        completion = nil
    }

    @objc private func run() {
        let idle = UIApplication.shared.isIdleTimerDisabled
        let result = entry { NativePlayer.current?.complete(true) }
        UIApplication.shared.isIdleTimerDisabled = idle
        launcher.makeKeyAndVisible()
        launcher.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        complete(result == 0)
        Self.current = nil
        finished?(result == 0)
    }
}

@_cdecl("rl_prepare_native")
func prepareNative(_ raw: UnsafePointer<CChar>, _ context: UnsafeMutableRawPointer) {
    let id = String(cString: raw)
    DispatchQueue.main.async { NativePlayer.prepare(id: id, context: context) }
}
