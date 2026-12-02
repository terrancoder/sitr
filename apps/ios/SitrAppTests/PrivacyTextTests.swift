/// About & privacy must agree with the App Privacy label and the privacy
/// manifest, which declare a User ID (the household ID) and Purchase
/// History: the text may not claim that Sitr sends "no identifiers".
import XCTest

@testable import Sitr

final class PrivacyTextTests: XCTestCase {
    func testPrivacyTextMatchesTheLabel() {
        for text in [SettingsAboutView.privacy, SettingsAboutView.privacyWithDnsFilter] {
            XCTAssertFalse(text.contains("no identifiers"), text)
            XCTAssertTrue(text.contains("no device or advertising identifiers"), text)
            XCTAssertTrue(text.contains("kept under a household ID"), text)
            XCTAssertTrue(text.contains("Apple's signed purchase record"), text)
        }
    }
}
