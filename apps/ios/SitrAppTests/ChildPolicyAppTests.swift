/// `policy.child` in the app (docs/sync-protocol.md §`policy.child` on iOS):
/// the child step after each round, the guardian's write-back and its one
/// extra round, the stored copy, and the guardian's edits. A stub sync
/// server in memory (SyncScheduler.transport); no network. Puts the
/// device's state back.
import SitrCore
import XCTest

@testable import Sitr

/// One household blob, as the sync server keeps it. A PUT is refused with
/// `402 lapsed` while `refusePut` is set.
private final class MemoryServer: SyncTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var blob: Data?
    private var etag = 1
    private let entExp: Double
    var refusePut = false
    private(set) var methods: [String] = []

    init(entExp: Double) { self.entExp = entExp }

    func store(_ state: HouseholdState, keys: SyncCrypto.HouseholdKeys) {
        guard case .success(let sealed) = Household.sealState(state, encKey: keys.encKey) else { return }
        lock.lock()
        blob = sealed
        etag += 1
        lock.unlock()
    }

    func state(keys: SyncCrypto.HouseholdKeys) -> HouseholdState? {
        lock.lock()
        defer { lock.unlock() }
        guard let blob, case .success(let s) = Household.openState(blob: blob, encKey: keys.encKey) else { return nil }
        return s
    }

    func takeMethods() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        let m = methods
        methods = []
        return m
    }

    func request(method: String, url: URL, headers: [String: String], body: Data?) async throws -> SyncHTTPResponse {
        lock.lock()
        defer { lock.unlock() }
        methods.append(method)
        let e = String(Int64(entExp))
        if method == "GET" {
            guard let blob else { return SyncHTTPResponse(status: 404, etagHeader: nil, body: Data(), entitlementExpiresHeader: e) }
            return SyncHTTPResponse(status: 200, etagHeader: "\"\(etag)\"", body: blob, entitlementExpiresHeader: e)
        }
        if refusePut {
            return SyncHTTPResponse(status: 402, etagHeader: nil, body: Data("lapsed".utf8), entitlementExpiresHeader: e)
        }
        blob = body
        etag += 1
        return SyncHTTPResponse(status: 200, etagHeader: "\"\(etag)\"", body: Data(), entitlementExpiresHeader: e)
    }
}

@MainActor
final class ChildPolicyAppTests: XCTestCase {
    private var originalSettings: AppSettings!
    private var originalKey: Data?
    private var originalClaimState: ClaimState!
    private var keys: SyncCrypto.HouseholdKeys!
    private var server: MemoryServer!

    override func setUp() async throws {
        originalSettings = SettingsStore.load()
        originalKey = Storage.loadRootSecret()
        originalClaimState = Family.loadState()
        // Never a real server, even if the stub were bypassed.
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrSyncBaseURL")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrClaimBaseURL")
        let secret = SyncCrypto.generateRootSecret()
        XCTAssertTrue(Storage.saveRootSecret(secret))
        guard case .success(let k) = SyncCrypto.deriveKeys(rootSecret: secret) else { return XCTFail("keys") }
        keys = k
        // Far from any renewal window, so no round claims (SyncRoundOrderTests).
        let entExp = Family.nowMs.rounded() + 30 * Entitlement.day
        var claim = ClaimState()
        claim.appliedHousehold = k.householdId
        claim.entExp = entExp
        Family.saveState(claim)
        server = MemoryServer(entExp: entExp)
        SyncScheduler.transport = server
    }

    override func tearDown() async throws {
        SyncScheduler.transport = URLSessionTransport()
        UserDefaults.standard.removeObject(forKey: "SitrSyncBaseURL")
        UserDefaults.standard.removeObject(forKey: "SitrClaimBaseURL")
        Storage.forgetRootSecret()
        if let originalKey { Storage.saveRootSecret(originalKey) }
        SettingsStore.persist(originalSettings)
        Family.saveState(originalClaimState)
    }

    /// This device in a household at `rev` (enrolled, so no enrol write).
    private func household(rev: Int, child: ChildPolicy? = nil) -> HouseholdState {
        var h = Household.emptyState(deviceId: SettingsStore.load().deviceId, now: 1000)
        h.rev = rev
        h.updatedAt = Double(1000 + rev)
        h.child = child
        return h
    }

    private func saveSettings(role: String, household h: HouseholdState, stored: ChildPolicy? = nil) {
        var s = SettingsStore.load()
        s.household = h
        s.role = role
        s.maxSeenRev = h.rev
        s.childPolicy = stored
        s.strictSearch = false
        s.mediaOff = []
        s.optionalOn = []
        SettingsStore.persist(s)
    }

    // (a)
    func testChildCopiesTheThreeFiltersOnceAndNotOnALockOrReelsChange() async throws {
        saveSettings(role: "child", household: household(rev: 1))
        let p1 = ChildPolicy(
            at: 10, strictSearch: true, mediaOff: ["newsite", "reddit"], optionalLists: ["future", "violence"])
        server.store(household(rev: 2, child: p1), keys: keys)
        let model = AppModel()

        await model.runSync()
        XCTAssertEqual(model.settings.syncStatus.state, .ok, model.settings.syncStatus.describe)
        XCTAssertTrue(model.settings.strictSearch)
        XCTAssertEqual(model.settings.mediaOff, ["reddit"], "unknown keys are not applied")
        XCTAssertEqual(model.settings.optionalOn, ["violence"])
        XCTAssertEqual(SettingsStore.load().childPolicy, p1, "unknown keys stay in the stored copy")
        XCTAssertEqual(SettingsStore.load().mediaOff, ["reddit"])
        XCTAssertEqual(server.takeMethods(), ["GET"], "a child device never writes child")

        // Tightened by hand on the child device.
        await model.mutate { $0.mediaOff.insert("x") }

        let p2 = ChildPolicy.lockRequested(p1, on: true, now: 20)
        server.store(household(rev: 3, child: p2), keys: keys)
        await model.runSync()
        XCTAssertEqual(model.settings.mediaOff, ["reddit", "x"], "a lock-only change copies nothing")
        XCTAssertEqual(model.settings.childPolicy, p2)

        let p3 = ChildPolicy.edited(p2, now: 30) { $0.reelsOff = true }
        server.store(household(rev: 4, child: p3), keys: keys)
        await model.runSync()
        XCTAssertEqual(model.settings.mediaOff, ["reddit", "x"], "a Reels-only change copies nothing")
        XCTAssertEqual(SettingsStore.load().childPolicy, p3)

        // A filter change replaces the switches, the hand-tightened one too.
        let p4 = ChildPolicy.edited(p3, now: 40) { $0.strictSearch = false }
        server.store(household(rev: 5, child: p4), keys: keys)
        await model.runSync()
        XCTAssertFalse(model.settings.strictSearch)
        XCTAssertEqual(model.settings.mediaOff, ["reddit"])
        XCTAssertEqual(SettingsStore.load().mediaOff, ["reddit"], "persisted, so the DNS filter reads it")
        XCTAssertEqual(server.takeMethods(), ["GET", "GET", "GET"])
    }

    // (b)
    func testGuardianRestoresADroppedChildWithOneExtraRound() async throws {
        let copy = ChildPolicy(at: 10, strictSearch: true)
        saveSettings(role: "guardian", household: household(rev: 2, child: copy), stored: copy)
        server.store(household(rev: 3), keys: keys)  // an older client dropped it
        let model = AppModel()

        await model.runSync()
        XCTAssertEqual(server.takeMethods(), ["GET", "GET", "PUT"], "one extra round writes it back")
        XCTAssertEqual(server.state(keys: keys)?.child, copy)
        XCTAssertEqual(model.settings.household?.child, copy)
        await model.runSync()
        XCTAssertEqual(server.takeMethods(), ["GET"], "settled: nothing more to write")

        // The background round does the same.
        server.store(household(rev: 9), keys: keys)
        await SyncScheduler.syncAndApply()
        XCTAssertEqual(server.takeMethods(), ["GET", "GET", "PUT"])
        XCTAssertEqual(server.state(keys: keys)?.child, copy)
    }

    // (b)
    func testARefusedWriteBackDoesNotStartAnotherRound() async throws {
        let copy = ChildPolicy(at: 10, mediaOff: ["x"])
        saveSettings(role: "guardian", household: household(rev: 2, child: copy), stored: copy)
        server.store(household(rev: 3), keys: keys)
        server.refusePut = true  // lapsed: read-only
        let model = AppModel()

        await model.runSync()
        XCTAssertEqual(server.takeMethods(), ["GET", "GET", "PUT"], "one write-back round, refused, and no other")
        XCTAssertEqual(model.settings.syncStatus.state, .error)
        XCTAssertEqual(model.settings.household?.child, copy, "kept locally for the next ordinary round")

        // The refused round's result never asks for a round, whatever it holds.
        var current = SettingsStore.load()
        var refused = current
        refused.household = household(rev: 3)
        refused.syncStatus = SyncStatus(state: .error, error: "lapsed")
        XCTAssertFalse(SyncScheduler.merge(into: &current, started: current, synced: refused))
    }

    // (c)
    func testLeavingClearsTheStoredCopy() async throws {
        saveSettings(role: "guardian", household: household(rev: 2), stored: ChildPolicy(at: 5, strictSearch: true))
        server.store(household(rev: 2), keys: keys)
        XCTAssertNotNil(SettingsStore.load().childPolicy)
        let model = AppModel()
        await model.leaveHousehold()
        XCTAssertNil(model.settings.childPolicy)
        XCTAssertNil(SettingsStore.load().childPolicy)
    }

    // (d)
    func testPersistKeepsWhatABackgroundRoundCopied() async throws {
        saveSettings(role: "child", household: household(rev: 2))
        let model = AppModel()
        // A background round meanwhile: new household, copied filters and copy.
        let p = ChildPolicy(at: 10, strictSearch: true, mediaOff: ["reddit"], optionalLists: ["violence"])
        var background = SettingsStore.load()
        background.household = household(rev: 3, child: p)
        background.childPolicy = p
        background.strictSearch = true
        background.mediaOff = ["reddit"]
        background.optionalOn = ["violence"]
        SettingsStore.persist(background)

        await model.mutate { $0.userBlock = ["example.com"] }
        var stored = SettingsStore.load()
        XCTAssertEqual(stored.userBlock, ["example.com"])
        XCTAssertTrue(stored.strictSearch)
        XCTAssertEqual(stored.mediaOff, ["reddit"])
        XCTAssertEqual(stored.optionalOn, ["violence"])
        XCTAssertEqual(stored.childPolicy, p)

        // A change that sets a filter itself still wins over the store.
        background = stored
        background.household = household(rev: 4, child: p)
        background.mediaOff = ["imgur"]
        SettingsStore.persist(background)
        await model.mutate { $0.mediaOff = ["x"] }
        stored = SettingsStore.load()
        XCTAssertEqual(stored.mediaOff, ["x"])
        XCTAssertEqual(stored.household?.rev, 4)
    }

    // (e)
    func testGuardianEditsAreRefusedOnThePlaceholderAndOnAChildDevice() async throws {
        var placeholder = SettingsStore.load()
        placeholder.household = Household.emptyState(deviceId: placeholder.deviceId, now: 0)
        placeholder.role = "guardian"
        placeholder.childPolicy = nil
        SettingsStore.persist(placeholder)
        let model = AppModel()
        await model.setChildFilters { $0.strictSearch = true }
        XCTAssertEqual(model.lastError, HouseholdView.waitingForFirstSync)
        XCTAssertNil(SettingsStore.load().household?.child)
        XCTAssertEqual(server.takeMethods(), [], "no round from a refused edit")

        let h = household(rev: 2)
        saveSettings(role: "child", household: h)
        server.store(h, keys: keys)
        let child = AppModel()
        await child.setChildFilters { $0.strictSearch = true }
        XCTAssertNil(SettingsStore.load().household?.child)
        XCTAssertEqual(SettingsStore.load().household?.rev, 2)
        XCTAssertNil(SettingsStore.load().childPolicy)
        _ = server.takeMethods()

        // A guardian's edit: the household's child and the stored copy, one write.
        saveSettings(role: "guardian", household: h)
        let guardian = AppModel()
        await guardian.requestChildLock(true)
        XCTAssertEqual(guardian.lastError, HouseholdView.needsPinForLock)
        XCTAssertNil(SettingsStore.load().household?.child)
        await guardian.setChildFilters { $0.mediaOff = ["x"] }
        let written = try XCTUnwrap(SettingsStore.load().household?.child)
        XCTAssertEqual(written.mediaOff, ["x"])
        XCTAssertEqual(SettingsStore.load().childPolicy, written)
        XCTAssertEqual(SettingsStore.load().household?.rev, 3)
        XCTAssertEqual(server.state(keys: keys)?.child, written)
        XCTAssertEqual(server.takeMethods(), ["GET", "PUT"])
    }
}
