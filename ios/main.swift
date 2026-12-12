import UIKit

@_cdecl("rl_installed")
func installed(_ raw: UnsafePointer<CChar>) -> Bool {
    guard let url = URL(string: String(cString: raw)) else { return false }
    let check = { UIApplication.shared.canOpenURL(url) }
    return Thread.isMainThread ? check() : DispatchQueue.main.sync(execute: check)
}

@_cdecl("rl_open")
func openGame(_ raw: UnsafePointer<CChar>, _ context: UnsafeMutableRawPointer) {
    let target = String(cString: raw)
    DispatchQueue.main.async {
        guard let url = URL(string: target) else {
            rl_complete(context, false)
            return
        }
        UIApplication.shared.open(url) { success in
            rl_complete(context, success)
        }
    }
}

start_app()
