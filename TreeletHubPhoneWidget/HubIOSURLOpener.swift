import Foundation

enum HubIOSURLOpener {
    static func open(_ url: URL, completion: ((Bool) -> Void)?) {
        _ = url
        completion?(false)
    }
}
