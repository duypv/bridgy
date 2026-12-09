import AppKit
import BridgyCore

/// "Trang được phép…": the trusted domains and the pages the user has answered a question about.
final class OriginsWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {
    private enum Row {
        case domain(String)
        case origin(RememberedOrigin)
    }

    private let policy: OriginPolicy
    private var rows: [Row] = []
    private let table = NSTableView()
    private let removeButton = NSButton(title: "Xoá", target: nil, action: nil)

    init(policy: OriginPolicy) {
        self.policy = policy
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 400),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Trang được phép — Bridgy"
        window.isReleasedWhenClosed = false
        super.init(window: window)

        for (id, title, width) in [("name", "Tên miền / trang web", 360.0), ("kind", "Loại", 220.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let note = NSTextField(wrappingLabelWithString:
            "Trang thuộc tên miền tin cậy (kể cả tên miền con) được gửi yêu cầu ký mà không bị hỏi “cho phép trang này?”. "
            + "Mỗi lần ký vẫn cần bạn bấm xác nhận.")
        note.textColor = .secondaryLabelColor
        note.translatesAutoresizingMaskIntoConstraints = false

        let addButton = NSButton(title: "Thêm tên miền…", target: self, action: #selector(addDomain))
        removeButton.target = self
        removeButton.action = #selector(removeSelected)
        let resetButton = NSButton(title: "Khôi phục mặc định", target: self, action: #selector(reset))
        let buttons = NSStackView(views: [addButton, removeButton, NSView(), resetButton])
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        [note, scroll, buttons].forEach(content.addSubview)
        NSLayoutConstraint.activate([
            note.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            note.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            note.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            buttons.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 10),
            buttons.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            buttons.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            buttons.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),
        ])
        window.contentView = content
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show() {
        reload()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func reload() {
        rows = policy.trustedDomains.map(Row.domain) + policy.rememberedOrigins().map(Row.origin)
        table.reloadData()
        removeButton.isEnabled = table.selectedRow >= 0
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let isName = tableColumn?.identifier.rawValue == "name"
        let text: String
        switch rows[row] {
        case .domain(let domain): text = isName ? domain : "Tên miền tin cậy"
        case .origin(let remembered): text = isName ? remembered.origin : (remembered.allowed ? "Trang đã cho phép" : "Trang đã từ chối")
        }
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingMiddle
        return field
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        removeButton.isEnabled = table.selectedRow >= 0
    }

    @objc private func addDomain() {
        let alert = NSAlert()
        alert.messageText = "Thêm tên miền tin cậy"
        alert.informativeText = "Nhập tên miền, ví dụ: hoadon.congty.vn. Chỉ thêm tên miền của nhà cung cấp hoá đơn mà bạn tin."
        alert.addButton(withTitle: "Thêm")
        alert.addButton(withTitle: "Huỷ")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if !policy.addTrustedDomain(field.stringValue) {
            let failed = NSAlert()
            failed.messageText = "Không thêm được"
            failed.informativeText = "“\(field.stringValue)” không phải tên miền hợp lệ, hoặc đã có trong danh sách. "
                + "Chỉ nhập tên miền, không kèm https:// hay đường dẫn."
            failed.runModal()
        }
        reload()
    }

    @objc private func removeSelected() {
        guard table.selectedRow >= 0 else { return }
        switch rows[table.selectedRow] {
        case .domain(let domain): policy.removeTrustedDomain(domain)
        case .origin(let remembered): policy.forget(origin: remembered.origin)
        }
        reload()
    }

    @objc private func reset() {
        policy.resetTrustedDomains()
        policy.forgetAll()
        reload()
    }
}
