# App Store listing copy — Sitr for iPhone and iPad

*Must stay consistent with docs/privacy-policy.md, the App Privacy label
(app-privacy.md beside this file), the Mac App Store listing, the in-app
text and every public statement (the six-way consistency rule,
Udocs/store-review-risk-register.md). No absolutist claims, only specific
ones a reader can check. App Store Connect renders these fields as PLAIN
TEXT: paste the lines under each heading as they are, without the tags.
The iOS app sells Sitr Family in the app, as an auto-renewing
subscription through Apple: no text here, or anywhere in the app, may
name another place to buy it (guideline 3.1.1). Apple rejects mentions of
other platforms in the listing, so none appear.*

*`[OWNER]` Do not submit this text until a sandbox purchase has created a
household on the live servers. The servers are ready: claim.sitrshield.com
has run since 25 November 2026 (sandbox receipts accepted) and the sync
server has run the version 2 code since 28 November 2026. But no real
purchase, in Apple's sandbox or on the website, has yet gone through
them; the purchase flow has passed automated tests on the simulator
against local test servers only. Also set the App Store Server
Notifications URL in App Store Connect first (refund notices). Delete
this note when that is done.*

*`[OWNER]` Two description claims are not yet tested on a device: the
Strict Search line, and "no allow entry opens them" for the adult,
gambling and dating lists (both pass unit and simulator tests only).
Test them on a phone in Safari, and with the DNS filter, before pasting;
otherwise delete the Strict Search line and the words "always on: no
allow entry opens them" (leaving "10,360 dating.").*

*`[OWNER]` The description's subscription paragraph gives the prices the
owner confirmed on 25 November 2026 (€6.99 a month, €59 a year, at
Apple's nearest price points). Check them, and the subscription's display
name ("Sitr Family" in the text; `apps/ios/Configs/Sitr.storekit` is only
local test configuration), against App Store Connect. The terms-of-use
link is the one the app's purchase card opens (`termsURL` in
`apps/ios/Sitr/Views/HouseholdView.swift`): Apple's standard licence
agreement. If Sitr publishes its own terms, change both, or enter them in
App Store Connect's licence agreement field.*

*Three line tags, each removable in one pass. Every tag starts its line
(column 0) and a line carries at most one tag; the tag applies to the
whole line.*

- *`[DNS]` — true only if the build ships the opt-in on-device DNS filter
  (SitrTunnel). Without it: delete every `[DNS]` line.*
- *`[NO-DNS]` — true only WITHOUT the DNS filter. With it: delete every
  `[NO-DNS]` line. (Keeping both sets would contradict itself.)*
- *`[ST]` — needs the Family Controls distribution entitlement. The owner
  enabled "Family Controls (Distribution)" on the app identifier on
  2026-11-18; it is not yet proven by a distribution-signed upload
  (Udocs/family-controls-entitlement-guide.md). The owner decided on
  2026-11-19 that Screen Time ships: keep the `[ST]` lines. Only if the
  distribution build fails to sign with Family Controls: delete every
  `[ST]` line.*

*Then remove the tag text itself (`[DNS] `, `[NO-DNS] `, `[ST] `) and
paste. Single-line fields (name, subtitle, promotional text, keywords)
carry no tags: they are true in every variant. Check each field's
character count, in every variant, against the limit in its heading.*

## App name (30 chars max)

Sitr — Family Content Filter

## Subtitle (30 chars max)

Blocks adult & gambling sites

## Promotional text (170 chars max)

Blocks about 100,000 adult, gambling and dating sites in Safari, on your device. No account, no analytics, no ads. The blocklist is public and the same for everyone.

## Description (4,000 chars max)

Sitr (سِتْر — "covering, protection") blocks adult, gambling and dating sites in Safari on iPhone and iPad. Built for Muslim families, it suits anyone who wants a cleaner internet without being watched.

PRIVATE BY DESIGN

[NO-DNS] • Filtering happens on your device. Safari applies Sitr's rules itself, so Sitr never sees the pages you visit.
[DNS] • Filtering happens on your device. Safari applies Sitr's rules itself, so Sitr never sees the pages you visit in Safari.
• The blocklist ships in the app, the same for every user. It is public, and every entry can be contested.
• No account, no analytics, no crash reports, no ads, no third-party SDKs.
• Public source code (MPL-2.0); the bundled lists can be checked against published checksums.

WHAT IT DOES

• Blocks about 100,000 sites in Safari: 43,884 adult, 45,811 gambling and 10,360 dating, always on: no allow entry opens them.
• An opt-in list of 258 gore and hate sites, off by default; old and incomplete, as the app says.
• Optional switches turn off all images and video on X, Reddit, Tumblr, Pinterest and Imgur (Sitr cannot tell which are explicit). Posts and text still load.
• Optional Strict Search blocks result images on search engines with no SafeSearch (Brave Search, Startpage, Mojeek, Yandex). Mojeek stops working entirely.
• Your own allow and block lists, kept on this device.
[ST] • Optional Screen Time filter: Apple's adult web filter in other browsers too, plus the first 40 sites on your block lists. On a Family Sharing child's device, turning it off needs a parent's approval.
• Optional "Wait before loosening": a loosening change waits 5 minutes to 24 hours before it can be made.
• Sitr Family (subscription): a household shares allow and block lists and a guardian PIN, end-to-end encrypted so our server cannot read them. Devices join with a pairing code. On a child's device loosening is refused (leaving needs the PIN); on a guardian's device it asks for the PIN if one is set.
• A guardian sets Strict Search, image and video switches and optional lists for all child devices.
• If Safari filtering fails, Home turns red and says why.
• "Report a site" opens a public GitHub form or your mail app; Sitr sends nothing.
[DNS] 
[DNS] OPTIONAL DNS FILTER (OFF BY DEFAULT)
[DNS] 
[DNS] It filters other apps with the same lists and settings. It is a local VPN that sees only DNS lookups; it decides on the device and logs or stores no names. It enforces SafeSearch on Google, Bing and DuckDuckGo, and Restricted Mode on YouTube; other lookups go, unencrypted, to your network's DNS server, never to Sitr. iOS lists it under VPN in Settings and shows a VPN badge. If it stops, Home turns red.

WHAT IT DOESN'T DO

No monitoring. Sitr never records, reports or shows anyone what you or your children browse. No screenshots, no location, no app lists.

HONEST LIMITS

[NO-DNS] • Sitr's lists apply in Safari and in web pages that apps open through Safari. They do not reach pages shown inside other apps' own web views.
[DNS] • Without the DNS filter, Sitr's lists apply only in Safari (and pages apps open through it).
[NO-DNS] • Other browsers and apps are not filtered by Sitr's lists.
[ST] • In other browsers, the Screen Time filter applies Apple's adult filter, not Sitr's category lists.
[DNS] • The DNS filter, and with it SafeSearch, works only while on, and not for apps with their own encrypted DNS. Lookups go unfiltered for up to a few seconds at each network change, and up to about two seconds each time it rereads the network's DNS server.
[DNS] • iOS allows one VPN at a time: another VPN app switches the DNS filter off.
[NO-DNS] • SafeSearch is not enforced on iOS: no supported iOS API can force it for every app.
• Anyone with the device passcode can switch Sitr off in Settings or delete the app. A parent's Screen Time restrictions can stop deletion; Sitr itself cannot.
• The wait and the guardian PIN slow only changes made in Sitr.
• Most entries come from public lists checked by name, so some will be wrong: use "Report a site".

SITR FAMILY SUBSCRIPTION

Filtering and joining a household are free. Creating one needs Sitr Family, which renews automatically until cancelled: €6.99 a month or €59 a year, or the App Store's local price. Cancel in your Apple Account settings.
Terms of use: https://www.apple.com/legal/internet-services/itunes/dev/stdeula/
Privacy policy: https://sitrshield.com/privacy

Source code, blocklist and appeals: https://github.com/terrancoder/sitr

## Keywords (100 chars max; comma-separated, no spaces after commas)

content blocker,parental controls,muslim,islamic,adult blocker,porn blocker,gambling,dating,privacy

*No word from the name (Sitr, Family, Content, Filter) apart from
"content", which stays in the phrase "content blocker". No Apple trademarks
(Safari, Screen Time) and no other apps' names (guideline 2.3.7). With
the DNS filter shipped, the owner may paste this alternate instead, with
"safesearch" in place of "porn blocker" (optional; the line above stays
true either way):*

[DNS] content blocker,parental controls,muslim,islamic,adult blocker,gambling,dating,safesearch,privacy

## What's New in This Version (4,000 chars max)

First release for iPhone and iPad.

*As far as I know App Store Connect does not offer this field on an
app's first version (confirm in App Store Connect); keep the line for the
record and use it from the second version on.*

## URLs

| Field | Value |
|---|---|
| Support URL | https://github.com/terrancoder/sitr/issues |
| Marketing URL | https://sitrshield.com |
| Privacy Policy URL | https://sitrshield.com/privacy |

*All three are the URLs already used in the Mac App Store listing and the
other store listings; none is new.*

The support page must show a way to contact the developer. The GitHub
issues page does; support@sitrshield.com (docs/privacy-policy.md) is the
email for anyone without a GitHub account.

## Category

- Primary: **Utilities** (matches `LSApplicationCategoryType =
  public.app-category.utilities`, apps/ios/Configs/App.xcconfig).
- Secondary: Lifestyle (optional; owner's choice).
- **Never** the Kids category, and never "Made for Kids": Sitr is a tool
  for parents and adults (app-privacy.md).

## Copyright

2026 Dooplin Apps

*App Store Connect asks for the year and the rights holder's name, and
shows the © itself (as remembered; confirm in the field's help text); the licence line (code MPL-2.0, blocklist data CC BY-SA 4.0)
belongs in the description or the app, where it already is (About &
privacy).*

## Version with subscription

The texts in this folder were rewritten on 25 November 2026 for the build
that sells Sitr Family in the app (docs/sync-protocol.md §Entitlement
version 2), and updated on 2 December 2026 for version 0.4.0 (the
guardian's settings for child devices). That version is not published,
and no real purchase has yet created a household on the live servers
(the `[OWNER]` note at the top). Still open:

- The privacy policy's section "Buying Sitr Family" was added to
  docs/privacy-policy.md on 2 December 2026; it needs the owner's
  approval and must be published at https://sitrshield.com/privacy before
  submission, because the purchase card links to that policy.
- screenshots.md: the captured set shows the earlier screens and must be
  retaken.
