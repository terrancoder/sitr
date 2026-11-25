import XCTest

/// End-to-end smoke test — the iOS analogue of tests/smoke/smoke.mjs.
///
/// One flow, because the app's state persists across tests in a run: it
/// walks onboarding when onboarding is showing (a fresh install, as in
/// CI) and otherwise starts from the home screen, then asserts the same
/// properties either way.
///
/// Three properties matter, and each guards something real:
///  1. Onboarding COMPLETES even though Safari cannot reload the blocker
///     in the simulator (and on a device before the user enables the
///     extension). Settings persist when the rules file is written; only
///     the "is it live" claim depends on Safari. This was a real bug.
///  2. With the blocker not enforcing, the app says so in red rather
///     than claiming protection — fail-visible, never optimistic.
///  3. The Family screen offers Join, no entitlement-token field and no
///     steering to an external purchase (App Store 3.1.1 posture; the
///     subscription is sold in the app).
final class SmokeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testSmokeFlow() {
        let app = XCUIApplication()
        app.launch()

        walkOnboardingIfPresent(app)

        // The tab bar is showing — on a fresh install this proves the
        // onboarding settings persisted despite Safari refusing to
        // reload rules for a blocker that isn't enabled.
        let filters = tab(app, "Filters")
        XCTAssertTrue(
            filters.waitForExistence(timeout: 10),
            "home screen never appeared — onboarding settings failed to persist")

        // Fail-visible: the blocker cannot enforce in the simulator, so
        // the app must say INACTIVE and must not claim protection.
        // Matched by identifier, not wording, on any element type.
        let inactive = app.descendants(matching: .any)["status.inactive"]
        XCTAssertTrue(
            inactive.waitForExistence(timeout: 5),
            "status must be red when the blocker is not enforcing")
        XCTAssertFalse(app.descendants(matching: .any)["status.active"].exists)

        // SafeSearch is permanently disclosed as unavailable on iOS.
        // The row merges its label, detail and status word into one
        // element, so match on a substring rather than the exact value.
        XCTAssertTrue(
            app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS[c] %@", "not available on iOS")
            ).firstMatch.exists,
            "the iOS SafeSearch limitation must be stated on the home screen")

        // Family screen: Join, no token field, no external purchase.
        tab(app, "Family").tap()
        XCTAssertTrue(app.buttons["Join"].waitForExistence(timeout: 5))
        XCTAssertFalse(
            app.textFields["sitr-ent-v1.… (paste your token)"].exists,
            "iOS must not offer an entitlement-token field")
        XCTAssertFalse(
            app.staticTexts.containing(
                NSPredicate(format: "label CONTAINS[c] 'sitrshield.com/family'")
            ).element.exists,
            "iOS must not steer to an external purchase")
    }

    /// QA note I-NO-03: the element tree shows an unlabeled switch beside
    /// each labelled toggle. The audit says whether any element lacks a
    /// description VoiceOver could read; the dump records the switches.
    @available(iOS 17.0, *)
    func testTogglesHaveDescriptions() throws {
        let app = XCUIApplication()
        app.launch()
        walkOnboardingIfPresent(app)
        let filters = tab(app, "Filters")
        XCTAssertTrue(filters.waitForExistence(timeout: 10))
        filters.tap()
        XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 5))
        for s in app.switches.allElementsBoundByIndex {
            print("switch label=\"\(s.label)\" value=\(String(describing: s.value)) frame=\(s.frame)")
        }
        try app.performAccessibilityAudit(for: [.sufficientElementDescription])
        tab(app, "Home").tap()
        let dns = app.descendants(matching: .any)["home.dnsFilter"]
        XCTAssertTrue(dns.waitForExistence(timeout: 5))
        dns.tap()
        XCTAssertTrue(app.descendants(matching: .any)["dnsfilter.status"].waitForExistence(timeout: 5))
        print("DNS screen switches: \(app.switches.count)")
        try app.performAccessibilityAudit(for: [.sufficientElementDescription])
    }

    /// A tab item. On iPhone it sits in a TabBar; on iPadOS the tab bar
    /// floats at the top and its items are plain buttons. No other button
    /// in the app is labelled exactly Home, Filters or Family.
    private func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func walkOnboardingIfPresent(_ app: XCUIApplication) {
        guard app.buttons["Continue"].waitForExistence(timeout: 10) else { return }
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.buttons["Continue"].waitForExistence(timeout: 5))
        app.buttons["Continue"].tap()
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5))
        finish.tap()
    }
}
