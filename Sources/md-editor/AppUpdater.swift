import AppKit
import Sparkle

/// Updates from GitHub Releases with Sparkle. The feed (SUFeedURL) is the
/// appcast.xml attached to the latest published release; each update is signed
/// with the EdDSA key whose public half is SUPublicEDKey, and must carry the
/// same Developer ID signature as the running app. The app checks once a day.
///
/// Debug builds don't create an updater: they aren't releases, and Sparkle's
/// XPC helpers only run from a properly signed, bundled app.
@MainActor
final class AppUpdater: NSObject {
    static let shared = AppUpdater()

    /// Nil in development builds.
    private let controller: SPUStandardUpdaterController?

    var isAvailable: Bool { controller != nil }

    private override init() {
        #if DEBUG
        controller = nil
        #else
        controller = SPUStandardUpdaterController(startingUpdater: true,
                                                  updaterDelegate: nil,
                                                  userDriverDelegate: nil)
        #endif
    }

    @objc func checkForUpdates(_ sender: Any?) {
        controller?.checkForUpdates(sender)
    }

    @objc func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        menuItem.isEnabled = isAvailable
        return isAvailable
    }
}
