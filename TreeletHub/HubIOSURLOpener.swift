import UIKit

enum HubIOSURLOpener {
    static func open(_ url: URL, completion: ((Bool) -> Void)?) {
        UIApplication.shared.open(url, options: [:]) { success in
            completion?(success)
        }
    }
}
