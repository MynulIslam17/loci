# Subscriptions — device test report (iOS)

Date: 30 Nov 2026 · Branch: `feat/iap-store-verification`

## Setup

| | |
|---|---|
| Device | iPhone 13 (physical) |
| Build | Flutter **profile** build (installed with `devicectl`, no debugger attached) |
| Store | Real **Apple Sandbox** (StoreKit configuration file **not** used) |
| Backend | Live API `https://api.lociapp.io/api/v1` |
| Accounts | One Sandbox Apple ID · Profile A = business owner with a paid plan · Profile B = a second business owner on Free |

Sandbox time is compressed: a **monthly** plan renews every **5 minutes**
and a **yearly** plan every **1 hour**. The App Store "Manage
subscriptions" page never lists Sandbox subscriptions; use
*Settings → App Store → Sandbox Account → Manage*.

Automated checks on the same code: `flutter test` → **284 passed**,
`flutter analyze` → no new issues (2 existing info notes in
`network_caller.dart`).

## Results

### Purchase, change, renew, restore, cancel

| # | Scenario | Expected | Result |
|---|---|---|---|
| 1 | Free owner opens Subscription | Free card marked "Current plan" and highlighted | ✅ Pass |
| 2 | Free → Monthly purchase | Sandbox sheet (not "Xcode"); after verify: Monthly, ACTIVE, 100 credits | ✅ Pass |
| 3 | Monthly → Yearly | Scheduled for next renewal: "Switching to Yearly" badge, banner and notice | ✅ Pass |
| 4 | Scheduled switch reaches renewal | Applies silently; the stale "Switching to…" notice disappears | ✅ Pass |
| 5 | Yearly → Monthly | Applied immediately | ✅ Pass |
| 6 | App restart / silent renewal | Current plan shown, no duplicate prompts or messages | ✅ Pass |
| 7 | Restore with nothing active | "Nothing to restore"-style message, plan unchanged | ✅ Pass |
| 8 | Restore while subscribed | Plan unchanged, no duplicate credits | ✅ Pass |
| 9 | Cancel in Sandbox settings | Stays paid with "Your plan ends on …" until the period ends, then Free | ✅ Pass — re-tested with full app restarts, see below |
| 10 | Transaction from the Xcode StoreKit environment | Rejected safely, no plan change | ✅ Pass |

### Navigation

| # | Scenario | Expected | Result |
|---|---|---|---|
| 11 | Drawer → Subscription (Free) | Plans screen | ✅ Pass |
| 12 | Drawer → Subscription (paid) | Plans screen with "Your plan … Manage" banner | ✅ Pass |
| 13 | Manage → My Subscription → Back | Returns to the plans | ✅ Pass |
| 14 | Manage → Change plan → Manage → Back → Back | Ends on Home, no duplicated screens | ✅ Pass |

### Offline

| # | Scenario | Expected | Result |
|---|---|---|---|
| 15 | Fresh launch with no internet, open Subscription | "Couldn't load your current plan" + Retry; button "Plan status unavailable" (disabled) | ✅ Pass |
| 16 | Back online | Plan loads, banner gone, no crash | ✅ Pass (the earlier "app closes" was the debug-build JIT crash when the debugger link drops; does not happen in profile/release) |
| 17 | Go offline with the plans screen open | Immediately: "You're offline · Purchases are paused…" + Retry; button "You're offline" (disabled) | ✅ Pass |
| 18 | Reconnect with the plans screen open | Plan reloads by itself, no app restart needed | ✅ Pass |
| 19 | Global "Network offline." strip | Pushes the app down; does not cover app bars or content | ✅ Pass |

### Same Sandbox Apple ID, different Loci profile

| # | Scenario | Expected | Result |
|---|---|---|---|
| 20 | Profile B opens Subscription | Free is current; "Subscribed on another Loci account" warning | ✅ Pass |
| 21 | Profile B: Restore Purchases | Rejected: "This purchase was made from a different Loci account"; stays Free | ✅ Pass |
| 22 | Profile B: select Monthly | Button "Apple ID used by another account" (disabled); no Apple sheet | ✅ Pass |
| 23 | Back to Profile A | Still Monthly, ACTIVE, credits unchanged (100 / 100, 0 used) | ✅ Pass |

### Drawer badge

| # | Scenario | Expected | Result |
|---|---|---|---|
| 24 | Free owner (Profile B) | **↑ UPGRADE** | ✅ Pass |
| 25 | Paid owner (Profile A) | **PRO** (gold) | ✅ Pass |
| 26 | Member | Lock icon (unchanged) | ✅ Unit test |
| 27 | Loading / failed / just switched account | No badge | ✅ Unit test |

### Re-subscribe and Apple ID ownership (30 Nov, afternoon)

| # | Scenario | Expected | Result |
|---|---|---|---|
| 28 | Profile A re-subscribes (Monthly) after its plan expired | Apple sheet → "You're subscribed", Monthly active, 100 credits | ✅ Pass |
| 29 | Cancel in Sandbox settings, then watch the server | "Renews on" → "Ends on" (still Monthly, PRO) → Free + UPGRADE after the period | ✅ Pass (Ends on at 10:30:39Z, still active at 10:34:29Z, Free at 10:36:19Z) |
| 30 | **Bug found:** another Loci account buys after Profile A's plan **expired** | Should be blocked before paying | ❌ Was allowed: Apple charged, then backend "already linked to another Loci account" (seen in TestFlight). Fixed: the device check now uses the first purchase of the Apple subscription, expired or not. ✅ Unit test; device check pending (needs a third Free account) |
| 31 | Fixed build: Profile A (owner) after expiry | Not blocked: "Continue with Monthly" enabled | ✅ Pass |

### Purchase timing (Profile A, Monthly, profile build, 30 Nov 10:52Z)

After Apple's "You're all set" the button now turns into **"Activating your
plan… · Payment received"** until the success screen. Measured with the
`[iap-timing]` log (debug/profile builds only):

| Step | Time |
|---|---|
| Tap → StoreKit transaction received (includes Apple's sheet and the user confirming) | 12.1 s |
| Backend verification (`POST /subscriptions/verify`) | **3.6 s** |
| Fetch subscription status (`GET /subscriptions/my`) | 1.0 s |
| Finish the transaction at Apple | 1.3 s |
| Navigate to the success screen | 0.01 s |
| **Wait after "You're all set"** | **≈ 6.0 s** |

Bottleneck: backend verification (≈ 60% of the wait; the server checks the
transaction with Apple). Finishing the transaction at Apple is second
(≈ 22%). No step was removed or reordered.

Note: TestFlight builds pay with the Apple ID signed into the App Store, while
Xcode/profile builds pay with the Sandbox tester under Settings → Developer.
Mixing both on one phone gives two different Apple IDs (here: Profile A on
the Sandbox tester, "Mynul Islam Noyon 017" Yearly via TestFlight).

## Not covered by these device tests

- Android / Google Play.
- Production App Store (only Sandbox).
- Ask to Buy / deferred purchases, billing retry and grace period,
  refunds and revocation (covered by unit tests on the client only; the
  backend side is listed in `docs/subscription_backend_requirements.md`).

## Re-test: cancel, then restart the app

Subscription `2000001271648274` (Monthly, Profile A), already cancelled in
Sandbox settings. Server replies from `GET /subscriptions/my`, read from the
app log; each restart is a full Flutter restart (all app state rebuilt,
plan fetched again from the server).

| Time (UTC) | Action | Server reply | App |
|---|---|---|---|
| 06:38:58 | App launch | `monthly`, `active`, `cancelAtPeriodEnd: true`, `currentPeriodEnd 06:42:41Z` | Monthly |
| 06:39:18 | Full restart (period still running) | Same: `monthly`, `active`, `cancelAtPeriodEnd: true` | Monthly |
| 06:42:41 | Paid period ends | — | — |
| 06:43:22 | Full restart (after period end) | `free` | Free |

Result: ✅ **Pass.** After cancelling, the paid plan stays until the end of
the paid period, including across app restarts, and turns Free only after
it. No reply returned Free early (2 × `monthly`, then 1 × `free`).
In Sandbox a monthly period is 5 minutes, so Free arrives within minutes of
cancelling — with a real monthly plan it would be up to a month.
