import BridgyCore
import XCTest

final class CertificateSelectorTests: XCTestCase {
    private let suite = "bridgy.tests.selector"
    private var defaults: UserDefaults!
    private var prompt: ScriptedPrompt!
    private var selector: CertificateSelector!
    private let a = Fixtures.certificate(Fixtures.certA)
    private let b = Fixtures.certificate(Fixtures.certB)

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        prompt = ScriptedPrompt()
        selector = CertificateSelector(defaults: defaults, prompt: prompt)
    }

    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    func testSingleCertificateIsChosenWithoutAsking() throws {
        XCTAssertEqual(try selector.choose(from: [a]), a)
        XCTAssertTrue(prompt.calls.isEmpty)
    }

    func testSeveralCertificatesAskTheUser() throws {
        prompt.pickIndex = 1
        XCTAssertEqual(try selector.choose(from: [a, b]), b)
        XCTAssertEqual(prompt.calls.count, 1)
        XCTAssertNil(selector.defaultSerial)
    }

    func testPickedDefaultIsRememberedAndUsedWithoutAsking() throws {
        prompt.pickIndex = 1
        prompt.makeDefault = true
        _ = try selector.choose(from: [a, b])
        XCTAssertEqual(selector.defaultSerial, b.serialHex)

        let later = CertificateSelector(defaults: defaults, prompt: prompt)
        XCTAssertEqual(try later.choose(from: [a, b]), b)
        XCTAssertEqual(prompt.calls.count, 1)
    }

    func testDefaultMissingFromTokenAsksAgain() throws {
        selector.defaultSerial = b.serialHex
        XCTAssertEqual(try selector.choose(from: [a]), a)
        prompt.pickIndex = 0
        let c = Fixtures.certificate(Fixtures.certA)
        XCTAssertEqual(try selector.choose(from: [a, c]), a)
        XCTAssertEqual(prompt.calls.count, 1)
        XCTAssertEqual(prompt.calls.first?.currentDefault, b.serialHex)
    }

    func testCancelPropagates() {
        prompt.cancel = true
        XCTAssertThrowsError(try selector.choose(from: [a, b])) { XCTAssertEqual($0 as? SigningError, .userCancelled) }
    }

    func testInteractiveChoiceAlwaysAsksAndCanClearDefault() throws {
        selector.defaultSerial = a.serialHex
        prompt.pickIndex = 1
        prompt.makeDefault = false
        XCTAssertEqual(try selector.chooseInteractively(from: [a, b]), b)
        XCTAssertEqual(prompt.calls.count, 1)
        XCTAssertNil(selector.defaultSerial)
    }
}
