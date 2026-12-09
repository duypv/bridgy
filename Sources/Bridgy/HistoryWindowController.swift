import AppKit
import BridgyCore

/// "Lịch sử ký…": every request Bridgy received, newest first.
final class HistoryWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private let store: HistoryStore
    private var entries: [HistoryEntry] = []
    private let table = NSTableView()
    private let detail = NSTextView()
    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM/yyyy HH:mm:ss"
        return formatter
    }()

    private static let columns: [(id: String, title: String, width: CGFloat)] = [
        ("date", "Thời điểm", 150), ("kind", "Yêu cầu", 110), ("origin", "Trang web", 230),
        ("certificate", "Chứng thư", 220), ("count", "Số tài liệu", 80), ("result", "Kết quả", 110),
    ]

    init(store: HistoryStore) {
        self.store = store
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 940, height: 520),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Lịch sử ký — Bridgy"
        window.isReleasedWhenClosed = false
        super.init(window: window)

        for column in Self.columns {
            let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.id))
            tableColumn.title = column.title
            tableColumn.width = column.width
            table.addTableColumn(tableColumn)
        }
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        let tableScroll = NSScrollView()
        tableScroll.documentView = table
        tableScroll.hasVerticalScroller = true

        detail.isEditable = false
        detail.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        detail.textContainerInset = NSSize(width: 6, height: 6)
        detail.autoresizingMask = [.width]
        let detailScroll = NSScrollView()
        detailScroll.documentView = detail
        detailScroll.hasVerticalScroller = true

        let split = NSSplitView(frame: window.contentLayoutRect)
        split.isVertical = false
        split.addArrangedSubview(tableScroll)
        split.addArrangedSubview(detailScroll)
        split.autoresizingMask = [.width, .height]
        window.contentView = split
        split.setPosition(340, ofDividerAt: 0)
        window.center()

        // Entries are recorded on background queues; show new ones while the window is open.
        NotificationCenter.default.addObserver(forName: HistoryStore.didChange, object: store, queue: .main) { [weak self] _ in
            guard let self, self.window?.isVisible == true else { return }
            self.reload(keepingSelection: true)
        }
    }

    private func reload(keepingSelection: Bool) {
        let selected = keepingSelection && table.selectedRow >= 0 ? entries[table.selectedRow] : nil
        entries = store.entries()
        table.reloadData()
        if let selected, let row = entries.firstIndex(of: selected) {
            table.selectRowIndexes([row], byExtendingSelection: false)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show() {
        reload(keepingSelection: false)
        detail.string = entries.isEmpty ? "Chưa có yêu cầu nào." : "Chọn một dòng để xem chi tiết."
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    static func resultText(_ result: String) -> String {
        switch result {
        case "ok": return "Thành công"
        case "user_cancelled": return "Đã huỷ"
        default: return "Lỗi"
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let entry = entries[row]
        let text: String
        switch tableColumn?.identifier.rawValue {
        case "date": text = formatter.string(from: entry.date)
        case "kind": text = entry.kind == .sign ? "Ký" : "Lấy chứng thư"
        case "origin": text = entry.origin
        case "certificate": text = entry.certificateSubject ?? ""
        case "count": text = entry.kind == .sign ? "\(entry.digests.count)" : ""
        default: text = Self.resultText(entry.result)
        }
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard table.selectedRow >= 0 else { return }
        let entry = entries[table.selectedRow]
        var lines = [
            "Thời điểm:  \(formatter.string(from: entry.date))",
            "Trang web:  \(entry.origin)",
            "Chứng thư:  \(entry.certificateSubject ?? "—")",
            "Số serial:  \(entry.certificateSerial ?? "—")",
            "Kết quả:    \(Self.resultText(entry.result))\(entry.message.map { " — \($0)" } ?? "")",
        ]
        if !entry.digests.isEmpty {
            lines.append("")
            lines.append("Mã băm của \(entry.digests.count) tài liệu:")
            lines += entry.digests.enumerated().map { "  \($0 + 1). \($1)" }
        }
        detail.string = lines.joined(separator: "\n")
    }
}
