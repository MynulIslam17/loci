# Community feature — review and fixes

Date: 1 Dec 2026 · Branch: `feat/iap-store-verification` (uncommitted — not committed, pushed or built for TestFlight)
Device: iPhone 18 Pro simulator, iOS 27.2, debug build · Backend: live `https://api.lociapp.io/api/v1`
Account: business owner with 6 owned communities

**Live-server rule:** rounds 1–2 created no posts, comments, poll options,
votes or memberships (no delete endpoints). On 2 Dec the owner flows were run
live on request, with clearly labelled QA content — every id is listed in
`docs/backend_issues.md` §2 for cleanup.

---

## 1. Fixes made

| # | Problem | Fix | Files |
|---|---|---|---|
| 0 | App didn't compile (`postQuestion` returned `bool` from `Future<void>`) | Composer `onSubmit` returns `Future<bool>`; text is cleared only on success (home screen updated to match) | `community_screen_controller.dart`, `shared/widgets/feed/post_input_field.dart`, `home/.../home_screen.dart` |
| 1 | A tab whose first load failed stayed blank (error only shown after a *successful* load) | Error + Retry shown whenever the tab has no items and the last load failed | `widgets/tabs/tab_body_wrapper.dart` |
| 2 | Adding a poll option could replace the whole post with a skeleton (no author/text/other options) | Service now returns only option data (`PollOptionUpdate`); controller merges it into the existing post — all options replaced, or one appended (no duplicates). Refetch only if the post isn't loaded | `community_service.dart`, `announcement_controller.dart`, `post_poll_option_controller.dart`, `community_screen_controller.dart` |
| 3 | One comment with a missing/odd `user` or `avatar` made the whole list fail (shown as "No comments yet") | Null-tolerant parsing: missing user → "Loci user", bare user id accepted, non-object entries skipped, missing `meta` tolerated | `data/models/comment_model.dart` |
| 4 | Failed comment post was silent and cleared the text; a saved comment with an unreadable reply was reported as failed | Error snackbar with the server's reason; text kept on failure; load failure shows error + Retry; send disabled when empty (44pt tap area); a saved comment is always treated as posted (author filled from the signed-in user) | `announcements_comment_controller.dart`, `shared/widgets/feed/post_comment_section.dart`, `post_comment_bottom_sheet.dart` |
| 5 | Grey broken-image icon for communities without a logo | Initials avatar ("CC", "BK", "SB"…), also used if the logo fails to load | new `widgets/community_avatar.dart`, `community_card.dart`, `shared/widgets/custom_image_container.dart` (new optional `fallback`) |
| 6 | "3 Member" / "1 Member" | `memberNoun` / `memberCountLabel`: "1 member", "3 members" | `core/utils/member_parse.dart`, `community_owner_header.dart`, `member_list_header.dart` |
| 7 | Owners saw "Join the … community to participate…" on their own communities | For owners/members the API's default invitation is replaced by "You manage this community. Post updates, offers and polls." / "You're a member…". Custom descriptions and Discover are unchanged | `community_card.dart` |
| 8 | Join QR could only be downloaded | **Share** button next to Download opens the native share sheet with the same branded QR image + invite text. Opt-in: only the community QR shows it; event/business QR sheets unchanged | `shared/widgets/qrcode_maker.dart`, `community_owner_header.dart`, `pubspec.yaml` (+`share_plus 12.0.2`) |
| 9 | Email field autocorrected addresses | Any `CustomTextField` with an email keyboard has autocorrect, suggestions and capitalisation off (**app-wide**: also login, sign-up, forgot password, referrals, meetings) | `shared/widgets/custom_text_field.dart` |
| 10 | Member search kept showing "3 Members" with 1 result | Header shows "1 of 3 members" while searching | `member_list_header.dart`, `community_member_controller.dart`, `community_member_screen.dart` |
| 11 | *(found while testing)* Search boxes autocorrected names — "noyon" became "not on" → 0 results | New `autocorrect` option on `CustomTextField` (default unchanged); off for the communities, member and tab searches | `custom_text_field.dart`, `community_search_bar.dart`, `all_community_screen.dart` |
| 12 | Scanning a community's join QR did nothing useful (sent to `/connections/scan`) | See §2 | `qr_code/.../my_qr_code_controller.dart`, new `community/domain/community_qr_code.dart`, `qr_scan_tab.dart` (hint text) |

Not changed: API contracts, endpoints, request bodies, subscription/paywall handling, roles and permissions.

## 2. Community QR joining (investigation + change)

**Findings (from live responses this session):**
- Community join codes from both `GET /communities/:id` (`qrCode`) and `GET /communities/:id/qr` are plain strings starting with `COMMUNITY-` (e.g. `COMMUNITY-0A4EC9F7`, `COMMUNITY-SUNRISE-<uuid>`).
- Personal connect codes from `GET /connections/my-qr` are signed tokens `<base64 JSON>.<signature>` with `entityType: "user"` — they never start with `COMMUNITY-`.
- The Discover "Join" button already sends the same `COMMUNITY-…` code to `POST /communities/join {qrCode}`.

**Change:** the existing Connect scanner (Menu → My QR-Code → Scan QR) now sends codes starting with `COMMUNITY-` to the existing `POST /communities/join {qrCode}` (via `CommunityService.joinCommunity`), closes the scanner and shows the server's message. Everything else still goes to `/connections/scan` unchanged. "Already a member" replies are shown as info, and a failed join restarts the camera. The hint now reads "Point your camera at a member's or community's QR code". No new API contract.

**Not done (needs a decision/backend):** QR codes are plain text, so the iPhone Camera app can't open Loci from them — that needs a deep-link URL format agreed with the backend (see §4). The scanner only lives under My QR-Code; there's no scan button on the Communities screen yet.

## 3. Test results

**Automated (mocked API, nothing sent to the server):**
- `test/features/community/community_fixes_test.dart` — 22 tests: malformed comments, failed/successful/void comment send, empty send blocked, comment load error + Retry, poll option merge (single-option and full-post responses, duplicates, unknown post), tab first-load error + Retry recovery, empty state, labels, initials, owner text, member search header. The tab test was confirmed to **fail on the old logic**.
- `test/features/community/community_qr_join_test.dart` — 6 tests: code detection, community code → join (not connect), personal code → connect, already-a-member, failed join.
- **Full suite: `flutter test` → 396 passed, 0 failed.** `flutter analyze` → no new issues (the 2 existing info notes in `network_caller.dart`).

**On the simulator (live API, read-only):**

| Check | Result |
|---|---|
| My communities: initials avatars (CC, BK, BX, SB) | ✅ |
| Owner card text; Discover keeps "Join…" invitation | ✅ |
| Header "1 Member" (1) / members header "3 members" | ✅ |
| Member search "noyon" → stays "noyon", "1 of 3 members" | ✅ |
| QR sheet: Share + Download; Share opens iOS share sheet with QR image + text | ✅ |
| Add-member email field: no autocorrect/prediction bar | ✅ |
| Comment sheet: send dimmed when empty, active with text | ✅ (not sent) |
| Connect scanner shows new hint | ✅ (simulator has no camera; join path covered by tests) |

Not exercised live (by your rule or simulator limits): actually posting a comment/poll option/vote, joining, the network-failure tab state (would need the Mac offline) — all covered by the mocked tests above. Re-check on a device once delete endpoints exist.

## 4. Backend — missing APIs and response inconsistencies

**Missing endpoints**
- `DELETE /community-announcements/:id` and edit (`PATCH`) — owners can't remove or fix a post; test data can't be cleaned up.
- `DELETE /community-announcements/:id/comments/:commentId` — no way to remove a comment.
- `DELETE` (or `POST …/leave`) for leaving a community — members can't leave; a test join can't be undone.
- Un-RSVP for events shared in a community (only "going" can be sent).
- Report post/comment.
- Community preview for non-members (Discover cards can't be opened before joining).
- Deep-link format for join QR codes (e.g. `https://lociapp.io/c/<code>`) so phone cameras open the app; the app would then route it to `POST /communities/join`.

**Response inconsistencies / to confirm**
- `POST /community-announcements/:id/poll-options`: app handles both "full announcement" and "single option" replies — please confirm which one is returned and keep it stable.
- Comment payloads: confirm `user` is always populated (`_id`, `name`, `avatar`); deleted users should come back as a placeholder rather than `null`.
- `POST …/comments` reply: confirm `data` is the created comment with `user` populated.
- ~~`POST /communities/join`: reply only has `message`~~ — resolved: it now returns the joined community (seen 2 Dec).
- Join error wording: "already a member" should be a distinct status/code rather than text the app has to match.
- Community list vs detail use different shapes: list `id`/`totalMembers`/`image`, detail `_id`/`memberCount`/`business`; announcement owner id is read from 6 possible keys and `qtype`/options/`postedAs` from several aliases. One documented contract would remove these guesses.
- `GET /community-announcements/:cid/all-activity` ("Activity announcements retrieved") lists activity *announcements*, not shareable activities. The picker no longer uses it; if a dedicated "activities this community can share" endpoint is wanted, it should return the business's events/routes/raffles.
- `GET /community-members/:cid/export` should send `text/csv; charset=utf-8` (non-ASCII names).

**Data issues seen**
- "betopia Community" appears twice in My communities.
- A community whose owner is inside shows 0 members — confirm whether the owner should be counted.
- Apple-relay sign-ups show random names ("smgpyft6kh") — set a fallback display name at sign-up.

## 5. Second round — remaining UX items (done)

| # | Problem | Fix | Files |
|---|---|---|---|
| 13 | Community name shown twice (app bar + header) | Header hides the name when the app bar already shows it (still shown if the app bar fell back to "Community") | `community_header_identity.dart`, `community_screen_header.dart`, `community_screen_body.dart`, owner/member headers |
| 14 | Post text in teal looked like a link | Body text uses the normal text colour; "See more/See less" uses the accent. **Shared widget — home feed changes too** | `shared/widgets/feed/expandable_text.dart` |
| 15 | Member rows said just "QR Code" / "Email Invite" | "Joined via QR code" / "Invited by email" | `member_card.dart` |
| 16 | Create announcement: a validation error stayed after switching type | The form is rebuilt on type change (typed text kept) | `create_announcement_screen.dart` |
| 17 | Activity picker empty until you type; slow replies could show results for an older query or type | Tapping the field lists the community's activities of that type (same endpoint, no `search`); clearing the box shows the full list; stale replies dropped; error + Retry; "No events to share yet" when there are none; autocorrect off | `search_activity_controller.dart`, `create_announcement_controller.dart`, `create_announcement_activity_section.dart` |
| 18 | Header had no error state when `GET /communities/:id` failed ("Community", 0 members, dead buttons, empty QR) | "Couldn't load community details" + Retry in owner and member headers; QR button refuses an empty code with a message | new `community_header_error.dart`, `my_community_controller.dart`, `community_owner_header.dart`, `community_member_header.dart` |
| 19 | Offer save button ~36pt | 44pt touch target with an accessibility label | `offer_card.dart` |
| 20 | **My QR-Code opened on the wrong page**: after visiting "My QR", reopening showed the Scan page (camera off) while the bar said "My QR", until you switched tabs | The page view opens on the remembered tab | `qr_code/presentation/pages/my_qr_code_screen.dart` |

**Comment sheet line:** the thin grey line above "No comments yet" is not drawn by any Flutter widget (checked with a live render/widget tree dump: the sheet is the top layer, opaque, and nothing sits there; its position changes between screenshots). It looks like a simulator rendering artifact — please check on a real phone; if it shows there, send a screenshot.

**Tests:** `test/features/community/community_ux_test.dart` — 7 tests (picker initial list, stale-reply guard ×2, clear → full list, header error + Retry, name not repeated, text colours). Full suite: **403 passed**. `flutter analyze`: only the 2 existing notes.

**Simulator (live, read-only):** header shows name once and "3 Members"; feed text dark; "Joined via QR code"; error cleared after Notice → Offer; picker lists immediately for Event/Route/Raffle (this business has none, so "No …s to share yet"); My QR-Code reopens on the last tab (both directions).

| 21 | Member search showed no loading state: the old list stayed on screen (or "No matching members" appeared early) while the server searched | Shimmer from the first keystroke until the latest search returns (also when clearing); pull-to-refresh unchanged; stale replies don't end it | `community_member_controller.dart`, `community_member_screen.dart`, test `member_search_shimmer_test.dart` (6 tests) |

| 22 | Offer image opened the Files app (`AppFilePicker` with extensions) | Uses the app's shared Camera / Photo Library sheet (`AppImagePicker`, same as raffles/activities/profile); photos incl. HEIC are converted to JPEG for the API | `create_announcement_screen.dart` |
| 23 | Attached image showed a generated file name (`loci_upload_….jpg`) | 16:9 photo preview with Change / Remove (44pt); PDFs/docs keep the file card | `shared/widgets/attachment_picker_field.dart` (only used here), test `attachment_preview_test.dart` |
| 24 | **Activity picker always empty** ("No activity found"): it called `GET /community-announcements/:cid/all-activity`, which returns activities *already announced* in the community — so nothing could ever be picked for a first announcement | Picker lists the community business's own events / routes / raffles from the existing `GET /events`, `/routes`, `/raffles?businessId=&search=&page&limit=` (same endpoints as Explore Activities). The business id comes from the loaded community (or `GET /communities/:id` once). Publishing unchanged: `activityRefType` + `activityId` = the item's `_id` | `community_repository.dart`, `community_service.dart`, `activity_model.dart` (`fromOwnActivity`), `search_activity_controller.dart`, test `activity_picker_test.dart` |

Only the community business's items are shown: the server filters by `businessId`, and the app also drops any item whose owner (`organizerBusiness` on events/routes, `sponsor` on raffles) is a different business.

Verified live in Z-Car Decoration Community (business `6a717bbd…`), nothing published by the checks: Event → "QA test event - please ignore" (Gulshan · 02/12/2026); search "zzz" → `…&search=zzz` → "No activities found"; Route → "QA test route" (Banani · Opens 9:35 AM); Raffle → "QA raffle test" (1 Dec – 2 Dec), selected → "Selected" card, then cleared. Every list item's owner id matched the community's business. A route announcement published by hand from the simulator at 17:00 sent `activityRefType: route`, `activityId: 6b0e40b2…` (the QA test route's `_id`) and `businessId: 6a717bbd…` — the existing publish contract.

Tests: `test/features/community/activity_picker_test.dart` (15) — request ordering, one business lookup, retry after a failed lookup, per-type URL + `businessId`/`search` params, other-business items dropped, and for Event/Route/Raffle the picked `_id` and type reaching `POST /community-announcements` unchanged (through the real repository/service with a fake network layer).

Member search is server-side: `GET /community-members/:cid?page&limit&searchTerm=` (400 ms debounce).

Still open: none of the listed UX items. Backend items in §4 are unchanged.

## 6. Third round — end-to-end as owner (2 Dec 2026)

All backend findings from this round are in **`docs/backend_issues.md`**.

**Checked live on the simulator** (Z-Car Decoration Community unless noted):

| Flow | Result |
|---|---|
| Communities list, server search (`&search=`), My/Discover tabs | ✅ |
| Post a poll (owner, posts as business with Moderator badge) | ✅ 201 |
| Mention a business → poll option; duplicate rejected by API | ✅ 201 / 400 |
| Vote, reopen shows "Already Voted", change vote to another option | ✅ 200 |
| Comment on poll / notice / offer / activity; like and unlike | ✅ |
| Notice (validation, publish, search) | ✅ |
| Offer with photo from the library (JPEG upload), save offer image, offer search | ✅ |
| Activity announcement (event) and RSVP "going" | ✅ |
| Members: list, search ("1 of 3 members"), CSV export dialog, add-member validation | ✅ |
| Add member with an email that has no account | ✅ after fix (#28) |
| Join QR code sheet (Share / Download) | ✅ |
| Join from Discover (same `POST /communities/join` as a QR scan) → member view | ✅ |
| Member view hides Announcement / member management | ✅ |
| Rapid back-swipes while opening communities (crash scenario) | ✅ 0 errors |

Not run live: scanning a join QR with the camera (simulator has none — join
path tested through Discover and in `community_qr_join_test.dart`); removing a
member (would remove a real person); posting as a member in another business's
community (same endpoint as the owner's post).

**Fixes**

| # | Problem | Fix | Files |
|---|---|---|---|
| 25 | Red screen "setState() or markNeedsBuild() called during build" when opening a community during a back-swipe: the page reset shared controllers (community, feed, search) from `initState`, marking other screens' `Obx` dirty mid-build | Plain fields are set in `initState` (`configure`); loading/resetting shared state starts right after the first frame (`load`). Same for Members, Create announcement, the comment sheets and the business-mention sheet | `community_screen.dart`, `community_screen_controller.dart`, `community_member_screen.dart`, `create_announcement_screen.dart`, `post_comment_bottom_sheet.dart`, `business_mention_bottom_sheet.dart` |
| 26 | `setState` used for UI state in Community | Replaced with reactive state (`Rx` + `Obx`): form key, communities tab hint, add-member submitting, offer download, poll mention field, mention search text. No `setState` left in Community | same files + `all_community_screen.dart`, `add_community_member_sheet.dart`, `offers_tab.dart`, `poll_mention_field.dart` |
| 27 | **Notice comments never showed** — the API rejects notices on the paginated comments endpoint (400) | Notices show the comments embedded in the announcement; a new comment is added to it so it's there on reopen | `announcement_model.dart`, `announcement_controller.dart`, `announcements_comment_controller.dart` |
| 28 | A failed add-member turned the member list into "Couldn't load members"; message was "Something went wrong / User not found" | Add/remove/export errors use their own field; "Couldn't add member — No Loci account uses this email. Ask them to sign up first…" | `community_member_controller.dart`, `community_member_screen.dart` |
| 29 | Event date shown raw ("2026-12-02T03:30:00.000Z") on community activity cards | Uses `dateLabel` like the Events screen ("Dec 02, 2026 · 9:30 AM") | `activity_tab.dart`, `build_activity_content.dart` |
| 30 | Route badge showed "reservation_and_walk_in" (also on Explore Routes) | `RouteType.displayLabel` → "Reservation + Walk-in" | `routes/presentation/widgets/route_card.dart` |
| 31 | A search with no results said "No offers yet / Community deals… will show up here" | `No offers match "zzz"` + "Try a different word or clear the search" (all four tabs) | `community_tab_empty_state.dart`, `tab_body_wrapper.dart` |
| 32 | "1 total votes" | "1 total vote" / "2 total votes" | `shared/widgets/feed/poll_bottom_sheet.dart` |

**Tests:** `test/features/community/community_e2e_fixes_test.dart` (9): notice
comments parsed, shown without the rejecting endpoint, kept after posting;
other types still paginate; failed add keeps the list; add-error wording;
search empty state; route label; `configure()` changes no shared state.
Full suite **432 passed**; `flutter analyze` only the 2 existing notes.

## 7. Test data from 2 Dec still to clean up (our side)

Created on request during the live check. All in **Z-Car Decoration Community** (`6a717c8bb0d437842a64da28`) unless noted. The delete/leave/cancel endpoints now exist, so we can remove these ourselves through the app or API, after approval (shared live data).

| What | Id |
|---|---|
| Poll "QA test poll - please ignore. Best car wash nearby?" | `6b0f89eaa5f1d3fbd3184750` |
| Poll options "mean clean", "spotless logistics" (+ owner's vote) | `6b0f8a40a5f1d3fbd3184770`, `6b0f8f27a5f1d3fbd318492a` |
| Comment on the poll | `6b0f8a98a5f1d3fbd3184783` |
| Notice "QA test notice - please ignore." (+ 2 comments, 1 like) | `6b0f8b07a5f1d3fbd31847ac` |
| Offer "QA test offer - please ignore. 10% off." (+ 1 comment) | `6b0f8c02a5f1d3fbd31847fd` |
| Activity announcement for "QA test event" (+ owner's RSVP "going") | `6b0f8c6fa5f1d3fbd3184832` |
| Activity announcement "hahah" (QA test route, posted by hand on 1 Dec) | `6b0ea8c4a5f1d3fbd3182938` |
| Owner account joined **mean clean Community** as a member | community `6b0e9f60a5f1d3fbd3182862` |
| Test account "Life Lesson" joined **Z-Car Decoration Community** by scanning its QR on a real iPhone | community `6a717c8bb0d437842a64da28`, code `COMMUNITY-4882450C` |
