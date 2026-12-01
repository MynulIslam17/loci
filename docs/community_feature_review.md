# Community feature — review and fixes

Date: 1 Dec 2026 · Branch: `feat/iap-store-verification`
Device: iPhone 18 Pro simulator, iOS 27.2, debug build · Backend: live `https://api.lociapp.io/api/v1`

**Live-server rule:** the checks below create no posts, comments, poll options,
votes or memberships, because the API has no endpoint to delete them. Those
flows are covered with mocked responses in automated tests instead.

This file covers the **activity picker** fix in *Create announcement → Activity*.
The rest of the Community review is added with its own changes.

---

## Activity picker

| # | Problem | Fix | Files |
|---|---|---|---|
| 17 | Activity picker empty until you type; slow replies could show results for an older query or type | Tapping the field lists the community's activities of that type (same endpoint, no `search`); clearing the box shows the full list; stale replies dropped; error + Retry; "No events to share yet" when there are none | `search_activity_controller.dart`, `create_announcement_controller.dart`, `create_announcement_activity_section.dart` |
| 24 | **Activity picker always empty** ("No activity found"): it called `GET /community-announcements/:cid/all-activity`, which returns activities *already announced* in the community — so nothing could ever be picked for a first announcement | Picker lists the community business's own events / routes / raffles from the existing `GET /events`, `/routes`, `/raffles?businessId=&search=&page&limit=` (same endpoints as Explore Activities). The business id comes from the loaded community (or `GET /communities/:id` once). Publishing unchanged: `activityRefType` + `activityId` = the item's `_id` | `community_repository.dart`, `community_service.dart`, `activity_model.dart` (`fromOwnActivity`), `search_activity_controller.dart`, test `activity_picker_test.dart` |

Only the community business's items are shown: the server filters by `businessId`, and the app also drops any item whose owner (`organizerBusiness` on events/routes, `sponsor` on raffles) is a different business.

Verified live in Z-Car Decoration Community (business `6a717bbd…`), nothing published by the checks: Event → "QA test event - please ignore" (Gulshan · 02/12/2026); search "zzz" → `…&search=zzz` → "No activities found"; Route → "QA test route" (Banani · Opens 9:35 AM); Raffle → "QA raffle test" (1 Dec – 2 Dec), selected → "Selected" card, then cleared. Every list item's owner id matched the community's business. A route announcement published by hand from the simulator at 17:00 sent `activityRefType: route`, `activityId: 6b0e40b2…` (the QA test route's `_id`) and `businessId: 6a717bbd…` — the existing publish contract.

Tests: `test/features/community/activity_picker_test.dart` (15) — request ordering, one business lookup, retry after a failed lookup, per-type URL + `businessId`/`search` params, other-business items dropped, and for Event/Route/Raffle the picked `_id` and type reaching `POST /community-announcements` unchanged (through the real repository/service with a fake network layer).

## Backend — response inconsistencies

- `GET /community-announcements/:cid/all-activity` ("Activity announcements retrieved") lists activity *announcements*, not shareable activities. The picker no longer uses it; if a dedicated "activities this community can share" endpoint is wanted, it should return the business's events/routes/raffles.
