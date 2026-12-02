# App Review notes — Sitr for iPhone and iPad

*Paste the text under "Notes for the reviewer" into App Store Connect →
the version → App Review Information → Notes. Tags work as in
listing.md: every tag starts its line, one tag per line. Delete lines
starting `[DNS]` if the build has no DNS filter; delete lines starting
`[NO-DNS]` if it has one; delete lines starting `[ST]` if the Family
Controls distribution entitlement is not granted (the owner decided on
2026-11-19 that Screen Time ships, so keep them unless the distribution
build fails to sign with Family Controls). Then remove the tag
text. The `[FILL]` placeholders are for the owner on submission day.
Lines starting `[OWNER]` are notes for the owner: act on them, then delete
them; they are never pasted.
Without `[ST]`, section 3 disappears and the numbering skips it; renumber
or leave the gap.*

*If the `[ST]` lines go, the build must not carry the Family Controls
entitlement either (apps/ios/Sitr/Sitr.entitlements line 13 sets it
unconditionally today), and the app still shows a "Screen Time filter"
card on Home ("off — optional") and a Screen Time tab in the tab bar;
check what both show in the submitted build, or the reviewer will open
them and find them broken.*

*Test household: the owner supplies the pairing code and PIN separately,
from a private file that is never committed
(`Udocs/app-review-test-household-2026-11-19.md`, gitignored). Never paste a pairing code
into this repo: a code IS a household's root secret
(docs/threat-model.md T7). Generate a fresh throwaway household for each
submission, with a guardian PIN set, and put the code and PIN only in
App Store Connect's private Notes field. Creating a household on the
official server needs a Sitr Family token (on iOS, a Sitr Family
purchase); joining one does not. The
pairing code does not expire and is not single-use, and a guardian device
can show it again with the PIN.*

*Sign-in information: the app has no account and no login, so untick
"Sign-in required".*

*`[DNS]` section 5.4 claims to confirm before submitting: the Apple
Developer membership is an **Organization** account (guideline 5.4 lets
only organization accounts use the VPN API; if it is an Individual
account, ship with `SITR_DNS_FILTER = NO` and delete the `[DNS]` lines);
and China mainland is unticked in Pricing and Availability (app-privacy.md
§6).*

## Notes for the reviewer

WHAT SITR IS

Sitr is an on-device content filter for families. It blocks adult, gambling and dating websites with a public blocklist that ships inside the app and is the same for every user. It is a filter, not a monitoring tool: it records nothing, reports nothing, and has no account, no login, no analytics, no ads and no third-party SDKs. All filtering works with no network connection.

The app's own network requests are for Sitr Family only: the household sync to https://sync.sitrshield.com, which stores one end-to-end-encrypted settings blob the server cannot read, and, for a subscriber, a check of Apple's signed purchase at https://claim.sitrshield.com when a household is created and about once a month to renew it. Without a household, the app makes no network requests of its own until Subscribe or "Create household" is tapped; the Family tab asks StoreKit for the subscription's products and prices.
[DNS] The optional DNS filter (section 8) forwards the device's own DNS lookups to the network's resolver; it sends nothing to us.

1. SAFARI CONTENT BLOCKER (the core feature; no entitlement needed)

a. Open Sitr once and go through the three welcome screens (Continue, Continue, Finish). The first launch writes the full list (about 100,000 rules) for Safari; before that, Safari has only a small built-in fallback list (about 500 rules).
b. Enable the blocker: Settings → Apps → Safari → Extensions → Sitr → turn on Allow Extension. (On iOS versions before 18: Settings → Safari → Extensions → Sitr.)
c. Return to Sitr. Home (the first tab) rechecks when the app comes to the front and turns green: "Protection active", and the "Safari filtering" card under "How this device is filtered" reads "enforced". Until the blocker is on, Home shows a red "Protection inactive" with the fix. This is by design: the app never claims protection it cannot confirm.
d. In Safari, open https://1xbet.com (a gambling site). It does not load; Safari shows an error page instead.
e. Filters tab: the "Always on" card says adult, gambling and dating blocking are always on and that no allow entry opens them; there are no switches for them. To see this: Lists tab → "Always allow these sites" → type 1xbet.com → Add. It is refused: "This site is on the adult, gambling or dating list and cannot be allowed. If it is listed by mistake, report it."
f. Filters tab → Social media → turn on "Images and video off on Reddit". The change is saved at once, and Sitr shows "Updating Safari rules…" while Safari loads the new rules in the background; with about 100,000 rules this can take around 30 to 40 seconds on a phone, and it is normal. When the banner has gone, Safari holds the new rules. Turn the switch off again.
[DNS] With the DNS filter on (section 8), the filter already applies such a change within a few seconds, before Safari has finished.

[OWNER] Strict Search (section 2) and the rule that no allow entry opens the adult, gambling or dating list (1e) pass unit and simulator tests only. Test both on a phone before pasting; if Strict Search fails, delete its paragraph in section 2 and change the Strict Search steps in section 6 to use "Images and video off on Reddit".

2. OPT-IN VIOLENCE LIST AND STRICT SEARCH

[NO-DNS] Filters tab → "Optional lists" (tap to open) → "Violent and hateful sites". It is off by default and holds 258 sites; the note under the switch says the list is old and incomplete and works in Safari only. To test: with the switch off, https://14words.com (a hate site on the list) loads in Safari; turn the switch on, wait until "Updating Safari rules…" has gone, and reload: it is blocked.
[DNS] Filters tab → "Optional lists" (tap to open) → "Violent and hateful sites". It is off by default and holds 258 sites; the note under the switch says the list is old and incomplete, and applies in Safari, and in other apps while the DNS filter is on. To test: with the switch off, https://14words.com (a hate site on the list) loads in Safari; turn the switch on, wait until "Updating Safari rules…" has gone, and reload: it is blocked.
Filters tab → "Search results" (tap to open) → "Strict Search", off by default. It blocks the servers that Brave Search, Startpage, Mojeek and Yandex load result images from, because those engines offer no SafeSearch setting; the text under the switch says what it blocks and that image results there will look broken. Text results are not changed.

[ST] 3. SCREEN TIME (FAMILY CONTROLS)
[ST] 
[ST] Screen Time tab (or Home → "Screen Time filter") → "Choose a mode":
[ST] • "Protect this device (mine)" requests FamilyControls authorization for .individual. Accept the system prompt. Home's "Screen Time filter" card then reads "enforced (individual)". This applies Apple's web content filter (ManagedSettings webContent.blockedByFilter, .auto) plus up to 40 sites from the user's own block lists, in Safari and other WebKit browsers.
[ST] • "Protect a child's device (Family Sharing)" requests .child authorization. It needs a device signed in to a child's Apple Account in a Family Sharing group, and a parent's approval to enable and to revoke.
[ST] To undo individual mode: the same screen → "Turn Screen Time filtering off", or remove Sitr's access in Settings → Screen Time.
[ST] Sitr does not use DeviceActivity and has no Screen Time app extensions.

4. HOUSEHOLD PAIRING (SITR FAMILY, optional)

Joining a household is free and needs no account. (Buying Sitr Family, to create a household, is section 10.)
a. Family tab → "Join a household".
b. Enter this test pairing code: [FILL: test pairing code]. Or tap "Scan QR code" to scan the code as a QR image. The camera is used only for this scan, only after that tap.
c. Choose "Guardian" (not "Child device"), then tap Join. The app syncs straight away; the household's PIN and lists appear after that first sync ("Sync now" repeats it).

5. GUARDIAN PIN (as a guardian device in the test household)

The PIN belongs to the household; the test household has one: [FILL: test guardian PIN].
a. Filters tab → Social media → turn on "Images and video off on Reddit" (no PIN: tightening never asks). Turn it off again: a PIN sheet appears; enter the PIN and the change is made. A wrong PIN is refused, and repeated wrong PINs lock the sheet for a growing time.
b. Family tab → Pairing → "Show pairing code" also asks for the PIN.
c. Family tab → "Change the guardian PIN": type a new PIN (4–32 characters) in the "New PIN" field and tap Change PIN; Sitr then asks for the current PIN to confirm. The new PIN works on every household device once they sync.

6. WAIT BEFORE LOOSENING (takes at least 5 minutes)

a. Home → the info button at the top right → About & privacy → "Wait before loosening" card → choose 5 minutes.
b. Filters tab → "Search results" (tap to open) → turn Strict Search on (no wait: tightening), then off. An alert says the change is held; tap "Start the wait".
c. On the "Wait before loosening" card in About & privacy the status counts down ("Ready in 4:59." ...). After 5 minutes it reads "Changes open for 10:00." Turn Strict Search off again: it goes through, after the PIN.
d. While changes are still open, set the wait back to Off (turning it off is itself a loosening change, so it needs the open window and the PIN). Leave it Off before section 9, or the steps there will be held.
The wait slows changes made inside Sitr only; the screen says so.

7. REPORT A SITE

Lists tab → "Report a site". "Ask to block a site" and "Report a wrongly blocked site" open public GitHub issue forms in Safari; "Email instead" opens Mail to support@sitrshield.com. Sitr sends nothing itself; these are ordinary links and carry no data from the app.

[DNS] 8. ON-DEVICE DNS FILTER (optional, off by default)
[DNS] 
[DNS] a. Home → under "How this device is filtered" → "DNS filter" (it reads "off — optional") → "Turn on the DNS filter…". Sitr's own disclosure appears first (What it does, What it sees, Where lookups go, Why iOS says VPN, Limits). Tap "Turn on". Only then does iOS ask permission to add a VPN configuration named "Sitr DNS filter"; allow it. The row reads "on", and Control Center shows a VPN badge in its status row. In Settings → VPN the configuration shows server "On this device".
[DNS] b. To test: with the filter on, open https://1xbet.com in a browser other than Safari: it fails to load. Search https://www.google.com/search?q=test: the results page shows SafeSearch locked on, and on Home, under "Enforced on this device", SafeSearch reads "Enforced" (Google, Bing, DuckDuckGo).
[DNS] c. The same screen has an optional switch, "Block encrypted-DNS bypass", off by default.
[DNS] d. To turn it off: the DNS filter screen → "Turn off the DNS filter". Like switching a category off, it asks for the guardian PIN in the test household (on a child's device it is refused). The configuration stays, so turning it on again asks nothing. If its VPN status switch is flipped off in Settings → VPN instead, Home turns red with the reason; iOS's Connect On Demand may then restart it by itself within a minute. Sitr itself never re-enables a configuration that was disabled or removed.
[DNS] What it is: a Network Extension packet tunnel that runs entirely on the device. Its routes cover only two synthetic DNS resolver addresses (10.111.222.1 and fd66:f83a:c650::1), so only DNS packets enter it; it cannot see any other traffic. It applies the same lists and settings as the Safari blocker. Blocked names are answered on the device; for Google, Bing, DuckDuckGo and YouTube it answers with a CNAME to the vendors' own SafeSearch / Restricted Mode hosts; every other lookup is forwarded, unencrypted (plain DNS), to the DNS resolvers of the network the device is on. There is no remote server, no VPN service, no TLS interception, and no logging of names.
[DNS] Limits, shown in the app: apps with their own encrypted DNS are not covered; for about half a second at each network change, and up to a few seconds if the new network is slow to announce its DNS server, lookups are not filtered, and the same for up to about two seconds each time the filter reads the network's DNS server again on the same network; iOS allows one VPN at a time, so another VPN app switches the filter off.

9. CHILD ROLE (do this last)

A device joined as a child cannot loosen anything, by design; it can leave the household only with the household's guardian PIN (before its first sync, without one).
a. Filters tab → Social media → turn on "Images and video off on Reddit".
b. Family tab → "Leave household". Sitr asks "Leave this household?"; tap Leave, then enter the PIN.
c. Join again with the same pairing code, this time choosing "Child device". The Join card says that joining as a child device clears this device's own "Always allow" list.
d. Filters tab → turn "Images and video off on Reddit" off. It is refused: "This is managed by your guardian."
[DNS] With the DNS filter on, "Turn off the DNS filter" is refused the same way.
e. To return the device to normal: Family tab → "Leave household" → Leave, then the guardian PIN. The device leaves the household and is removed from its device list. With "Keep the household key in iCloud Keychain" on, the Family tab then shows "Household key in iCloud Keychain": a copy kept for the user's other Apple devices. It does not stop section 10.

[OWNER] Paste section 10 only after a sandbox purchase has created a household on the live servers. The servers are ready (claim.sitrshield.com since 25 November 2026, the sync server on version 2 since 28 November 2026), but no real purchase, sandbox or website, has gone through them yet; the purchase flow has been tested only on the simulator against local test servers. Do not submit the build before then: App Review will try the purchase.
[OWNER] Set the App Store Server Notifications URL (production and Sandbox) in App Store Connect before submitting (docs/sync-protocol.md §Owner's operating rules).
[OWNER] The claim service accepts sandbox purchases (switch set); turn it off again after the review (docs/threat-model.md T15, "Sandbox").
[OWNER] Check the two product IDs and the prices against App Store Connect.

10. SITR FAMILY SUBSCRIPTION (in-app purchase; after section 9)

Sitr Family is an auto-renewing subscription sold in the app, monthly (com.sitrshield.sitr.family.month) or yearly (com.sitrshield.sitr.family.year). It is needed only to create a household; filtering and joining a household are free. No Sitr account is needed: the purchase uses the Apple Account on the device (a sandbox account in review), and Sitr learns no name or email.
a. The device must not be in a household (section 9 ends that way). Family tab → "Create a household" card. It lists both products, each with its price per month or per year, its name, "Renews automatically every month until cancelled." (or "every year") and a Subscribe button, then "Restore Purchases" and links to the privacy policy and the terms of use.
b. Tap Subscribe on either product. If a household key is kept in iCloud Keychain, Sitr first asks "Start a new household?"; tap Start. Then confirm Apple's purchase sheet. The app checks the purchase with https://claim.sitrshield.com and creates the household. The Family tab then shows "Guardian device" and, under "Pairing", the new household's pairing code and its QR code, without asking for a PIN (the new household has none yet). Other devices join with that code as in section 4.
c. To restore: on a device that is not in a household, Family tab → "Restore Purchases". With an active Sitr Family purchase on the Apple Account, the card then reads "Your Sitr Family subscription is active." and offers "Create household".
d. After leaving a household (Family tab → "Leave household"), "Create household" starts a new household with the same purchase: in the sandbox at once, after the one confirmation above if a household key is kept in iCloud Keychain.
A purchase made in the sandbox creates a test household: it stays writable for at most about 25 hours unless renewed, and the server deletes it after 7 days.
A second device that joined as a child device, or whose Apple Account has no Sitr Family purchase, shows "Renewal is due. Waiting for renewal on the guardian device that renews the Family plan…" on the Family tab throughout: it does not claim, so it cannot tell a test household from one whose renewal is due. Filtering and syncing continue. The device that holds the purchase shows no such notice.

The subscription covers all of the user's devices (guideline 3.1.2(a)): it belongs to the household, not to one device. Any number of the user's devices (up to 20) join the household free with its pairing code, on any Apple Account, and get every Sitr Family feature. Only one device renews the household; the user can move that renewal to another device holding the purchase with "Renew on this device" on the Family tab (allowed once in 180 days). Restore Purchases works on every device signed in to the purchasing Apple Account.

11. GUARDIAN'S SETTINGS FOR CHILD DEVICES (optional; needs a second device)

A guardian sets Strict Search, the "images and video off" sites and the optional lists for all child devices of the household from the guardian's own device.
a. On a guardian device of the household (the device from section 10, or one joined as "Guardian" in section 4): Family tab → "Child phones". Turn on Strict Search there (no PIN: turning a setting on never asks).
b. On a second iPhone or iPad: Family tab → "Join a household", enter the same pairing code, choose "Child device", tap Join.
c. After its first sync (it syncs on joining; "Sync now" repeats it), the second device's Filters tab shows Strict Search on, and turning it off is refused: "This is managed by your guardian." Changes made later in "Child phones" reach the child device at its next sync (when Sitr is opened, or "Sync now").
The same section also lets the guardian request Reels blocking ("Block Reels in the Facebook app") and the child lock ("Lock child phones") for Android child phones; an iPhone or iPad child device applies only the three filter settings, and Sitr cannot lock an iPhone or iPad. The lock buttons stay disabled until the household has a guardian PIN.
[DNS] On an iPhone or iPad, "Block encrypted-DNS bypass" from this section works only while that device's DNS filter is on.

[DNS] GUIDELINE 5.4 (VPN API)
[DNS] 
[DNS] • The DNS filter is optional and off by default; the user turns it on.
[DNS] • Its purpose is parental control and content blocking: an on-device DNS filter. It is not a VPN service: no remote server, no change of location, no traffic tunnelled anywhere.
[DNS] • It routes only two local resolver addresses; no other traffic enters it.
[DNS] • No remote server: blocked names are answered on the device, and allowed lookups go to the network's own DNS server.
[DNS] • The DNS filter collects no data: names are decided in memory and never logged, stored or sent. The privacy policy (https://sitrshield.com/privacy) says what the filter handles and commits that we do not sell, use or disclose to third parties any data from it, for any purpose.
[DNS] • Sitr's disclosure is shown before the iOS permission prompt, and stays available on the DNS filter screen under "About the DNS filter".
[DNS] • Submitted from an organization developer account.
[DNS] • Not offered in territories that require a VPN licence: the app is not available in China mainland.

WHY EACH ENTITLEMENT AND EXTENSION EXISTS

• Safari Content Blocker extension (com.sitrshield.sitr.blocker): hands Safari the blocking rules. Safari applies them; the extension cannot see browsing.
• App Groups (group.com.sitrshield.sitr): the app writes the generated rules and settings into the shared container, and the content blocker reads the rules from there.
[ST] • Family Controls (com.apple.developer.family-controls), main app only: FamilyControls authorization (.individual and .child) and ManagedSettings web content filtering, as in section 3.
• Camera (NSCameraUsageDescription): "Sitr uses the camera only to scan a household pairing code." Used only after tapping "Scan QR code"; the system's DataScannerViewController reads the QR code, and nothing is stored or sent.
• Background fetch (BGAppRefreshTask com.sitrshield.sitr.sync): refreshes the household settings (and, for a subscriber, the subscription's monthly token), best-effort, no sooner than every 30 minutes, only while the device is in a household. With no household it does nothing.
• In-App Purchase (StoreKit): the Sitr Family subscription in section 10. The app never sets appAccountToken.
[DNS] • Network Extension, packet tunnel provider (main app and com.sitrshield.sitr.tunnel): the optional on-device DNS filter in section 8. Not a VPN service: it routes only DNS, to itself, and sends nothing to us or any third party. The app group also carries Sitr's settings to the filter.

NO ACCOUNT

There is no sign-up, login or Sitr account of any kind. Sitr Family is bought with the device's Apple Account through StoreKit, and a household is joined with a pairing code; nothing identifies a person to Sitr.

Source code: https://github.com/terrancoder/sitr
Privacy policy: https://sitrshield.com/privacy
