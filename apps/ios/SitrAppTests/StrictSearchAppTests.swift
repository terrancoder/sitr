/// Strict Search in the app (Android: Filters → Search results): a
/// device-local setting, off by default; on, Safari blocks the result-image
/// hosts of strict-search-hosts.json in the static layer, before the allow
/// entries, so an allow opens one again. Puts the device's settings back.
import CryptoKit
import SitrCore
import XCTest

@testable import Sitr

@MainActor
final class StrictSearchAppTests: XCTestCase {
    func testTheBundledHostMapLoads() throws {
        let hosts = try XCTUnwrap(BlockerController.strictSearchHosts, "strict-search-hosts.json is bundled and verifies")
        XCTAssertTrue(hosts.hosts.contains("imgs.search.brave.com"))
        XCTAssertTrue(hosts.enginesWithoutSafeMode.contains("Brave Search"))
    }

    func testSafariRulesFollowTheSwitchBeforeTheAllows() throws {
        var off = AppSettings()
        off.userAllow = ["imgs.search.brave.com"]
        var on = off
        on.strictSearch = true
        XCTAssertEqual(
            BlockerController.enabledFragments(disabledCategories: [], mediaOff: [], optionalOn: [], strictSearch: true),
            ["adult", "gambling", "dating", "strict-search"])
        XCTAssertNotEqual(BlockerController.ruleInputsKey(on), BlockerController.ruleInputsKey(off))
        let offSum = try BlockerController.expectedChecksum(off).get()
        let onSum = try BlockerController.expectedChecksum(on).get()
        XCTAssertNotEqual(onSum, offSum)

        let hosts = try XCTUnwrap(BlockerController.strictSearchHosts).hosts.sorted()
        let last = try BlockerController.loadFragments(categories: ["adult", "gambling", "dating"]).get()
        let rules = try SafariRules.build(
            staticRules: SafariRules.perDomain(hosts, action: .block), userBlock: [], userAllow: on.userAllow,
            householdBlock: [], householdAllow: [], alwaysBlock: last
        ).get()
        let expected = SHA256.hash(data: SafariRules.serialize(rules)).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(onSum, expected)
    }

    func testTheSettingIsDeviceLocalAndOffByDefault() async {
        XCTAssertFalse(AppSettings().strictSearch)
        let original = SettingsStore.load()
        defer { SettingsStore.persist(original) }
        let model = AppModel()
        await model.setStrictSearch(true)
        XCTAssertTrue(model.settings.strictSearch)
        XCTAssertTrue(SettingsStore.load().strictSearch)
        XCTAssertTrue(TunnelSettings(defaults: Storage.defaults).strictSearch, "the DNS filter reads the same key")
        await model.setStrictSearch(false)
        XCTAssertFalse(SettingsStore.load().strictSearch)
    }
}
