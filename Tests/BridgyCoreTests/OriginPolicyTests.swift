import BridgyCore
import XCTest

final class OriginPolicyTests: XCTestCase {
    private let suite = "bridgy.tests.origin"
    private var defaults: UserDefaults!
    private var policy: OriginPolicy!

    override func setUp() {
        UserDefaults().removePersistentDomain(forName: suite)
        defaults = UserDefaults(suiteName: suite)
        policy = OriginPolicy(defaults: defaults)
    }

    override func tearDown() { UserDefaults().removePersistentDomain(forName: suite) }

    func testMissingOriginIsDenied() {
        XCTAssertEqual(policy.decision(for: nil), .deny)
        XCTAssertEqual(policy.decision(for: ""), .deny)
    }

    func testPlainHttpIsDenied() {
        XCTAssertEqual(policy.decision(for: "http://x.easyinvoice.vn"), .deny)
    }

    func testEasyInvoiceDomainsAreAllowed() {
        XCTAssertEqual(policy.decision(for: "https://abc.easyinvoice.vn"), .allow)
        XCTAssertEqual(policy.decision(for: "https://easyinvoice.vn"), .allow)
        XCTAssertEqual(policy.decision(for: "https://0000000000.easyinvoice.com.vn"), .allow)
        XCTAssertEqual(policy.decision(for: "https://ABC.EasyInvoice.vn:8443"), .allow)
    }

    func testLookalikeDomainsMustBeAsked() {
        XCTAssertEqual(policy.decision(for: "https://easyinvoice.vn.evil.com"), .ask)
        XCTAssertEqual(policy.decision(for: "https://evileasyinvoice.vn"), .ask)
        XCTAssertEqual(policy.decision(for: "https://example.com"), .ask)
    }

    func testGarbageOriginIsDenied() {
        XCTAssertEqual(policy.decision(for: "null"), .deny)
        XCTAssertEqual(policy.decision(for: "https://"), .deny)
    }

    func testRememberedApprovalPersists() {
        policy.remember(origin: "https://portal.example.com", allowed: true)
        XCTAssertEqual(policy.decision(for: "https://portal.example.com"), .allow)
        XCTAssertEqual(OriginPolicy(defaults: defaults).decision(for: "https://portal.example.com"), .allow)
        XCTAssertEqual(policy.decision(for: "https://other.example.com"), .ask)
    }

    func testRememberedDenialPersists() {
        policy.remember(origin: "https://bad.example.com", allowed: false)
        XCTAssertEqual(OriginPolicy(defaults: defaults).decision(for: "https://bad.example.com"), .deny)
    }

    func testForgetAllClearsRememberedOrigins() {
        policy.remember(origin: "https://portal.example.com", allowed: true)
        policy.forgetAll()
        XCTAssertEqual(policy.decision(for: "https://portal.example.com"), .ask)
    }

    func testOriginMustBeExactlySchemeHostPort() {
        XCTAssertEqual(policy.decision(for: "https://evil.com\\@easyinvoice.vn"), .deny)
        XCTAssertEqual(policy.decision(for: "https://user@easyinvoice.vn"), .deny)
        XCTAssertEqual(policy.decision(for: "https://demo.easyinvoice.vn/path"), .deny)
        XCTAssertEqual(policy.decision(for: "https://demo.easyinvoice.vn?x=1"), .deny)
        XCTAssertEqual(policy.decision(for: " https://demo.easyinvoice.vn"), .deny)
    }

    func testNormalizedOriginIsLowerCaseSchemeHostPort() {
        XCTAssertEqual(OriginPolicy.normalizedOrigin("https://ABC.EasyInvoice.vn:8443"), "https://abc.easyinvoice.vn:8443")
        XCTAssertNil(OriginPolicy.normalizedOrigin("http://abc.easyinvoice.vn"))
        XCTAssertNil(OriginPolicy.normalizedOrigin(nil))
    }

    // MARK: Managing the trusted list

    func testTrustedDomainsStartWithEasyInvoice() {
        XCTAssertEqual(policy.trustedDomains, ["easyinvoice.vn", "easyinvoice.com.vn"])
    }

    func testAddedDomainIsTrustedWithItsSubdomainsAndPersists() {
        XCTAssertTrue(policy.addTrustedDomain(" Hoadon.Example.VN "))
        XCTAssertEqual(policy.decision(for: "https://hoadon.example.vn"), .allow)
        XCTAssertEqual(policy.decision(for: "https://a.hoadon.example.vn"), .allow)
        XCTAssertEqual(OriginPolicy(defaults: defaults).trustedDomains,
                       ["easyinvoice.vn", "easyinvoice.com.vn", "hoadon.example.vn"])
    }

    func testAddingTheSameDomainTwiceKeepsOneEntry() {
        XCTAssertTrue(policy.addTrustedDomain("hoadon.example.vn"))
        XCTAssertFalse(policy.addTrustedDomain("HOADON.example.vn"))
        XCTAssertEqual(policy.trustedDomains.count, 3)
    }

    func testThingsThatAreNotDomainsCannotBeAdded() {
        for bad in ["", "vn", "localhost", "https://x.example.vn", "a b.vn", "*.example.vn", "ex ample", ".vn", "a..vn", "x.example.vn/path"] {
            XCTAssertFalse(policy.addTrustedDomain(bad), bad)
        }
        XCTAssertEqual(policy.trustedDomains.count, 2)
    }

    func testRemovedDomainIsNoLongerTrusted() {
        policy.removeTrustedDomain("easyinvoice.com.vn")
        XCTAssertEqual(policy.decision(for: "https://x.easyinvoice.com.vn"), .ask)
        XCTAssertEqual(policy.decision(for: "https://x.easyinvoice.vn"), .allow)
        XCTAssertEqual(OriginPolicy(defaults: defaults).trustedDomains, ["easyinvoice.vn"])
    }

    func testResetRestoresTheDefaultDomains() {
        policy.removeTrustedDomain("easyinvoice.vn")
        _ = policy.addTrustedDomain("hoadon.example.vn")
        policy.resetTrustedDomains()
        XCTAssertEqual(policy.trustedDomains, ["easyinvoice.vn", "easyinvoice.com.vn"])
    }

    func testRememberedOriginsAreListedAndCanBeForgottenOneByOne() {
        policy.remember(origin: "https://b.example.com", allowed: false)
        policy.remember(origin: "https://a.example.com", allowed: true)
        XCTAssertEqual(policy.rememberedOrigins(), [
            RememberedOrigin(origin: "https://a.example.com", allowed: true),
            RememberedOrigin(origin: "https://b.example.com", allowed: false),
        ])
        policy.forget(origin: "https://b.example.com")
        XCTAssertEqual(policy.rememberedOrigins(), [RememberedOrigin(origin: "https://a.example.com", allowed: true)])
        XCTAssertEqual(policy.decision(for: "https://b.example.com"), .ask)
    }

    func testForgetAllKeepsTrustedDomains() {
        _ = policy.addTrustedDomain("hoadon.example.vn")
        policy.forgetAll()
        XCTAssertEqual(policy.trustedDomains.count, 3)
    }
}
