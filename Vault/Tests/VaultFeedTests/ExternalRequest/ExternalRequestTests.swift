import AuthenticationServices
import Foundation
import Testing
import VaultCore
@testable import VaultFeed

struct ExternalRequestTests {
    @Test
    func init_setupLink_isOne() throws {
        #expect(try ExternalRequest(url: url("otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP")) == .setupLink(setupLink()))
        #expect(try ExternalRequest(url: url("otpauth://totp/ada")) == .setupLink(.unusable))
    }

    @Test(arguments: ["https://example.com", "vault://otp/5E4B1B1C-3D0F-4B0E-9B0E-0D3C2A8B5C7D/detail"])
    func init_anyOtherLink_isNil(string: String) throws {
        #expect(try ExternalRequest(url: url(string)) == nil)
    }

    @Test
    func init_credentialExchange_isItsToken() {
        let token = UUID()
        let activity = NSUserActivity(activityType: ASCredentialExchangeActivity)
        activity.userInfo = [ASCredentialImportToken: token]

        #expect(ExternalRequest(activity: activity) == .importCodes(token: token))
    }

    @Test
    func init_credentialExchangeWithNoToken_isNil() {
        let activity = NSUserActivity(activityType: ASCredentialExchangeActivity)
        #expect(ExternalRequest(activity: activity) == nil)

        activity.userInfo = [ASCredentialImportToken: "not a token"]
        #expect(ExternalRequest(activity: activity) == nil)
    }

    @Test
    func init_anyOtherActivity_isNil() {
        let activity = NSUserActivity(activityType: "com.example.browsing")
        activity.userInfo = [ASCredentialImportToken: UUID()]

        #expect(ExternalRequest(activity: activity) == nil)
    }

    /// Any web page can open a link, so it can't be a way to lose what the user is typing.
    @Test
    func outcome_whileAnItemIsBeingEdited_isIgnored() throws {
        let requests = try [
            ExternalRequest.setupLink(setupLink()),
            .setupLink(.unusable),
            .importCodes(token: UUID()),
        ]

        #expect(requests.map { $0.outcome(isEditingItem: true) } == [.ignored, .ignored, .ignored])
    }

    @Test
    func outcome_whileNothingIsBeingEdited_isWhatWasAskedFor() throws {
        let link = try setupLink()
        guard case let .code(code) = link else {
            Issue.record("Expected a code")
            return
        }
        let token = UUID()

        #expect(ExternalRequest.setupLink(link).outcome(isEditingItem: false) == .newCode(code))
        #expect(ExternalRequest.setupLink(.unusable).outcome(isEditingItem: false) == .unusableLink)
        #expect(ExternalRequest.importCodes(token: token).outcome(isEditingItem: false) == .importCodes(token: token))
    }

    private func setupLink() throws -> SetupLink {
        try #require(SetupLink(url: url("otpauth://totp/ada?secret=JBSWY3DPEHPK3PXP")))
    }

    private func url(_ string: String) throws -> URL {
        try #require(URL(string: string))
    }
}
