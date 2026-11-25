/// "Create household" on the production path, with the claim and sync
/// answers stubbed (SyncScheduler.transport, Debug only): every claim sends
/// the secret derived for the pending household, and the pending key
/// survives a rebind question, Cancel, a relaunch, a lost answer and a 402,
/// so each retry derives the same secret. No network: the stub answers
/// everything and the hosts point at a dead local port. Puts the device's
/// state back.
import SitrCore
import StoreKit
import StoreKitTest
import XCTest

@testable import Sitr

/// The claim service and the sync server, in memory. Claims answer from
/// `claimAnswers` in order (then a token); PUTs from `putAnswers` (then 201,
/// stored). Records each claim's `claim_secret` and `replace`.
final class FakeServers: SyncTransport, @unchecked Sendable {
    private let lock = NSLock()
    var claimAnswers: [(Int, String)] = []
    var putAnswers: [(Int, String)] = []
    /// PUTs that get no answer (a timeout), before putAnswers.
    var lostPuts = 0
    /// Seconds the first claim takes (a slow claim service).
    var firstClaimDelay: Double = 0
    private(set) var putTokens: [String?] = []
    /// Claims that reached this transport (counted before any delay).
    private(set) var claimsArrived = 0
    private(set) var claimSecrets: [String] = []
    private(set) var replaces: [Bool] = []
    private var blobs: [String: Data] = [:]
    let exp = Family.nowMs.rounded() + 30 * Entitlement.day

    static func token(per: Double, exp: Double) -> String {
        let payload = #"{"v":2,"plan":"family","term":"month","per":\#(Int64(per)),"exp":\#(Int64(exp)),"jti":"AAAAAAAAAAAAAAAAAAAAAA"}"#
        return "sitr-ent-v2.\(b64url(Data(payload.utf8))).c2ln"
    }

    func request(method: String, url: URL, headers: [String: String], body: Data?) async throws -> SyncHTTPResponse {
        if url.path.hasSuffix("v1/entitlement/claim") {
            // The answer is the one queued when the claim arrives; a slow one
            // is only delivered later.
            let (delay, response) = lock.withLock { () -> (Double, SyncHTTPResponse) in
                claimsArrived += 1
                defer { firstClaimDelay = 0 }
                return (firstClaimDelay, answer(method: method, url: url, body: body))
            }
            if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
            return response
        }
        let lost = lock.withLock { () -> Bool in
            guard method == "PUT" else { return false }
            putTokens.append(headers["X-Sitr-Entitlement"])
            if lostPuts > 0 {
                lostPuts -= 1
                return true
            }
            return false
        }
        if lost { throw URLError(.timedOut) }
        return lock.withLock { answer(method: method, url: url, body: body) }
    }

    private func answer(method: String, url: URL, body: Data?) -> SyncHTTPResponse {
        func answer(_ status: Int, _ text: String, etag: String? = nil, e: Bool = false) -> SyncHTTPResponse {
            SyncHTTPResponse(
                status: status, etagHeader: etag, body: Data(text.utf8),
                entitlementExpiresHeader: e ? String(Int64(exp)) : nil)
        }
        if url.path.hasSuffix("v1/entitlement/claim") {
            let json = (try? JSONSerialization.jsonObject(with: body ?? Data())) as? [String: Any]
            claimSecrets.append(json?["claim_secret"] as? String ?? "")
            replaces.append(json?["replace"] as? Bool ?? false)
            if !claimAnswers.isEmpty {
                let (status, text) = claimAnswers.removeFirst()
                return answer(status, text)
            }
            return answer(200, #"{"token":"\#(Self.token(per: Family.nowMs - Entitlement.day, exp: exp))"}"#)
        }
        let key = url.path
        if method == "GET" {
            guard let blob = blobs[key] else { return answer(404, "") }
            return SyncHTTPResponse(status: 200, etagHeader: "\"1\"", body: blob, entitlementExpiresHeader: String(Int64(exp)))
        }
        if !putAnswers.isEmpty {
            let (status, text) = putAnswers.removeFirst()
            return answer(status, text)
        }
        blobs[key] = body
        return answer(201, "", etag: "\"1\"", e: true)
    }
}

func b64url(_ d: Data) -> String {
    d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

// Raw Keychain items, for the upgrade and lookup-order tests and the snapshot.
private func rawQuery(_ account: String, synced: Bool) -> [String: Any] {
    [
        kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
        kSecAttrSynchronizable as String: synced,
    ]
}

func rawAdd(_ account: String, _ data: Data, synced: Bool) {
    rawDelete(account, synced: synced)
    var add = rawQuery(account, synced: synced)
    add[kSecValueData as String] = data
    add[kSecAttrAccessible as String] =
        synced ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    XCTAssertEqual(SecItemAdd(add as CFDictionary, nil), errSecSuccess)
}

func rawLoad(_ account: String, synced: Bool) -> Data? {
    var q = rawQuery(account, synced: synced)
    q[kSecReturnData as String] = true
    var out: AnyObject?
    return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
}

func rawDelete(_ account: String, synced: Bool) {
    SecItemDelete(rawQuery(account, synced: synced) as CFDictionary)
}

let baseAccount = "sitr-family-claim-secret"
let baseCopyAccount = "sitr-family-claim-base-icloud"

/// Everything these tests change on the simulator, put back afterwards.
@MainActor
struct DeviceSnapshot {
    let settings = SettingsStore.load()
    let key = Storage.loadRootSecret()
    let copy = rawLoad("sitr-household-key-icloud", synced: true)
    let base = rawLoad(baseAccount, synced: false)
    let baseCopy = rawLoad(baseCopyAccount, synced: true)
    let claim = Family.loadState()
    let pending = Family.createPending
    let on = Storage.keychainInICloud
    let id = Storage.storedHouseholdId
    let layout = Storage.defaults.object(forKey: "householdKeyLayout")
    // The old single-slot items (synchronizable), which a test may add or remove.
    let legacyKey = rawLoad("sitr-household-root-secret", synced: true)
    let legacyBase = rawLoad(baseAccount, synced: true)

    func restore() {
        Storage.failingSaves = []
        Storage.probeStatusForTests = nil
        SyncScheduler.transport = URLSessionTransport()
        UserDefaults.standard.removeObject(forKey: "SitrSyncBaseURL")
        UserDefaults.standard.removeObject(forKey: "SitrClaimBaseURL")
        Storage.forgetRootSecret()
        if let key { Storage.saveRootSecret(key) }
        Storage.defaults.set(id, forKey: "householdId")
        rawDelete("sitr-household-key-icloud", synced: true)
        if let copy { rawAdd("sitr-household-key-icloud", copy, synced: true) }
        for (account, value, synced) in [
            (baseAccount, base, false), (baseCopyAccount, baseCopy, true),
            ("sitr-household-root-secret", legacyKey, true), (baseAccount, legacyBase, true),
        ] {
            rawDelete(account, synced: synced)
            if let value { rawAdd(account, value, synced: synced) }
        }
        SettingsStore.persist(settings)
        Family.saveState(claim)
        Family.createPending = pending
        // Not setKeychainInICloud: that writes or deletes the copy.
        Storage.defaults.set(on, forKey: "keychainInICloud")
        Storage.defaults.set(layout, forKey: "householdKeyLayout")
    }

    /// Dead ports for anything that is not stubbed, a stub, no household,
    /// no key in use, no copy, nothing pending, the switch on.
    static func cleanDevice() -> FakeServers {
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrSyncBaseURL")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrClaimBaseURL")
        let fake = FakeServers()
        SyncScheduler.transport = fake
        Storage.forgetRootSecret()
        Storage.deleteICloudCopy()
        Family.createPending = false
        Family.saveState(ClaimState())
        Storage.defaults.set(true, forKey: "keychainInICloud")
        Storage.defaults.set(true, forKey: "householdKeyLayout")  // upgraded; tests that need it unset it
        var s = SettingsStore.load()
        s.household = nil
        s.role = nil
        SettingsStore.persist(s)
        return fake
    }
}

/// The claim secret this device sends for household `secret`.
func claimSecret(for secret: Data) -> String {
    b64url(ClaimSecret.derive(base: Storage.claimBase()!, householdId: Family.householdId(secret)!))
}

@MainActor
final class ClaimSecretCreateTests: XCTestCase {
    private var snapshot: DeviceSnapshot!
    private var fake: FakeServers!
    private let bound = (409, #"{"error":"bound-to-other-device"}"#)

    override func setUp() async throws {
        snapshot = DeviceSnapshot()
        fake = DeviceSnapshot.cleanDevice()
        XCTAssertEqual(Endpoints.claim.absoluteString, "http://127.0.0.1:9")
        XCTAssertEqual(Endpoints.sync.absoluteString, "http://127.0.0.1:9")
    }

    override func tearDown() async throws {
        snapshot.restore()
    }

    /// Second create on a bound subscription: the question, then "Start
    /// here" (replace: true) with the same secret creates the household.
    func testBoundAsksThenStartHereCreatesTheHousehold() async throws {
        fake.claimAnswers = [bound]
        let model = AppModel()
        model.purchasedCredential = "a-credential"  // as right after a purchase
        await model.createHousehold()
        XCTAssertTrue(model.askReplace, "the rebind question")
        XCTAssertNil(model.settings.household)
        XCTAssertTrue(Family.createPending)
        let key = try XCTUnwrap(Storage.loadRootSecret(), "the pending key exists before the claim")
        XCTAssertEqual(fake.claimSecrets, [claimSecret(for: key)])
        XCTAssertNil(Storage.loadICloudCopy(), "no copy of a household that does not exist")

        model.askReplace = false  // the alert closes; "Start here" passes the gate
        await model.createHousehold(replace: true)
        XCTAssertNil(model.familyMessage, model.familyMessage ?? "")
        XCTAssertNotNil(model.settings.household, "created")
        XCTAssertEqual(model.settings.role, "guardian")
        XCTAssertEqual(fake.replaces, [false, true])
        XCTAssertEqual(fake.claimSecrets, [claimSecret(for: key), claimSecret(for: key)], "the same secret")
        XCTAssertFalse(Family.createPending)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertEqual(Storage.storedHouseholdId, Family.householdId(key))
        XCTAssertEqual(Storage.loadICloudCopy()?.key, key, "the switch is on: the copy is written")
        XCTAssertEqual(Family.loadState().appliedHousehold, Family.householdId(key))
    }

    /// replacement-used at create: the dated sentence, the key still pending.
    func testReplacementUsedShowsTheDate() async throws {
        let until = Family.nowMs.rounded() + 100 * Entitlement.day
        fake.claimAnswers = [bound, (409, #"{"error":"replacement-used","retry_after":\#(Int64(until))}"#)]
        let model = AppModel()
        model.purchasedCredential = "a-credential"
        await model.createHousehold()
        XCTAssertTrue(model.askReplace)
        model.askReplace = false
        await model.createHousehold(replace: true)
        let date = Date(timeIntervalSince1970: until / 1000).formatted(date: .long, time: .omitted)
        XCTAssertEqual(
            model.familyMessage, "The renewal was moved recently. A new household can be started on \(date).")
        XCTAssertEqual(HouseholdView.replacementUsedAtCreate(retryAfter: until), model.familyMessage)
        XCTAssertEqual(
            HouseholdView.replacementUsedAtCreate(retryAfter: nil),
            "The renewal was moved recently. A new household can be started in up to 180 days.")
        XCTAssertNil(model.settings.household)
        XCTAssertTrue(Family.createPending)
        XCTAssertEqual(Set(fake.claimSecrets).count, 1)
    }

    /// Cancel at the question, a relaunch (a new AppModel over the same
    /// stores), a lost claim answer: every retry derives the same secret.
    func testCancelRelaunchAndRetryDeriveTheSameSecret() async throws {
        fake.claimAnswers = [bound, (503, "{}"), bound]
        let model = AppModel()
        model.purchasedCredential = "a-credential"
        await model.createHousehold()
        XCTAssertTrue(model.askReplace)
        model.askReplace = false  // Cancel
        let key = try XCTUnwrap(Storage.loadRootSecret())

        let relaunched = AppModel()  // no purchasedCredential in memory now
        await relaunched.createHousehold(credential: "a-credential")
        XCTAssertTrue(relaunched.familyMessage?.contains("could not be reached") == true, relaunched.familyMessage ?? "")
        await relaunched.createHousehold(credential: "a-credential")
        XCTAssertTrue(relaunched.askReplace)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertTrue(Family.createPending)
        XCTAssertEqual(fake.claimSecrets, Array(repeating: claimSecret(for: key), count: 3))
    }

    /// A definite 402 no longer throws the pending key away: the retry
    /// creates the household under the same id with the same secret.
    func testA402KeepsThePendingKey() async throws {
        fake.putAnswers = [(402, "token-used"), (402, "token-used")]
        let model = AppModel()
        await model.createHousehold(credential: "a-credential")
        XCTAssertNil(model.settings.household)
        XCTAssertTrue(model.familyMessage?.contains("already created a household") == true, model.familyMessage ?? "")
        XCTAssertTrue(Family.createPending)
        let key = try XCTUnwrap(Storage.loadRootSecret())

        await model.createHousehold(credential: "a-credential")
        XCTAssertNotNil(model.settings.household)
        XCTAssertEqual(Storage.loadRootSecret(), key, "the same household id")
        XCTAssertEqual(Set(fake.claimSecrets), [claimSecret(for: key)])
        XCTAssertEqual(fake.claimSecrets.count, 3, "claim, the one re-claim after the 402, the retry")
    }

    /// Joining over a pending creation is refused unless the user chose to
    /// give it up ("Join anyway"); then the pending key goes, and a later
    /// create makes a new one.
    func testJoiningGivesUpThePendingCreationOnlyWhenTold() async throws {
        fake.claimAnswers = [bound]
        let model = AppModel()
        await model.createHousehold(credential: "a-credential")
        let pendingKey = try XCTUnwrap(Storage.loadRootSecret())
        XCTAssertTrue(Family.createPending)
        let other = SyncCrypto.generateRootSecret()
        XCTAssertEqual(Family.loadState().lastRefusal, .boundToOtherDevice)

        // A caller that skipped the question cannot drop it.
        await model.joinHousehold(code: PairingCode.encode(rootSecret: other), asChild: false)
        XCTAssertEqual(model.lastError, HouseholdView.giveUpWarning)
        XCTAssertNil(SettingsStore.load().household)
        XCTAssertTrue(Family.createPending)
        XCTAssertEqual(Storage.loadRootSecret(), pendingKey, "the pending key is kept")
        Storage.saveICloudCopy(other)
        model.lastError = nil
        await model.joinFromICloudKey(asChild: false)
        XCTAssertEqual(model.lastError, HouseholdView.giveUpWarning)
        XCTAssertEqual(Storage.loadRootSecret(), pendingKey)

        // "Join anyway".
        model.lastError = nil
        await model.joinHousehold(code: PairingCode.encode(rootSecret: other), asChild: false, givingUpPending: true)
        XCTAssertNil(model.lastError)
        XCTAssertFalse(Family.createPending)
        XCTAssertNil(Family.loadState().lastRefusal, "the given-up creation's answer is not the joined household's")
        XCTAssertEqual(Storage.loadRootSecret(), other)
        await model.leaveHousehold(asJoinPlaceholder: true)
        await model.createHousehold(credential: "a-credential")
        XCTAssertNotNil(model.settings.household)
        let newKey = try XCTUnwrap(Storage.loadRootSecret())
        XCTAssertNotEqual(newKey, pendingKey)
        XCTAssertEqual(fake.claimSecrets.last, claimSecret(for: newKey))
    }

    /// "Start here" got the token, then the creating write was lost (no
    /// answer) or refused (402): the retry ("Create household") claims with
    /// replace: false and the SAME secret, and creates the household.
    func testStartHereThenALostCreatingWriteRetriesWithTheSameSecret() async throws {
        fake.claimAnswers = [bound]
        fake.lostPuts = 1
        try await startHereThenRetry(firstAttemptMessage: "could not be created yet")
    }

    func testStartHereThenA402RetriesWithTheSameSecret() async throws {
        fake.claimAnswers = [bound]
        fake.putAnswers = [(402, "token-used"), (402, "token-used")]
        try await startHereThenRetry(firstAttemptMessage: "already created a household")
    }

    private func startHereThenRetry(firstAttemptMessage: String) async throws {
        let model = AppModel()
        await model.createHousehold(credential: "a-credential")
        XCTAssertTrue(model.askReplace)
        let key = try XCTUnwrap(Storage.loadRootSecret())
        await model.createHousehold(replace: true, credential: "a-credential")  // "Start here"
        XCTAssertNil(model.settings.household)
        XCTAssertTrue(model.familyMessage?.contains(firstAttemptMessage) == true, model.familyMessage ?? "")
        XCTAssertTrue(Family.createPending)
        let replacesBefore = fake.replaces.count
        await model.createHousehold(credential: "a-credential")  // the retry
        XCTAssertNil(model.familyMessage, model.familyMessage ?? "")
        XCTAssertNotNil(model.settings.household, "created")
        XCTAssertEqual(Storage.loadRootSecret(), key)
        XCTAssertEqual(fake.replaces[1], true, "Start here")
        XCTAssertEqual(Array(fake.replaces[replacesBefore...]), [false], "the retry does not rebind again")
        XCTAssertEqual(Set(fake.claimSecrets), [claimSecret(for: key)], "the same secret throughout")
        XCTAssertFalse(Family.createPending)
    }

    /// The claim base cannot be written: its own message, not "no purchase",
    /// and nothing that blocks the retry.
    func testAFailedBaseWriteSaysSoAndTheRetryWorks() async throws {
        rawDelete(baseAccount, synced: false)
        rawDelete(baseCopyAccount, synced: true)
        Storage.failingSaves = [baseAccount]
        let model = AppModel()
        await model.createHousehold(credential: "a-credential")
        XCTAssertEqual(model.familyMessage, "Sitr could not save a key on this device. Restart the device and try again.")
        XCTAssertTrue(fake.claimSecrets.isEmpty, "no claim without a base")
        let key = try XCTUnwrap(Storage.loadRootSecret())
        Storage.failingSaves = []
        await model.createHousehold(credential: "a-credential")
        XCTAssertNil(model.familyMessage, model.familyMessage ?? "")
        XCTAssertNotNil(model.settings.household)
        XCTAssertEqual(Storage.loadRootSecret(), key)
    }

    /// The rebind question: never left set by an earlier attempt, and a note
    /// stays under Create in case the alert could not be shown.
    func testTheRebindQuestionIsClearedAtEachAttemptAndLeavesANote() async throws {
        fake.claimAnswers = [bound]
        let model = AppModel()
        await model.createHousehold(credential: "a-credential")
        XCTAssertTrue(model.askReplace)
        XCTAssertEqual(model.familyMessage, HouseholdView.startHereNote)
        // Still set (swallowed while another alert closed): the next attempt clears it.
        await model.createHousehold(credential: "a-credential")
        XCTAssertFalse(model.askReplace)
        XCTAssertNotNil(model.settings.household)
    }

    /// A kill between the creating write and storing the household: the flag
    /// is still set and the key kept, so the retry finds the same household.
    /// A leftover flag in a household is harmless, and leaving clears it.
    func testThePendingFlagOutlivesTheCreatingWrite() async throws {
        let model = AppModel()
        await model.createHousehold(credential: "a-credential")
        XCTAssertFalse(Family.createPending)
        Family.createPending = true  // as if killed before the flag was cleared
        let key = try XCTUnwrap(Storage.loadRootSecret())
        await model.createHousehold(credential: "a-credential")
        XCTAssertEqual(model.familyMessage, HouseholdView.alreadyInHousehold)
        await model.joinHousehold(code: PairingCode.encode(rootSecret: SyncCrypto.generateRootSecret()), asChild: false)
        XCTAssertEqual(model.lastError, HouseholdView.alreadyInHousehold)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        await model.leaveHousehold()
        XCTAssertFalse(Family.createPending)
    }

    /// The pairing code the model holds is only the household just created:
    /// a new create replaces it, leaving and joining clear it. The screen's
    /// handler is keyed on householdIdentity, which changes with each.
    func testThePairingCodeIsOnlyTheHouseholdJustCreated() async throws {
        let model = AppModel()
        await model.createHousehold(credential: "a-credential")
        let first = try XCTUnwrap(Storage.loadRootSecret())
        XCTAssertEqual(model.newPairingCode, PairingCode.encode(rootSecret: first))
        let firstIdentity = try XCTUnwrap(model.householdIdentity)
        await model.leaveHousehold()
        XCTAssertNil(model.newPairingCode)
        XCTAssertNil(model.householdIdentity)
        await model.createHousehold(credential: "a-credential")
        let second = try XCTUnwrap(Storage.loadRootSecret())
        XCTAssertEqual(model.newPairingCode, PairingCode.encode(rootSecret: second), "replaced")
        XCTAssertNotEqual(model.householdIdentity, firstIdentity)
        await model.leaveHousehold()
        model.newPairingCode = PairingCode.encode(rootSecret: second)  // a code still held
        await model.joinHousehold(code: PairingCode.encode(rootSecret: first), asChild: false)
        XCTAssertNil(model.newPairingCode, "joining clears it")
        XCTAssertEqual(model.householdIdentity, firstIdentity)
    }

    private func purchase() async throws -> SKTestSession {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Configs/Sitr.storekit")
        let session = try SKTestSession(contentsOf: config)
        session.disableDialogs = true
        session.clearTransactions()
        let products = try await Product.products(for: [Entitlement.Products.monthly])
        let product = try XCTUnwrap(products.first)
        guard case .success(let verification) = try await product.purchase() else {
            XCTFail("no purchase")
            return session
        }
        await verification.unsafePayloadValue.finish()
        for _ in 0..<20 where await Family.latestTransaction() == nil {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        return session
    }

    private func inHousehold(_ key: Data) {
        XCTAssertTrue(Storage.saveRootSecret(key))
        var s = SettingsStore.load()
        s.household = Household.emptyState(deviceId: s.deviceId, now: 1)
        s.role = "guardian"
        SettingsStore.persist(s)
    }

    /// Each renewal path sends the secret of the household the device is in:
    /// "Renew on this device" (replace: true), "Try again" (the retry), and
    /// the claim before a sync round (foreground, background refresh and
    /// Transaction.updates all run it), one claim each.
    func testRenewalsDeriveFromTheHouseholdInUse() async throws {
        let session = try await purchase()
        defer { session.clearTransactions() }
        let key = SyncCrypto.generateRootSecret()
        inHousehold(key)
        let model = AppModel()
        await model.renewOnThisDevice()
        XCTAssertEqual(fake.replaces, [true], "\(fake.replaces)")
        Family.saveState(ClaimState())  // never applied a token here: rule (b) claims
        await model.retryFamilyClaim()
        XCTAssertEqual(fake.replaces, [true, false], "the retry claimed")
        Family.saveState(ClaimState())
        await model.runSync()
        XCTAssertEqual(fake.replaces, [true, false, false], "the round claimed")
        XCTAssertEqual(fake.claimSecrets, Array(repeating: claimSecret(for: key), count: 3))
    }

    /// A slow round for household 1 is still out when the user leaves and
    /// creates household 2: the leave waits for it, so household 2's claim
    /// state holds nothing of household 1 (its token never goes on household
    /// 2's writes).
    func testALeaveWaitsForTheRoundOfTheHouseholdLeft() async throws {
        let session = try await purchase()
        defer { session.clearTransactions() }
        let h1 = SyncCrypto.generateRootSecret()
        inHousehold(h1)
        let t1 = FakeServers.token(per: Family.nowMs - 2 * Entitlement.day, exp: fake.exp + Entitlement.day)
        fake.claimAnswers = [(200, #"{"token":"\#(t1)"}"#)]
        fake.firstClaimDelay = 1.5
        let model = AppModel()
        let round = Task { await model.runSync() }
        for _ in 0..<100 where fake.claimsArrived == 0 {  // until its claim is out
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(fake.claimsArrived, 1)
        await model.leaveHousehold()
        await model.createHousehold(credential: "a-credential")
        await round.value
        XCTAssertNotNil(model.settings.household, model.familyMessage ?? "")
        let h2 = try XCTUnwrap(Storage.loadRootSecret())
        XCTAssertNotEqual(h2, h1)
        let state = Family.loadState()
        XCTAssertFalse(state.tokens.contains { $0.raw == t1 }, "household 1's token is not household 2's")
        XCTAssertEqual(state.appliedHousehold, Family.householdId(h2))
        XCTAssertTrue(fake.putTokens.contains(t1), "household 1's token went with its own writes")
    }
}
