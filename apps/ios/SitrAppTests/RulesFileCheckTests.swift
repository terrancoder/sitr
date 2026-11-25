/// The status trusts the stored checksum only while the rules file Safari
/// loads still hashes to it (BlockerController.verifyHeldRules). A replaced
/// or missing file clears the claim, so Home cannot stay green over rules
/// the app did not write. Works on a temporary file: the App Group
/// container and the stored checksum are left alone.
import CryptoKit
import SitrCore
import XCTest

@testable import Sitr

final class RulesFileCheckTests: XCTestCase {
    private var file: URL!

    override func setUpWithError() throws {
        file = FileManager.default.temporaryDirectory.appendingPathComponent("blockerList-\(UUID().uuidString).json")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: file)
    }

    /// The bytes `apply` writes for default settings, and their checksum.
    private func realList() throws -> (json: Data, checksum: String) {
        let last = try BlockerController.loadFragments(categories: ["adult", "gambling", "dating"]).get()
        let rules = try SafariRules.build(
            staticRules: [], userBlock: [], userAllow: [], householdBlock: [], householdAllow: [], alwaysBlock: last
        ).get()
        let json = SafariRules.serialize(rules)
        let checksum = SHA256.hash(data: json).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(checksum, try BlockerController.expectedChecksum(AppSettings()).get())
        return (json, checksum)
    }

    /// What the status shows after the check, with the blocker enabled.
    private func statusAfterCheck(held: String?) -> BlockerStatus {
        var s = AppSettings()
        s.appliedRulesChecksum = BlockerController.heldRulesMatch(file: file, held: held) ? held : nil
        return StatusModel.blockerStatus(enabled: true, settings: s)
    }

    func testAfterANormalApplyTheStatusIsEnforced() throws {
        let (json, checksum) = try realList()
        try json.write(to: file, options: .atomic)
        XCTAssertTrue(BlockerController.heldRulesMatch(file: file, held: checksum))
        XCTAssertEqual(statusAfterCheck(held: checksum), .active)
    }

    func testAReplacedFileIsNotEnforced() throws {
        let (_, checksum) = try realList()
        try Data(#"[{"trigger":{"url-filter":"x"},"action":{"type":"block"}}]"#.utf8).write(to: file, options: .atomic)
        XCTAssertFalse(BlockerController.heldRulesMatch(file: file, held: checksum))
        XCTAssertEqual(statusAfterCheck(held: checksum), .stale, "needs the real list rewritten, never green")
    }

    func testAMissingFileIsNotEnforced() throws {
        let (_, checksum) = try realList()
        XCTAssertFalse(BlockerController.heldRulesMatch(file: file, held: checksum))
        XCTAssertFalse(BlockerController.heldRulesMatch(file: nil, held: checksum), "no App Group container")
        XCTAssertEqual(statusAfterCheck(held: checksum), .stale)
    }

    /// A build before the check stored the same value (the hash of the
    /// written bytes): it verifies as it is. Nothing stored (first launch,
    /// or a reload that never took) claims nothing: stale, so it is written.
    func testUpgradeAndFirstLaunch() throws {
        let (json, checksum) = try realList()
        try json.write(to: file, options: .atomic)
        XCTAssertEqual(statusAfterCheck(held: checksum), .active, "an upgrade over the right file stays green")
        XCTAssertTrue(BlockerController.heldRulesMatch(file: file, held: nil))
        XCTAssertEqual(statusAfterCheck(held: nil), .stale)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(statusAfterCheck(held: nil), .stale, "first launch: no file, nothing claimed")
    }

    /// A disabled blocker still shows "off", whatever the file holds.
    func testADisabledBlockerIsUnchanged() throws {
        var s = AppSettings()
        s.appliedRulesChecksum = try realList().checksum
        XCTAssertEqual(StatusModel.blockerStatus(enabled: false, settings: s), .disabled)
    }
}
