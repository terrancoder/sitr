# Testing Sitr on a real device

Unit tests and the conformance fixtures prove the logic; an emulator or
simulator proves the app runs. Neither proves how the filter behaves on
a real network — carrier IPv6, captive portals, Doze, another VPN taking
the slot. This is the runbook for that last mile.

## Android

### Install

Enable **Developer options** (tap Build number seven times in Settings →
About phone), then **USB debugging**, and connect the phone.

```sh
export PATH="$HOME/Library/Android/sdk/platform-tools:$PATH"
adb devices                      # confirm the device shows as "device"
cd apps/android
./gradlew :app:installDebug      # debug signing needs no account
```

The debug build is signed with the local debug keystore, so sideloading
needs no Play account and no developer program.

### First run

Tap **Turn on protection**. Android shows its own VPN consent dialog —
that dialog is the system's, not ours, and it must be accepted by hand
on a real device (the emulator run pre-authorised it with `appops`,
which is a test shortcut, not something the app can do for itself).

### Verify filtering

Fastest check without a computer: open Chrome and load a site from
[`blocklist/sources/gambling/domains.txt`](../blocklist/sources/gambling/domains.txt)
— `bet365.com` is the usual benign test — and confirm it fails to
resolve while an ordinary site still loads.

With adb, the same checks precisely:

```sh
adb shell ping -c1 bet365.com      # blocked  -> 0.0.0.0 (ping prints 127.0.0.1)
adb shell ping -c1 example.com     # allowed  -> a real address
adb shell ping -c1 www.google.com  # rewritten -> forcesafesearch.google.com
```

Note that the system resolver caches: after changing a category or a
list, a name queried in the last few minutes may keep its old answer.
Test settings changes with a domain you have not queried yet.

Two behaviours that look like faults and are not: a query issued in the
first moment after the tunnel comes up can fail outright ("unknown
host") because the engine has not yet been handed the network's
resolvers — clients retry and it settles; and a blocked name renders as
`127.0.0.1` in `ping` output, which is how it prints the `0.0.0.0` the
engine actually answers.

### What only a real device shows

| Scenario | How to trigger | Expected |
|---|---|---|
| Another VPN takes the slot | Connect any other VPN app | Sitr's notification turns red ("turned off or replaced"), status matches |
| Fixed Private DNS | Settings → Network → Private DNS → enter a hostname | Red, with the guidance to set it to Automatic or Off. On the Android 15 and 16 devices tested, no name could be looked up while both were on ("Private DNS broken"); filtering works again at once on Automatic |
| Always-on VPN | Settings → Network → VPN → Sitr → Always-on. Leave **Block connections without VPN OFF** | Survives reboot; lockdown would break all non-DNS traffic because our tunnel carries only DNS |
| Reboot without always-on | Restart the phone | Either the service returns, or the notification says it did not — never silence |
| Doze | Leave the phone idle overnight | Filtering intact; sync may defer |
| Network handover | Walk from Wi-Fi to cellular | Upstream resolvers re-read, filtering continues |
| Captive portal | Join a hotel/airport Wi-Fi | The portal must still be reachable |
| IPv6-only carrier | A carrier on 464XLAT | Filtering works over the IPv6 resolver |
| Force-stop | Settings → Apps → Sitr → Force stop | Android removes the notification and runs nothing of ours until Sitr is opened again, so there is **no warning** in this state — no app can give one. Opening Sitr starts filtering again by itself, and Home shows "Protection active" (seen on Android 16, 0.3.0) |
| App update | `adb install -r` a newer build, or a Play update | Filtering comes back by itself within seconds, without opening the app. On Xiaomi/HyperOS this needs Autostart allowed for Sitr |
| Notifications denied | Deny the notification permission, or switch the "Protection warnings" channel off | Home shows "Warnings are switched off" with a button to notification settings |
| VPN disconnected in Settings | Settings → Network → VPN → Sitr → Disconnect | The red notification stays after the service has stopped |

## iOS

### One-time setup (before the first device build)

1. In the Apple Developer portal, register the App IDs and the group:
   `com.sitrshield.sitr`, `com.sitrshield.sitr.blocker`,
   `com.sitrshield.sitr.tunnel` (the DNS filter's packet tunnel), and App
   Group `group.com.sitrshield.sitr`. Enable the Network Extensions
   capability on `com.sitrshield.sitr` and `com.sitrshield.sitr.tunnel`.
   To build without the DNS filter (no tunnel, no Network Extensions
   entitlement), set `SITR_DNS_FILTER = NO` in
   `apps/ios/Configs/Shared.xcconfig`, or pass `SITR_DNS_FILTER=NO` to
   `xcodebuild`.
2. **Enable Family Controls (Development)** on `com.sitrshield.sitr`.
   The app requests `com.apple.developer.family-controls`, so signing
   for a device fails without it. This one is self-service; only the
   *distribution* variant needs Apple's approval
   (`Udocs/family-controls-entitlement-guide.md`). To test before then,
   the alternative is temporarily removing that key from
   `apps/ios/Sitr/Sitr.entitlements` — Screen Time is runtime-gated, so
   everything else still works.
3. Set your team, either in Xcode's Signing pane or in
   `apps/ios/Configs/Shared.xcconfig`:

   ```
   DEVELOPMENT_TEAM = ABCDE12345
   ```

### Install

```sh
xcrun devicectl list devices            # get the device UDID
open apps/ios/Sitr.xcodeproj            # select the device, press Run
```

or headless:

```sh
xcodebuild -project apps/ios/Sitr.xcodeproj -scheme Sitr \
  -destination 'platform=iOS,id=<UDID>' build
```

### First run

The blocker is off until the user enables it: **Settings → Apps →
Safari → Extensions → Sitr Blocker**. Until then the app says
PROTECTION INACTIVE, which is correct — that is the state being
reported, not a bug.

### Verify filtering

Load a blocked domain in Safari; it should fail to load while ordinary
sites work. Then check the honest-status behaviour, which matters as
much as the blocking:

| Scenario | How to trigger | Expected |
|---|---|---|
| Blocker disabled | Turn Sitr Blocker off in Settings | App shows red with the enable steps |
| Rules stale | Change a switch on the Filters tab, then background/foreground the app | Green again once Safari reloads; red "needs reload" if it did not |
| Non-Safari browser | Open the same site in Chrome for iOS | Still blocked **only** if Screen Time or the DNS filter is on; otherwise not — this is the documented limit, not a defect |
| Screen Time revoked | Turn Sitr off in Settings → Screen Time | App shows red for that row |
| Child mode | Enable Screen Time in child mode on a Family Sharing child device | Revoking requires the parent |
| SafeSearch | Search on Google | Enforced only while the DNS filter is on; **not enforced** without it. The app says so; confirm it does not claim otherwise |
| DNS filter and a network change | With the DNS filter on, switch Wi-Fi off and on | Filtering comes back each time; a lookup in the window around the change (about half a second; up to a few seconds if the network is slow to announce its DNS server; up to about two seconds each time the filter reads the network's DNS server again on the same network) can go unfiltered ([threat-model.md](threat-model.md) T14) |
| DNS filter and a settings change | With the DNS filter on, turn a switch on the Filters tab on or off | The DNS filter applies it within a few seconds; Home shows "Updating Safari rules…" until Safari has loaded the new rules (tens of seconds with the full list) |
| DNS filter switched off in iOS Settings | Flip the VPN status switch off | Home turns red with the reason; Connect On Demand may restart the filter by itself within a minute. To keep it off, Connect On Demand must be switched off too ([threat-model.md](threat-model.md) T14) |
| Always-on lists | Add a gambling site to "Always allow these sites" (Lists tab) | Refused with "This site is on the adult, gambling or dating list and cannot be allowed. If it is listed by mistake, report it." An allow entry for such a site stored by an earlier build, or in the household's allow list, does not open it in Safari or, with the DNS filter on, in another browser. Not yet tested on a device |
| Strict Search | Filters tab → "Search results" → Strict Search on; search images on Brave Search | Image results look broken in Safari and, with the DNS filter on, in another browser; text results still load; Mojeek does not load at all. Not yet tested on a device |
| Family: leave and start again | With a Sitr Family purchase, create a household, leave it, then "Create household" again, with "Keep the household key in iCloud Keychain" on and off | A second household is created: in the sandbox at once; with the switch on, after one confirmation ("Start a new household?"). In production the app asks "Start the household on this device?" (the rebind, once in 180 days); a second restart shows the date it becomes possible. Not yet tested on a device; the production rebind cannot be shown with Xcode purchases |
| Family: iCloud Keychain on two devices | Two Apple devices on one Apple Account, switch on. Device A creates or joins a household; device B joins from "Household key in iCloud Keychain". Then A leaves and starts another household, or turns the switch off | B stays in its household and keeps its key whatever A does; a device in no household is offered only the newest copy. After A turns the switch off, B keeps its claim secret's base and can still renew; a device that never had the base cannot renew ([sync-protocol.md](sync-protocol.md) §iCloud Keychain). Not yet tested on a device (needs two devices) |

### Reading the results honestly

Two observations that look like failures and are not:

- **Searching for a blocked site still returns results.** Sitr blocks the
  domain, not the search listing — follow the link and it fails. See
  [threat-model.md](threat-model.md) T11.
- **Gambling terms are unaffected by SafeSearch.** SafeSearch covers
  explicit sexual content; it was never a gambling filter. Gambling is
  handled by blocking those domains.

And one that is a real limit: on search engines with no vendor-published
safe-mode endpoint — **Brave Search** among them — SafeSearch cannot be
enforced at all, so explicit results and image thumbnails are unfiltered
there even while the destination domains stay blocked. Strict Search,
when switched on, blocks those engines' result-image servers (not yet
tested on a device); text results stay unfiltered.

## Safari Web Extension (macOS)

Build and enable per the Safari runbook (internal: `Udocs/safari.md`),
then verify **on a real
Safari 26+** — these are the platform behaviors nothing in CI can prove
(Safari has no `testMatchOutcome`, and its DNR→content-blocker
translation has known quirks):

- **V1 — SafeSearch redirect transforms.** Search on google.com — the
  result page must land with `safe=active` in the URL; bing.com/search
  must gain `adlt=strict`; duckduckgo.com must gain `kp=1`;
  youtube.com must show Restricted Mode. This is THE go/no-go: Safari's
  support for DNR redirect URLTransforms is undocumented, and if it
  fails, SafeSearch must be disclosed as unavailable on Safari (T10
  pattern), never approximated.
- **V7 — media greylist gating.** With greylist mode on, images on
  reddit.com look broken while the site loads and images elsewhere are
  untouched (`initiatorDomains` needs Safari 26).
- **Ladder checks.** A user "always allow" entry re-opens a blocklisted
  gambling test domain and leaves an adult-listed one blocked; an allow
  on google.com leaves `safe=active` in place; in allowlist-only mode an image-allowlist entry restores
  a site's images but a hotlinked blocklisted-domain image stays broken.
- **Grants are part of the proof.** Revoke the extension's access to
  google.com in Safari settings — the status must go red with the
  grants message, not stay green.
- **V8 — update behavior.** After bumping the extension version and
  rebuilding: user-disabled categories stay disabled and a chosen media
  mode stays on (the wake-time re-assert covers whichever reset
  behavior Safari actually has — undocumented, so observe and note it).
- **Badge.** Text `!`/`?` appears; colors don't (expected — the popup
  and host app carry red/green).

Hard-won gotchas for the Safari dev loop (all cost real hours once):

- **Reloading a temporary extension resets its website access** (and
  Safari's per-site records survive independently of the global "other
  websites" dropdown). After every Reload: re-grant, or nothing blocks
  and no error says why.
- **"Allow unsigned extensions" resets when Safari quits.**
- **Safari serves temporary-extension resources live from disk** — HTML
  and JS edits apply on next page open without a Reload (and without
  the permission reset). Ruleset/manifest changes DO need a Reload.
- **Never include `object` or `csp_report` in `resourceTypes`** — see
  threat-model T13; Safari drops such rules with zero diagnostics.
- **Safari's enabled-ruleset state ignores manifest `enabled: true` for
  rulesets it hasn't seen before** — the worker's wake-time re-assert
  exists precisely for this; don't bypass it.
- Verify with never-visited domains: previously-visited sites confound
  probes with caches, site service workers, and per-site permission
  records.

## Recording results

Note the OS version, device, and carrier for anything that fails —
DNS behaviour varies by carrier and OEM more than by Android version.
Anything that turns out to be a platform limit rather than a bug
belongs in [threat-model.md](threat-model.md) as a disclosed limit,
not in a bug tracker.
