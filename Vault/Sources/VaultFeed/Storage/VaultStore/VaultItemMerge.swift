import Foundation
import VaultCore

/// What merging a backup's items into the vault changes, worked out the same way by every store.
///
/// The copy of an item updated more recently wins, with one exception: advancing a HOTP counter doesn't change the
/// item's updated date, so for a copy of the same HOTP code, the higher counter is kept, whichever copy wins.
/// Otherwise merging another device's backup could take the counter back, and the next code would be one already
/// used.
struct VaultItemMerge {
    /// The payload's items to import: each one updated more recently than the stored item with its id, carrying the
    /// stored counter if that's higher.
    var itemsToImport: [VaultItem] = []
    /// The counters to advance stored HOTP codes to, where the payload's copy is older but its counter is higher.
    var countersToAdvance: [Identifier<VaultItem>: UInt64] = [:]

    init(payload: [VaultItem], stored: [VaultItem]) {
        let storedByID = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        for item in payload {
            let storedItem = storedByID[item.id]
            if item.metadata.updated > storedItem?.metadata.updated ?? .distantPast {
                var imported = item
                if let storedItem, let counter = storedItem.hotpCounter(ifSameCodeAs: item) {
                    imported.raiseHOTPCounter(to: counter)
                }
                itemsToImport.append(imported)
            } else if let storedItem,
                      let counter = item.hotpCounter(ifSameCodeAs: storedItem),
                      let storedCounter = storedItem.hotpCounter(ifSameCodeAs: item),
                      counter > max(storedCounter, countersToAdvance[item.id] ?? 0)
            {
                countersToAdvance[item.id] = counter
            }
        }
    }
}

extension VaultItem {
    /// This item's HOTP counter, if `other` is a HOTP code with the same secret.
    fileprivate func hotpCounter(ifSameCodeAs other: VaultItem) -> UInt64? {
        guard case let .otpCode(code) = item, case let .hotp(counter) = code.type,
              case let .otpCode(otherCode) = other.item, case .hotp = otherCode.type,
              code.data.secret == otherCode.data.secret
        else { return nil }
        return counter
    }

    fileprivate mutating func raiseHOTPCounter(to counter: UInt64) {
        guard case var .otpCode(code) = item, case let .hotp(current) = code.type, counter > current else { return }
        code.type = .hotp(counter: counter)
        item = .otpCode(code)
    }
}
