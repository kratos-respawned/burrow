import AppKit

enum MainMenu {
    static func make() -> NSMenu {
        let bar = NSMenu()
        add("Burrow", to: bar, [
            item("About Burrow", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings…", #selector(MenuActions.openConfig(_:)), ",", target: MenuActions.shared),
            item("Theme Store…", #selector(MenuActions.openThemeStore(_:)), ",", [.command, .shift], target: MenuActions.shared),
            .separator(),
            item("Hide Burrow", #selector(NSApplication.hide(_:)), "h"),
            item("Quit Burrow", #selector(NSApplication.terminate(_:)), "q"),
        ])
        add("File", to: bar, [
            item("New Window", #selector(AppDelegate.newWindow(_:)), "n", target: AppDelegate.shared),
            item("New Tab", #selector(BrowserController.newTab(_:)), "t"),
            item("New Folder", #selector(BrowserController.newFolder(_:)), "n", [.command, .shift]),
            .separator(),
            item("Open", #selector(BrowserController.openSelection(_:)), "o"),
            item("Open in Terminal", #selector(BrowserController.openInTerminal(_:)), "t", [.command, .option]),
            item("Open in Editor", #selector(BrowserController.openInEditor(_:)), "e", [.command, .option]),
            item("Start Claude Here", #selector(BrowserController.startClaude(_:)), "c", [.command, .shift]),
            .separator(),
            item("Quick Look", #selector(BrowserController.quickLook(_:)), "y"),
            item("Duplicate", #selector(BrowserController.duplicate(_:)), "d"),
            item("Rename", #selector(BrowserController.rename(_:)), ""),
            item("Move to Trash", #selector(BrowserController.moveToTrash(_:)), "\u{8}"),
            item("Show in Enclosing Folder", #selector(BrowserController.showInEnclosingFolder(_:)), "r"),
            .separator(),
            item("Close Tab", #selector(BrowserController.closeTab(_:)), "w"),
            item("Close Window", #selector(NSWindow.performClose(_:)), "w", [.command, .shift]),
        ])
        add("Edit", to: bar, [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(BrowserController.copy(_:)), "c"),
            item("Copy Path", #selector(BrowserController.copyPath(_:)), "c", [.command, .option]),
            item("Paste", #selector(BrowserController.paste(_:)), "v"),
            item("Move Item Here", #selector(BrowserController.pasteMovingFiles(_:)), "v", [.command, .option]),
            item("Select All", #selector(NSResponder.selectAll(_:)), "a"),
            .separator(),
            item("Find", #selector(BrowserController.performFind(_:)), "f"),
            item("Find in Files", #selector(BrowserController.findInFiles(_:)), "f", [.command, .shift]),
        ])
        add("View", to: bar, [
            item("as List", #selector(BrowserController.showAsList(_:)), "1"),
            item("as Grid", #selector(BrowserController.showAsGrid(_:)), "2"),
            .separator(),
            item("Show Hidden Files", #selector(BrowserController.toggleHidden(_:)), ".", [.command, .shift]),
            item("Show Preview", #selector(BrowserController.togglePreview(_:)), "p", [.command, .shift]),
            item("Toggle Sidebar", #selector(BrowserController.toggleSidebarPane(_:)), "s", [.command, .control]),
            .separator(),
            item("Theme Store…", #selector(MenuActions.openThemeStore(_:)), target: MenuActions.shared),
        ])
        add("Go", to: bar, [
            item("Back", #selector(BrowserController.goBack(_:)), "["),
            item("Forward", #selector(BrowserController.goForward(_:)), "]"),
            hidden(item("Back", #selector(BrowserController.goBack(_:)), String(UnicodeScalar(NSLeftArrowFunctionKey)!))),
            hidden(item("Forward", #selector(BrowserController.goForward(_:)), String(UnicodeScalar(NSRightArrowFunctionKey)!))),
            item("Enclosing Folder", #selector(BrowserController.goUp(_:)), String(UnicodeScalar(NSUpArrowFunctionKey)!)),
            item("Open Selection", #selector(BrowserController.openSelection(_:)), String(UnicodeScalar(NSDownArrowFunctionKey)!)),
            .separator(),
            item("Home", #selector(BrowserController.goHome(_:)), "h", [.command, .shift]),
            item("Desktop", #selector(BrowserController.goDesktop(_:)), "d", [.command, .shift]),
            item("Downloads", #selector(BrowserController.goDownloads(_:)), "l", [.command, .option]),
            item("Applications", #selector(BrowserController.goApplications(_:)), "a", [.command, .shift]),
            item("Work", #selector(BrowserController.goWork(_:)), "w", [.command, .shift]),
            .separator(),
            item("Go to Folder…", #selector(BrowserController.goToFolder(_:)), "g", [.command, .shift]),
        ])
        let window = add("Window", to: bar, [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:)), ""),
            .separator(),
            item("Show Previous Tab", #selector(BrowserController.showPreviousTab(_:)), "{"),
            item("Show Next Tab", #selector(BrowserController.showNextTab(_:)), "}"),
        ])
        NSApp.windowsMenu = window
        return bar
    }

    @discardableResult
    private static func add(_ title: String, to bar: NSMenu, _ items: [NSMenuItem]) -> NSMenu {
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = menu
        bar.addItem(holder)
        return menu
    }

    private static func hidden(_ item: NSMenuItem) -> NSMenuItem {
        item.isHidden = true
        item.allowsKeyEquivalentWhenHidden = true
        return item
    }

    private static func item(_ title: String, _ action: Selector, _ key: String = "",
                             _ modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        return item
    }
}

final class MenuActions: NSObject {
    static let shared = MenuActions()

    @objc func openConfig(_ sender: Any?) {
        DevApps.openInEditor([URL(fileURLWithPath: Config.file)])
    }

    @objc func openThemeStore(_ sender: Any?) {
        ThemeStore.shared.show()
    }
}
