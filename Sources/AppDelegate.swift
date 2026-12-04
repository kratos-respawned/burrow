import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let shared = AppDelegate()
    private var browsers: [BrowserController] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        DevApps.warmUp()
        ClaudeSessions.shared.start()
        SearchIndex.shared.start()
        // Links and files that launch Burrow arrive just after this, so the last folder only opens if nothing else did.
        DispatchQueue.main.async { [self] in if browsers.isEmpty { newBrowser(at: Preferences.lastFolder) } }
        NSApp.activate()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { newBrowser(at: Preferences.lastFolder) }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let path = url.isFileURL ? url.path : linkedPath(url) else { continue }
            show(path)
        }
    }

    private func show(_ path: String) {
        guard let browser = NSApp.orderedWindows.lazy.compactMap({ $0.windowController as? BrowserController }).first
        else { return newBrowser(at: path) }
        let isFolder = FolderListing.item(atPath: path)?.isFolder == true
        browser.newTab(folder: isFolder ? path : (path as NSString).deletingLastPathComponent, selecting: isFolder ? nil : path)
        browser.showWindow(nil)
        NSApp.activate()
    }

    // burrow://open?path=~/work shows a folder, or a file selected in its folder; a link never launches anything.
    private func linkedPath(_ link: URL) -> String? {
        guard link.scheme == "burrow", link.host == "open",
              let value = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "path" })?.value
        else { return nil }
        let path = ((value as NSString).expandingTildeInPath as NSString).standardizingPath
        return path.hasPrefix("/") && FileManager.default.fileExists(atPath: path) ? path : nil
    }

    func keep(_ browser: BrowserController) {
        browsers.append(browser)
    }

    func forget(_ browser: BrowserController) {
        browsers.removeAll { $0 === browser }
    }

    @objc func newWindow(_ sender: Any?) {
        newBrowser(at: (NSApp.keyWindow?.windowController as? BrowserController)?.folder ?? Preferences.lastFolder)
    }

    func newBrowser(at path: String) {
        let isFolder = FolderListing.item(atPath: path)?.isFolder == true
        let browser = BrowserController(folder: isFolder ? path : (path as NSString).deletingLastPathComponent)
        if !isFolder { browser.reveal(path) }
        keep(browser)
        browser.showWindow(nil)
    }
}
