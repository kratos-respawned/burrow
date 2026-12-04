import AppKit
import Quartz
import UniformTypeIdentifiers

final class PreviewPane: NSViewController {
    private let nameLabel = NSTextField(labelWithString: "")
    private let detailsLabel = NSTextField(wrappingLabelWithString: "")
    private let icon = NSImageView()
    private let quickLook = QLPreviewView(frame: .zero, style: .compact)!
    private let textScroll = NSTextView.scrollableTextView()
    private var shownPath: String?
    private let readLimit = 200_000

    private var text: NSTextView { textScroll.documentView as! NSTextView }

    override func loadView() {
        nameLabel.font = Theme.mono(13, .bold)
        nameLabel.textColor = Theme.foreground
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.allowsExpansionToolTips = true
        detailsLabel.isSelectable = false
        detailsLabel.maximumNumberOfLines = 3
        detailsLabel.alignment = .center
        icon.imageScaling = .scaleProportionallyUpOrDown
        text.isEditable = false
        text.font = Theme.mono(11.5)
        text.backgroundColor = Theme.background
        text.textColor = Theme.foreground
        text.textContainerInset = NSSize(width: 8, height: 8)
        quickLook.shouldCloseWithWindow = false

        let header = NSStackView(views: [icon, nameLabel, detailsLabel])
        header.orientation = .vertical
        header.alignment = .centerX
        header.spacing = 6
        header.edgeInsets = NSEdgeInsets(top: 52, left: 14, bottom: 10, right: 14)
        let stack = NSStackView(views: [header, quickLook, textScroll])
        stack.orientation = .vertical
        stack.spacing = 0
        stack.distribution = .fill
        quickLook.setContentHuggingPriority(.defaultLow, for: .vertical)
        textScroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 72),
            icon.heightAnchor.constraint(equalToConstant: 72),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            nameLabel.widthAnchor.constraint(lessThanOrEqualTo: header.widthAnchor, constant: -28),
            detailsLabel.widthAnchor.constraint(lessThanOrEqualTo: header.widthAnchor, constant: -28),
        ])
        let background = FilledView(Theme.sidebar, line: .minX)
        stack.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: background.topAnchor),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 1),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
        ])
        view = background
        show(nil)
    }

    func show(_ item: FileItem?) {
        guard isViewLoaded, item?.path != shownPath || item == nil else { return }
        shownPath = item?.path
        quickLook.isHidden = true
        textScroll.isHidden = true
        guard let item else {
            icon.image = nil
            nameLabel.stringValue = "No selection"
            detailsLabel.stringValue = ""
            return
        }
        loadIcon(for: item)
        nameLabel.stringValue = item.name
        showDetails([FileLook.kind(of: item), item.isFolder ? nil : FileLook.size(of: item),
                     "Modified " + FileLook.date(item.modified)].compactMap { $0 }.joined(separator: " · "))
        if item.isFolder { return showFolderSummary(item) }
        if isText(item) { return showText(item) }
        quickLook.isHidden = false
        quickLook.previewItem = item.url as NSURL
    }

    private func showFolderSummary(_ item: FileItem) {
        let shown = detailsLabel.stringValue
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let count = FolderReader.entries(in: item.path).count
            DispatchQueue.main.async {
                guard self?.shownPath == item.path else { return }
                self?.showDetails("\(count.formatted()) items · " + shown)
            }
        }
    }

    private func showDetails(_ text: String) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let details = NSMutableAttributedString(attributedString: Theme.label(text, weight: .regular))
        details.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: details.length))
        detailsLabel.attributedStringValue = details
    }

    private func loadIcon(for item: FileItem) {
        icon.image = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let image = NSWorkspace.shared.icon(forFile: item.path)
            image.size = NSSize(width: 72, height: 72)
            DispatchQueue.main.async { if self?.shownPath == item.path { self?.icon.image = image } }
        }
    }

    private func showText(_ item: FileItem) {
        text.string = ""
        textScroll.isHidden = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self, readLimit] in
            let handle = FileHandle(forReadingAtPath: item.path)
            let data = (try? handle?.read(upToCount: readLimit)) ?? nil
            try? handle?.close()
            let content = data.map { String(decoding: $0, as: UTF8.self) } ?? ""
            DispatchQueue.main.async {
                guard self?.shownPath == item.path else { return }
                self?.text.string = content
                self?.text.scrollToBeginningOfDocument(nil)
            }
        }
    }

    private func isText(_ item: FileItem) -> Bool {
        if FileLook.isCode(item) { return true }
        guard let type = UTType(filenameExtension: item.fileExtension) else { return false }
        return type.conforms(to: .sourceCode) || type.conforms(to: .plainText) || type.conforms(to: .json)
    }
}
