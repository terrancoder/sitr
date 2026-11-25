import Foundation
import SitrCore

/// Sitr's always-blocked lists in the app process. `covers`: "is this name
/// on the adult list?". `alwaysBlocked`: adult, gambling or dating, as
/// Android's SitrApp.alwaysBlocked — the add screens refuse such an allow
/// entry (no allow opens those lists on iOS), and the Screen Time filter
/// does not pass such a name to Apple's adult filter as an exception. The same
/// sorted, checksum-verified lists the DNS filter uses (`<id>.domains`,
/// bundled in the app too), and the same parent walk: a listed parent
/// covers its subdomains.
enum AdultList {
    static let refusal =
        "This site is on the adult, gambling or dating list and cannot be allowed. If it is listed by mistake, report it."

    /// nil when the bundled list is missing or fails verification.
    static let set: DomainSet? = load("adult")
    private static let others: [DomainSet?] = [load("gambling"), load("dating")]

    private static func load(_ id: String) -> DomainSet? {
        guard let listURL = Bundle.main.url(forResource: id, withExtension: "domains"),
            let sumsURL = Bundle.main.url(forResource: "checksums", withExtension: "json"),
            let list = try? Data(contentsOf: listURL),
            let sums = try? JSONSerialization.jsonObject(with: Data(contentsOf: sumsURL)) as? [String: String],
            let expected = sums["\(id).domains"]
        else { return nil }
        return try? DomainSet(artifact: list, expectedSha256Hex: expected)
    }

    /// Fails closed: with the list unavailable every name counts as listed,
    /// so nothing is allowed past it.
    static func covers(_ name: String) -> Bool {
        guard let set else { return true }
        return DecisionSnapshot.covers(set, name)
    }

    /// Adult, gambling or dating; fails closed per list, like `covers`.
    static func alwaysBlocked(_ name: String) -> Bool {
        covers(name) || others.contains { set in set.map { DecisionSnapshot.covers($0, name) } ?? true }
    }
}
