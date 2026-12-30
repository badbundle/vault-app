import Foundation

/// One of the QR codes of an export from Google Authenticator, which can take several.
public struct GoogleAuthenticatorExportPart: Equatable, Hashable, Sendable {
    /// An account in the export that Vault can't make codes for, with what it's called, so the user can be told.
    public struct UnsupportedAccount: Equatable, Hashable, Sendable {
        public enum Reason: Equatable, Hashable, Sendable {
            /// It has no key.
            case noKey
            /// It uses a hash Vault doesn't, such as MD5.
            case algorithm
            /// Its codes have a number of digits this version doesn't know.
            case digits
            /// It isn't a time-based or counter-based code.
            case type
            /// Its counter is one no code can have.
            case counter
        }

        public var issuer: String
        public var accountName: String
        public var reason: Reason

        public init(issuer: String, accountName: String, reason: Reason) {
            self.issuer = issuer
            self.accountName = accountName
            self.reason = reason
        }
    }

    /// The same for every part of one export.
    public var exportID: Int64
    /// Which part this is, from zero.
    public var index: Int
    /// How many parts the export has.
    public var count: Int
    public var codes: [OTPAuthCode]
    public var unsupportedAccounts: [UnsupportedAccount]

    public init(
        exportID: Int64,
        index: Int,
        count: Int,
        codes: [OTPAuthCode],
        unsupportedAccounts: [UnsupportedAccount] = [],
    ) {
        self.exportID = exportID
        self.index = index
        self.count = count
        self.codes = codes
        self.unsupportedAccounts = unsupportedAccounts
    }
}

/// Reads the QR codes Google Authenticator shows for Transfer accounts, Export accounts.
///
/// Each holds an `otpauth-migration://offline?data=…` link, whose data is a Base64 protocol buffer. Google doesn't
/// document it. This is the message as other apps that read it describe it, which agree with one another and with
/// published exports:
///
/// - https://github.com/beemdevelopment/Aegis/blob/master/app/src/main/proto/google_auth.proto
/// - https://github.com/dim13/otpauth/blob/master/migration/migration.proto
/// - https://github.com/scito/extract_otp_secrets
///
/// ```
/// message MigrationPayload {
///   repeated OtpParameters otp_parameters = 1;
///   int32 version = 2;
///   int32 batch_size = 3;
///   int32 batch_index = 4;
///   int32 batch_id = 5;
/// }
/// message OtpParameters {
///   bytes secret = 1;
///   string name = 2;
///   string issuer = 3;
///   Algorithm algorithm = 4;  // 1 SHA-1, 2 SHA-256, 3 SHA-512, 4 MD5
///   DigitCount digits = 5;    // 1 six, 2 eight
///   OtpType type = 6;         // 1 counter-based, 2 time-based
///   int64 counter = 7;
/// }
/// ```
///
/// There's no period, as Google Authenticator only makes 30-second codes. A field that's left out has the default an
/// `otpauth` link would give it, apart from the type. Fields that aren't listed are skipped.
///
/// Anyone can make a QR code, so nothing in it is trusted: each length is checked against what's there before it's
/// read, and the link, the accounts and the number of parts all have a limit. An account Vault can't make codes for is
/// listed with the reason, and doesn't stop the others.
public struct GoogleAuthenticatorExportDecoder: Sendable {
    public enum DecodingError: Error, Equatable {
        /// It isn't a Google Authenticator export at all.
        case notAnExport
        /// It says it is one, but can't be read.
        case malformed
        /// It's larger than any export could be.
        case tooLarge
    }

    /// The most characters in a link. The largest QR code holds 2,953 bytes.
    static let maximumLinkLength = 8192
    /// The most accounts in one part. Google Authenticator puts 10 in each.
    static let maximumAccounts = 100
    /// The most parts in an export.
    static let maximumParts = 100

    public init() {}

    /// Whether `text` is one of the links in an export, whether or not it can be read.
    public static func isExport(_ text: String) -> Bool {
        text.prefix(linkPrefix.count).lowercased() == linkPrefix
    }

    private static let linkPrefix = "otpauth-migration:"

    public func decode(_ text: String) throws(DecodingError) -> GoogleAuthenticatorExportPart {
        guard Self.isExport(text) else { throw .notAnExport }
        guard text.utf8.count <= Self.maximumLinkLength else { throw .tooLarge }
        guard
            let components = URLComponents(string: text),
            components.host?.lowercased() == "offline",
            let encoded = components.queryItems?.first(where: { $0.name == "data" })?.value,
            let payload = Self.data(fromBase64: encoded),
            payload.isEmpty == false
        else { throw .malformed }
        return try decode(payload: payload)
    }

    private func decode(payload: Data) throws(DecodingError) -> GoogleAuthenticatorExportPart {
        var part = GoogleAuthenticatorExportPart(exportID: 0, index: 0, count: 1, codes: [])
        var index: Int64 = 0
        var count: Int64 = 1
        var accounts = 0
        var reader = ProtobufReader(payload)
        while let field = try reader.nextField() {
            switch (field.number, field.value) {
            case let (1, .bytes(account)):
                accounts += 1
                guard accounts <= Self.maximumAccounts else { throw .tooLarge }
                switch try decode(account: account) {
                case let .success(code): part.codes.append(code)
                case let .failure(unsupported): part.unsupportedAccounts.append(unsupported.account)
                }
            case let (3, .varint(value)): count = Int64(bitPattern: value)
            case let (4, .varint(value)): index = Int64(bitPattern: value)
            case let (5, .varint(value)): part.exportID = Int64(bitPattern: value)
            default: break
            }
        }
        // Left out, or zero, when there's only one.
        count = count == 0 ? 1 : count
        guard count > 0, index >= 0, index < count else { throw .malformed }
        guard count <= Self.maximumParts else { throw .tooLarge }
        part.count = Int(count)
        part.index = Int(index)
        return part
    }

    private struct Unsupported: Error {
        var account: GoogleAuthenticatorExportPart.UnsupportedAccount
    }

    private func decode(account data: Data) throws(DecodingError) -> Result<OTPAuthCode, Unsupported> {
        var secret = Data()
        var name = ""
        var issuer = ""
        var algorithm: UInt64 = 0
        var digits: UInt64 = 0
        var type: UInt64 = 0
        var counter: Int64 = 0
        var reader = ProtobufReader(data)
        while let field = try reader.nextField() {
            switch (field.number, field.value) {
            case let (1, .bytes(value)): secret = value
            case let (2, .bytes(value)): name = Self.text(value)
            case let (3, .bytes(value)): issuer = Self.text(value)
            case let (4, .varint(value)): algorithm = value
            case let (5, .varint(value)): digits = value
            case let (6, .varint(value)): type = value
            case let (7, .varint(value)): counter = Int64(bitPattern: value)
            default: break
            }
        }
        let label = Self.label(name: name, issuer: issuer)

        func unsupported(_ reason: GoogleAuthenticatorExportPart.UnsupportedAccount.Reason)
            -> Result<OTPAuthCode, Unsupported>
        {
            .failure(Unsupported(account: .init(issuer: label.issuer, accountName: label.accountName, reason: reason)))
        }

        guard secret.isEmpty == false else { return unsupported(.noKey) }
        let codeAlgorithm: OTPAuthAlgorithm
        switch algorithm {
        case 0: codeAlgorithm = .default
        case 1: codeAlgorithm = .sha1
        case 2: codeAlgorithm = .sha256
        case 3: codeAlgorithm = .sha512
        default: return unsupported(.algorithm)
        }
        let codeDigits: OTPAuthDigits
        switch digits {
        case 0: codeDigits = .default
        case 1: codeDigits = 6
        case 2: codeDigits = 8
        default: return unsupported(.digits)
        }
        let codeType: OTPAuthType
        switch type {
        case 1:
            guard let count = UInt64(exactly: counter), OTPAuthType.HOTP.validCounters.contains(count) else {
                return unsupported(.counter)
            }
            codeType = .hotp(counter: count)
        case 2:
            codeType = .totp()
        default:
            return unsupported(.type)
        }
        return .success(OTPAuthCode(
            type: codeType,
            data: OTPAuthCodeData(
                // A copy, so it doesn't keep the whole export's bytes with it.
                secret: OTPAuthSecret(data: Data(secret), format: .base32),
                algorithm: codeAlgorithm,
                digits: codeDigits,
                accountName: label.accountName,
                issuer: label.issuer,
            ),
        ))
    }
}

// MARK: - Helpers

extension GoogleAuthenticatorExportDecoder {
    /// A name. If it isn't all UTF-8, what can't be read is replaced: a damaged name is no reason to lose the key.
    private static func text(_ data: Data) -> String {
        // swiftlint:disable:next optional_data_string_conversion
        String(decoding: data, as: UTF8.self)
    }

    /// The site and account of `name`, which is often "Site:account", as the label of an `otpauth` link is.
    ///
    /// The site is only taken off the front of the name if it's the issuer, or there's no issuer, so an account that
    /// has a colon in it is kept whole.
    private static func label(name: String, issuer: String) -> (issuer: String, accountName: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let colon = name.firstIndex(of: ":") else { return (issuer, name) }
        let site = name[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
        let account = name[name.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard site.isEmpty == false, account.isEmpty == false else { return (issuer, name) }
        if issuer.isEmpty {
            return (site, account)
        }
        return site.caseInsensitiveCompare(issuer) == .orderedSame ? (issuer, account) : (issuer, name)
    }

    /// Reads Base64 with or without its padding, and with the characters that are changed or lost in some links.
    private static func data(fromBase64 encoded: String) -> Data? {
        var base64 = encoded
            .replacingOccurrences(of: " ", with: "+")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.hasSuffix("=") {
            base64.removeLast()
        }
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64)
    }
}

/// Reads the fields of a protocol buffer message one at a time (https://protobuf.dev/programming-guides/encoding/):
/// just what an export needs, so Vault doesn't take on a library for it.
private struct ProtobufReader {
    enum Value {
        case varint(UInt64)
        /// Text, bytes or another message.
        case bytes(Data)
        /// A fixed-size number, which an export has none of.
        case fixed
    }

    struct Field {
        var number: UInt64
        var value: Value
    }

    private var remaining: Data

    init(_ data: Data) {
        remaining = data
    }

    /// The next field, or `nil` at the end of the message.
    mutating func nextField() throws(GoogleAuthenticatorExportDecoder.DecodingError) -> Field? {
        guard remaining.isEmpty == false else { return nil }
        let key = try readVarint()
        let number = key >> 3
        guard number > 0 else { throw .malformed }
        switch key & 0b111 {
        case 0:
            return try Field(number: number, value: .varint(readVarint()))
        case 1:
            _ = try readBytes(count: 8)
            return Field(number: number, value: .fixed)
        case 2:
            return try Field(number: number, value: .bytes(readBytes(count: readVarint())))
        case 5:
            _ = try readBytes(count: 4)
            return Field(number: number, value: .fixed)
        default:
            // Groups, which were dropped from protocol buffers long ago, and types that don't exist.
            throw .malformed
        }
    }

    /// Up to 64 bits, seven to a byte, the lowest first.
    private mutating func readVarint() throws(GoogleAuthenticatorExportDecoder.DecodingError) -> UInt64 {
        var value: UInt64 = 0
        for shift in stride(from: UInt64(0), through: 63, by: 7) {
            guard let byte = remaining.popFirst() else { throw .malformed }
            let bits = UInt64(byte & 0x7F)
            // The tenth byte has room for only one more bit.
            guard shift < 63 || bits <= 1 else { throw .malformed }
            value |= bits << shift
            if byte & 0x80 == 0 {
                return value
            }
        }
        throw .malformed
    }

    private mutating func readBytes(count: UInt64) throws(GoogleAuthenticatorExportDecoder.DecodingError) -> Data {
        // Compared before it's made an `Int`, so a length from the code can't overflow.
        guard count <= UInt64(remaining.count) else { throw .malformed }
        let bytes = remaining.prefix(Int(count))
        remaining = remaining.dropFirst(Int(count))
        return bytes
    }
}
