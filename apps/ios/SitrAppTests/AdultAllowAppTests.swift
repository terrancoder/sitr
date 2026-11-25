/// No allow entry for an adult-, gambling- or dating-listed name: the add
/// screens refuse it, and the Screen Time filter never passes an
/// adult-listed one to Apple's filter. Uses the lists bundled in the app. Needs no server; puts the device's lists back.
import CryptoKit
import SitrCore
import XCTest

@testable import Sitr

@MainActor
final class AdultAllowAppTests: XCTestCase {
    func testTheBundledListLoadsAndWalksParents() {
        XCTAssertNotNil(AdultList.set, "adult.domains is bundled in the app and verifies")
        XCTAssertTrue(AdultList.covers("pornhub.com"))
        XCTAssertTrue(AdultList.covers("www.pornhub.com"), "a listed parent covers its subdomains")
        XCTAssertTrue(AdultList.covers("403.hqhost.net"))
        XCTAssertFalse(AdultList.covers("hqhost.net"), "the parent of a listed subdomain is not listed")
        XCTAssertFalse(AdultList.covers("bet365.com"), "gambling is not the adult list")
        XCTAssertTrue(AdultList.alwaysBlocked("www.pornhub.com"))
        XCTAssertTrue(AdultList.alwaysBlocked("bet365.com"), "gambling.domains is bundled in the app and verifies")
        XCTAssertTrue(AdultList.alwaysBlocked("www.tinder.com"), "dating.domains is bundled in the app and verifies")
        XCTAssertFalse(AdultList.alwaysBlocked("hqhost.net"))
    }

    func testAddingAnAdultAllowIsRefusedWithTheSentence() async {
        let model = AppModel()
        let original = SettingsStore.load()
        defer { SettingsStore.persist(original) }

        XCTAssertEqual(
            model.allowRefusal("www.pornhub.com"),
            "This site is on the adult, gambling or dating list and cannot be allowed. If it is listed by mistake, report it.")
        XCTAssertNil(model.allowRefusal("hqhost.net"))
        XCTAssertEqual(model.allowRefusal("bet365.com"), AdultList.refusal)
        XCTAssertEqual(model.allowRefusal("m.tinder.com"), AdultList.refusal)

        await model.addDeviceDomain(allow: true, domain: "pornhub.com")
        XCTAssertEqual(model.lastError, AdultList.refusal)
        XCTAssertFalse(model.settings.userAllow.contains("pornhub.com"))

        model.lastError = nil
        await model.addHouseholdDomain(allow: true, domain: "m.pornhub.com")
        XCTAssertEqual(model.lastError, AdultList.refusal, "the household list refuses it too")

        model.lastError = nil
        await model.addDeviceDomain(allow: true, domain: "bet365.com")
        XCTAssertEqual(model.lastError, AdultList.refusal, "a gambling allow is refused")
        XCTAssertFalse(model.settings.userAllow.contains("bet365.com"))
        model.lastError = nil
        await model.addHouseholdDomain(allow: true, domain: "tinder.com")
        XCTAssertEqual(model.lastError, AdultList.refusal, "a dating allow is refused in the household list")

        // Blocking a listed name, and allowing anything else, still work.
        model.lastError = nil
        await model.addDeviceDomain(allow: false, domain: "pornhub.com")
        await model.addDeviceDomain(allow: false, domain: "bet365.com")
        await model.addDeviceDomain(allow: true, domain: "hqhost.net")
        XCTAssertNil(model.lastError)
        XCTAssertTrue(model.settings.userBlock.contains("pornhub.com"))
        XCTAssertTrue(model.settings.userBlock.contains("bet365.com"))
        XCTAssertTrue(model.settings.userAllow.contains("hqhost.net"))
    }

    /// iOS: the Safari blocker always enables gambling and dating, whatever
    /// the device or household switches say, and builds the same rules.
    func testSafariIgnoresTheGamblingAndDatingSwitches() throws {
        let both = ["sitr_gambling", "sitr_dating"]
        XCTAssertEqual(
            BlockerController.enabledFragments(disabledCategories: both, mediaOff: [], optionalOn: []),
            ["adult", "gambling", "dating"])
        var off = AppSettings()
        off.disabledCategories = both
        var household = Household.emptyState(deviceId: "d", now: 1)
        household.disabledCategories = both
        off.household = household
        var on = AppSettings()
        on.household = Household.emptyState(deviceId: "d", now: 1)
        let offSum = try BlockerController.expectedChecksum(off).get()
        XCTAssertEqual(offSum, try BlockerController.expectedChecksum(on).get())
    }

    /// iOS: the app puts the gambling and dating rules after every allow
    /// entry, with the adult rules, so an allow for bet365.com or
    /// tinder.com does not open them in Safari.
    func testSafariPutsGamblingAndDatingAfterTheAllows() throws {
        var s = AppSettings()
        s.userAllow = ["bet365.com"]
        var household = Household.emptyState(deviceId: "d", now: 1)
        household.allowDomains = ["tinder.com"]
        s.household = household
        let last = try BlockerController.loadFragments(categories: ["adult", "gambling", "dating"]).get()
        let rules = try SafariRules.build(
            staticRules: [], userBlock: [], userAllow: s.userAllow, householdBlock: [],
            householdAllow: household.allowDomains, alwaysBlock: last
        ).get()
        let expected = SHA256.hash(data: SafariRules.serialize(rules)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(try BlockerController.expectedChecksum(s).get(), expected)
    }

    func testScreenTimeExceptionsLeaveOutAlwaysBlockedNames() {
        var s = AppSettings()
        s.userAllow = ["pornhub.com", "bet365.com", "hqhost.net"]
        var household = Household.emptyState(deviceId: "d", now: 1)
        household.allowDomains = ["www.pornhub.com", "403.hqhost.net", "example.org"]
        s.household = household
        let except = ScreenTimeController.exceptions(s, isAdult: AdultList.alwaysBlocked)
        XCTAssertEqual(except, ["example.org", "hqhost.net"])
    }
}
