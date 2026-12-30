/// An account from another app that Vault can't make codes for, with what it's called, so the user can be told.
public struct UnsupportedCodeAccount: Equatable, Hashable, Sendable {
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
        /// Its codes change after a time no code can have.
        case period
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
