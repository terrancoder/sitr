# Sitr privacy policy

*Effective: 2026-07-21; updated 2026-11-29. This policy covers the Sitr browser extension
(Chrome and Safari) and the Sitr apps for iOS, Android, and macOS. This file is the source of the published
policy; the store listings, the Chrome data-safety form, the Google Play
Data safety form, the Apple App Privacy labels, in-app text, website, and
public statements must all agree
with it.*

## The short version

All filtering happens on your device. Your browsing history never leaves
it. We run no ad network and we don't sell your data.

## What Sitr collects and transmits

Sitr transmits **no data about you**: no browsing history, no URLs, no
identifiers, no device information, no usage analytics, no crash reports.

With no household configured, the extension makes no network requests at
all, and the apps contact no server of ours (the Android app, and the iOS
app's DNS filter if you turn it on, pass your device's own DNS lookups on
to your network's resolver, described below). The
rulesets ship inside the extension and app packages and are **identical
for every user** — so we have no way to see which sites you visit.

**Sitr Family sync (optional).** If you create or join a household, the
extension or app contacts exactly one endpoint, which stores a single
end-to-end-encrypted blob of household *settings* (shared allow/block
lists, category configuration, the guardian PIN hash and, in the Android
app, the guardian's settings for child phones — never browsing data). Encryption keys are derived on your devices from a secret that is
never transmitted; the server cannot read the blob, keeps no request logs,
stores credentials only hashed, and rounds timestamps to the day. The full
wire protocol and the server's source code are public:
[sync-protocol.md](sync-protocol.md), [data-flow.md](data-flow.md),
[`server/sync/`](../server/sync/). Any future endpoint will be documented
in [data-flow.md](data-flow.md) before it ships.

## The iOS and Android apps

The apps inherit every commitment in this policy verbatim: no analytics,
no crash reports, no accounts, no advertising, no third-party code, no
browsing data transmitted, ever. Sitr Family sync works the same way in
the apps and talks to the same single endpoint.

**Android.** The app filters by DNS. It reads DNS query names on your
device — the hostnames your apps look up — to decide whether to block,
allow, or rewrite them (for SafeSearch). Those names are never
transmitted, logged, or stored; the decision happens in memory and the
name is discarded. Allowed queries are forwarded to the resolver your
device's network already uses — never to a Sitr resolver or any
third-party resolver — so your DNS traffic goes where it would have gone
without Sitr. Sitr sends those lookups without encryption, so Android's automatic encrypted DNS (Private DNS) is not used while Sitr is on, and your network operator can see the names it could already see without Private DNS.

**Android child lock (optional).** If a guardian turns on the child lock,
Sitr's accessibility service reads the text and type of the window in front of you
when it is Settings, an installer, the Play Store, a system dialog or, on
Xiaomi phones, the Second space and Dual apps screens, on
the device, to recognise the screens that would switch Sitr off — its
app info and other settings pages that show Sitr's name, uninstalling, its
VPN and accessibility settings, the VPN disconnect dialog, Developer
options, adding users, setting up or opening a private space, Second space
and Dual apps (Xiaomi), the Private DNS dialog
and the mobile network reset — and closes them. That text is checked in memory and discarded at once; it is
never stored, logged or transmitted. The guardian can switch it off at
any time with the PIN. A guardian can also turn it on or off for all
child phones in the household from their own Android phone; turning it
off there asks for the PIN too.

**Android Reels blocking (optional, off by default).** If you turn on
"Block Reels in the Facebook app" and agree to Sitr's disclosure, the
same accessibility service reads the Facebook app's screen each time it
changes, on the device, only to check whether it is Reels. This text can
include posts, names and comments. If the Reels tab or a reel opened full
screen is in front, Sitr switches Facebook to its Home tab or presses
Back. The text stays in the phone's memory only while that one screen
change is checked, then it is thrown away. Nothing is stored, logged or
transmitted, and nothing is reported to anyone: there is no history and
no counter. While the switch is off, Android sends Sitr nothing from
Facebook. The accessibility service reads no app other than Facebook and
the system screens the child lock uses. Reel previews in the feed stay
visible, and Facebook in a browser is not covered. On a child phone in a
Sitr Family household, a guardian can also turn Reels blocking on or off
from their own Android phone; it works only where the accessibility
service is on, and switching that on in Sitr shows the same disclosure.
Explainer:
[reels-blocking-privacy.md](reels-blocking-privacy.md).

**iOS.** Filtering uses Safari content-blocker rules and, when you turn
them on, Apple's Screen Time framework and Sitr's DNS filter. The content
blocker and Screen Time apply rules on the device without reporting
anything back; neither gives Sitr any visibility into your browsing. The
app uses the camera only when you tap to scan a household pairing QR
code; no image is stored or sent.

**iOS DNS filter (optional, off by default).** If you turn it on, after
Sitr's disclosure screen (and, the first time, iOS's own VPN
permission), Sitr runs a local VPN on your device that carries only DNS
lookups — the hostnames your apps look up — and no other traffic. It
reads each name on your device to decide whether to block it, rewrite it
(for SafeSearch), or let it through, using the same lists and settings
as Sitr's Safari blocker, plus an encrypted-DNS list if you turn that
on. Blocked names are answered on the device. Allowed lookups are
forwarded, unencrypted, to your current network's own DNS server — never
to a Sitr server or any third-party DNS service — and for SafeSearch
Sitr also looks up the search engine's SafeSearch address at that same
server. Your network operator can see those names, as it can whenever
your device uses the network's resolver. The VPN connects to no server,
and nothing from it is sent to us. Names are not stored or logged: the
decision happens in memory, and recent answers are kept in memory for at
most a minute so that repeated lookups are quick.

Data from the DNS filter never reaches us, and we do not sell it, use it,
or disclose it to third parties, for any purpose. The app's only use of a
lookup is to answer it on your device.

Our answers on the Google Play Data safety form and the Apple App Privacy
labels mirror this policy exactly.

## What Sitr stores on your device

Your settings: which optional categories you disabled, which opt-in lists
you turned on (such as the violence list), whether you turned on the iOS
DNS filter or Reels blocking (Android), which sites you personally
allowed or blocked, and — if you use Sitr Family — your household's shared
lists, its key material, the guardian PIN (as a salted hash) and, in the
Android app, the guardian's settings for child phones. If you
turn on "Wait before loosening", Sitr also stores
the wait you chose and the time of any pending request. These stay in
your browser's local extension storage — or, in the apps, in the app's
private local storage — are never uploaded except as the encrypted
household blob described above, and are deleted when you uninstall the
extension or app. The opt-in lists, the DNS filter setting, the Reels blocking
setting and the wait setting you choose on a device are not part of that blob:
they are never sent to us. Only the guardian's settings for child phones in
the Android app, such as their choice of opt-in lists and Reels blocking,
travel in the encrypted blob. On iPhone and
iPad, iOS includes the app's settings (not the household's encryption key)
in your own device backup, if you make one; the Android app opts out of
device backups.

**Reporting a site.** The "Report a site" links open a GitHub issue form
in your browser or a message in your mail app. Sitr itself sends nothing.
A GitHub issue is public and needs a GitHub account; an email reaches us
like any other email. On devices managed by an
organization (Sitr for Institutions), the administrator's policy is
delivered read-only through the browser's own enterprise mechanism; it can
force filtering on but cannot make Sitr report anything about you —
nothing in Sitr reports browsing, in any tier.

## Analytics and third parties

Analytics are off by default — in fact, none exist. Sitr contains no
advertising, attribution, analytics, or session-replay SDKs, and no
third-party code that transfers data. Sitr is open source — extension and
apps — so you can verify every one of these statements against the code.
The extension and the Android app's unsigned APK build reproducibly, so
you can confirm the shipped package matches the source; Apple's re-signing
makes a byte-for-byte iOS check impossible for anyone, so there we publish
tagged source, archive checksums, and byte-identical bundled rulesets you
can verify ([mobile.md](mobile.md) §Verifiability).

## Children

Sitr is a content filter and may be installed for family use. Because we
collect no personal information from anyone, we collect none from children.
Sitr Family is built to protect without surveilling: there is no browsing
report, no screenshot feed, and no location tracking of any family member,
and the household sync blob contains settings only, unreadable by us. If a
future feature ever collects personal information from children, it will
require verifiable parental consent and a revision of this policy first
(COPPA).

## Your rights (GDPR/CCPA)

We hold no personal data about you — the household blob is ciphertext we
cannot read, tied to no account, name, or email — so there is nothing for
us to access, export, correct, or delete beyond what you control directly:
leaving a household deletes its data from your device, and the server
deletes a household blob that has not been written to for 18 months. To
have it deleted sooner, email privacy@dooplin.com; the apps have no
"delete from server" button yet. We do not sell or share personal
information as defined by the CCPA. For questions:
support@sitrshield.com (product & support) or privacy@dooplin.com
(privacy & legal).

## Changes

Policy changes are made in the public repository, so every change is visible
with its full history and rationale.
