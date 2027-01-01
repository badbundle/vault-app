import Foundation
import SwiftUI
import VaultCore
import VaultFeed

struct VaultDetailCreateView<
    PreviewGenerator: VaultItemPreviewViewGenerator<VaultItem.Payload>,
>: View {
    var creatingItem: CreatingItem
    /// The new code's key and names, if they came from a site's setup link.
    var initialCode: OTPAuthCode?
    var previewGenerator: PreviewGenerator
    var copyActionHandler: any VaultItemCopyActionHandler
    @Binding var navigationPath: NavigationPath
    @Environment(VaultDataModel.self) private var dataModel
    @Environment(VaultInjector.self) private var injector
    @Environment(DeviceAuthenticationService.self) private var authenticationService
    @Environment(\.presentationMode) private var presentationMode
    @Environment(\.newItemDefaults) private var newItemDefaults

    var body: some View {
        switch creatingItem {
        case .otpCode:
            OTPCodeDetailView(
                initialCode: initialCode,
                newCodeWithEditor: VaultDataModelEditorAdapter(
                    dataModel: dataModel,
                    keyDeriverFactory: injector.vaultKeyDeriverFactory,
                ),
                navigationPath: $navigationPath,
                dataModel: dataModel,
                newItemDefaults: newItemDefaults,
                previewGenerator: previewGenerator,
                copyActionHandler: copyActionHandler,
                presentationMode: presentationMode,
            )
        case .secureNote:
            SecureNoteDetailView(
                newNoteWithEditor: VaultDataModelEditorAdapter(
                    dataModel: dataModel,
                    keyDeriverFactory: injector.vaultKeyDeriverFactory,
                ),
                navigationPath: $navigationPath,
                dataModel: dataModel,
                newItemDefaults: newItemDefaults,
            )
        case .recoveryPhrase:
            if authenticationService.canAuthenticate {
                RecoveryPhraseDetailView(
                    newPhraseWithEditor: VaultDataModelEditorAdapter(
                        dataModel: dataModel,
                        keyDeriverFactory: injector.vaultKeyDeriverFactory,
                    ),
                    navigationPath: $navigationPath,
                    dataModel: dataModel,
                )
            } else {
                RecoveryPhrasePasscodeRequiredView()
            }
        case .privateKey:
            if authenticationService.canAuthenticate {
                PrivateKeyDetailView(
                    newKeyWithEditor: VaultDataModelEditorAdapter(
                        dataModel: dataModel,
                        keyDeriverFactory: injector.vaultKeyDeriverFactory,
                    ),
                    navigationPath: $navigationPath,
                    dataModel: dataModel,
                )
            } else {
                RecoveryPhrasePasscodeRequiredView(
                    navigationTitle: "Private Key",
                    subtitle: "Private keys are always locked with your device passcode. Set up a passcode on this device to store a private key.",
                )
            }
        }
    }
}
