import BridgyCore
import XCTest

/// Drives the real server over loopback on an ephemeral port.
final class SignServerTests: XCTestCase {
    private let suite = "bridgy.tests.server"
    private var defaults: UserDefaults!
    private var token: SoftToken!
    private var approver: BlockingApprover!
    private var server: SignServer!
    private var port: UInt16 = 0
    private var asked: [String] = []
    private var askGate: DispatchSemaphore?
    private var askAnswer = true
    private let lock = NSLock()

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        token = SoftToken()
        approver = BlockingApprover()
        let handler = MessageHandler(token: token, chooser: FirstChooser(), approver: approver, history: MemoryHistory())
        server = SignServer(handler: handler, policy: OriginPolicy(defaults: defaults), askOrigin: { [unowned self] origin in
            self.lock.lock()
            self.asked.append(origin)
            let gate = self.askGate
            self.lock.unlock()
            gate?.wait()
            return self.askAnswer
        }, port: 0)
        let ready = expectation(description: "listening")
        server.start { state in if state == .listening { ready.fulfill() } }
        wait(for: [ready], timeout: 5)
        port = server.boundPort ?? 0
        XCTAssertNotEqual(port, 0)
    }

    override func tearDown() {
        approver.release()
        askGate?.signal()
        server.stop()
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private func connect(origin: String?) -> URLSessionWebSocketTask {
        var request = URLRequest(url: URL(string: "ws://127.0.0.1:\(port)/")!)
        request.timeoutInterval = 5
        if let origin { request.setValue(origin, forHTTPHeaderField: "Origin") }
        let task = URLSession(configuration: .ephemeral).webSocketTask(with: request)
        task.resume()
        return task
    }

    /// Sends one message and returns the reply text, or nil when the server refused or stayed silent.
    private func exchange(_ task: URLSessionWebSocketTask, _ message: String, timeout: TimeInterval = 5) -> String? {
        let done = expectation(description: "reply")
        var reply: String?
        task.send(.string(message)) { _ in }
        task.receive { result in
            if case .success(.string(let text)) = result { reply = text }
            done.fulfill()
        }
        _ = XCTWaiter.wait(for: [done], timeout: timeout)
        return reply
    }

    private let probe = #"{"type":"SIGN"}"#   // answered with invalid_argument, touches nothing

    private func signMessage(nonce: String) -> String {
        let hash = Data(repeating: 7, count: 32).base64EncodedString()
        return "{\"type\":\"SIGN\",\"nonce\":\"\(nonce)\",\"hashtype\":\"xml\",\"cert\":\"\(Fixtures.certA)\",\"hash\":\"\(hash)\"}"
    }

    func testTrustedOriginGetsAReply() {
        let reply = exchange(connect(origin: "https://demo.easyinvoice.vn"), probe)
        XCTAssertTrue(reply?.contains("invalid_argument") ?? false, reply ?? "nil")
    }

    func testMissingOriginIsRefused() {
        XCTAssertNil(exchange(connect(origin: nil), probe))
    }

    func testPlainHttpOriginIsRefused() {
        XCTAssertNil(exchange(connect(origin: "http://demo.easyinvoice.vn"), probe))
        XCTAssertTrue(asked.isEmpty)
    }

    func testUnknownOriginIsAskedOnceAndRemembered() {
        XCTAssertNotNil(exchange(connect(origin: "https://portal.example.com"), probe))
        XCTAssertNotNil(exchange(connect(origin: "https://portal.example.com"), probe))
        XCTAssertEqual(asked, ["https://portal.example.com"])
    }

    func testDeclinedOriginIsRefused() {
        askAnswer = false
        XCTAssertNil(exchange(connect(origin: "https://bad.example.com"), probe))
        XCTAssertNil(exchange(connect(origin: "https://bad.example.com"), probe))
        XCTAssertEqual(asked, ["https://bad.example.com"])
    }

    func testPendingOriginQuestionDoesNotBlockTrustedPages() {
        askGate = DispatchSemaphore(value: 0)
        let unknown = connect(origin: "https://slow.example.com")
        let pending = expectation(description: "question shown")
        DispatchQueue.global().async {
            while true {
                self.lock.lock()
                let shown = !self.asked.isEmpty
                self.lock.unlock()
                if shown { break }
                usleep(10_000)
            }
            pending.fulfill()
        }
        wait(for: [pending], timeout: 5)

        XCTAssertNotNil(exchange(connect(origin: "https://demo.easyinvoice.vn"), probe))
        // A second unknown origin is refused rather than stacking another question.
        XCTAssertNil(exchange(connect(origin: "https://other.example.com"), probe, timeout: 2))
        XCTAssertEqual(asked, ["https://slow.example.com"])
        unknown.cancel()
    }

    func testSecondRequestWhileOneIsBeingConfirmedGetsBusyReply() {
        approver.block()
        let task = connect(origin: "https://demo.easyinvoice.vn")
        task.send(.string(signMessage(nonce: "first"))) { _ in }
        approver.waitUntilAsked()
        let reply = exchange(task, signMessage(nonce: "second"))
        XCTAssertTrue(reply?.contains("\"second\"") ?? false, reply ?? "nil")
        XCTAssertTrue(reply?.contains("technical_error") ?? false)
        XCTAssertEqual(approver.askedCount, 1)
        approver.release()
    }

    func testClosingThePageWhileConfirmingSignsNothing() {
        approver.block()
        let task = connect(origin: "https://demo.easyinvoice.vn")
        task.send(.string(signMessage(nonce: "first"))) { _ in }
        approver.waitUntilAsked()
        task.cancel(with: .goingAway, reason: nil)
        Thread.sleep(forTimeInterval: 0.5)
        approver.release()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(token.signCallCount, 0)
    }
}

/// An approver that can hold a request open, like a dialog waiting for the user.
final class BlockingApprover: SignApproving {
    private let gate = DispatchSemaphore(value: 0)
    private let askedSignal = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var blocking = false
    private var count = 0

    var askedCount: Int { lock.lock(); defer { lock.unlock() }; return count }

    func block() { lock.lock(); blocking = true; lock.unlock() }

    func release() {
        lock.lock()
        let wasBlocking = blocking
        blocking = false
        lock.unlock()
        if wasBlocking { gate.signal() }
    }

    func waitUntilAsked() { _ = askedSignal.wait(timeout: .now() + 5) }

    func approve(_ request: SignApprovalRequest) throws {
        lock.lock()
        count += 1
        let shouldBlock = blocking
        lock.unlock()
        askedSignal.signal()
        if shouldBlock { gate.wait() }
    }
}
