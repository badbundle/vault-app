import Foundation
import VaultCore

/// What a QR code scanned for a new code holds.
public enum ScannedOTPCode: Equatable, Hashable, Sendable {
    /// One code, from an `otpauth` link.
    case code(OTPAuthCode)
    /// Part of an export from Google Authenticator, which can have many codes, to be imported instead.
    case googleAuthenticatorExport(GoogleAuthenticatorExportPart)
}

/// Handles the scanning of OTP codes from a single QR code.
public final class OTPCodeScanningHandler: CodeScanningHandler {
    public init() {}

    public func decode(data: String) -> CodeScanningResult<ScannedOTPCode> {
        do {
            if GoogleAuthenticatorExportDecoder.isExport(data) {
                return try .endScanning(.dataRetrieved(.googleAuthenticatorExport(
                    GoogleAuthenticatorExportDecoder().decode(data),
                )))
            }
            guard let uri = OTPAuthURI(string: data) else {
                throw URLError(.badURL)
            }
            let code = try OTPAuthURIDecoder().decode(uri: uri)
            return .endScanning(.dataRetrieved(.code(code)))
        } catch {
            return .continueScanning(.invalidCode)
        }
    }

    public var hasPartialState: Bool {
        false
    }

    public func makeSimulatedHandler() -> some SimulatedCodeScanningHandler<ScannedOTPCode> {
        SimulatedOTPCodeScanningHandler()
    }
}

final class SimulatedOTPCodeScanningHandler: SimulatedCodeScanningHandler {
    init() {}

    func decodeSimulated() -> CodeScanningResult<ScannedOTPCode> {
        do {
            let demoCode = try makeDemoCode()
            return .endScanning(.dataRetrieved(.code(demoCode)))
        } catch {
            return .endScanning(.unrecoverableError)
        }
    }

    private func makeDemoCode() throws -> OTPAuthCode {
        try OTPAuthCode(
            type: .totp(period: 30),
            data: .init(secret: .base32EncodedString("AA"), accountName: "Test Account", issuer: "Test Issuer"),
        )
    }
}
