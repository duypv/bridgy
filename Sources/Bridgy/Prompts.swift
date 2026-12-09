import AppKit
import BridgyCore
import BridgyToken

/// Every dialog Bridgy shows. Callers are background queues; each dialog runs on the main thread.
final class Prompts: PINProviding, SignApproving, CertificatePrompting {
    private func onMain<T>(_ body: () throws -> T) rethrows -> T {
        if Thread.isMainThread { return try body() }
        return try DispatchQueue.main.sync(execute: body)
    }

    private func alert(_ title: String, _ text: String, buttons: [String], style: NSAlert.Style = .informational) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = style
        buttons.forEach { alert.addButton(withTitle: $0) }
        NSApp.activate(ignoringOtherApps: true)
        return alert
    }

    static func expiry(_ certificate: TokenCertificate) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM/yyyy"
        return formatter.string(from: certificate.notAfter)
    }

    static func title(_ certificate: TokenCertificate) -> String {
        "\(certificate.subject) — hết hạn \(expiry(certificate))"
    }

    // MARK: PINProviding

    func requestPIN(_ request: PINRequest) throws -> String {
        try onMain {
            var text = "Nhập mã PIN của USB ký số\(request.tokenLabel.isEmpty ? "" : " “\(request.tokenLabel)”")."
            if request.finalTry {
                text += "\n\nChỉ còn 1 lần thử. Nhập sai sẽ khoá USB."
            } else if request.countLow {
                text += "\n\nSố lần thử còn lại rất ít. Hãy nhập cẩn thận."
            }
            let dialog = alert("Mã PIN", text, buttons: ["Ký", "Huỷ"], style: request.finalTry ? .critical : .informational)
            let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
            dialog.accessoryView = field
            dialog.window.initialFirstResponder = field
            guard dialog.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else {
                throw SigningError.userCancelled
            }
            return field.stringValue
        }
    }

    // MARK: SignApproving

    func approve(_ request: SignApprovalRequest) throws {
        try onMain {
            let count = request.digests.count
            let text = """
            Trang web: \(request.origin)
            Chứng thư: \(Self.title(request.certificate))
            Số tài liệu: \(count)

            Chữ ký số có giá trị pháp lý. Chỉ bấm Ký nếu bạn vừa yêu cầu ký trên trang này.
            """
            // "Huỷ" is the default button: a stray Return while typing elsewhere must not sign.
            let dialog = alert(count == 1 ? "Ký 1 tài liệu?" : "Ký \(count) tài liệu?", text, buttons: ["Huỷ", "Ký"])
            dialog.buttons[1].keyEquivalent = ""
            guard dialog.runModal() == .alertSecondButtonReturn else { throw SigningError.userCancelled }
        }
    }

    // MARK: CertificatePrompting

    func pick(from certificates: [TokenCertificate], currentDefault: String?) throws -> CertificatePick {
        try onMain {
            let dialog = alert("Chọn chứng thư để ký", "Chỉ hiện các chứng thư còn hạn trên USB.", buttons: ["Chọn", "Huỷ"])
            let popup = NSPopUpButton(frame: NSRect(x: 0, y: 30, width: 420, height: 26))
            popup.addItems(withTitles: certificates.map(Self.title))
            let selected = certificates.firstIndex { $0.serialHex == currentDefault } ?? 0
            popup.selectItem(at: selected)
            let checkbox = NSButton(checkboxWithTitle: "Đặt làm mặc định (lần sau không hỏi lại)", target: nil, action: nil)
            checkbox.frame = NSRect(x: 0, y: 0, width: 420, height: 22)
            checkbox.state = currentDefault != nil ? .on : .off
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 58))
            container.addSubview(popup)
            container.addSubview(checkbox)
            dialog.accessoryView = container
            guard dialog.runModal() == .alertFirstButtonReturn, popup.indexOfSelectedItem >= 0 else {
                throw SigningError.userCancelled
            }
            return CertificatePick(certificate: certificates[popup.indexOfSelectedItem], makeDefault: checkbox.state == .on)
        }
    }

    // MARK: Other questions

    func askOrigin(_ origin: String) -> Bool {
        onMain {
            alert("Cho phép trang này dùng USB ký số?",
                  "\(origin)\n\nTrang này không thuộc EasyInvoice. Chỉ cho phép nếu bạn tin trang này.",
                  buttons: ["Từ chối", "Cho phép"], style: .warning).runModal() == .alertSecondButtonReturn
        }
    }

    /// `no` is the default button: Return alone never says yes to a warning.
    func confirm(_ title: String, _ text: String, yes: String, no: String) -> Bool {
        onMain {
            let dialog = alert(title, text, buttons: [no, yes], style: .warning)
            dialog.buttons[1].keyEquivalent = ""
            return dialog.runModal() == .alertSecondButtonReturn
        }
    }

    func inform(_ title: String, _ text: String) {
        onMain { _ = alert(title, text, buttons: ["Đóng"]).runModal() }
    }
}
