import XCTest

extension XCUIElement {
    /// Whether the element is there, or appears within `timeout`.
    ///
    /// `waitForExistence(timeout:)` first checks after a second, even for an element that's already there, and most
    /// are: XCUITest waits for the app to settle after every action.
    func appears(within timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }

    /// Whether the element has gone, or goes within `timeout`.
    func disappears(within timeout: TimeInterval) -> Bool {
        !exists || waitForNonExistence(timeout: timeout)
    }
}

extension XCUIApplication {
    /// Scrolls the feed, or an item's page, down until `element` is on screen, as someone would to reach what's below the
    /// first screenful: both only make the rows they show, so one further down isn't there to find until then. `false`
    /// if it never comes on screen.
    func scrollDown(toShow element: XCUIElement, maxSwipes: Int = 6) -> Bool {
        for _ in 0 ..< maxSwipes {
            if element.exists, element.isHittable {
                return true
            }
            swipeUp(velocity: .slow)
        }
        return element.exists && element.isHittable
    }
}
