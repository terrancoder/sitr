/// The household key in use (device-only) and its iCloud copy (a separate
/// synchronizable item with the household id): who reads and writes which,
/// the restored-device adoption, and the upgrade from the single-slot
/// layout. Uses the simulator's real Keychain. A simulator with no iCloud
/// account keeps synchronizable items locally: these tests prove the rules,
/// not syncing between devices. No network (stub transport, dead ports).
import SitrCore
import XCTest

@testable import Sitr

@MainActor
final class KeySplitTests: XCTestCase {
    private var snapshot: DeviceSnapshot!
    private let slot = "sitr-household-root-secret"

    override func setUp() async throws {
        snapshot = DeviceSnapshot()
        _ = DeviceSnapshot.cleanDevice()
        deleteRaw(synced: true)
        rawDelete(baseAccount, synced: false)
        rawDelete(baseAccount, synced: true)
        rawDelete(baseCopyAccount, synced: true)
    }

    override func tearDown() async throws {
        snapshot.restore()  // the old synchronizable items included
    }

    // MARK: raw items of the old single slot

    private func addRaw(_ data: Data, synced: Bool) { rawAdd(slot, data, synced: synced) }
    private func loadRaw(synced: Bool) -> Data? { rawLoad(slot, synced: synced) }
    private func deleteRaw(synced: Bool) { rawDelete(slot, synced: synced) }

    private func inHousehold(_ yes: Bool, role: String = "guardian") {
        var s = SettingsStore.load()
        s.household = yes ? Household.emptyState(deviceId: s.deviceId, now: 1) : nil
        s.role = yes ? role : nil
        s.syncStatus = .neverSynced
        SettingsStore.persist(s)
    }

    private var upgraded: Bool { Storage.defaults.bool(forKey: "householdKeyLayout") }
    private func notUpgraded() { Storage.defaults.removeObject(forKey: "householdKeyLayout") }

    // MARK: rules

    func testTheCopyEncodingIsVersionedAndChecked() {
        let key = SyncCrypto.generateRootSecret()
        let data = Storage.encodeCopy(key)!
        XCTAssertEqual(data.count, 65)
        XCTAssertEqual(data.first, 1)
        XCTAssertEqual(Storage.decodeCopy(data)?.key, key)
        XCTAssertEqual(Storage.decodeCopy(data)?.householdId, Family.householdId(key))
        var otherVersion = data
        otherVersion[0] = 2
        XCTAssertNil(Storage.decodeCopy(otherVersion))
        var wrongId = data
        wrongId[64] = wrongId[64] == UInt8(ascii: "0") ? UInt8(ascii: "1") : UInt8(ascii: "0")
        XCTAssertNil(Storage.decodeCopy(wrongId), "an id the key does not derive")
        XCTAssertNil(Storage.decodeCopy(data.dropLast()))
    }

    func testLeaveRemovesTheKeyInUseAndKeepsTheCopy() async {
        let key = SyncCrypto.generateRootSecret()
        let model = AppModel()
        await model.joinHousehold(secret: key, asChild: false)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertNil(loadRaw(synced: true), "the key in use is never synchronizable")
        XCTAssertEqual(Storage.loadICloudCopy()?.key, key, "joined with the switch on: copy written")
        XCTAssertEqual(Storage.storedHouseholdId, Family.householdId(key))
        await model.leaveHousehold(asJoinPlaceholder: true)
        XCTAssertNil(Storage.loadRootSecret())
        XCTAssertNil(Storage.storedHouseholdId)
        XCTAssertEqual(Storage.loadICloudCopy()?.key, key, "kept for the user's other devices")
        XCTAssertTrue(model.iCloudKeyFound)
        XCTAssertFalse(SyncScheduler.stillInHousehold(key))

        // With the switch off: no copy is written, leaving leaves nothing.
        Storage.deleteICloudCopy()
        await model.setKeychainInICloud(false)
        await model.joinHousehold(secret: key, asChild: false)
        XCTAssertNil(Storage.loadICloudCopy())
        await model.leaveHousehold(asJoinPlaceholder: true)
        XCTAssertNil(Storage.loadRootSecret())
        XCTAssertNil(Storage.loadICloudCopy())
        XCTAssertFalse(model.iCloudKeyFound)
    }

    func testTheCopyNeverChangesTheKeyInUse() async {
        let key = SyncCrypto.generateRootSecret()
        let other = SyncCrypto.generateRootSecret()
        XCTAssertTrue(Storage.saveRootSecret(key))
        inHousehold(true)
        // Another device created or joined another household: copy replaced.
        Storage.saveICloudCopy(other)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        Storage.deleteICloudCopy()
        XCTAssertEqual(Storage.loadRootSecret(), key)
        // Switch on in a household: writes the copy. Off: deletes only the copy.
        Storage.setKeychainInICloud(true)
        XCTAssertEqual(Storage.loadICloudCopy()?.key, key)
        Storage.setKeychainInICloud(false)
        XCTAssertNil(Storage.loadICloudCopy())
        XCTAssertEqual(Storage.loadRootSecret(), key, "the key in use stays")
        // Out of a household (a pending creation's key): on writes nothing.
        inHousehold(false)
        Storage.setKeychainInICloud(true)
        XCTAssertNil(Storage.loadICloudCopy())
        // "Remove from iCloud Keychain" removes the copy only.
        Storage.saveICloudCopy(other)
        let model = AppModel()
        await model.refreshFamily()
        XCTAssertTrue(model.iCloudKeyFound)
        await model.removeICloudKey()
        XCTAssertNil(Storage.loadICloudCopy())
        XCTAssertFalse(model.iCloudKeyFound)
        XCTAssertEqual(Storage.loadRootSecret(), key)
    }

    /// A restored phone: in a household by its settings (and the household
    /// id from the backup), no key in use. It takes the copy only if it is
    /// that household's.
    func testARestoredDeviceAdoptsOnlyItsOwnHouseholdsCopy() async {
        let key = SyncCrypto.generateRootSecret()
        let other = SyncCrypto.generateRootSecret()
        XCTAssertTrue(Storage.saveRootSecret(key))
        inHousehold(true)
        let id = Storage.storedHouseholdId
        Storage.forgetRootSecret()
        Storage.defaults.set(id, forKey: "householdId")  // what the backup brought back

        Storage.saveICloudCopy(other)  // another household's copy
        let model = AppModel()
        await model.runSync()
        XCTAssertNil(Storage.loadRootSecret(), "nothing adopted")
        XCTAssertEqual(
            model.settings.syncStatus.error,
            "this device has no household key — leave the household and join again with a pairing code")
        XCTAssertEqual(Storage.loadICloudCopy()?.key, other, "the copy is left alone")

        Storage.saveICloudCopy(key)  // this household's copy
        await model.runSync()
        XCTAssertEqual(Storage.loadRootSecret(), key, "adopted")
        XCTAssertNil(loadRaw(synced: true))
        XCTAssertNotEqual(
            model.settings.syncStatus.error,
            "this device has no household key — leave the household and join again with a pairing code")
    }

    /// Upgrade, switch on: the old synchronizable slot becomes the
    /// device-only key in use, then the copy; the old item stays for devices
    /// still on an older build.
    func testUpgradeFromASynchronizableSlot() {
        let key = SyncCrypto.generateRootSecret()
        addRaw(key, synced: true)
        inHousehold(true)
        Storage.defaults.removeObject(forKey: "householdId")
        notUpgraded()
        Storage.upgradeKeyLayout()
        XCTAssertTrue(upgraded)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertEqual(loadRaw(synced: false), key, "device-only")
        XCTAssertEqual(loadRaw(synced: true), key, "the old synchronizable item is not removed")
        XCTAssertEqual(Storage.loadICloudCopy()?.key, key)
        XCTAssertEqual(Storage.storedHouseholdId, Family.householdId(key))
        // Once only: a later launch changes nothing, the copy included.
        let other = SyncCrypto.generateRootSecret()
        Storage.saveICloudCopy(other)
        Storage.upgradeKeyLayout()
        XCTAssertEqual(Storage.loadICloudCopy()?.key, other)
        XCTAssertEqual(Storage.loadRootSecret(), key)
    }

    /// Upgrade out of a household: no key in use is made from the old item
    /// and no copy is written (only a device in the household writes one);
    /// the old item stays.
    func testUpgradeOutsideAHouseholdWritesNoCopy() async {
        let key = SyncCrypto.generateRootSecret()
        addRaw(key, synced: true)
        inHousehold(false)
        notUpgraded()
        Storage.upgradeKeyLayout()
        XCTAssertTrue(upgraded)
        XCTAssertNil(Storage.loadRootSecret())
        XCTAssertEqual(loadRaw(synced: true), key)
        XCTAssertNil(rawLoad("sitr-household-key-icloud", synced: true))
    }

    /// A pending creation's key: kept as the key in use, but no copy of a
    /// household that does not exist yet.
    func testUpgradeWithAPendingCreationWritesNoCopy() {
        let key = SyncCrypto.generateRootSecret()
        addRaw(key, synced: true)
        inHousehold(false)
        Family.createPending = true
        notUpgraded()
        Storage.upgradeKeyLayout()
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertNil(rawLoad("sitr-household-key-icloud", synced: true))
    }

    /// A device that upgrades later finds a newer copy (another device's new
    /// household, or its base): not overwritten with the stale old values.
    func testUpgradeDoesNotOverwriteANewerCopy() {
        let key = SyncCrypto.generateRootSecret()
        let newer = SyncCrypto.generateRootSecret()
        let oldBase = SyncCrypto.generateRootSecret()
        let newerBase = SyncCrypto.generateRootSecret()
        addRaw(key, synced: true)
        rawAdd(baseAccount, oldBase, synced: true)
        Storage.saveICloudCopy(newer)
        rawAdd(baseCopyAccount, newerBase, synced: true)
        inHousehold(true)
        notUpgraded()
        Storage.upgradeKeyLayout()
        XCTAssertTrue(upgraded)
        XCTAssertEqual(Storage.loadRootSecret(), key, "still this device's key in use")
        XCTAssertEqual(Storage.loadICloudCopy()?.key, newer, "not overwritten")
        XCTAssertEqual(rawLoad(baseAccount, synced: false), oldBase, "the base in use")
        XCTAssertEqual(rawLoad(baseCopyAccount, synced: true), newerBase, "not overwritten")
    }

    /// Before the first unlock (simulated: the probe says locked): nothing
    /// changes and the upgrade is not marked done.
    func testUpgradeWithTheKeychainLockedChangesNothing() {
        let key = SyncCrypto.generateRootSecret()
        addRaw(key, synced: true)
        inHousehold(true)
        notUpgraded()
        Storage.probeStatusForTests = errSecInteractionNotAllowed
        Storage.upgradeKeyLayout()
        XCTAssertFalse(upgraded)
        XCTAssertNil(Storage.loadRootSecret())
        XCTAssertNil(rawLoad("sitr-household-key-icloud", synced: true))
        Storage.probeStatusForTests = nil
        Storage.upgradeKeyLayout()  // later: unlocked
        XCTAssertTrue(upgraded)
        XCTAssertEqual(Storage.loadRootSecret(), key)
    }

    /// The probe itself on a readable Keychain (it writes its item if new).
    func testTheKeychainProbeSaysReadable() {
        rawDelete("sitr-keychain-probe", synced: false)
        XCTAssertTrue(Storage.keychainReadable())
        XCTAssertTrue(Storage.keychainReadable())
    }

    /// Locked: runSync does not tell the user to leave the household.
    func testRunSyncSaysNothingWhileLocked() async {
        inHousehold(true)
        Storage.probeStatusForTests = errSecInteractionNotAllowed
        let model = AppModel()
        await model.runSync()
        XCTAssertNotEqual(
            model.settings.syncStatus.error,
            "this device has no household key — leave the household and join again with a pairing code")
    }

    /// A failed save leaves the upgrade to be tried again, and nothing lost.
    func testUpgradeAfterAFailedSaveIsTriedAgain() {
        let key = SyncCrypto.generateRootSecret()
        addRaw(key, synced: true)
        inHousehold(true)
        notUpgraded()
        Storage.failingSaves = [slot]
        Storage.upgradeKeyLayout()
        XCTAssertFalse(upgraded)
        XCTAssertNil(Storage.loadRootSecret())
        XCTAssertEqual(loadRaw(synced: true), key)
        Storage.failingSaves = []
        Storage.upgradeKeyLayout()
        XCTAssertTrue(upgraded)
        XCTAssertEqual(Storage.loadRootSecret(), key)
    }

    /// A phone restored from an older build's backup: in a household by its
    /// settings, no key anywhere yet. The upgrade waits; when the old item
    /// syncs in later, it is adopted and the household id recorded.
    func testARestoreAdoptsTheOldItemThatArrivesLate() async {
        inHousehold(true)
        Storage.defaults.removeObject(forKey: "householdId")
        notUpgraded()
        let model = AppModel()
        await model.runSync()
        XCTAssertFalse(upgraded, "nothing found: tried again later")
        XCTAssertNil(Storage.loadRootSecret())
        let key = SyncCrypto.generateRootSecret()
        addRaw(key, synced: true)  // iCloud Keychain delivers it
        await model.runSync()
        XCTAssertTrue(upgraded)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertEqual(Storage.storedHouseholdId, Family.householdId(key))
        XCTAssertNotEqual(
            model.settings.syncStatus.error,
            "this device has no household key — leave the household and join again with a pairing code")
    }

    /// Switching off (and "Remove from iCloud Keychain", for the key) also
    /// removes the old synchronizable items, so the caption is true; never
    /// while the old key item may still be this device's only key.
    func testSwitchOffAndRemoveDeleteTheOldItems() async {
        let key = SyncCrypto.generateRootSecret()
        inHousehold(true)
        XCTAssertTrue(Storage.saveRootSecret(key))
        _ = Storage.claimBase()
        addRaw(key, synced: true)
        rawAdd(baseAccount, SyncCrypto.generateRootSecret(), synced: true)
        Storage.setKeychainInICloud(false)
        XCTAssertNil(loadRaw(synced: true))
        XCTAssertNil(rawLoad(baseAccount, synced: true))
        XCTAssertEqual(Storage.loadRootSecret(), key)

        Storage.setKeychainInICloud(true)
        inHousehold(false)
        addRaw(key, synced: true)
        Storage.saveICloudCopy(key)
        let model = AppModel()
        await model.removeICloudKey()
        XCTAssertNil(loadRaw(synced: true), "Remove takes the old item too")
        XCTAssertNil(Storage.loadICloudCopy())

        // In a household with no key in use found yet: the old item may be it.
        Storage.forgetRootSecret()
        inHousehold(true)
        addRaw(key, synced: true)
        Storage.failingSaves = [slot]  // the upgrade cannot take it yet
        notUpgraded()
        Storage.setKeychainInICloud(false)
        XCTAssertEqual(loadRaw(synced: true), key, "not removed")
    }

    /// Out of a household, a kept key that is only the old synchronizable
    /// item (upgraded outside a household: no copy) still makes switching
    /// off ask "Remove the kept key?"; switching off removes it.
    func testAKeptOldItemAlsoAsksBeforeSwitchingOff() async {
        let model = AppModel()
        XCTAssertFalse(model.keptKeyExists())
        addRaw(SyncCrypto.generateRootSecret(), synced: true)
        XCTAssertFalse(model.iCloudCopyExists())
        XCTAssertTrue(model.keptKeyExists())
        await model.setKeychainInICloud(false)
        XCTAssertNil(loadRaw(synced: true))
        XCTAssertFalse(model.keptKeyExists())
    }

    /// After the upgrade, switching off removes the old base even on a
    /// device that has no base in use (the caption stays true).
    func testSwitchOffRemovesTheOldBaseOnceUpgraded() {
        rawAdd(baseAccount, SyncCrypto.generateRootSecret(), synced: true)
        Storage.setKeychainInICloud(false)
        XCTAssertNil(rawLoad(baseAccount, synced: true))
    }

    /// A child device writes no key copy: not when joining, not when the
    /// switch is turned on, not at the upgrade. The base copy is unaffected.
    func testAChildDeviceWritesNoKeyCopy() async {
        let key = SyncCrypto.generateRootSecret()
        let model = AppModel()
        await model.joinHousehold(secret: key, asChild: true)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertNil(rawLoad("sitr-household-key-icloud", synced: true))
        XCTAssertFalse(model.keepsRejoinableCopy(), "the leave text names no kept key")
        Storage.setKeychainInICloud(true)
        XCTAssertNil(rawLoad("sitr-household-key-icloud", synced: true))
        rawAdd(baseAccount, SyncCrypto.generateRootSecret(), synced: false)
        Storage.setKeychainInICloud(true)
        XCTAssertNotNil(rawLoad(baseCopyAccount, synced: true), "the base copy still")

        Storage.forgetRootSecret()
        addRaw(key, synced: true)
        inHousehold(true, role: "child")
        notUpgraded()
        Storage.upgradeKeyLayout()
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertNil(rawLoad("sitr-household-key-icloud", synced: true))

        // A guardian device: the copy, and the leave text names it.
        await model.leaveHousehold()
        await model.joinHousehold(secret: key, asChild: false)
        XCTAssertEqual(Storage.loadICloudCopy()?.key, key)
        XCTAssertTrue(model.keepsRejoinableCopy())
    }

    /// Upgrade, switch off: the slot was already device-only; it stays the
    /// key in use, no copy is written, the household id is recorded.
    func testUpgradeFromADeviceOnlySlot() {
        let key = SyncCrypto.generateRootSecret()
        addRaw(key, synced: false)
        inHousehold(true)
        Storage.defaults.set(false, forKey: "keychainInICloud")
        Storage.defaults.removeObject(forKey: "householdId")
        Storage.defaults.removeObject(forKey: "householdKeyLayout")
        Storage.upgradeKeyLayout()
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertNil(Storage.loadICloudCopy())
        XCTAssertEqual(Storage.storedHouseholdId, Family.householdId(key))
    }

    /// Off: no copy is read. No offer, no adoption on restore.
    func testASwitchedOffDeviceReadsNoCopy() async {
        let key = SyncCrypto.generateRootSecret()
        Storage.saveICloudCopy(key)
        Storage.defaults.set(false, forKey: "keychainInICloud")
        let model = AppModel()
        await model.refreshFamily()
        XCTAssertFalse(model.iCloudKeyFound, "no offer, so no \"Start a new household?\" either")
        await model.joinFromICloudKey(asChild: false)
        XCTAssertNil(SettingsStore.load().household)
        // Restored and in that very household: still nothing adopted.
        XCTAssertTrue(Storage.saveRootSecret(key))
        inHousehold(true)
        let id = Storage.storedHouseholdId
        Storage.forgetRootSecret()
        Storage.defaults.set(id, forKey: "householdId")
        XCTAssertNil(Storage.adoptICloudCopy())
        XCTAssertEqual(rawLoad("sitr-household-key-icloud", synced: true).flatMap(Storage.decodeCopy)?.key, key)
    }

    // MARK: claim base

    private let h1 = "0123456789abcdef0123456789abcdef"

    /// The device-only base always wins over any synchronizable value.
    func testTheBaseInUseWinsOverAnySynchronizableValue() {
        let inUse = SyncCrypto.generateRootSecret()
        rawAdd(baseAccount, inUse, synced: false)
        rawAdd(baseCopyAccount, SyncCrypto.generateRootSecret(), synced: true)
        rawAdd(baseAccount, SyncCrypto.generateRootSecret(), synced: true)  // an old synced slot
        XCTAssertEqual(Storage.claimBase(), inUse)
    }

    /// Another device turns the switch off (the base copy goes): this
    /// device keeps its base in use and derives the same secret; a new device
    /// with no base makes its own (and would get bound-to-other-device).
    func testSwitchOffElsewhereLeavesTheBaseInUse() {
        let first = Storage.claimBase()!
        XCTAssertEqual(rawLoad(baseCopyAccount, synced: true), first, "made with the switch on: copy written")
        XCTAssertEqual(rawLoad(baseAccount, synced: false), first, "device-only")
        let secret = ClaimSecret.derive(base: first, householdId: h1)
        Storage.setKeychainInICloud(false)  // the deletion that reaches every device
        XCTAssertNil(rawLoad(baseCopyAccount, synced: true))
        Storage.defaults.set(true, forKey: "keychainInICloud")  // this device's switch is still on
        XCTAssertEqual(ClaimSecret.derive(base: Storage.claimBase()!, householdId: h1), secret)
        rawDelete(baseAccount, synced: false)  // a brand-new device
        XCTAssertNotEqual(ClaimSecret.derive(base: Storage.claimBase()!, householdId: h1), secret)
    }

    /// No base in use, the switch on, a copy: adopted as the device-only base.
    func testTheBaseCopyMustBe32Bytes() {
        rawAdd(baseCopyAccount, Data(repeating: 7, count: 31), synced: true)
        let base = Storage.claimBase()
        XCTAssertEqual(base?.count, 32)
        XCTAssertNotEqual(base, Data(repeating: 7, count: 31))
    }

    func testANewDeviceAdoptsTheBaseCopy() {
        let copy = SyncCrypto.generateRootSecret()
        rawAdd(baseCopyAccount, copy, synced: true)
        XCTAssertEqual(Storage.claimBase(), copy)
        XCTAssertEqual(rawLoad(baseAccount, synced: false), copy)
        // Switch on later on a device with its own base: its base becomes the copy.
        let own = SyncCrypto.generateRootSecret()
        rawAdd(baseAccount, own, synced: false)
        Storage.setKeychainInICloud(true)
        XCTAssertEqual(rawLoad(baseCopyAccount, synced: true), own)
    }

    /// Switch off: the copy is neither read nor written.
    func testASwitchedOffDeviceIgnoresTheBaseCopy() {
        let copy = SyncCrypto.generateRootSecret()
        rawAdd(baseCopyAccount, copy, synced: true)
        Storage.defaults.set(false, forKey: "keychainInICloud")
        let base = Storage.claimBase()
        XCTAssertNotNil(base)
        XCTAssertNotEqual(base, copy)
        XCTAssertEqual(rawLoad(baseCopyAccount, synced: true), copy, "not replaced")
    }

    /// Upgrade of the one synchronizable base item: device-only first, then
    /// the copy; the old item stays for devices on an older build.
    func testBaseUpgradeFromASynchronizableItem() {
        let old = SyncCrypto.generateRootSecret()
        rawAdd(baseAccount, old, synced: true)
        notUpgraded()
        Storage.upgradeKeyLayout()
        XCTAssertEqual(rawLoad(baseAccount, synced: false), old)
        XCTAssertEqual(rawLoad(baseCopyAccount, synced: true), old)
        XCTAssertEqual(rawLoad(baseAccount, synced: true), old)
        XCTAssertEqual(Storage.claimBase(), old)
    }

    /// Upgrade, switch off: a device-only base stays; nothing goes to iCloud.
    func testBaseUpgradeFromADeviceOnlyItem() {
        let old = SyncCrypto.generateRootSecret()
        rawAdd(baseAccount, old, synced: false)
        Storage.defaults.set(false, forKey: "keychainInICloud")
        Storage.defaults.removeObject(forKey: "householdKeyLayout")
        Storage.upgradeKeyLayout()
        XCTAssertEqual(Storage.claimBase(), old)
        XCTAssertNil(rawLoad(baseCopyAccount, synced: true))
    }

    /// Upgrade, switch off, out of a household, the old synchronizable key
    /// slot present: nothing in iCloud is removed, nothing is kept in use.
    func testUpgradeWithTheSwitchOffTouchesNothingInICloud() {
        let key = SyncCrypto.generateRootSecret()
        addRaw(key, synced: true)
        inHousehold(false)
        Storage.defaults.set(false, forKey: "keychainInICloud")
        Storage.defaults.removeObject(forKey: "householdKeyLayout")
        Storage.upgradeKeyLayout()
        XCTAssertNil(Storage.loadRootSecret())
        XCTAssertEqual(loadRaw(synced: true), key, "left in iCloud")
        XCTAssertNil(rawLoad("sitr-household-key-icloud", synced: true))
    }
}
