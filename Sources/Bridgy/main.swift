import AppKit
import BridgyCore
import BridgyToken

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var server: SignServer?
    private var status: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second copy would fight over the port: hand over to the running one.
        if let identifier = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if others.first != nil {
                Prompts().inform("Bridgy đang chạy", "Bridgy đã mở sẵn. Xem biểu tượng của nó trên thanh menu.")
                NSApp.terminate(nil)
                return
            }
        }

        let defaults = UserDefaults.standard
        let prompts = Prompts()
        let integrity = DriverIntegrity(defaults: defaults)
        let token = TokenBox(pinProvider: prompts, integrity: integrity)
        let selector = CertificateSelector(defaults: defaults, prompt: prompts)
        let policy = OriginPolicy(defaults: defaults)
        let history = HistoryStore(fileURL: DriverInstaller.supportDirectory.appendingPathComponent("history.jsonl"))
        let handler = MessageHandler(token: token, chooser: selector, approver: prompts, history: history)

        let status = StatusItemController(token: token, selector: selector, policy: policy, prompts: prompts,
                                          history: history, integrity: integrity)
        self.status = status
        let server = SignServer(handler: handler, policy: policy, askOrigin: prompts.askOrigin)
        self.server = server
        server.start { [weak status] state in
            NSLog("Bridgy server: %@", String(describing: state))
            status?.setServerState(state)
        }

        do {
            try token.loadDriver()
        } catch {
            // Say why an installed driver was refused before offering to replace it.
            if token.isDriverInstalled, case SigningError.technical(let reason) = error {
                prompts.inform("Không dùng được driver Viettel-CA", reason)
            }
            status.installDriver()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        server?.stop()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
