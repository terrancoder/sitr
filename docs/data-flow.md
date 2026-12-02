# Sitr data flow

This document lists **every** outbound network request the extension and
the Sitr apps for iOS and Android make, every field they store, and every
retention period. It is intentionally short.

## Network requests made by Sitr clients

**Base filtering: no request to Sitr or anyone else.** The rulesets ship
inside each client — the extension package and the app binaries — and
update by republishing through the browser or app store (MV3 forbids
remote code anyway). The only traffic filtering adds is in the DNS
filters (Android, and iOS when the user turns it on): they pass the
device's own DNS lookups on to the network's resolvers and look up
SafeSearch hosts there (sections below).

**Sitr Family sync (opt-in, only when a household exists): one sync
endpoint.** A subscriber's device also contacts the claim service, a
second host (§Family subscriptions, entitlement version 2, below). Full protocol: [sync-protocol.md](sync-protocol.md); server
source: [`server/sync/`](../server/sync/).

| Endpoint | Method | Request contains | Response | Frequency |
|---|---|---|---|---|
| `https://sync.sitrshield.com/v1/blob/{householdId}` | GET / PUT (the server also accepts DELETE, but no current client sends it) | a random household id, a derived bearer credential, and an **E2E-encrypted blob the server cannot read** — no account, no email, no browsing data, no device identifiers | the same opaque blob (or a version conflict) | on settings change, once when the device leaves the household (to remove its own entry from the device list), and periodically while a household is configured: every 30 minutes on the extension (alarm) and Android (WorkManager); on iOS, on app foreground plus a background app refresh task whose earliest start is 30 minutes out, which iOS may delay |

What the operator can learn: that *some* household id synced at some time
from some IP — nothing about its members, devices, or settings, and nothing
about anyone's browsing (which never leaves the device in any tier).
Server-side retention: no request logs; write timestamps rounded to the
day; blobs idle ~18 months deleted; auth credentials stored only hashed;
IP-derived state limited to an in-memory rate limiter cleared hourly.

Devices with no household configured make **zero** sync requests, same
as always (the DNS filters' relaying is described below). If a Family subscription token is saved, every PUT carries
it in the `X-Sitr-Entitlement` header (the server checks it only when a
request creates a household) — a signed
credential minted by us that contains an expiry date and **no customer
identity** (see [sync-protocol.md](sync-protocol.md) §Entitlement; the
billing provider never sees household ids or keys, and the server
verifies tokens offline).

**Client platforms.** The table above is complete for sync on all three
clients: the extension, the iOS app, and the Android app talk to the
**same single sync endpoint**; the only other endpoint any of them has is
the claim service (§Family subscriptions, entitlement version 2). Each client
codebase has exactly one HTTP call site, with a second base URL used only
for the claim — extension:
`extension/src/lib/sync/client.ts`; iOS: the `URLSessionTransport` in
`apps/ios/Sitr/Controllers/SyncScheduler.swift` (SitrCore's `SyncClient`
holds only the protocol logic and a transport protocol, no networking);
Android: `SyncHttp.kt`. All three send only GET and PUT, and none
deletes the server blob. When a device leaves a
household it sends one more PUT of the household's state without its
own entry, so the other devices stop listing it (if the server cannot be
reached, its place stays taken; Android tries up to four times over
about 15 seconds). A device that joined but never received
the household sends nothing, neither on leaving nor when the server has
no household for its code. A guardian's "Reset device list" (in the
extension, "Refresh device list") is
an ordinary PUT that sets the list to that device alone; every device
still in use adds itself again at its next sync. The Safari build for macOS
runs the extension codebase inside Safari — same file, same single call site, a new runtime
host rather than a new call site (the macOS host app itself has no
network code at all). A device with no household configured contacts no
Sitr server on any platform, except the claim service when the user
starts a household with a Sitr Family subscription. The DNS filters (Android, and iOS when
turned on) relay the device's own DNS lookups to the network's resolvers
and look up SafeSearch hosts at those same resolvers (next sections);
they contact nothing else.

### Android DNS engine (on-device only)

The Android app filters by answering DNS queries locally inside a
VpnService. The engine inspects DNS query names **on-device only** to
decide block / allow / rewrite. Allowed queries are forwarded to the
network's own resolvers — the ones the device would use anyway — never to
a Sitr resolver or any third-party resolver. They are forwarded
unencrypted (plain UDP), so Android's automatic encrypted DNS is not used
while Sitr runs. Query names are never sent to Sitr or anyone else, never
logged, and never stored. This is a broader
technical capability than the extension's DNR engine (where the browser
matches rules and extension code never sees a hostname); see
[threat-model.md](threat-model.md) T9 for the analysis.

### iOS DNS filter (optional, on-device only)

The iOS app has an optional DNS filter, off by default. The user turns it
on in the DNS filter screen after Sitr's disclosure; the first time, iOS
then asks for permission to add a VPN configuration, lists the filter
under VPN in Settings, and shows a VPN badge in Control Center while the
filter runs. It is a local packet tunnel (`NEPacketTunnelProvider`,
target `apps/ios/SitrTunnel`, engine in
`apps/ios/SitrCore/Sources/SitrCore/Dns/`) built the same way as the
Android engine above. No remote server is involved.

- **What enters the tunnel: DNS lookups only.** The tunnel routes only
  two synthetic resolver addresses (`10.111.222.1/32` and
  `fd66:f83a:c650::1/128`) and sets them as the device's DNS servers for
  every domain. Packets to any other address never enter it, so it cannot
  see web or app traffic even in principle. A packet to those addresses
  that is not a UDP lookup on port 53 is dropped (a TCP connection
  attempt is refused with a reset).
- **What is decided on the device.** The engine reads the query name and
  type in memory and decides with the lists bundled in the app — the same
  `apps/shared/blocklists/android/` files the Android app uses, verified
  against their checksums at start — with the same settings as the
  Safari blocker, plus the opt-in encrypted-DNS list when switched on,
  and the user's and the household's own lists. The app tells the
  tunnel each time it saves settings (a Darwin notification), and the
  tunnel rebuilds its decision data. A blocked name is answered by the
  tunnel itself: `0.0.0.0` or `::` for A/AAAA, an empty answer for every other record type. An A or
  AAAA lookup of a search engine host in the SafeSearch map gets a CNAME
  to that engine's SafeSearch host plus its addresses (HTTPS, SVCB and
  ANY lookups of those hosts get an empty answer). Firefox's canary name
  `use-application-dns.net` gets an empty answer.
- **What leaves the device.** Every other lookup is forwarded unchanged
  to the resolvers the current network supplies — never to a Sitr
  resolver or any third-party resolver, and there is no fallback
  resolver. Lookups go unencrypted, over UDP port 53; a truncated answer
  is fetched again over TCP port 53 from the same resolver. A reply is
  accepted only from the resolver that was asked and only if it matches
  the query. To build a SafeSearch answer the tunnel itself looks up the
  SafeSearch host's addresses (A and AAAA), likewise unencrypted, at the
  same resolvers and
  reuses a successful answer for 5 minutes; when that fails, or while the
  network's resolvers are not yet known, it uses addresses compiled into
  the app (there are none for DuckDuckGo, whose answer is then the CNAME
  alone).
- **How the resolvers are learned.** With libresolv's `res_ninit` and
  `res_getservers`, a public API that reports the system's DNS servers
  (the system's libresolv, linked directly:
  `apps/ios/SitrCore/Sources/CResolv/CResolv.c`). At start it is read
  before the tunnel's DNS settings are applied. While they are applied,
  `res_ninit` reports only the tunnel's own address, and iOS has no
  supported way to read the network's resolvers, so when the network in
  use changes the tunnel removes its settings, reads `res_ninit` and
  applies them again (at most three tries after a network change, then
  five more over about 16 minutes if those find none, and at most three
  such windows in any minute). In that window (about half a second, up
  to a few seconds if the new network is slow to announce its DNS server,
  and up to about two seconds each time it reads that server again on
  the same network; [threat-model.md](threat-model.md) T14)
  iOS sends lookups straight to the network's resolver, as it would
  without Sitr, and they are not filtered. From the network change until
  the new resolvers are read, lookups the tunnel would forward are
  dropped (apps retry), including any already queued, never sent to the
  previous network's resolvers; if all eight tries find none, they stay
  dropped until the network changes.
- **What is stored: nothing.** No query name is written to storage or
  to a log (the one exception, test names in Debug builds, is below).
  Recent answers are kept in memory for up to 60 seconds (at most 1,024
  of them) so a repeated lookup is answered at once; they are cleared
  when the settings or the network's resolvers change and are gone when
  the tunnel stops. In Release (App Store) builds the tunnel writes
  nothing to disk and nothing to the system log: its diagnostics code is
  compiled out (`#if DEBUG`). Development (Debug) builds write a
  diagnostics file to the app's shared container, for testing on our own
  devices: counts, states, timings, memory use, error messages, the
  network's resolver and gateway addresses and interface names, and the
  decision for a fixed list of ten test names (`ProbeNames` in
  `TunnelDiagnostics.swift`) and for names under the reserved
  `.sitr-probe.test` suffix — no other name (see also Logs).
- **What the app stores about it.** Whether the user turned the filter
  on, in the app's settings on the device. iOS itself keeps the filter's
  VPN configuration ("Sitr DNS filter", server "On this device") in iOS
  Settings; turning the filter off in Sitr keeps that configuration.
- **What Sitr's servers see: nothing.** The DNS filter has no connection
  to any Sitr server; the sync endpoint above is unchanged. The network's
  resolver sees the allowed lookups and the SafeSearch host lookups, as
  it does whenever the device uses it.

How the filter combines with an encrypted-DNS profile or app, or with
iCloud Private Relay, is not yet tested ([threat-model.md](threat-model.md)
T14).

### Android child lock (on-device only)

Guard mode's accessibility service reads the text of the foreground
window, only when it belongs to Settings, an installer, the Play Store,
a system dialog or, on Xiaomi phones, the Second space and Dual apps
screens, to match it against a fixed list of screens that would switch
Sitr off (`GuardRules.kt`), and closes a match. The text is checked in
memory and discarded; nothing is stored, logged or sent. The child lock
acts only after a guardian turns it on. See [child-lock.md](child-lock.md).

### Android Reels blocking (on-device only)

The same accessibility service has a second, separate use: "Block Reels
in the Facebook app" on the Filter categories screen. It is off by
default, free, and set by the user after Sitr's disclosure dialog.

- **What Android delivers.** The service asks Android for the window
  events of the child lock's apps only (`GuardRules.packages`), plus the
  Facebook app (`com.facebook.katana`, `REELS_APPS` in `ReelsRules.kt`)
  while the switch is on. While it is off, the service receives nothing
  from Facebook.
- **What is read.** On a Facebook window event, at most once every
  250 ms, the service asks Facebook only for the screen items whose text
  or label contains the letters "reel" (case-insensitive; in the
  full-screen reel window also the Bengali label "রিল"). It does not walk
  the whole screen. For each item returned it reads the class name, the
  label and whether it is selected (`ReelsRules.decide`). Matching items
  can include post text or names that contain "reel". The disclosure
  dialog describes this more broadly ("the text and labels on that
  screen"), on purpose.
- **What it does.** If the Reels tab is the selected tab, it clicks
  Facebook's first tab (Home). If a reel is open full screen, it presses
  Back. It then shows the toast "Reels are off in Sitr".
- **What is stored: nothing.** No screen text is kept after the check:
  no log, no counter, no history, no file, no network call. Between
  events the service holds in memory only the id and class name of the
  last window that opened (for example Facebook's full-screen reel
  window), replaced by the next one and gone when the service stops.
- **Setting.** `reelsOff` in the app-private preferences, device-local
  (table below). On a child phone in a household, a guardian's setting from
  the household blob (`policy.child`) replaces it when the guardian changes it.

Explainer and limits: [reels-blocking-privacy.md](reels-blocking-privacy.md);
threat model: [threat-model.md](threat-model.md) T12.

### "Report a site" links (no request)

The "Report a site" links on every platform are ordinary links: they open
a GitHub issue form in the browser, or a message to support@sitrshield.com
in the mail app. The client itself sends nothing, so they are not
endpoints and have no row in the table above. A GitHub issue is public.

If a blocklist-update endpoint is ever added, it will appear here first,
carry nothing user-specific, and return an artifact **identical for every
user**, checksum-verified before applying. The same promise covers the
apps: today their blocklists ship inside the store-reviewed binaries and
update only through store releases.

### Family subscriptions, entitlement version 2

> In effect on the servers: the claim service has run at
> claim.sitrshield.com since 25 November 2026 (Apple receipts are checked
> there, Apple sandbox receipts accepted; website purchases are claimed
> there too), and the sync server has run the version 2 code since
> 28 November 2026. No real purchase, on the website or in Apple's
> sandbox, has yet gone through it end to end. Apple's refund notices
> (the notifications row below) do not arrive yet: their URL is not yet
> set in App Store Connect. The iOS app that sells the
> subscription (0.4.0) is not yet released. Full rules:
> [sync-protocol.md](sync-protocol.md) §Entitlement version 2.

The claim service is a second host, `claim.sitrshield.com`, a separate
service with its own storage; the sync host never receives a claim
request. Each client keeps one HTTP call site, with a second base URL
used only for the claim. The extension asks for the claim host as an optional permission
when the user enters a subscription code; the apps need no permission.
A network observer, or the DNS resolver, can see that a device contacts
the claim host: in practice, that it is the device that renews a
subscription, or tries to. After a device receives a new token, its next
sync writes the household even when nothing changed, so the token reaches
the sync server: one more `PUT` of the same kind as above. A sync server
that sends no end date (open mode, or a legacy household before a cut-over
date is set) makes clients treat the household as a version 1 household
(sync-protocol.md §What each client must do).

| From → to | Endpoint | Request contains | Response | Frequency |
|---|---|---|---|---|
| extension, Android → claim service (a guardian device, or a device creating a household; a child-role device never claims) | `POST https://claim.sitrshield.com/v1/entitlement/claim` | `source: "polar"`, the subscription code (Polar's subscription ID), the device's claim secret (32 random bytes, the same every month; it binds the subscription to one claimer), a `replace` flag (true only for a rebind the user agreed to) and a `current` flag (true when the household is lapsed). No household id, no sync credential, no other device identifier, nothing about browsing. The claim secret is a stable value, so it links one device's monthly claims, which the subscription ID already does | a signed token (plan, term, end date, random token ID; no identity), or a reason code | only on a device that holds a subscription code: (a) to create a household, and once more when the sync server refuses the token on creation; (b) at once when the device has never applied a version 2 token to its current household (a code just entered, or a legacy household); (c) once a month for every plan, in a window from 7 days before the UTC month ends to the 4th, the first attempt at a random time in its first 5 days; (d) at once when the household is lapsed, with `current: true`. While the sync server sends no end date (a version 1 server, open mode, or a legacy household before a cut-over date is set), (c) and (d) do not apply, and after (b) the device claims again only once its held token's end date has passed. Retries: a day later when the token does not move the end date, and at most once a day after `payment-pending`, `inactive` or `revoked`, or while a lapsed household's subscription is still bound to another device; with backoff after `429`, `502`, `503` or no network. When the user taps "Try again", or "Renew on this device" (a rebind with `replace: true`, offered only to create a household or when the end date is less than 2 days away, or has passed and a claim without it was refused as bound). After a `bound-to-other-device` answer, no automatic claim while the end date is in the future |
| iOS → claim service | same | `source: "apple"`, Apple's signed transaction for the Family subscription, the claim secret (32 bytes derived on the device for the household from a random base that is never sent, so the same every month for that household and different for another household), the `replace` and `current` flags. No household id | same | at purchase and household creation, then as above |
| iOS → Apple | StoreKit (Apple's own purchase flow) | whatever Apple's purchase sheet sends; Sitr adds nothing, and never sets `appAccountToken` | the signed transaction | at purchase, renewal and Restore |
| Apple → claim service | `POST https://claim.sitrshield.com/v1/entitlement/apple/notifications` | Apple's signed notification (refund, renewal, expiry, …) | empty | sent by Apple, not by any client |
| website → claim service | `GET https://claim.sitrshield.com/v1/entitlement/subscription/{checkoutId}` | the checkout ID from the welcome page | `{"code": <subscription ID>}`, or a reason code; nothing stored | once, on the welcome page after checkout (a website call, not a client one) |
| claim service → Polar | `GET /v1/subscriptions/{id}` (claims); `GET /v1/checkouts/{id}` (the exchange above and the version 1 route) | the subscription ID, or the checkout ID | status, product, interval, paid end, or the checkout's status and subscription ID; Polar also sends the buyer's details; the service keeps only the listed fields and stores and logs nothing else | one call per website claim; one per exchange; two per version 1 claim |
| iOS → iCloud Keychain (Apple) | synchronizable Keychain items | a copy of the household root secret with its household id, and a copy of the random base of the claim secret | none | written only by a device whose switch "Keep the household key in iCloud Keychain" is on (on by default); turning the switch off on any device deletes both copies (every device keeps its own key and base in use) |

Apple's signed transaction also contains the transaction ID, the
storefront country, the price and a device-verification value. The claim
service reads only the fields it checks (bundle, environment, product,
original transaction ID, expiry, revocation, ownership type, signing date)
and stores none of them.

What the claim service stores, in its own database on its own volume,
which the sync service never opens:

- per subscription that renews: a keyed hash of the subscription ID (the
  marker), a keyed hash of the claim secret it is bound to (the binder),
  and the end of the last month it claimed for (the same value for every
  subscription that claimed for that month). Deleted once its newest
  token has expired, on the 4th of the first month it did not renew for.
- per marker, only while needed: the day of the last rebind (kept 180
  days). Sandbox purchases store neither binder nor month.
- per refunded or revoked Apple transaction (and per reversed one): a
  keyed hash of its transaction ID, its expiry, the date Apple signed the
  newest refund or reversal notice and which of the two it was, kept
  until that expiry (at most about a
  year for a yearly subscription). The raw transaction ID is never
  stored or logged.
- until the version 1 cut-over: a keyed hash of each checkout redeemed on
  the version 1 claim route and its token's expiry, so it mints once per
  checkout and can repeat that same token until its expiry. Deleted at
  the cut-over.
- no token, no token ID, no claim secret, no subscription ID, no checkout
  ID, no product, no name, no email, no IP address. The operator can still
  match a website marker to a named buyer, because Polar lists every
  subscription ID for the operator; it cannot match a marker to a
  household.

Apple's signed transactions and notifications are checked with Node's
own crypto library against Apple's pinned root certificate; no call goes
to Apple.

What the sync server adds:

- per household: the entitlement's end date (`ent_exp`), the same date
  for every household that renewed in a month, and, for a test household
  made with an App Review or TestFlight purchase, the day it is deleted
  (7 days after creation).
- a table of used-token hashes with each token's end date, and no
  household id: version 2 tokens and, from deployment until the cut-over,
  version 1 tokens, which become single-use. Deleted when the token's end
  date passes.
- responses tell a household's devices its end date
  (`X-Sitr-Entitlement-Expires`).

Local items for Sitr Family subscriptions, with the same retention rules as the table below:

| Item | Where | Contains | Retention |
|---|---|---|---|
| Subscription code | extension `storage.local`; Android encrypted under the Keystore key that protects the root secret; not stored on iOS (StoreKit holds the purchase) | Polar's subscription ID | until removed by the user on a guardian device, or the device leaves the household; deleted together with the claim secret |
| Claim secret | extension `storage.local`; Android app-private preferences, encrypted under the Keystore key that protects the root secret; iOS stores only the random base: the base in use, a device-only Keychain item, and, while a device's switch is on, a copy in iCloud Keychain; it derives the claim secret from the base in use for each household. Never sent to the sync server, never in the household blob | 32 random bytes | kept with the credential, deleted with it; on iOS, which stores no credential, the base in use is kept when the device leaves and when the switch is turned off; turning the switch off removes the copy |
| Subscription token | as today; iOS App Group storage | signed token: plan, term, end date, random token ID | until replaced, or once the server shows it was applied |
| Claim state (`claimState`) | extension `storage.local`, full channel only (not in the Mac App Store build); Android app-private preferences and iOS App Group storage (`familyClaimState`), where it also holds the household's end date and whether it is lapsed. Never sent anywhere, never in the household blob | what this device knows about its own claims: the household's end date as the sync server sent it, held tokens not yet applied, the last claim refusal and its retry date, the renewal-window time, backoff | until the device leaves the household; entering or removing the code keeps only the end-date fields |
| Institutions-code notice (`claimOtherPlan`) | extension `storage.local`, full channel only; Android app-private preferences (`planNotAccepted`) | `true` after a sync round deleted the subscription code because its token was for another plan (Sitr for Institutions), so the options page can say so; nothing else | until a code is entered again, the user dismisses the notice, or the device leaves the household |
| Household end (`householdEnd`) | extension `storage.local`, every build | the household's end date as the sync server sent it, whether the household is read-only (lapsed), and whether it is a test household; no identifier | overwritten by each sync round; removed when the device leaves the household |
| Household root secret (iOS) | Keychain: the key in use, always device-only; while the switch is on, also an iCloud copy (synchronizable) | the key in use: the root secret of the household the device is in (its household id is also kept in App Group storage, which a device backup carries; the key is not); the copy: a household's root secret and its household id | the key in use: until the device leaves the household; the copy: until the switch is turned off or the user taps "Remove from iCloud Keychain" (leaving keeps it; creating or joining another household replaces it) |

## Data stored locally

| Item | Where | Contains | Retention |
|---|---|---|---|
| Protection status | `storage.local` | `active` / `inactive` + missing ruleset ids | overwritten on every check |
| Category preferences | `storage.local` | which optional categories are disabled | until changed by the user |
| Media filtering mode | `storage.local` | `off` / `greylist` / `allowlist` — the T12 image+media layer | until changed by the user |
| Opt-in lists | `storage.local` (`enabledOptionalLists`) | which off-by-default lists the user turned on (`sitr_violence`; the Android app and the iOS DNS filter also have the encrypted-DNS hosts list). The iOS app also stores its Strict Search switch (`strictSearch`). Device-local; on a child phone or child iPhone or iPad, replaced by the guardian's choice from the household blob (`policy.child`) when the guardian changes it (on iOS, the optional lists and Strict Search) | until changed by the user |
| Reels blocking (Android) | app-private preferences (`reelsOff`) | boolean: whether "Block Reels in the Facebook app" is on. Device-local; on a child phone, replaced by the guardian's choice from the household blob (`policy.child`) when the guardian changes it | until changed by the user |
| Wait before loosening | `storage.local` (`loosenDelayMinutes`, `loosenDelayRequest`) | the chosen wait (0, 5, 30, 60, 360 or 1440 minutes) and the time of a pending request — in the apps, a reading of two clocks. Device-local: never in the household blob. All three platforms | until changed or the request ends |
| Per-site allow/deny | DNR dynamic rules | domains the user chose | until removed by the user |
| Image allowlist | DNR dynamic rules | sites whose images stay visible in allowlist-only mode | until removed by the user |
| Household state | `storage.local` + DNR dynamic rules | shared allow/block lists, category config, guardian PIN hash; in the apps also the guardian's settings for child phones and lock requests with the device ids that confirmed them (`policy.child`), and each phone's last copy of them | until the device leaves the household |
| Household root secret | `storage.local` | the key material syncing is derived from — never sent anywhere | until the device leaves the household |
| Guardian PIN | `storage.local` | salted PBKDF2 hash + failed-attempt counter | until changed/removed |
| Sync status | `storage.local` | last sync result, shown on the options page | overwritten each sync |
| Subscription token | `storage.local` | signed entitlement (expiry date only, no identity) | until replaced/removed |
| Managed policy | `storage.managed` (read-only) | the organization's settings, delivered by the browser | controlled by the administrator |

The apps store the same items in platform-native storage, with the same
retention:

| Platform | Household root secret | Everything else |
|---|---|---|
| iOS | Keychain | App Group storage (shared with the content blocker extension and the DNS filter's tunnel) |
| Android | encrypted at rest under an Android Keystore key | app-private preferences |

Managed policy on Android arrives read-only via `RestrictionsManager`
([mobile.md](mobile.md)); there is no managed layer in the iOS app.

## Data transmitted about the user

None — in every tier. No URLs, no history, no device or advertising
identifiers, no telemetry,
no crash reports, no "anonymized" or "aggregate" usage data. The household
sync blob contains household *settings*, is encrypted on-device, and is
unreadable by the server. There is one `fetch(` call site in the entire
extension codebase (`extension/src/lib/sync/client.ts`) — verify by
searching the source for `fetch(`. The apps hold the same line: one HTTP
call site per client codebase (see Client platforms above).

## Logs

Developer-facing `console` output only, local to the browser. Logs never
contain visited URLs, tokens, or identifiers (enforced as a review rule).
The iOS DNS filter logs nothing in Release builds (iOS itself logs its
own VPN connect and disconnect lines). Debug builds write the tunnel's
state changes and the resolver addresses it learned to the device's
system log (subsystem `com.sitrshield.sitr.tunnel`), never a query name.
The Android app logs nothing in release builds. Debug builds write one
line per attempt to take the device off a household's list on leaving
(tag `Sitr`): the outcome and the error text, no identifier.
The sync server logs nothing per-request (see
[`server/sync/README.md`](../server/sync/README.md)).
