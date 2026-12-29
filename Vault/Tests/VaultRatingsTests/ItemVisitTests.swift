import Foundation
import Testing
import VaultRatings

struct ItemVisitTests {
    @Test
    func isFinished_beforeAnything_isFalse() {
        #expect(!ItemVisit().isFinished)
    }

    @Test
    func isFinished_whileTheItemIsOpen_isFalse() {
        var sut = ItemVisit()

        sut.didShowItem()

        #expect(!sut.isFinished)
    }

    @Test
    func didClose_afterTheItemWasShown_isFinished() {
        var sut = ItemVisit()
        sut.didShowItem()

        sut.didClose(wentWell: true)

        #expect(sut.isFinished)
    }

    @Test
    func didClose_whenTheItemNeverUnlocked_isntFinished() {
        var sut = ItemVisit()

        sut.didClose(wentWell: true)

        #expect(!sut.isFinished)
    }

    @Test
    func didClose_whenItDidntGoWell_isntFinished() {
        var sut = ItemVisit()
        sut.didShowItem()

        sut.didClose(wentWell: false)

        #expect(!sut.isFinished)
    }

    @Test
    func didClose_theNextItemNeverUnlocked_isntFinishedByTheOneBefore() {
        var sut = ItemVisit()
        sut.didShowItem()
        sut.didClose(wentWell: true)
        sut.didMoveOn()

        sut.didClose(wentWell: true)

        #expect(!sut.isFinished)
    }

    @Test
    func didMoveOn_afterClosing_isntFinished() {
        var sut = ItemVisit()
        sut.didShowItem()
        sut.didClose(wentWell: true)

        sut.didMoveOn()

        #expect(!sut.isFinished)
    }

    /// An encrypted item's page is replaced once its password opens it, and the feed may hear of that after the new
    /// page has shown the item.
    @Test
    func didMoveOn_whileTheItemIsShown_stillFinishesWhenItCloses() {
        var sut = ItemVisit()
        sut.didShowItem()
        sut.didMoveOn()

        sut.didClose(wentWell: true)

        #expect(sut.isFinished)
    }
}
