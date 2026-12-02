/// `policy.child` (docs/sync-protocol.md §Guardian-set child settings): what
/// a guardian set for every child phone of the household. Port of the
/// Android ChildPolicy.kt; the shared fixtures do not cover it. Absent means
/// "no instruction".
///
/// iOS by role: a guardian iPhone writes every member as Android does; a
/// child iPhone applies only strictSearch, mediaOff and optionalLists, and
/// never writes (no `lockAcks` entry: it cannot lock).
import Foundation

/// The latest lock request a guardian sent to the household's child phones.
public struct LockRequest: Equatable {
    public var on: Bool
    public var at: Int64

    public init(on: Bool, at: Int64) {
        self.on = on
        self.at = at
    }
}

public struct ChildPolicy: Equatable {
    public var at: Int64
    public var strictSearch: Bool
    public var mediaOff: [String]
    public var optionalLists: [String]
    public var reelsOff: Bool
    public var lock: LockRequest?
    public var lockAcks: [String: Int64]

    public init(
        at: Int64 = 0,
        strictSearch: Bool = false,
        mediaOff: [String] = [],
        optionalLists: [String] = [],
        reelsOff: Bool = false,
        lock: LockRequest? = nil,
        lockAcks: [String: Int64] = [:]
    ) {
        self.at = at
        self.strictSearch = strictSearch
        self.mediaOff = mediaOff
        self.optionalLists = optionalLists
        self.reelsOff = reelsOff
        self.lock = lock
        self.lockAcks = lockAcks
    }

    public static let maxKeys = 32
    public static let maxAcks = 20

    /// True only for a real JSON boolean (`1` bridges to Bool in Swift).
    private static func bool(_ v: Any?) -> Bool? {
        guard let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }

    /// A whole number in 0...2^53−1; checked before Int64(_:), which traps.
    private static func time(_ v: Any?) -> Int64? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        let d = n.doubleValue
        guard d.truncatingRemainder(dividingBy: 1) == 0, d >= 0, d <= Household.maxSafeInteger
        else { return nil }
        return Int64(d)
    }

    private static func isKey(_ s: String) -> Bool {
        let u = Array(s.unicodeScalars)
        return (1...32).contains(u.count)
            && u.allSatisfy { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "-" }
    }

    private static func tidy(_ keys: [String]) -> [String] {
        Array(Array(Set(keys)).sorted(by: Household.jsLess).prefix(maxKeys))
    }

    private static func keys(_ v: Any?) -> [String] {
        guard let a = v as? [Any] else { return [] }
        return tidy(a.compactMap { $0 as? String }.filter(isKey))
    }

    /// Valid entries, the 20 smallest keys (code-unit order) kept.
    public static func capAcks(_ acks: [String: Int64]) -> [String: Int64] {
        let kept = acks.keys.filter { !$0.isEmpty && $0.utf16.count <= 64 }
            .sorted(by: Household.jsLess).prefix(maxAcks)
        return Dictionary(uniqueKeysWithValues: kept.map { ($0, acks[$0]!) })
    }

    /// Total: anything not an object is absent; bad members fall back.
    public static func sanitize(_ raw: Any?) -> ChildPolicy? {
        guard let o = raw as? [String: Any] else { return nil }
        var lock: LockRequest?
        if let l = o["lock"] as? [String: Any], let on = bool(l["on"]), let at = time(l["at"]) {
            lock = LockRequest(on: on, at: at)
        }
        var acks: [String: Int64] = [:]
        for (k, v) in o["lockAcks"] as? [String: Any] ?? [:] {
            if let t = time(v) { acks[k] = t }
        }
        return ChildPolicy(
            at: time(o["at"]) ?? 0,
            strictSearch: bool(o["strictSearch"]) == true,
            mediaOff: keys(o["mediaOff"]),
            optionalLists: keys(o["optionalLists"]),
            reelsOff: bool(o["reelsOff"]) == true,
            lock: lock,
            lockAcks: capAcks(acks)
        )
    }

    /// The JSON object shape; `lock` only when set, `lockAcks` always.
    public static func toJSONObject(_ p: ChildPolicy) -> [String: Any] {
        var o: [String: Any] = [
            "at": p.at,
            "strictSearch": p.strictSearch,
            "mediaOff": p.mediaOff,
            "optionalLists": p.optionalLists,
            "reelsOff": p.reelsOff,
            "lockAcks": p.lockAcks,
        ]
        if let lock = p.lock { o["lock"] = ["on": lock.on, "at": lock.at] as [String: Any] }
        return o
    }

    /// A guardian's change to the filters; `at` always moves forward. Lists
    /// tidied as the sanitizer does, so the written state equals its synced
    /// copy (else every sync would push it again). Build `base` from
    /// `state.child ?? stored ?? ChildPolicy()`, never from a view that lost it.
    public static func edited(
        _ base: ChildPolicy, now: Int64, _ change: (inout ChildPolicy) -> Void
    ) -> ChildPolicy {
        var next = base
        change(&next)
        next.at = max(now, base.at + 1)
        next.mediaOff = tidy(next.mediaOff)
        next.optionalLists = tidy(next.optionalLists)
        next.lock = base.lock
        next.lockAcks = base.lockAcks
        return next
    }

    /// A new lock (or unlock) request: a later `lock.at`, acks emptied.
    public static func lockRequested(_ base: ChildPolicy, on: Bool, now: Int64) -> ChildPolicy {
        var next = base
        next.at = max(now, base.at + 1)
        next.lock = LockRequest(on: on, at: max(now, (base.lock?.at ?? 0) + 1))
        next.lockAcks = [:]
        return next
    }

    /// The stored copy after a sync: replaced only by one not older.
    public static func adopt(_ stored: ChildPolicy?, _ incoming: ChildPolicy?) -> ChildPolicy? {
        if let incoming, stored == nil || incoming.at >= stored!.at { return incoming }
        return stored
    }

    /// Number of child phones that applied the current lock request. A child
    /// iPhone never acks, so it is never counted.
    public static func confirmed(_ p: ChildPolicy) -> Int {
        guard let l = p.lock else { return 0 }
        return p.lockAcks.values.filter { $0 == l.at }.count
    }

    /// Guardian write-back: the copy to write when the state lost it or
    /// holds an older one, with the acks of both for the copy's request (on
    /// the same key the state's value wins).
    public static func writeBack(_ state: ChildPolicy?, _ stored: ChildPolicy?) -> ChildPolicy? {
        guard var back = stored else { return nil }
        if let state, state.at >= back.at { return nil }
        guard let lockAt = back.lock?.at else {
            back.lockAcks = [:]
            return back
        }
        let union = back.lockAcks.merging(state?.lockAcks ?? [:]) { _, s in s }
        back.lockAcks = capAcks(union.filter { $0.value == lockAt })
        return back
    }

    /// The three filters a child iPhone applies. `reelsOff` is left out (an
    /// Android phone copies on it too): an iPhone cannot apply it, and a
    /// copy on a Reels-only change would undo switches tightened by hand.
    static func sameFilters(_ a: ChildPolicy?, _ b: ChildPolicy?) -> Bool {
        let x = a ?? ChildPolicy(), y = b ?? ChildPolicy()
        return x.strictSearch == y.strictSearch && x.mediaOff == y.mediaOff
            && x.optionalLists == y.optionalLists
    }
}

/// What an iPhone does with `policy.child` after a sync.
public struct ChildStep: Equatable {
    /// The new stored copy (`adopt`, or the written-back copy).
    public let stored: ChildPolicy?
    /// A child iPhone copies strictSearch, mediaOff and optionalLists from
    /// this into its own switches (known keys only); nil = leave them.
    public let copyFilters: ChildPolicy?
    /// A guardian's write-back, already a new revision: save it and sync
    /// again. Nil = nothing to write.
    public let write: HouseholdState?

    public init(stored: ChildPolicy?, copyFilters: ChildPolicy?, write: HouseholdState?) {
        self.stored = stored
        self.copyFilters = copyFilters
        self.write = write
    }
}

public enum ChildSync {
    /// The whole iOS rule set, called after every successful sync with the
    /// synced household. A child iPhone never writes: it cannot lock, so it
    /// never acks, and `reelsOff`/`lock`/`lockAcks` ride along untouched.
    public static func step(
        isChild: Bool,
        household: HouseholdState,
        stored: ChildPolicy?,
        deviceId: String,
        now: Double
    ) -> ChildStep {
        if Household.isJoinPlaceholder(household) {
            return ChildStep(stored: stored, copyFilters: nil, write: nil)
        }
        let copy = ChildPolicy.adopt(stored, household.child)
        if isChild {
            // Only when the three filters changed: a lock request or a
            // Reels-only change moves `at` too and must not reset the phone.
            let changed = copy != nil && !ChildPolicy.sameFilters(copy, stored)
            return ChildStep(stored: copy, copyFilters: changed ? copy : nil, write: nil)
        }
        guard let back = ChildPolicy.writeBack(household.child, copy) else {
            return ChildStep(stored: copy, copyFilters: nil, write: nil)
        }
        var next = household
        next.child = back
        return ChildStep(
            stored: back, copyFilters: nil,
            write: Household.bumpRev(next, deviceId: deviceId, now: now))
    }
}
