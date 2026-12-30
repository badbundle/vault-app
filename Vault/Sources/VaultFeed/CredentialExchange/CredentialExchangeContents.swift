import AuthenticationServices
import Foundation
import FoundationExtensions
import VaultCore

/// The part of what another app sent through the system that Vault takes in: its codes, and nothing else (G120).
///
/// Apps send passwords and passkeys as well, so this counts them, to say they were left out, and keeps nothing of
/// them. Each code is checked before it's used, as the system says only that the data has the right shape. One Vault
/// can't make is listed with the reason, and doesn't stop the others.
struct CredentialExchangeContents: Equatable {
    private(set) var codes = [OTPAuthCode]()
    private(set) var unsupportedAccounts = [UnsupportedCodeAccount]()
    /// How many passwords, passkeys, notes and other things there were.
    private(set) var otherCount = 0

    init(_ data: ASExportedCredentialData) {
        for item in data.accounts.flatMap(\.items) {
            for credential in item.credentials {
                guard case let .totp(code) = credential else {
                    otherCount += 1
                    continue
                }
                add(code, from: item)
            }
        }
    }

    private mutating func add(_ code: ASImportableCredential.TOTP, from item: ASImportableItem) {
        let issuer = Self.firstName(code.issuer, item.title)
        let accountName = Self.firstName(code.userName, item.loginName)

        func unsupported(_ reason: UnsupportedCodeAccount.Reason) -> UnsupportedCodeAccount {
            UnsupportedCodeAccount(issuer: issuer, accountName: accountName, reason: reason)
        }

        guard code.secret.isNotEmpty else {
            unsupportedAccounts.append(unsupported(.noKey))
            return
        }
        let algorithm: OTPAuthAlgorithm
        switch code.algorithm {
        case .sha1: algorithm = .sha1
        case .sha256: algorithm = .sha256
        case .sha512: algorithm = .sha512
        @unknown default:
            unsupportedAccounts.append(unsupported(.algorithm))
            return
        }
        guard Self.validDigits.contains(code.digits) else {
            unsupportedAccounts.append(unsupported(.digits))
            return
        }
        let period = UInt64(code.period)
        guard OTPAuthType.TOTP.validPeriods.contains(period) else {
            unsupportedAccounts.append(unsupported(.period))
            return
        }
        codes.append(OTPAuthCode(
            type: .totp(period: period),
            data: OTPAuthCodeData(
                secret: OTPAuthSecret(data: code.secret, format: .base32),
                algorithm: algorithm,
                digits: OTPAuthDigits(value: code.digits),
                accountName: accountName,
                issuer: issuer,
            ),
        ))
    }

    /// A code is made from a 31-bit number, so it never has more than ten digits that mean anything.
    private static let validDigits: ClosedRange<UInt16> = 1 ... 10

    /// The first of `names` that says something.
    private static func firstName(_ names: String?...) -> String {
        names.lazy
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: \.isNotEmpty) ?? ""
    }
}

extension ASImportableItem {
    /// The user name of the login the item is for, if it has one. The password beside it is never read.
    fileprivate var loginName: String? {
        for case let .basicAuthentication(login) in credentials {
            if let name = login.userName?.value, name.isNotBlank {
                return name
            }
        }
        return nil
    }
}
