import XCTest

/// The common tasks from start to end. Making a smaller copy, comparing it and queueing its original is one of the
/// walks of `ScreenTests`.
final class TaskTests: AppTestCase {
    func testAGroupGetsAnotherKeeperAndIsReviewed() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
        find("2 of 3")
        tap("Next photo")
        tap("Make keeper")
        tap("Queue the others")
        find("2 photos of this group are in the queue.")
        // The keeper before is one of the others now.
        tap("Previous photo")
        find("2 of 3")
        find("Keep")
        tap("Keep all")
        find("This group is under Reviewed.")
        back()

        find("To review (7)")
        tap("Reviewed (1)")
        tap("Move back")
        find("No group is under Reviewed. Keep all moves one here.")
        find("To review (8)")
        go(to: .queue)
        find("Nothing is queued")
    }

    func testTwoPhotosAreComparedAndOneIsDeleted() {
        open()
        go(to: .similar)
        tap("Photo", within: 20)
        tap("Compare")
        tap("Second picture: next photo")
        find("3 of 3")
        // The first one that can be pressed belongs to the second picture. The first picture is the keeper.
        tap("Make keeper")
        tap("Delete")
        find("Keep")
        back()
        go(to: .queue)
        find("From Compare")
        find("Review 1 photo")
    }

    func testAnItemIsQueuedFromAListAndKept() {
        open()
        go(to: .videos)
        tap("Video", within: 20)
        find("Length, 8 seconds")
        tap("Delete")
        find("Keep")
        back()
        // Its row says it as well.
        find("Keep")
        go(to: .queue)
        find("From videos")
        tap("Keep")
        find("Nothing is queued")
    }

    func testAProtectedPhotoIsQueuedOnlyAfterAQuestion() {
        open()
        go(to: .months)
        find("August", within: 20)
        // The third photo of March was edited.
        tap("March")
        tap("Keep")
        find(card: "2 of 6")
        tap("Keep")
        find(card: "3 of 6")
        tap("Delete")
        answer("Cancel")
        find(card: "3 of 6")
        tap("Delete")
        answer("Queue it")
        find(card: "4 of 6")
        go(to: .queue)
        find("From months")
        find("Review 1 photo")
    }

    func testAMonthIsReviewedWithButtonsAndSwipes() {
        open()
        go(to: .months)
        tap("July", within: 20)
        find(card: "1 of 9")
        tap("Keep")
        find(card: "2 of 9")
        tap("Delete")
        swipe(find(card: "3 of 9"), to: 0.1)
        swipe(find(card: "4 of 9"), to: 0.9)
        find(card: "5 of 9")
        tap("Undo")
        find(card: "4 of 9")
        tap("Undo")
        find(card: "3 of 9")
        back()
        find("July, 7 of 9 left")
        // Opened again, it goes on where it was, and Undo as well.
        tap("July")
        find(card: "3 of 9")
        tap("Undo")
        find(card: "2 of 9")
        tap("Delete")
        find(card: "3 of 9")
        go(to: .queue)
        find("From months")
        find("Review 1 photo")
    }

    func testABatchIsDeletedOnceItIsConfirmedAndAllowed() {
        open()
        go(to: .screenshots)
        tap("Delete", within: 20)
        tap("Delete")
        tap("Delete")
        go(to: .queue)
        find("Review 3 photos")
        tap("Include Screenshot")
        tap("Review 2 photos")

        readToTheEnd()
        tap("Confirm")
        answer("Don’t allow")
        find("Nothing was deleted")
        find("Everything on the list is still in the library, and in the queue.")
        tap("Done")

        tap("Review 2 photos")
        readToTheEnd()
        tap("Confirm")
        answer("Delete")
        find("Removed 2 photos")
        tap("Done")

        // The one that was left out is still there.
        find("Everything is left out")
        tap("Keep")
        find("Nothing is queued")
        go(to: .screenshots)
        find("3 screenshots")
    }

    func testWhatRestsOnAKeeperIsNotSentOnceTheKeeperIsQueued() {
        open()
        go(to: .similar)
        // The first photo of a card is its keeper.
        tap("Photo", within: 20)
        tap("Queue the others")
        find("2 photos of this group are in the queue.")
        tap("Delete")
        go(to: .queue)
        find("Needs another look")
        XCTAssertFalse(app.buttons["review"].exists, "There is something to send.")
        // Deciding again makes the two rest on nothing. The last one of the group still waits.
        tap("Delete")
        find("Review 1 photo")
        tap("Delete")
        find("Review 2 photos")
        find("Delete the others first. Then this one can be queued again.")
    }

    /// A row goes with its tap, and the one below comes up under the finger.
    func testADoubleTapInTheQueueDecidesAboutOnePhoto() {
        open()
        go(to: .similar)
        // The first photo of a card is its keeper.
        tap("Photo", within: 20)
        tap("Queue the others")
        find("2 photos of this group are in the queue.")
        tap("Delete")
        go(to: .queue)
        find("Needs another look, 3 photos")
        find("Keep").doubleTap()
        find("Needs another look, 2 photos")
    }

    /// Each of these screens has its button where the one before it had its own, and can come up at once.
    func testADoubleTapSkipsNoScreenOnTheWayToTheResult() {
        open(.full)
        tap("No", within: 60)
        tap("Continue")
        go(to: .screenshots)
        tap("Delete", within: 20)
        go(to: .queue)
        // Upright, an iPad shows all of a short review at once, and Confirm waits for nothing.
        turn(.portrait)
        find("Review 1 photo").doubleTap()
        readToTheEnd()
        find("Confirm").doubleTap()
        let result = find("Removed 1 photo from your library")
        XCTAssertFalse(result.waitForNonExistence(timeout: 2), "Nobody could read what came of it.")
    }

    // MARK: The card of a month

    /// Pulls a card across the screen with a finger.
    /// - Parameter end: how far across it the finger leaves.
    private func swipe(_ card: XCUIElement, to end: Double) {
        let ends = [1 - end, end].map { card.coordinate(withNormalizedOffset: CGVector(dx: $0, dy: 0.5)) }
        ends[0].press(forDuration: 0.05, thenDragTo: ends[1])
    }
}
