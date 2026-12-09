// Command-line checks against the real USB token. Not part of the app.
import AppKit
import BridgyCore
import BridgyToken
import CryptoKit
import Foundation
import Security

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func describe(_ error: Error) -> String {
    if case SigningError.technical(let reason) = error { return reason }
    if case SigningError.userCancelled = error { return "da huy" }
    return "\(error)"
}

/// Reads the PIN without echoing it: from the terminal when there is one,
/// otherwise from a dialog (the command may be run without a terminal).
struct InteractivePIN: PINProviding {
    func requestPIN(_ request: PINRequest) throws -> String {
        isatty(STDIN_FILENO) != 0 ? try fromTerminal(request) : try fromDialog(request)
    }

    private func fromTerminal(_ request: PINRequest) throws -> String {
        if request.countLow, !request.finalTry { print("CANH BAO: so lan thu PIN con lai rat it.") }
        if request.finalTry {
            print("CANH BAO: chi con 1 lan thu PIN. Nhap sai se khoa USB. Go 'yes' de tiep tuc: ", terminator: "")
            guard readLine() == "yes" else { throw SigningError.userCancelled }
        }
        guard let pin = getpass("PIN cua USB \(request.tokenLabel): "), pin.pointee != 0 else {
            throw SigningError.userCancelled
        }
        return String(cString: pin)
    }

    private func fromDialog(_ request: PINRequest) throws -> String {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let alert = NSAlert()
        alert.messageText = "Bridgy: ký thử bằng USB “\(request.tokenLabel)”"
        alert.informativeText = "Nhập mã PIN để ký một chuỗi thử nghiệm (không phải hoá đơn)."
            + (request.finalTry ? "\n\nChỉ còn 1 lần thử. Nhập sai sẽ khoá USB." : "")
        alert.alertStyle = request.finalTry ? .critical : .informational
        alert.addButton(withTitle: "Ký thử")
        alert.addButton(withTitle: "Huỷ")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        app.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else {
            throw SigningError.userCancelled
        }
        return field.stringValue
    }
}

func openToken(_ driverPath: String) -> PKCS11Token {
    do { return try PKCS11Token(driverPath: driverPath, pinProvider: InteractivePIN()) } catch { fail(describe(error)) }
}

func listCertificates(_ driverPath: String) {
    let token = openToken(driverPath)
    do {
        let formatter = ISO8601DateFormatter()
        for certificate in try token.certificates() {
            print("\(certificate.serialHex) | \(formatter.string(from: certificate.notAfter)) | \(certificate.subject)")
        }
    } catch { fail(describe(error)) }
}

/// Signs a fixed test string and checks the signature against the certificate's public key.
func signTest(_ driverPath: String) {
    let token = openToken(driverPath)
    do {
        guard let certificate = try token.certificates().first else { fail("FAIL: khong co chung thu con han tren USB") }
        let digest = Data(SHA256.hash(data: Data("bridgy-sign-test".utf8)))
        let signature = try token.sign(digestInfo: HashAlgorithm.sha256.digestInfoPrefix + digest, certificate: certificate)
        guard let secCertificate = SecCertificateCreateWithData(nil, certificate.der as CFData),
              let publicKey = SecCertificateCopyKey(secCertificate) else { fail("FAIL: khong doc duoc khoa cong khai") }
        let valid = SecKeyVerifySignature(publicKey, .rsaSignatureDigestPKCS1v15SHA256, digest as CFData,
                                          signature as CFData, nil)
        token.forgetPIN()
        print(valid ? "OK" : "FAIL: chu ky khong khop voi chung thu")
        exit(valid ? 0 : 1)
    } catch { fail("FAIL: \(describe(error))") }
}

func installDriver(_ dmgPath: String) {
    do {
        let url = try DriverInstaller.install(fromDMG: URL(fileURLWithPath: dmgPath))
        print(url.path)
        print("checksum: \(DriverInstaller.checksumMatches(url) ? "OK" : "KHAC ban da kiem thu")")
    } catch { fail("FAIL: \(error)") }
}

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    fail("usage: bridgy-cli certs <driver.dylib> | sign-test <driver.dylib> | install-driver <installer.dmg>")
}
switch arguments[1] {
case "certs": listCertificates(arguments[2])
case "sign-test": signTest(arguments[2])
case "install-driver": installDriver(arguments[2])
default: fail("unknown command \(arguments[1])")
}
