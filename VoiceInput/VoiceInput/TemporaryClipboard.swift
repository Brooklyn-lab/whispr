import Cocoa

/// Puts text on the pasteboard and brings the previous contents back once it has been read.
/// If nothing reads the text (the paste was blocked), it stays available for a manual Cmd+V.
final class TemporaryClipboard: NSObject, NSPasteboardItemDataProvider {

    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    private let pasteboard: NSPasteboard
    private let restoreDelay: TimeInterval
    private var text = ""
    /// Types stay in their original order: apps prefer the earlier ones.
    private var saved: [[(type: NSPasteboard.PasteboardType, data: Data)]] = []
    private var ownChangeCount = -1

    init(pasteboard: NSPasteboard = .general, restoreDelay: TimeInterval = 1) {
        self.pasteboard = pasteboard
        self.restoreDelay = restoreDelay
    }

    func put(_ text: String) {
        // After two dictations in a row the pasteboard still holds our own text:
        // keep what was saved before the first one.
        if pasteboard.changeCount != ownChangeCount { saved = snapshot() }
        self.text = text

        let item = NSPasteboardItem()
        item.setDataProvider(self, forTypes: [.string])
        item.setString("", forType: Self.transient)
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        ownChangeCount = pasteboard.changeCount
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        item.setString(text, forType: type)
        let count = ownChangeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + restoreDelay) { [weak self] in
            self?.restore(ifUnchangedSince: count)
        }
    }

    private func restore(ifUnchangedSince count: Int) {
        guard !saved.isEmpty, pasteboard.changeCount == count else { return }
        let items = saved.map { contents -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in contents { item.setData(data, forType: type) }
            return item
        }
        saved = []
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        vlog("clipboard restored")
    }

    private func snapshot() -> [[(type: NSPasteboard.PasteboardType, data: Data)]] {
        if #available(macOS 15.4, *), [.ask, .alwaysDeny].contains(pasteboard.accessBehavior) {
            vlog("clipboard not saved: allow VoiceInput in Paste from Other Apps")
            return []
        }
        let items = pasteboard.pasteboardItems ?? []
        // Password managers clear what they copied after a while; restoring it would undo that.
        guard !items.contains(where: { $0.types.contains(Self.concealed) || $0.types.contains(Self.transient) }) else { return [] }
        return items.map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }.filter { !$0.isEmpty }
    }
}
