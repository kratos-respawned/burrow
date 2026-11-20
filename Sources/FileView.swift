import AppKit
import Quartz

protocol FileListDelegate: AnyObject {
    func fileList(open items: [FileItem])
    func fileList(selectionChanged items: [FileItem])
    func fileList(drop urls: [URL], into folder: String, copy: Bool)
    func fileList(rename item: FileItem, to name: String)
    func fileList(sortChanged sort: FileSort)
    func fileList(menuFor items: [FileItem]) -> NSMenu
}

enum FileLayout: Int {
    case list, grid
}

class FileView: NSViewController {
    weak var delegate: FileListDelegate?
    var folder: String?
    var accessory: (FileItem) -> NSView? = { _ in nil }
    var showsFolderColumn = false
    var sort = FileSort()
    private(set) var items: [FileItem] = []
    private var renaming: FileItem?
    private var typeSelect = TypeSelect()

    var selectedItems: [FileItem] { selectedIndexes.map { items[$0] } }

    var selectedIndexes: IndexSet { [] }
    var clickedIndex: Int? { nil }
    var keyView: NSView { view }
    func reloadContent() {}
    func selectIndexes(_ indexes: IndexSet) {}
    func refreshAccessories() {}
    func nameField(at index: Int) -> NSTextField? { nil }
    func iconView(at index: Int) -> NSView? { nil }

    func show(_ newItems: [FileItem], selecting path: String? = nil) {
        let selected = path.map { [$0] } ?? selectedItems.map(\.path)
        items = newItems
        reloadContent()
        select(paths: Set(selected))
    }

    func select(paths: Set<String>) {
        selectIndexes(IndexSet(items.indices.filter { paths.contains(items[$0].path) }))
    }

    func focus() {
        view.window?.makeFirstResponder(keyView)
        if selectedIndexes.isEmpty && !items.isEmpty { selectIndexes([0]) }
    }

    func beginRename() {
        guard selectedIndexes.count == 1, let index = selectedIndexes.first, let field = nameField(at: index) else { return }
        let item = items[index]
        renaming = item
        field.delegate = self
        field.isEditable = true
        view.window?.makeFirstResponder(field)
        let baseName = item.isFolder ? item.name : (item.name as NSString).deletingPathExtension
        field.currentEditor()?.selectedRange = NSRange(location: 0, length: (baseName as NSString).length)
    }

    func handleKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function, .capsLock])
        switch event.keyCode {
        case 36 where flags.isEmpty, 76 where flags.isEmpty:
            beginRename()
            return true
        case 49 where flags.isEmpty && !typeSelect.isTyping():
            toggleQuickLook()
            return true
        default:
            guard flags.subtracting(.shift).isEmpty, let text = event.characters, TypeSelect.isTypeable(text) else { return false }
            let current = selectedIndexes.count == 1 ? selectedIndexes.first : nil
            if let match = typeSelect.index(typing: text, count: items.count, current: current, name: { items[$0].name }) {
                selectIndexes([match])
            }
            return true
        }
    }

    @objc func toggleQuickLook() {
        guard let panel = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible { panel.orderOut(nil) } else { panel.makeKeyAndOrderFront(nil) }
    }

    func selectionDidChange() {
        delegate?.fileList(selectionChanged: selectedItems)
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible { QLPreviewPanel.shared().reloadData() }
    }

    func openSelection() {
        guard !selectedItems.isEmpty else { return }
        delegate?.fileList(open: selectedItems)
    }

    func folderPath(at index: Int?) -> String? {
        guard let index, items.indices.contains(index), items[index].isFolder else { return nil }
        return items[index].path
    }

    func drop(_ info: NSDraggingInfo, onto index: Int?) -> Bool {
        guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty,
              let target = folderPath(at: index) ?? folder
        else { return false }
        delegate?.fileList(drop: urls, into: target, copy: NSEvent.modifierFlags.contains(.option))
        return true
    }

    func dragOperation(for info: NSDraggingInfo) -> NSDragOperation {
        NSEvent.modifierFlags.contains(.option) || info.draggingSourceOperationMask == .copy ? .copy : .move
    }

    func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        return menu
    }
}

extension FileView: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        let clicked = clickedIndex
        if let clicked, !selectedIndexes.contains(clicked) { selectIndexes([clicked]) }
        menu.removeAllItems()
        guard let built = delegate?.fileList(menuFor: clicked == nil ? [] : selectedItems) else { return }
        for item in built.items { built.removeItem(item); menu.addItem(item) }
    }
}

extension FileView: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, let item = renaming else { return }
        field.isEditable = false
        renaming = nil
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || name == item.name { field.stringValue = item.name } else { delegate?.fileList(rename: item, to: name) }
        view.window?.makeFirstResponder(keyView)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.cancelOperation(_:)), let item = renaming else { return false }
        textView.string = item.name
        view.window?.makeFirstResponder(keyView)
        return true
    }
}

extension FileView: QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { selectedItems.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        selectedItems[index].url as NSURL
    }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        keyView.keyDown(with: event)
        return true
    }

    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: QLPreviewItem!) -> NSRect {
        guard let index = selectedIndexes.first, let window = view.window, let icon = iconView(at: index) else { return .zero }
        return window.convertToScreen(icon.convert(icon.bounds, to: nil))
    }
}
