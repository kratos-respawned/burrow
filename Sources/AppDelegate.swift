import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()
    private var browsers: [BrowserController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        DevApps.warmUp()
        ClaudeSessions.shared.start()
        SearchIndex.shared.start()
        if browsers.isEmpty { newBrowser(at: Preferences.lastFolder) }
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { newBrowser(at: Preferences.lastFolder) }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { newBrowser(at: url.path) }
    }

    func keep(_ browser: BrowserController) {
        browsers.append(browser)
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: browser.window, queue: .main) { [weak self] _ in
            self?.browsers.removeAll { $0 === browser }
        }
    }

    @objc func newWindow(_ sender: Any?) {
        newBrowser(at: (NSApp.keyWindow?.windowController as? BrowserController)?.folder ?? Preferences.lastFolder)
    }

    private func newBrowser(at path: String) {
        let isFolder = FolderListing.item(atPath: path)?.isFolder == true
        let browser = BrowserController(folder: isFolder ? path : (path as NSString).deletingLastPathComponent)
        if !isFolder { browser.reveal(path) }
        keep(browser)
        browser.showWindow(nil)
    }
}
