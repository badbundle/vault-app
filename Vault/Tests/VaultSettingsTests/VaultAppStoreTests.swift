import Foundation
import Testing
import VaultSettings

struct VaultAppStoreTests {
    @Test
    func writeReviewURL_isVaultsAppStorePageAtWriteAReview() {
        let url = VaultAppStore.writeReviewURL

        #expect(url.host() == "apps.apple.com")
        #expect(url.path() == "/app/id6738931366")
        #expect(url.query() == "action=write-review")
    }
}
