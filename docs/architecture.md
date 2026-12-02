# Sitr architecture

Sitr's browser client is a Manifest V3 extension. All filtering runs
**on-device** via the browser's `declarativeNetRequest` (DNR) engine. There
is no proxy, no VPN, no certificate installation, and no per-request server
call — the browser itself evaluates URL/header metadata against rulesets
bundled in the package. The native iOS and Android apps are separate engines
with the same semantics — see [Mobile engines](#mobile-engines) below.

## Layers

| Layer | Where it runs | Implementation |
|---|---|---|
| Filtering engine | Browser DNR | Static rulesets in `extension/rulesets/` |
| Bulk blocklist | On-device | "Safe" block-only rules, compiled from the public `blocklist/` sources |
| SafeSearch / YouTube | On-device | Separate "unsafe" ruleset: query-param redirects (Google `safe=active`, Bing `adlt=strict`, DuckDuckGo `kp=1`) and the `YouTube-Restrict: Strict` request header. (Bing was a host redirect to `strict.bing.com` until that host started bouncing direct HTTPS requests to the homepage — 2026-08; the DNS engines still use the host, whose VIP honors the original Host header) |
| User allow/deny | On-device | DNR **dynamic** rules + `storage.local`; never uploaded |
| Status surfacing | On-device | Service worker verifies rulesets are enabled; anything less than proof renders a red "Protection INACTIVE" badge |

## Why DNR and not a proxy

A network proxy must terminate TLS to filter by URL, which means installing a
root certificate and being *able* to read everything. DNR cannot read request
or response bodies at all — it matches on URL and header metadata inside the
browser, before the network. Choosing DNR **is** the privacy decision: the
architecture is incapable of seeing browsing content, so the privacy claim
doesn't depend on our good behavior. The Android engine and the optional
iOS DNS filter deliberately trade some of that structural purity — a DNS
filter must read query names to filter them — for system-wide coverage;
T9 and T14 in [threat-model.md](threat-model.md) state the trade and its
structural mitigations plainly.

## Rule priority ladder

Three dynamic layers sit above the static rulesets. Within a layer an
explicit allow wins; a higher layer's block beats a lower layer's allow
(managed > household > device user > static). The adult list and
SafeSearch sit above every layer: no allow entry, managed included, opens
an adult-listed site or switches SafeSearch off. On Android the gambling
and dating lists sit there too (see the portable contract below).
Implementation: `extension/src/lib/ruleLayers.ts`.

| Layer | Kind | Dynamic-rule id base | Cap | Priority |
|---|---|---|---|---|
| Media filter (greylist / blanket) | block | (static, compiler ranges) | — | **1** |
| Image allowlist | allow (`image`+`media` only) | 4,000,000 | 2,500 | **2** |
| Static blocklist (gambling, dating, opt-in lists) | block | (static, compiler ranges) | — | **5** |
| Device user | block | 1,500,000 | 4,500 | **10** |
| Device user | allow | 1,000,000 | 4,500 | **20** |
| Household | block | 2,500,000 | 4,500 | **30** |
| Household | allow | 2,000,000 | 4,500 | **40** |
| Managed (institution) | block | 3,500,000 | 4,500 | **50** |
| Managed (institution) | allow | 3,000,000 | 4,500 | **60** |
| Adult list + SafeSearch | block / redirect / header | (static, compiler ranges) | — | **100** |

Static category blocks sit at priority **5** (the adult list at 100), above the image-allowlist
band, so an image-allowlist entry (or the session-scoped escape hatch,
also priority 2) re-enables images on that site without ever overriding
a category block — a hotlinked image from a blocklisted domain stays
blocked. A device-user allow (20) still beats a gambling, dating or
opt-in-list block, which is the T5 contract (on Android it no longer
opens gambling or dating). No allow of any layer beats
the adult list or SafeSearch (priority 100); a wrongly listed adult site
is fixed through the public appeals process.

The six layer caps (6 × 4,500 = 27,000) plus the image-allowlist band
(2,500) leave **500 rules of reserved headroom**. The budget is planned
against Safari's combined dynamic+session pool of 30,000 — the binding
constraint across engines; Chrome gives session rules a separate 5,000
quota, so the headroom exists for Safari's sake. Overflow is a surfaced
error, never truncation.

## Household state and sync (Sitr Family)

Household settings (shared allow/block lists, category config, guardian
PIN hash and, on Android, the guardian's settings for child phones,
`policy.child`) are one JSON document with a monotonic `rev` counter, merged
**last-writer-wins** (rev, then timestamp, then device id) — settings
edits come only from guardian devices, and any other device writes only to add
itself to the device list, remove itself when it leaves, or (an Android
child phone) confirm a lock request, so conflicts
are rare and a lost edit is re-enterable.
Vector clocks were deliberately rejected as complexity without a customer.
Sync is optional, E2E-encrypted, and specified in
[sync-protocol.md](sync-protocol.md); a device with no household makes no
network requests at all. Planned, not yet released: Family becomes a
subscription, and a device that holds a subscription code also calls a
separate claim service ([sync-protocol.md](sync-protocol.md)
§Entitlement version 2 (planned)). Managed (enterprise) policy arrives via the
browser's own `chrome.storage.managed` and is never fetched by us — see
[institutions/deployment.md](institutions/deployment.md).

## Determinism and verification

`tools/compiler` turns the list sources — `blocklist/sources/*/domains.txt`
(hand-curated) and `imported.txt` (written by `tools/import` from pinned
snapshots of public lists), plus the opt-in lists under
`blocklist/optional/` — into DNR JSON byte-reproducibly (sorted input, fixed batching, fixed ID ranges, stable
serialization). CI compiles twice and diffs, and publishes SHA-256 checksums
(`extension/rulesets/checksums.json`) so anyone can rebuild from the public
sources and confirm the shipped artifact matches.

## Mobile engines

The native apps (`apps/ios/`, `apps/android/`) add no new semantics, and
no lists of their own except one: the opt-in list of encrypted-DNS
hosts, used only by the DNS filters (Android, and iOS). They consume the same `blocklist/` sources through the same
deterministic compiler, via two new emitters: `--safari-out` writes Safari
content-blocker JSON with layer precedence expressed as rule ordering plus
`ignore-previous-rules`; `--android-out` writes plain sorted domain lists
plus the DNS SafeSearch host map. Both are committed to
`apps/shared/blocklists/{safari,android}/` with per-directory SHA-256
checksums and the same compile-twice-and-diff CI check. Blocklists ship
inside the store-reviewed app binaries and update via store releases, same
as the extension; a signed static update endpoint is a documented future
design, not built.

| Engine | Coverage | Mechanism |
|---|---|---|
| Chrome extension | The browser | DNR static + dynamic rules |
| Safari Web Extension (macOS) | Safari | The same extension codebase and DNR rulesets, byte-identical, staged by `tools/pack/stage-safari.mjs`; Safari translates DNR into its content-blocker engine in-process |
| Safari content blocker (iOS) | Safari; WebKit browsers via optional Screen Time | Compiled content-blocker JSON; FamilyControls/ManagedSettings |
| DNS filter (Android) | System-wide | Local `VpnService`, DNS-only tun |
| DNS filter (iOS, optional) | Apps that use the system resolver | Local packet tunnel (`NEPacketTunnelProvider`, `apps/ios/SitrTunnel`), DNS-only routes |

**The portable contract.** The rule priority ladder above is the
cross-platform semantics, not a Chrome detail: managed > household >
device user > static; within a layer an explicit allow wins; a higher
layer's block beats a lower layer's allow; the adult list and SafeSearch
sit above every layer, and no allow entry opens them
(`apps/shared/fixtures/decision.json`). Android and iOS have one
exception: they treat the gambling and dating lists like the adult list.
They are always on, no allow entry opens them, and both ignore a
gambling or dating switch in the household settings (Android keeps the ids
in the blob for the extension, which keeps its switches). Every engine must reproduce the rest
— Chrome as DNR dynamic-rule priorities, Safari as rule ordering, Android
and the iOS DNS filter as an in-memory decision function evaluated per
DNS query. Conformance
fixtures at `apps/shared/fixtures/`, generated from the TypeScript
reference, pin the shared logic (sync crypto, merge, the layer gate) so
the Swift and Kotlin implementations are tested against the same vectors.

**Safari content blocker (iOS).** WebKit compiles the ruleset and
evaluates it in-process, so like DNR the app never sees browsing —
structurally, not by policy. It protects Safari only. Optional Screen
Time integration (FamilyControls/ManagedSettings) extends coverage to
WebKit browsers system-wide — Apple's adult filter plus a capped part of
the user's own block lists —
where `.individual` mode is revocable friction and only `.child` mode via
Family Sharing (parent approval required to revoke) gives real tamper
resistance. Neither layer can enforce SafeSearch; on iOS only the
optional DNS filter (below) does. T10 in
[threat-model.md](threat-model.md) states the platform limits. Safari's
format has no `requestDomains` batching, so every domain is one rule, and
WebKit rejects a whole list above 150,000 rules: the compiler fails the
build unless all lists (opt-in ones included) plus a 5,000-rule reserve for
user and household rules fit in 145,000, and the app checks the same cap.
The app assembles the active list on the device; before its first launch
the blocker serves a bundled fallback holding only the hand-curated tier.
The adult, gambling and dating rules come last, after every allow rule,
so no allow entry opens them; iOS has no switches for these lists.

**DNS filter (Android).** A local `VpnService` where the tun routes only
the synthetic resolver addresses, so exclusively DNS packets can enter it
— the engine structurally cannot see non-DNS traffic, and there is no TLS
interception. Blocked A/AAAA queries are answered NOERROR with
`0.0.0.0`/`::` rather than NXDOMAIN, because NXDOMAIN invites
search-domain retries and, in some clients, secure-DNS fallback, while an
unroutable address ends resolution cleanly and the connection fails
instantly on-device; HTTPS/SVCB (type 65) queries for blocked and
SafeSearch-mapped hosts are answered NODATA so ECH cannot carry the name
past the filter. SafeSearch is enforced by rewriting engine hosts to
their published SafeSearch counterparts, and allowed queries are
forwarded only to the network's own resolvers — never to a Sitr or
third-party resolver. The bypass and conflict surface (a fixed Private DNS hostname, a browser's
own DoH, another VPN app taking the slot, no lockdown support) is
disclosed in T9 of [threat-model.md](threat-model.md); the optional child
lock that closes it on a child's phone is in T7 and
[child-lock.md](child-lock.md).

**DNS filter (iOS, optional).** Off by default. The Android engine's
design as a local packet tunnel (`apps/ios/SitrTunnel`, engine in
`apps/ios/SitrCore/Sources/SitrCore/Dns/`): only the two synthetic
resolver addresses are routed, blocked names are answered on the device,
SafeSearch hosts are rewritten by CNAME, and allowed lookups go to the
network's own resolvers, read with libresolv's `res_ninit`. iOS has no
supported way to read those resolvers while the tunnel is up, so at each
network change the tunnel briefly removes its settings and lookups in
that window are not filtered; that, the one-VPN slot, and the fact that
Apple documents this use as unsupported are in T14 of
[threat-model.md](threat-model.md).

## DNR limits we design within

~30k guaranteed static rules (we batch 1,000 domains per rule via
`requestDomains`, so the ~100,000-domain list takes about 100 static rules
in Chrome; the iOS content blocker, at one rule per domain and 150,000
rules at most, is the binding limit on list size — see the iOS paragraph
above), 30k dynamic
rules (user rules capped at 5,000 per kind with a surfaced error), and the
unsafe ruleset is kept to a handful of hand-reviewed rules.
