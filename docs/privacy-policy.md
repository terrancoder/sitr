# Sitr privacy policy

*Effective: 2026-07-21; updated 2026-12-02. This policy covers the Sitr browser extension
(Chrome and Safari) and the Sitr apps for iOS, Android, and macOS. This file is the source of the published
policy; the store listings, the Chrome data-safety form, the Google Play
Data safety form, the Apple App Privacy labels, in-app text, website, and
public statements must all agree
with it.*

## The short version

All filtering happens on your device. Your browsing history never leaves
it. We run no ad network and we don't sell your data.

## What Sitr collects and transmits

Sitr transmits **no data about your browsing or your device**: no browsing history, no URLs, no
device or advertising identifiers, no device information, no usage analytics, no crash reports.

With no household configured, the extension makes no network requests at
all, and the apps contact no server of ours (the Android app, and the iOS
app's DNS filter if you turn it on, pass your device's own DNS lookups on
to your network's resolver, described below). The one exception: to
start a household with a Sitr Family subscription, the device first
contacts our checking service (see "Buying Sitr Family"). The
rulesets ship inside the extension and app packages and are **identical
for every user** — so we have no way to see which sites you visit.

**Sitr Family sync (optional).** If you create or join a household, the
extension or app contacts one endpoint for sync, which stores a single
end-to-end-encrypted blob of household *settings* (shared allow/block
lists, category configuration, the guardian PIN hash and the guardian's
settings for child phones — never browsing data). The server keeps the
blob under a household ID derived on your devices; that ID is tied to no
account, name or email. Encryption keys are derived on your devices from a secret that is
never transmitted; the server cannot read the blob, keeps no request logs,
stores credentials only hashed, and rounds timestamps to the day. The full
wire protocol and the server's source code are public:
[sync-protocol.md](sync-protocol.md), [data-flow.md](data-flow.md),
[`server/sync/`](../server/sync/). Any future endpoint will be documented
in [data-flow.md](data-flow.md) before it ships. If you use a Sitr
Family subscription, your device also contacts our checking service,
described under "Buying Sitr Family".

## The iOS and Android apps

The apps inherit every commitment in this policy verbatim: no analytics,
no crash reports, no accounts, no advertising, no third-party code, no
browsing data transmitted, ever. Sitr Family sync works the same way in
the apps and talks to the same endpoints.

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
child phones in the household from their own Android phone, iPhone or
iPad; turning it off there asks for the PIN too.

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
from their own Android phone, iPhone or iPad; it works only where the accessibility
service is on, and switching that on in Sitr shows the same disclosure.
Explainer:
[reels-blocking-privacy.md](reels-blocking-privacy.md).

**iOS.** Filtering uses Safari content-blocker rules and, when you turn
them on, Apple's Screen Time framework and Sitr's DNS filter. The content
blocker and Screen Time apply rules on the device without reporting
anything back; neither gives Sitr any visibility into your browsing. The
app uses the camera only when you tap to scan a household pairing QR
code; no image is stored or sent. In a Sitr Family household, a guardian
can set Strict Search, the sites with images and video off, and the
optional lists for all child devices; a child iPhone or iPad applies
these settings from the encrypted household blob.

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
labels mirror this policy exactly. On Apple's label, the household ID is
declared as a User ID and the checking service's purchase record as
Purchase History; neither is linked to your identity or used for
tracking.

## Buying Sitr Family

Sitr Family is a subscription, monthly or yearly. Sitr itself has no
accounts and asks for no name or email.

**In the iOS app.** You pay Apple through the App Store. Apple handles
the payment and your Apple Account; Sitr never receives your Apple ID,
name or email. To get a token for your household, the app sends Apple's
signed record of the purchase to our checking service, together with a
secret derived on the device for your household (the same every month).
That record contains the purchase's ID numbers, the product, its dates,
your App Store country and the price. The service reads only what it
needs to check the purchase (the app, whether it is a real or a test
purchase, the product, whether it was bought or shared through Family
Sharing, the subscription's and the purchase's ID numbers, the expiry and
whether it was refunded) and keeps none of it as sent; what it derives
and stores is listed below. A purchase whose record shows a refund gets
no token. Apple can also notify our service when a purchase is refunded
or revoked; after such a notice, no further token is issued for that
purchase.

**On the website.** You pay Polar, which sells Sitr for us as merchant of
record. Polar collects your payment and contact details, and, as the
seller, we can see your order in Polar's dashboard. Polar's own privacy
policy covers what Polar does with them. After checkout you get a
subscription code: the ID Polar gives your subscription. The welcome page
gets it from our checking service, which asks Polar for it and stores
nothing. The code is not a secret from Polar or from us. In versions of
the extension and the Android app that renew by themselves, you enter it
once (the Safari version from the Mac App Store only joins households);
the device then gets each month's token by itself. Earlier versions take
a one-time token instead, which the welcome page also shows. The extension first asks your browser for permission to
contact claim.sitrshield.com; it asks only when you enter a code. The
device sends the code to our checking service together with a random
secret it makes and keeps, the same every month. The first device that
does so is tied to your subscription by that secret; another device can
take over only once in 180 days, or after the first one has stopped
renewing. Removing the code, or leaving the household, deletes the code
and the secret from the device; the subscription then stays tied to the
deleted secret until its last token expires, so a household created with
it before then needs that once-in-180-days takeover. Our checking service
sends the code to Polar and uses only the subscription's status, product,
billing interval and the end of the paid period. Polar's answer also
contains your details as a buyer; the service stores and logs none of
Polar's answer.

**What our servers store.** The checking service runs separately from
the sync server, at claim.sitrshield.com, with its own storage; the two
share no key or data. Your device contacts it only to create a household
or to renew, so someone watching your network can see that your device
renews a subscription, though not which one. While your subscription
renews, the checking service stores a keyed hash of your subscription's
ID number (a value from which the ID cannot be read back), a keyed hash
of the random secret your renewing device keeps, and the last month it
renewed for (the same for everyone who renewed for that month); it
deletes them once the last token has expired, a few days into the first
month without a renewal. If Apple notifies it that an App Store purchase
was refunded or revoked, or that a refund was reversed, it stores a keyed
hash of that purchase's ID number, its end date and the date of Apple's
notice, until that end date (at most the rest of the period paid, up to a
year). If another device took over your subscription, it stores the day,
for 180 days. Until the old version 1 tokens are retired, it also stores
a keyed hash of each checkout that received one, with that token's
expiry. It stores no name, no email, no IP address and no token. The sync
server stores, for each household, the date its subscription runs until,
which is the same date for every household that renewed that month, and
a list of used tokens (a hash and an end date each, with no household
attached), deleted when each token expires. No stored value links your
household to your subscription.

Two limits, stated plainly. Someone who holds our checking service's key
and already knows a subscription's ID number can test whether it is in
our records; for website purchases we know every subscription's ID from
Polar, so we could match each of these records to a named website buyer
(not to a household). And someone who compares copies of our databases
taken at different times can see when a household first appeared and in
which month it stopped renewing, and when a subscription started and
stopped claiming; with few subscribers such moments can be matched, and
Polar shows us when each website buyer bought and cancelled. Our servers
keep no request logs, so we do not record which device asked for which
token.

**When a subscription ends.** Your household becomes read-only: every
device keeps filtering with its last settings, and changes do not sync
until you renew. Tokens are issued per calendar month, so after a
cancellation the household keeps syncing until a few days after the end
of the month in which the paid period ended. Nothing is deleted then;
the household's encrypted blob is deleted after 18 months without a
write, as before. Purchases made by Apple's reviewers and test users
(Apple's sandbox) create test households, which are deleted after 7
days.

**Your household key in iCloud Keychain (iPhone and iPad).** The app can
keep a copy of your household's key in iCloud Keychain, together with
the random value that renews your subscription, so your other Apple
devices and a restored iPhone can rejoin and renew without the pairing
code. It is on by default, and you can turn it off in the app; turning it
off removes the copy from iCloud Keychain. The key goes to Apple's iCloud
Keychain, never to us. Anyone who can sign in to your Apple Account on a
new device and unlock iCloud Keychain gets the key, and with it the
household, just as anyone who holds the pairing code does.

## What Sitr stores on your device

Your settings: which optional categories you disabled, which opt-in lists
you turned on (such as the violence list), whether you turned on the iOS
DNS filter or Reels blocking (Android), which sites you personally
allowed or blocked, and — if you use Sitr Family — your household's shared
lists, its key material, the guardian PIN (as a salted hash) and the
guardian's settings for child phones. If you
turn on "Wait before loosening", Sitr also stores
the wait you chose and the time of any pending request. These stay in
your browser's local extension storage — or, in the apps, in the app's
private local storage — are never uploaded except as the encrypted
household blob described above, and are deleted when you uninstall the
extension or app. The opt-in lists, the DNS filter setting, the Reels blocking
setting and the wait setting you choose on a device are not part of that blob:
they are never sent to us. Only the guardian's settings for child phones,
such as their choice of opt-in lists, Strict Search and Reels blocking,
travel in the encrypted blob. If you use Sitr Family, the extension and
the Android app also store your subscription code and the random secret
that renews your subscription, the iOS app stores the random value it
derives that secret from (sent only to our checking service, as the
derived secret, and never in the household blob), and every app stores
the current token. On iPhone and iPad, iOS includes the app's settings
(not the household's encryption key) in your own device backup, if you
make one; while "Keep the household key in iCloud Keychain" is on, a
copy of the key is kept in your iCloud Keychain (see "Buying Sitr
Family"). The Android app opts out of device backups.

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

Sitr is a content filter and may be installed for family use. We collect
no personal information from children: a child's device sends us only
the encrypted household settings, and never contacts our checking
service; the record of a Sitr Family purchase concerns the adult who
bought it.
Sitr Family is built to protect without surveilling: there is no browsing
report, no screenshot feed, and no location tracking of any family member,
and the household sync blob contains settings only, unreadable by us. If a
future feature ever collects personal information from children, it will
require verifiable parental consent and a revision of this policy first
(COPPA).

## Your rights (GDPR/CCPA)

We hold almost no personal data about you. The household blob is
ciphertext we cannot read, tied to no account, name, or email. If you
subscribe, our checking service holds a keyed hash of your
subscription's ID number while the subscription renews (longer only
after a takeover by another device, or until version 1 tokens are
retired, as described above); this is pseudonymous data. Polar, as
merchant of record, holds your order for website purchases, and Apple
holds App Store purchases. To cancel, use your Apple Account's
subscription settings for an App Store purchase; for a website purchase,
use Polar's customer portal or email us. Leaving a household deletes its
data from your device, and the server deletes a household blob that has
not been written to for 18 months. To have it deleted sooner, email
privacy@dooplin.com; the apps have no
"delete from server" button yet. We do not sell or share personal
information as defined by the CCPA. For questions:
support@sitrshield.com (product & support) or privacy@dooplin.com
(privacy & legal).

## Changes

Policy changes are made in the public repository, so every change is visible
with its full history and rationale.
