# App Store screenshot plan — Sitr for iPhone and iPad

*Retaken 2 December 2026 from the 0.4.0 code: see "Captured set" at the
end. The app has a tab bar (Home, Filters, Lists, Family, Screen Time), no
Gambling or Dating switches, and a purchase card on the Family tab. The
shot list below describes the current screens. Rules
(Udocs/store-review-risk-register.md, "Screenshots show real UI states
only"): every shot is a real screen of the submitted build in a state it
can actually reach. No mockups, no composited UI, and no Screen Time UI
unless the Family Controls entitlement is granted and the feature is live
in that build. Captions may sit above the screenshot on a plain
background, but each must be true of the build. Same tags as listing.md:
`[DNS]` shots only if the DNS filter ships, `[ST]` shots only with the
Screen Time entitlement.*

## Sizes

| Display | Simulator | Portrait pixels | Required |
|---|---|---|---|
| iPhone with Dynamic Island, medium display (6.3-inch) | iPhone 16 Pro / iPhone 17 Pro (or newer Pro) | 1206 × 2622 (1179 × 2556 also accepted) | **yes**: Apple requires at least one iPhone set at this size; up to 10 shots |
| iPhone 6.9-inch | iPhone 16 Pro Max (or newer Pro Max) | 1320 × 2868 (1290 × 2796 also accepted) | optional |
| iPad 13-inch | iPad Pro 13-inch (M4) | 2064 × 2752 (2048 × 2732 also accepted) | yes, because the app runs on iPad (`TARGETED_DEVICE_FAMILY = 1,2`, apps/ios/Configs/Shared.xcconfig:7). No shot 2b on iPad: there is no iPad device, and the simulator cannot run the DNS filter |

Pixel sizes and counts are from Apple's screenshot specifications as
remembered: **confirm on the App Store Connect upload page** before
capturing. Smaller sizes are scaled down from these by App Store Connect. Use the
same shots, in the same order, on both devices. Portrait on both.

## Setup before capturing

- A fresh install, opened once (so the full list is written, not the
  500-rule fallback), Safari blocker enabled, so Home is green. After
  any settings change, wait until "Updating Safari rules…" has gone
  before capturing (unless that banner is what the shot shows).
- Appearance: Light for every shot (Home → the info button → About &
  privacy → Appearance), so the
  set looks like one product. Optionally repeat the set in Dark later.
- Status bar: 9:41, full battery, full signal (`xcrun simctl status_bar
  <device> override --time 9:41 --batteryLevel 100 --cellularBars 4`).
- For the household shots: a throwaway test household with a guardian
  PIN, joined as "Guardian". Never capture a revealed pairing code: it
  is the household's root secret. After "Create household" the Family tab
  shows the new code at once, without a PIN: do not capture that state.
- The Family tab before joining may be captured: the "Join a household"
  card's footnote only says to ask the household's guardian for the
  pairing code, and names no other platform
  (apps/ios/Sitr/Views/HouseholdView.swift:137). Never with a real code
  typed in.
- Never capture a price: screenshots may not show prices (guideline
  2.3.7). The "Create a household" card shows the subscription's prices,
  so it is not captured; shot 6 uses the guardian member view instead.
- Never capture the "Debug builds only" → "Diagnostics" section of the
  DNS filter screen; it is not in a Release build. The Family shots need a
  household on local servers, which only a Debug build accepts, so the set
  is captured from a Debug build with no debug-only screen in view.

## Shot list

| # | Screen | State | Caption |
|---|---|---|---|
| 1 | Home tab (`HomeStatusView`) | Green "Protection active" card; "Enforced on this device": Adult content blocking, Gambling and Dating "Enforced", SafeSearch and YouTube Restricted Mode "Off" (SafeSearch: "not available on iOS"; `[DNS]` builds: "not available on iOS without the DNS filter"); "How this device is filtered": Safari filtering "enforced", Screen Time filter "off — optional" (`[DNS]` builds also DNS filter "off — optional"); tab bar visible | Filters in Safari, on your device |
| 2 | Safari | https://1xbet.com open, showing Safari's error page because the content blocker stopped it | Adult and gambling sites stop loading in Safari |
| 3 | Filters tab (`CategoriesView`, title "Filter categories") | The "Always on" card (adult, gambling and dating; no allow entry opens them); "Search results" closed, reading "Strict Search is off."; "Social media" open with its switches off | About 100,000 sites blocked. Adult, gambling and dating are always on. |
| 4 | Lists tab (`ListsView`, "Allow & block lists") | One or two example domains in "Always block these sites", the "Report a site" card visible below | Your own allow and block lists. Report a wrong block. |
| 5 | About & privacy, "Wait before loosening" card (`SettingsAboutView`) | Wait set to 30 minutes, a request running: status "Ready in 24:13." (any value; it counts down live) | Make loosening wait 5 minutes to 24 hours |
| 6 | Family tab, guardian device in a household (`HouseholdView`) | The member view (no price on screen, guideline 2.3.7): card "Guardian device", "2/20 devices enrolled (fair use).", last sync OK, "Show pairing code" NOT tapped, the guardian PIN card saying a PIN is set | Share lists across your family's devices, end-to-end encrypted |
| 6b | Family tab, guardian device, the "Child phones" section (new in 0.4.0) | The filters card: "Strict Search" on, then the five "Images and video off on …" switches (X, Reddit, Tumblr, Pinterest, Imgur) with one of them on, then "Block Reels in the Facebook app", "Violent and hateful sites" and "Block encrypted-DNS bypass"; below it the "Lock child phones" card. No pairing code on screen. Framing: see the note below the table | Set Strict Search and filters for your children's devices |
| 7 | About & privacy (`SettingsAboutView`) | Scrolled so "Privacy" and "Honest limits on iOS" are both visible | No account. No analytics. No ads. |

The "Create a household" purchase card is not captured: it shows prices.

**Shot 6b.** No note in the section names another platform (reworded
2 December 2026). The five media sites' names (X, Reddit, Tumblr,
Pinterest, Imgur) and "Facebook" in "Block Reels in the Facebook app" are
on screen, as the site names are in shot 3. On iPhone the "Lock child
phones" card is below the frame; the iPad frame shows it.


**Shot 1 and the Screen Time card.** Home always shows a "Screen Time
filter" card (apps/ios/Sitr/Views/HomeStatusView.swift:47, `:258-270`);
it reads "off — optional" in every build, and every screen shows a
Screen Time tab in the tab bar (RootView.swift:182-184). The risk register
forbids Screen Time UI in screenshots without the entitlement. If the
entitlement is not granted, cropping shot 1 no longer helps, because the
tab bar is in every shot: the app would have to hide the card and the tab
in such builds first. The owner decided on 2026-11-19 that Screen Time ships, so
this applies only if the distribution build fails to sign with Family
Controls. Decided the same day: shots as planned; phone shots allowed for
the Sitr app screens in this file.

[ST] Shot 8: Screen Time tab (`ScreenTimeSetupView`), the explanation and the two mode buttons, before authorization. Caption: "Optional: Apple's adult filter in other browsers too".

[DNS] Add when the DNS filter ships, after shot 2:
[DNS] Shot 2b: Home with the DNS filter on: under "How this device is filtered", DNS filter "on"; under "Enforced on this device", SafeSearch and YouTube Restricted Mode "Enforced". The file in the captured set shows the earlier Home screen and must be retaken on the phone. No VPN icon in the status bar: the phone used does not show a VPN indicator there while the filter is connected; Control Center does show a VPN badge in its status row (owner's observation, 20 November 2026). Source: real phone (iPhone 13 Pro Max), 19 November 2026, scaled from 1284 × 2778 to 1320 × 2868; its status bar is the phone's own (6:53, not 9:41). iPhone only: there is no iPad version (no iPad device; the simulator cannot run the tunnel). Caption: "Optional DNS filter for other apps, on your device".
[DNS] Shot 2c: a browser other than Safari, https://1xbet.com failing to load with the DNS filter on. **Not taken**: needs another browser app on the phone and the owner's yes. Caption: "Blocks the same sites in other apps".
[DNS] Shot 2d (optional): the DNS filter disclosure ("What it does", "What it sees", "Where lookups go", "Why iOS says VPN", "Limits") before "Turn on". Caption: "What it sees and where lookups go, before you turn it on".
[DNS] Check every caption against what the screen actually says in the submitted build.

Order: 1 to 7 (with 6b) tells the story without Screen Time or the DNS filter.
If both extras ship, keep the set at 10 or fewer (App Store Connect's
limit): drop 7 first.

## Check before upload

- Every caption is a claim: it must match listing.md and the screen.
- No shot shows another platform's name, a price or purchase link (not
  even the in-app purchase card), a pairing code, or a real person's
  data.
- iPad shots are taken on the iPad simulator, not stretched from iPhone.

## Captured set

Retaken 2 December 2026 from the 0.4.0 code (Debug build on the simulator,
local servers, status bar 9:41). PNG, no alpha channel. Each folder holds
the same eight files: 1, 2, 3, 4, 5, 6, 6b, 7.

| Folder | Size | Simulator | Needed |
|---|---|---|---|
| `screenshots/iphone-6.3/` | 1206 × 2622 | iPhone 17 Pro | required |
| `screenshots/ipad-13/` | 2064 × 2752 | iPad Pro 13-inch (M5) | required |
| `screenshots/iphone-6.9/` | 1320 × 2868 | iPhone 17 Pro Max | optional |

- Not taken: 2b and 2c (the DNS filter runs only on a real device); 2d
  and 2e (DNS filter disclosure and off state; they can be taken on the
  simulator if wanted); [ST] shot 8 (Family Controls does not run on the
  simulator).
- Differences from the table: 6 is the guardian member view on the device
  that bought the subscription, and shows "Household runs until" with a
  date one day ahead (a simulator purchase lasts a day) and "Manage
  subscription", no price; 3 and 6b show third-party site names, which
  cannot be scrolled out of view; on iPhone, 7 shows "Privacy" only, the
  iPad frame also "Honest limits on iOS"; on iPhone, 1 has the DNS filter
  and Screen Time cards partly under the tab bar.
