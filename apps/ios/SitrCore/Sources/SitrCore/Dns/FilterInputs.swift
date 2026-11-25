/// Exactly what the DNS filter's snapshot is built from: the lists that
/// exist and apply, and the four domain lists. Settings that give equal
/// inputs give the same snapshot, so the recovery machine (TunnelRecovery)
/// compares these to skip a reload: a household revision that changes only
/// its rev, devices or PIN, a category id with no list, or a media switch
/// for a site without a media list rebuilds nothing and keeps the cache.
public struct FilterInputs: Equatable, Sendable {
    /// List stems in the builder's order (adult, gambling, dating, Strict
    /// Search, media, opt-in), only those this bundle has.
    public internal(set) var lists: [String]
    public internal(set) var householdAllow: Set<String>
    public internal(set) var householdBlock: Set<String>
    public internal(set) var userAllow: Set<String>
    public internal(set) var userBlock: Set<String>
}

extension BlocklistBundle {
    /// Port of rebuildEngine's inputs, the same as the Safari blocker
    /// (BlockerController.enabledFragments): adult, gambling and dating
    /// always (on iOS, as on Android, any disabledCategories in the settings
    /// or the household blob are kept for other platforms and ignored
    /// here); Strict Search switched on adds its hosts; each site in `mediaOff` adds `<site>-media.domains`; each
    /// opt-in list switched on adds `<id>.domains`; a list this bundle does
    /// not have is left out.
    public func filterInputs(_ settings: TunnelSettings) -> FilterInputs {
        var stems = ["adult", "gambling", "dating"]
        if settings.strictSearch { stems.append(Self.strictSearchList) }
        stems += settings.mediaOff.sorted().map { "\($0)-media" }
        stems += Self.optionalLists.filter(settings.optionalOn.contains)
        return FilterInputs(
            lists: stems.filter { sets[$0] != nil },
            householdAllow: Set(settings.household?.allowDomains ?? []),
            householdBlock: Set(settings.household?.blockDomains ?? []),
            userAllow: Set(settings.userAllow),
            userBlock: Set(settings.userBlock))
    }

    /// The adult, gambling and dating lists are their own layer, checked
    /// before every allow entry (the Safari blocker emits them last); the
    /// other lists keep their place after the allow and block entries.
    public static let alwaysBlockLists: Set<String> = ["adult", "gambling", "dating"]

    public func snapshot(_ f: FilterInputs) -> DecisionSnapshot {
        DecisionSnapshot(
            householdAllow: f.householdAllow,
            householdBlock: f.householdBlock,
            userAllow: f.userAllow,
            userBlock: f.userBlock,
            staticBlock: f.lists.filter { !Self.alwaysBlockLists.contains($0) }.compactMap { sets[$0] },
            alwaysBlock: f.lists.filter(Self.alwaysBlockLists.contains).compactMap { sets[$0] }
        )
    }
}
