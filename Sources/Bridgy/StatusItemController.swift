import AppKit
import BridgyCore
import BridgyToken
import UniformTypeIdentifiers

/// The menu-bar item: shows what Bridgy is doing and holds its few commands.
final class StatusItemController: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let token: TokenBox
    private let selector: CertificateSelector
    private let policy: OriginPolicy
    private let prompts: Prompts
    private let historyWindow: HistoryWindowController
    private let originsWindow: OriginsWindowController
    private let integrity: DriverIntegrity
    private var pollOutstanding = false
    private let background = DispatchQueue(label: "vn.hanphuc.bridgy.status")

    private let serverLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let tokenLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let defaultLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let driverItem = NSMenuItem(title: "Cài driver Viettel-CA…", action: #selector(installDriver), keyEquivalent: "")
    private var serverState: SignServer.State = .stopped
    private var tokenPresent = false
    private var timer: Timer?

    init(token: TokenBox, selector: CertificateSelector, policy: OriginPolicy, prompts: Prompts, history: HistoryStore,
         integrity: DriverIntegrity) {
        self.token = token
        self.selector = selector
        self.policy = policy
        self.prompts = prompts
        self.historyWindow = HistoryWindowController(store: history)
        self.originsWindow = OriginsWindowController(policy: policy)
        self.integrity = integrity
        super.init()

        let menu = NSMenu()
        menu.autoenablesItems = false
        for line in [serverLine, tokenLine, defaultLine] {
            line.isEnabled = false
            menu.addItem(line)
        }
        menu.addItem(.separator())
        menu.addItem(command("Chọn chứng thư…", #selector(chooseCertificate)))
        menu.addItem(command("Lịch sử ký…", #selector(showHistory)))
        menu.addItem(command("Quên PIN", #selector(forgetPIN)))
        menu.addItem(command("Trang được phép…", #selector(showOrigins)))
        driverItem.target = self
        menu.addItem(driverItem)
        menu.addItem(.separator())
        menu.addItem(command("Thoát Bridgy", #selector(quit)))
        item.menu = menu
        refresh()

        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.pollToken() }
        pollToken()
    }

    func setServerState(_ state: SignServer.State) {
        DispatchQueue.main.async {
            self.serverState = state
            self.refresh()
        }
    }

    private func command(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    private func pollToken() {
        // The check waits while a signature or PIN dialog holds the token; do not stack checks behind it.
        guard !pollOutstanding else { return }
        pollOutstanding = true
        background.async { [weak self] in
            guard let self else { return }
            let present = self.token.isTokenPresent
            DispatchQueue.main.async {
                self.pollOutstanding = false
                self.tokenPresent = present
                self.refresh()
            }
        }
    }

    private func refresh() {
        var healthy = false
        switch serverState {
        case .listening:
            serverLine.title = "Đang chờ EasyInvoice ở cổng \(SignServer.defaultPort)"
            healthy = true
        case .failed(let reason):
            serverLine.title = "Lỗi: \(reason)"
        case .stopped:
            serverLine.title = "Chưa chạy"
        }
        if !token.isDriverLoaded {
            tokenLine.title = "Chưa cài driver Viettel-CA"
        } else {
            tokenLine.title = tokenPresent ? "USB ký số: đã cắm" : "USB ký số: chưa cắm"
        }
        defaultLine.title = selector.defaultSerial.map { "Chứng thư mặc định: …\($0.suffix(8))" } ?? "Chứng thư mặc định: chưa đặt"
        driverItem.isHidden = token.isDriverLoaded
        let symbol = !healthy ? "exclamationmark.triangle" : (tokenPresent ? "signature" : "pencil.slash")
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Bridgy")
        item.button?.toolTip = "Bridgy — \(serverLine.title)"
    }

    @objc private func chooseCertificate() {
        background.async { [self] in
            do {
                let certificates = try token.certificates()
                guard !certificates.isEmpty else {
                    return prompts.inform("Không có chứng thư", "USB không có chứng thư nào còn hạn.")
                }
                _ = try selector.chooseInteractively(from: certificates)
            } catch SigningError.technical(let reason) {
                prompts.inform("Không đọc được USB", reason)
            } catch {}
            DispatchQueue.main.async { self.refresh() }
        }
    }

    @objc private func showHistory() { historyWindow.show() }

    @objc private func forgetPIN() {
        background.async { [token] in token.forgetPIN() }
    }

    @objc private func showOrigins() { originsWindow.show() }

    @objc func installDriver() {
        let panel = NSOpenPanel()
        panel.title = "Chọn tệp cài đặt của Viettel-CA"
        panel.message = "Chọn tệp viettel-ca_v6_installer.dmg tải từ viettel-ca.vn (mục Token Manager V6 cho MacOS)."
        panel.allowedContentTypes = [UTType(filenameExtension: "dmg") ?? .diskImage]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let dmg = panel.url else { return }
        background.async { [self] in
            do {
                let url = try DriverInstaller.install(fromDMG: dmg)
                if !DriverInstaller.checksumMatches(url),
                   !prompts.confirm("Driver khác bản đã kiểm thử",
                                    "Tệp này chứa một bản driver khác với bản Bridgy đã được thử. Có thể vẫn chạy được.",
                                    yes: "Vẫn dùng", no: "Bỏ") {
                    try? FileManager.default.removeItem(at: url)
                    return
                }
                integrity.record(url)
                try token.loadDriver()
            } catch DriverInstaller.InstallError.wrongArchitecture {
                prompts.inform("Driver không hợp với máy này", "Bản driver trong tệp này không có mã cho loại chip của máy này. Hãy tải bản mới hơn từ viettel-ca.vn.")
            } catch SigningError.technical(let reason) {
                prompts.inform("Không dùng được driver", reason)
            } catch {
                prompts.inform("Không cài được driver", "Không tìm thấy driver Viettel-CA trong tệp đã chọn.")
            }
            DispatchQueue.main.async { self.refresh() }
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
