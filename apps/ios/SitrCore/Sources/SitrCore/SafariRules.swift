/// Safari content-blocker rule assembly — the iOS embodiment of the rule
/// ladder in extension/src/lib/ruleLayers.ts.
///
/// WebKit evaluates rules in order and `ignore-previous-rules` cancels only
/// EARLIER rules, so emitting weakest layer first reproduces the ladder
/// exactly (no managed layer on iOS v1):
///
///   1. static category blocks   (compiler-emitted fragments, except the
///                                adult, gambling and dating lists)
///   2. device-user blocks
///   3. device-user allows       → ignore-previous-rules
///   4. household blocks         (beats user allows: comes later)
///   5. household allows         → ignore-previous-rules (beats 1–4)
///   6. adult, gambling, dating  (LAST: no ignore-previous-rules comes after
///                                it, so no allow entry can cancel it)
///
/// Semantics preserved: allow wins within a layer; a higher layer's block
/// beats a lower layer's allow; nothing opens an adult-, gambling- or
/// dating-listed name.
/// Overflow is a surfaced error, never a truncation.
///
/// Every rule is REQUEST-level: a host-anchored `url-filter` matching a
/// request to the domain or a subdomain, whatever page it is on — parity
/// with DNR `requestDomains` and the Android DNS engine. (The earlier
/// `if-domain` shape is matched by WebKit against the TOP-LEVEL page, so
/// it only blocked visits: a frame or image from a blocked site still
/// loaded on any other page.) An allow therefore admits requests TO the
/// allowed domain, exactly as it does on the other platforms.
import Foundation

public struct SafariRule: Equatable {
    public enum Action: String {
        case block
        case ignorePreviousRules = "ignore-previous-rules"
    }

    public let urlFilter: String
    public let ifDomain: [String]?
    public let action: Action

    public init(urlFilter: String = ".*", ifDomain: [String]?, action: Action) {
        self.urlFilter = urlFilter
        self.ifDomain = ifDomain
        self.action = action
    }

    var jsonObject: [String: Any] {
        var trigger: [String: Any] = ["url-filter": urlFilter]
        if let ifDomain { trigger["if-domain"] = ifDomain }
        return ["trigger": trigger, "action": ["type": action.rawValue]]
    }
}

public enum SafariRules {
    /// Mirrors SAFARI_RULE_BUDGET and SAFARI_RULE_RESERVE in
    /// tools/compiler/src/emitSafari.ts — change them together. WebKit
    /// fails the WHOLE list above 150,000 rules; the compiler guarantees
    /// every Safari list (categories, optional lists, media lists) fits in
    /// `ruleBudget - ruleReserve` with all of them on, which leaves
    /// `ruleReserve` for the user's and household's own rules and 5,000 of
    /// headroom under WebKit's limit.
    public static let ruleBudget = 145_000
    public static let ruleReserve = 5_000

    /// The `url-filter` for one domain. Must stay byte-identical to
    /// `safariUrlFilter` in tools/compiler/src/emitSafari.ts, which emits
    /// the static category rules (golden-tested on both sides; that file
    /// documents what each part matches).
    public static func urlFilter(for domain: String) -> String {
        #"^[^:]+://+([^/]*@)?([^:/]+\.)?"#
            + domain.replacingOccurrences(of: ".", with: #"\."#)
            + #"\.?[:/]"#
    }

    /// One rule per domain — WebKit's regex subset has no alternation.
    public static func perDomain(_ domains: [String], action: SafariRule.Action) -> [SafariRule] {
        domains.map { SafariRule(urlFilter: urlFilter(for: $0), ifDomain: nil, action: action) }
    }

    /// Assemble the full blocker list from the bundled static fragments and
    /// the dynamic layers. `staticRules` are the compiler-emitted rules for
    /// the ENABLED categories, in sorted-category order.
    /// `alwaysBlock`: the adult, gambling and dating rules, emitted after
/// every allow.
    public static func build(
        staticRules: [SafariRule],
        userBlock: [String],
        userAllow: [String],
        householdBlock: [String],
        householdAllow: [String],
        alwaysBlock: [SafariRule] = []
    ) -> Result<[SafariRule], SitrError> {
        let listRules = staticRules.count + alwaysBlock.count
        // Checked separately, not as one total: a total-only check would
        // let today's user rules pass and then fail after a list update
        // grows the static part. Overflow fails the whole build — static
        // rules are never dropped and Safari keeps what it had.
        if listRules > ruleBudget - ruleReserve {
            return .failure(
                SitrError(
                    "the bundled lists need \(listRules) Safari rules (limit \(ruleBudget - ruleReserve)) — this app build is broken"
                ))
        }
        let own = userBlock.count + userAllow.count + householdBlock.count + householdAllow.count
        if own > ruleReserve {
            return .failure(
                SitrError(
                    "your allow and block lists (with the household's) hold \(own) sites; Safari has room for \(ruleReserve) — remove some"
                ))
        }
        var rules = staticRules
        rules += perDomain(userBlock, action: .block)
        rules += perDomain(userAllow, action: .ignorePreviousRules)
        rules += perDomain(householdBlock, action: .block)
        rules += perDomain(householdAllow, action: .ignorePreviousRules)
        rules += alwaysBlock
        return .success(rules)
    }

    /// Stable JSON for SFContentBlockerManager: 2-space indent, sorted keys,
    /// trailing newline — deterministic so the applied-rules checksum in the
    /// fail-visible status check is meaningful.
    ///
    /// Written byte by byte into one buffer: JSONSerialization over ~110k
    /// dictionaries plus the String round-trip peaked at ~230 MB for a
    /// 17 MB list; this peaks at the output size.
    public static func serialize(_ rules: [SafariRule]) -> Data {
        guard !rules.isEmpty else { return Data("[]\n".utf8) }
        var out = Data()
        out.reserveCapacity(rules.count * 180)
        func put(_ s: String) { out.append(contentsOf: s.utf8) }
        put("[\n")
        for (i, rule) in rules.enumerated() {
            put("  {\n    \"action\": {\n      \"type\": \"\(rule.action.rawValue)\"\n    },\n    \"trigger\": {\n")
            if let ifDomain = rule.ifDomain {
                put("      \"if-domain\": [\(ifDomain.map(jsonString).joined(separator: ", "))],\n")
            }
            put("      \"url-filter\": \(jsonString(rule.urlFilter))\n    }\n  }")
            put(i == rules.count - 1 ? "\n" : ",\n")
        }
        put("]\n")
        return out
    }

    /// A JSON string literal: quote, backslash and control characters
    /// escaped — everything else passes through as UTF-8.
    static func jsonString(_ s: String) -> String {
        var r = "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": r += "\\\""
            case "\\": r += "\\\\"
            case _ where scalar.value < 0x20: r += String(format: "\\u%04x", scalar.value)
            default: r.unicodeScalars.append(scalar)
            }
        }
        return r + "\""
    }

    /// Trigger/action keys this parser actually understands. A fragment
    /// using any OTHER key (e.g. a future "resource-type") must be
    /// rejected, not skimmed: silently dropping an unknown trigger key
    /// widens the rule — a resource-type-scoped block would degrade into a
    /// block-everything rule for those hosts. Fail visible instead.
    private static let knownTriggerKeys: Set<String> = ["url-filter", "if-domain"]
    private static let knownActionKeys: Set<String> = ["type"]
    private static let knownRuleKeys: Set<String> = ["trigger", "action"]

    /// Parse compiler-emitted fragment JSON (apps/shared/blocklists/safari).
    public static func parseFragment(_ data: Data) -> Result<[SafariRule], SitrError> {
        guard let parsed = try? JSONSerialization.jsonObject(with: data),
            let array = parsed as? [[String: Any]]
        else {
            return .failure(SitrError("ruleset fragment is not a JSON array"))
        }
        var rules: [SafariRule] = []
        for item in array {
            guard
                let trigger = item["trigger"] as? [String: Any],
                let urlFilter = trigger["url-filter"] as? String,
                let actionObject = item["action"] as? [String: Any],
                let actionType = actionObject["type"] as? String,
                let action = SafariRule.Action(rawValue: actionType)
            else {
                return .failure(SitrError("ruleset fragment has an unknown rule shape"))
            }
            let unknown = Set(item.keys).subtracting(knownRuleKeys)
                .union(Set(trigger.keys).subtracting(knownTriggerKeys))
                .union(Set(actionObject.keys).subtracting(knownActionKeys))
            if let key = unknown.sorted().first {
                return .failure(
                    SitrError(
                        "ruleset fragment uses \"\(key)\", which this app version does not understand — refusing to load a rule it would misapply"
                    ))
            }
            rules.append(
                SafariRule(
                    urlFilter: urlFilter,
                    ifDomain: trigger["if-domain"] as? [String],
                    action: action
                ))
        }
        return .success(rules)
    }
}
