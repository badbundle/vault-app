import AppIntents
import WidgetKit

/// Configuration intent backing the OTP widget's edit sheet. The user picks
/// a single OTP item; everything else is derived from current item state at
/// timeline-build time.
///
/// The system keeps the chosen item's entity, with its site and account, in
/// the widget's settings, and Edit Widget shows it, after the item is deleted,
/// hidden or locked, and while another vault is open. Vault can't clear it, so
/// the edit sheet's description says so, without naming why an item might go
/// (MANIFESTO C9). See "Accepted limits" in docs/security-model.md.
public struct OTPWidgetIntent: WidgetConfigurationIntent {
    public nonisolated static let title: LocalizedStringResource = "Pick OTP Code"
    public nonisolated static let description = IntentDescription(
        "Show a one-time code in the widget. The widget's settings keep the code's site and account until you remove the widget, even once the code is deleted from Vault.",
    )

    @Parameter(title: "Code")
    public var item: OTPWidgetItemEntity?

    public init() {}

    public init(item: OTPWidgetItemEntity?) {
        self.item = item
    }
}
