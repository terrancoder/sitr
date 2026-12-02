/// policy.child — the vectors in docs/sync-protocol.md §Test vectors, ported
/// from the Android ChildPolicyTest, adapted where an iPhone never acks.
import Foundation
import Testing

@testable import SitrCore

private func json(_ s: String) -> Any { try! JSONSerialization.jsonObject(with: Data(s.utf8)) }

private func state(_ child: ChildPolicy?, rev: Int = 5) -> HouseholdState {
    HouseholdState(rev: rev, updatedAt: 1000, updatedBy: "g", devices: ["a", "b"], child: child)
}

private func canonical(_ s: HouseholdState) -> String {
    let data = try! JSONSerialization.data(
        withJSONObject: Household.toJSONObject(s), options: [.sortedKeys])
    return String(decoding: data, as: UTF8.self)
}

@Suite struct ChildPolicyTests {
    @Test func sanitizeVectorFromTheSpec() {
        let policy = json(
            """
            { "childLockOptions": true, "child": { "at": 1764320000000, "strictSearch": true,
              "mediaOff": ["x", "Imgur", "x", "reddit", "bad key!", 7, "newsite"],
              "optionalLists": "violence", "reelsOff": "yes",
              "lock": { "on": true, "at": 1764320100000 },
              "lockAcks": { "dev-a": 1764320100000, "dev-b": 1764310000000, "": 5, "dev-c": "x" } } }
            """) as! [String: Any]
        let p = ChildPolicy.sanitize(policy["child"])!
        let expected = json(
            """
            { "at": 1764320000000, "strictSearch": true, "mediaOff": ["newsite", "reddit", "x"],
              "optionalLists": [], "reelsOff": false, "lock": { "on": true, "at": 1764320100000 },
              "lockAcks": { "dev-a": 1764320100000, "dev-b": 1764310000000 } }
            """)
        expectJSONEqual(ChildPolicy.toJSONObject(p), expected, "spec vector")
        #expect(ChildPolicy.confirmed(p) == 1)
        // Whole state through sanitize: the same child.
        let whole: [String: Any] = ["v": 1, "rev": 2, "policy": policy]
        #expect(try! Household.sanitize(whole).get().child == p)
    }

    @Test func badShapesFallBack() {
        for raw in ["5", "null", "[]"] {
            #expect(ChildPolicy.sanitize((json("{\"c\": \(raw)}") as! [String: Any])["c"]) == nil)
        }
        let notObject = json(#"{"v":1,"rev":2,"policy":5}"#)
        #expect(try! Household.sanitize(notObject).get().child == nil)
        for lock in [#"{"on": "true", "at": 1}"#, #"{"on": true}"#, #"{"on": true, "at": 1.5}"#,
                     #"{"on": 1, "at": 1}"#, #"{"on": true, "at": true}"#] {
            #expect(ChildPolicy.sanitize(json("{\"lock\": \(lock)}"))!.lock == nil, "\(lock)")
        }
        for at in ["-1", "1e300", "\"1\"", "true", "1.5"] {
            #expect(ChildPolicy.sanitize(json("{\"at\": \(at)}"))!.at == 0, "\(at)")
        }
        // `1` bridges to Bool in Swift; the sanitizer must not take it.
        let ones = ChildPolicy.sanitize(json(#"{"strictSearch": 1, "reelsOff": 1}"#))!
        #expect(!ones.strictSearch && !ones.reelsOff)
        let many = (1...25).map { String(format: "\"d%02d\": 7", $0) }.joined(separator: ",")
        let acks = ChildPolicy.sanitize(json("{\"lockAcks\": {\(many)}}"))!.lockAcks
        #expect(acks.count == 20 && acks["d20"] == 7 && acks["d21"] == nil)
    }

    @Test func householdEmitsChildOnlyWhenSetAndRoundTrips() throws {
        let policy = Household.toJSONObject(state(nil))["policy"] as! [String: Any]
        #expect(policy["child"] == nil)
        let s = state(ChildPolicy(at: 9, mediaOff: ["x"], lock: LockRequest(on: false, at: 3)))
        #expect(try Household.sanitize(Household.toJSONObject(s)).get() == s)
        #expect(s != state(nil), "child is part of equality")
    }

    /// (a) A household that never used the feature serializes as before.
    @Test func stateWithoutChildSerializesExactlyAsBefore() {
        #expect(
            canonical(Household.emptyState(deviceId: "d", now: 5))
                == #"{"allowDomains":[],"blockDomains":[],"devices":["d"],"disabledCategories":[],"policy":{"childLockOptions":true},"rev":1,"updatedAt":5,"updatedBy":"d","v":1}"#
        )
    }

    /// (b) Unknown keys, a lock and acks survive parse → seal → open.
    @Test func roundTripKeepsEveryMember() throws {
        let raw = json(
            """
            {"v":1,"rev":3,"updatedAt":1000,"updatedBy":"g","policy":{"childLockOptions":false,
             "child":{"at":1764320000000,"strictSearch":true,"mediaOff":["future-site","reddit"],
             "optionalLists":["new-list","violence"],"reelsOff":true,
             "lock":{"on":true,"at":1764320100000},"lockAcks":{"p1":1764320100000,"p2":5}}}}
            """)
        let s = try Household.sanitize(raw).get()
        #expect(s.child?.mediaOff == ["future-site", "reddit"])
        #expect(s.child?.optionalLists == ["new-list", "violence"])
        #expect(s.child?.reelsOff == true && s.child?.lock == LockRequest(on: true, at: 1764320100000))
        #expect(s.child?.lockAcks == ["p1": 1764320100000, "p2": 5])
        let key = Data(repeating: 7, count: 32)
        let blob = try Household.sealState(s, encKey: key).get()
        #expect(try Household.openState(blob: blob, encKey: key).get() == s)
        expectJSONEqual(
            Household.toJSONObject(s)["policy"]!, (raw as! [String: Any])["policy"]!, "policy round trip")
    }

    @Test func guardianEditsMoveAtForward() {
        let base = ChildPolicy(at: 500, lock: LockRequest(on: true, at: 400), lockAcks: ["a": 400])
        let e = ChildPolicy.edited(base, now: 100) {
            $0.strictSearch = true
            $0.mediaOff = ["x", "imgur", "x"]
        }
        #expect(e.mediaOff == ["imgur", "x"])
        #expect(e.at == 501 && e.strictSearch)
        #expect(e.lockAcks == base.lockAcks && e.lock == base.lock)
        let l = ChildPolicy.lockRequested(base, on: false, now: 100)
        #expect(l.lock == LockRequest(on: false, at: 401))
        #expect(l.lockAcks.isEmpty && l.at == 501)
    }

    @Test func adoptAndWriteBackGoByAt() {
        let stored = ChildPolicy(at: 200)
        #expect(ChildPolicy.adopt(stored, ChildPolicy(at: 100)) == stored)
        #expect(ChildPolicy.adopt(stored, nil) == stored)
        #expect(ChildPolicy.adopt(stored, ChildPolicy(at: 200, strictSearch: true))
            == ChildPolicy(at: 200, strictSearch: true))
        #expect(ChildPolicy.writeBack(ChildPolicy(at: 100), stored) == stored)
        #expect(ChildPolicy.writeBack(ChildPolicy(at: 200), stored) == nil)
        #expect(ChildPolicy.writeBack(ChildPolicy(at: 300), stored) == nil)
        #expect(ChildPolicy.writeBack(nil, nil) == nil)
        // Absent child: the copy's acks for its own request only.
        let copy = ChildPolicy(at: 600, lock: LockRequest(on: true, at: 500), lockAcks: ["a": 500, "b": 400])
        #expect(ChildPolicy.writeBack(nil, copy)!.lockAcks == ["a": 500])
    }

    /// Android's ackHealsButNeverPastTheCap: an iPhone never acks, so only
    /// the child step's hands-off and write-back's capped union remain.
    @Test func childNeverAcksAndWriteBackUnionCaps() {
        let p = ChildPolicy(at: 10, lock: LockRequest(on: true, at: 50), lockAcks: ["x": 50, "y": 40])
        let step = ChildSync.step(isChild: true, household: state(p), stored: nil, deviceId: "b", now: 2000)
        #expect(step.write == nil)
        #expect(step.stored?.lockAcks == p.lockAcks)

        let lock = LockRequest(on: true, at: 50)
        let mine = Dictionary(uniqueKeysWithValues: (1...15).map { (String(format: "a%02d", $0), Int64(50)) })
        let theirs = Dictionary(uniqueKeysWithValues: (10...25).map { (String(format: "a%02d", $0), Int64(50)) })
        let back = ChildPolicy.writeBack(
            ChildPolicy(at: 5, lock: lock, lockAcks: theirs.merging(["a10": 49]) { _, n in n }),
            ChildPolicy(at: 9, lock: lock, lockAcks: mine))!
        #expect(back.lockAcks.count == 20)
        #expect(back.lockAcks["a21"] == 50 && back.lockAcks["a22"] == nil, "a10 dropped, so a21 is 20th")
        #expect(back.lockAcks["a10"] == nil, "state's value wins on the same key, then filtered")
    }

    @Test func childStepCopiesOnceNeverLocksNeverWrites() {
        let p = ChildPolicy(at: 10, strictSearch: true, lock: LockRequest(on: true, at: 20))
        let first = ChildSync.step(isChild: true, household: state(p), stored: nil, deviceId: "b", now: 2000)
        #expect(first.copyFilters == p && first.stored == p && first.write == nil)

        let again = ChildSync.step(isChild: true, household: state(p), stored: p, deviceId: "b", now: 3000)
        #expect(again.copyFilters == nil, "same filters: not copied again")

        // A lock-only policy or a lock-only change never touches the filters.
        let lockOnly = ChildPolicy(at: 40, lock: LockRequest(on: true, at: 40))
        #expect(ChildSync.step(isChild: true, household: state(lockOnly), stored: nil, deviceId: "b", now: 4000)
            .copyFilters == nil)
        var relock = p
        relock.at = 50
        relock.lock = LockRequest(on: false, at: 50)
        let r = ChildSync.step(isChild: true, household: state(relock), stored: p, deviceId: "b", now: 4000)
        #expect(r.copyFilters == nil && r.stored == relock && r.write == nil)

        // Nor does a Reels-only change: an iPhone cannot apply it.
        var reels = relock
        reels.at = 60
        reels.reelsOff = true
        let rr = ChildSync.step(isChild: true, household: state(reels), stored: relock, deviceId: "b", now: 4500)
        #expect(rr.copyFilters == nil && rr.stored == reels)

        // An older child in the state does not roll the copy back.
        let old = ChildSync.step(isChild: true, household: state(ChildPolicy(at: 1)), stored: p, deviceId: "b", now: 5000)
        #expect(old.stored == p && old.copyFilters == nil)
    }

    @Test func guardianStepRestoresADroppedCopy() {
        let copy = ChildPolicy(at: 10, reelsOff: true)
        let step = ChildSync.step(isChild: false, household: state(nil), stored: copy, deviceId: "g", now: 2000)
        #expect(step.write?.child == copy)
        #expect(step.write?.rev == 6 && step.write?.updatedBy == "g")
        #expect(step.stored == copy && step.copyFilters == nil)
        let placeholder = Household.emptyState(deviceId: "g", now: 0)
        let p = ChildSync.step(isChild: false, household: placeholder, stored: copy, deviceId: "g", now: 1)
        #expect(p == ChildStep(stored: copy, copyFilters: nil, write: nil))
        // A child iPhone never writes back, even when the state lost the field.
        #expect(ChildSync.step(isChild: true, household: state(nil), stored: copy, deviceId: "c", now: 2000)
            .write == nil)
    }

    /// (c) Two guardian iPhones, a child iPhone and an old client that drops
    /// the field on every write: the field comes back, the newest `at`
    /// wins, and the exchange settles.
    @Test func convergesWithAnOldClient() {
        struct Phone {
            let id: String
            let isChild: Bool
            var local: HouseholdState
            var stored: ChildPolicy?
            var copies = 0
        }
        var clock = 1000.0
        func tick() -> Double { clock += 1; return clock }
        var server = Household.emptyState(deviceId: "g1", now: tick())
        var g1 = Phone(id: "g1", isChild: false, local: server)
        var g2 = Phone(id: "g2", isChild: false, local: server)
        var kid = Phone(id: "c", isChild: true, local: server)
        var writes = 0

        // SyncClient's rule, then the child step; a write-back syncs again.
        func sync(_ p: inout Phone) {
            let merged = Household.merge(p.local, server)
            if merged != server {
                server = server.rev >= merged.rev ? Household.bumpRev(merged, deviceId: p.id, now: tick()) : merged
            }
            p.local = server
            let step = ChildSync.step(
                isChild: p.isChild, household: server, stored: p.stored, deviceId: p.id, now: tick())
            p.stored = step.stored
            if step.copyFilters != nil { p.copies += 1 }
            if let w = step.write {
                writes += 1
                p.local = w
                server = Household.merge(w, server)
            }
        }
        func guardianEdit(_ p: inout Phone, now: Int64, _ change: (inout ChildPolicy) -> Void) {
            sync(&p)
            let base = p.local.child ?? p.stored ?? ChildPolicy()
            let e = ChildPolicy.edited(base, now: now, change)
            var next = p.local
            next.child = e
            p.local = Household.bumpRev(next, deviceId: p.id, now: tick())
            p.stored = e
            sync(&p)
        }
        func oldClientWrite() {
            var dropped = server
            dropped.child = nil
            server = Household.bumpRev(dropped, deviceId: "old", now: tick())
        }

        guardianEdit(&g1, now: 100) { $0.strictSearch = true }
        sync(&g2)
        sync(&kid)
        #expect(g2.stored?.at == 100 && kid.copies == 1)
        oldClientWrite()
        guardianEdit(&g1, now: 200) { $0.mediaOff = ["reddit"] }
        #expect(g1.stored?.at == 200 && g1.stored?.strictSearch == true, "built from the stored copy")
        oldClientWrite()

        writes = 0
        var quietPass = false
        for _ in 0..<5 {
            let before = writes
            sync(&g2)  // stale copy (at 100): writes it back first
            sync(&g1)  // newer copy (at 200): wins
            sync(&kid)
            if writes == before { quietPass = true; break }
        }
        #expect(quietPass, "the exchange settles")
        #expect(server.child?.at == 200 && server.child?.mediaOff == ["reddit"])
        #expect(g1.stored == server.child && g2.stored == server.child && kid.stored == server.child)
        #expect(kid.copies == 2, "the child copied each guardian change once")
        #expect(writes == 2, "one stale write-back, one winning write-back")
    }

    /// Cross-platform: the plaintext an Android guardian really seals (edited,
    /// lockRequested, two withAck, bumpRev, Household.sealState) parses here
    /// with every member intact, and survives this side's own seal → open.
    @Test func readsWhatAndroidWrites() throws {
        // Produced by the Android core (JVM org.json); regenerate, never edit, if the format changes.
        let android = #"{"rev":8,"updatedBy":"android-guardian","pin":{"saltB64":"AAECAwQFBgcICQoLDA0ODw==","hashB64":"q83vEjRWeJA/q83vEjRWeJA/q83vEjRWeJA/q83vEjQ=","v":1,"algo":"PBKDF2-SHA256","iterations":600000},"devices":["android-guardian","child-a","child-b"],"v":1,"allowDomains":["example.org"],"blockDomains":["bad.example"],"disabledCategories":["sitr_dating"],"updatedAt":1764320100123,"policy":{"childLockOptions":true,"child":{"lockAcks":{"child-b":1764320100000,"child-a":1764320100000},"at":1764320100000,"mediaOff":["reddit","zz-future-site"],"lock":{"at":1764320100000,"on":true},"reelsOff":true,"strictSearch":true,"optionalLists":["violence"]}}}"#
        let child = ChildPolicy(
            at: 1764320100000, strictSearch: true, mediaOff: ["reddit", "zz-future-site"],
            optionalLists: ["violence"], reelsOff: true, lock: LockRequest(on: true, at: 1764320100000),
            lockAcks: ["child-a": 1764320100000, "child-b": 1764320100000])
        let expected = HouseholdState(
            rev: 8, updatedAt: 1764320100123, updatedBy: "android-guardian",
            allowDomains: ["example.org"], blockDomains: ["bad.example"],
            devices: ["android-guardian", "child-a", "child-b"], disabledCategories: ["sitr_dating"],
            pin: PinRecord(
                iterations: 600000, saltB64: "AAECAwQFBgcICQoLDA0ODw==",
                hashB64: "q83vEjRWeJA/q83vEjRWeJA/q83vEjRWeJA/q83vEjQ="),
            childLockOptions: true, child: child)
        let s = try Household.sanitize(json(android)).get()
        #expect(s.child == child)
        #expect(s == expected)
        let key = Data(repeating: 7, count: 32)
        let blob = try Household.sealState(s, encKey: key).get()
        #expect(try Household.openState(blob: blob, encKey: key).get() == expected)
    }
}
