# Loci: open backend issues (updated 2 Dec 2026)

Tested from the iOS app against the local API (`https://sushil6002.ssh.bd/api/v1`).
Only open issues are listed. Fixed items are removed. The app side of the Community guide is done.

---

## 1. Mention search: show only businesses, near the user (P1)

**Seen**
- Google results include non-businesses:
  - a road or block: `"C, Block, 7 N - S Rd"`
  - residential buildings whose address is a plus code: `"Habib Monson DFD"`
  - a government office in Columbus, Ohio, returned to a user in Dhaka (search `"Dodd"`)
- `location` is not documented. Sending `location=23.78060,90.40740` (Dhaka, as `lat,lng`) returned US car washes for `"car wash"`. Without it, results are in Dhaka. The app currently does not send `location`.

**Please**
1. Ask Google for businesses only (e.g. Places Text Search with `includedType` / `type=establishment`).
2. Drop results whose types include `route`, `street_address`, `premise`, `subpremise`, `plus_code`, `locality`, `sublocality`, `neighborhood`, `administrative_area_level_*`, `postal_code`, `political` or `country`.
3. Drop results with no `businessStatus`.
4. Restrict results to a radius around the user; biasing alone isn't enough.
5. Tell us the `location` format you expect (`lat,lng`? separate `lat` and `lng`? a city name?), or use the user's saved location.
6. Return `types` / `primaryType` on each Google result.
7. Apply the limit after filtering, so `limit=20` returns up to 20 real businesses.

**App today:** hides Google results that are clearly addresses: the name is the start of its own address, the name is a plus code, or the name has no letters. Loci businesses are never hidden. This is only a safety net; the filtering belongs in the backend.

## 2. Home polls (`/questions`): same contract as Community polls (P1)

The app already sends and reads these fields on Home polls.

1. `POST /questions/:id/poll-options` accepts `businessId` (Loci business) **or** `placeId` (Google place). Both at once → 422.
2. Every response that includes options (list, details, add, vote) returns `businessId`, `placeId`, `isRegistered` and `addedBy` on each option.
3. Check duplicates by `businessId` / `placeId`. A duplicate returns `400` with `code: "DUPLICATE_POLL_OPTION"`.
4. **New:** `DELETE /questions/:id/poll-options/:optionId`. Today it returns `404 Route not found`. Rules:
   - The question author can delete any option.
   - The person who added an option can delete it only while nobody else has voted on it; otherwise `409` with `code: "OPTION_HAS_VOTES"`.
5. Errors include a `code`, the same as Community.

## 3. Old poll options have no business link, which allows duplicates (P2)

- Options added before the update (e.g. `"mean clean"`, `"spotless logistics"`) return `businessId: null, placeId: null`. The app can't open their business profile.
- Because of this, the by-id duplicate check let the same business in twice. Adding `"mean clean"` (`businessId 6a7cbfbe0501c7099dcc7702`) to a poll that already had a text-only `"mean clean"` returned `201 Poll option added`. We removed the test duplicate.

**Please**
1. Backfill `businessId` on old options (Home and Community) where the name clearly matches one Loci business.
2. Until the backfill is done, also count it as a duplicate when an existing option **without** an id has the same name (case-insensitive).

## 4. Richer place details for businesses not on Loci (P3)

`GET /places/:placeId/details` returns only `name`, `address` and `coordinates`. The app's "Not on Loci yet" business page would be much better with:
- `phone`
- `website`
- `category`
- `rating` and `userRatingCount`
- `openingHours`
- 1–3 `photos` (proxied URLs)

Mention-search Google results also have `logo: null`; one photo there would help. Until then, the page links to Google Maps for photos, hours and reviews.

## 5. Explore Activities (events, routes, raffles): open items after the update

Checked on local on 2 Dec. **Working:**
- Publish and unpublish with `PATCH /:id {status}`.
- Archive with `PATCH /:id/archive` (status becomes `cancelled`).
- `DELETE /:id`.
- `page`, `limit`, `search` and `meta.total` on rsvps, check-ins and participants (default `limit` 20).
- The owner can see a draft raffle.
- Update errors use the same `errors: {field: [..]}` shape as create.
- Editing another business's activity returns `BUSINESS_ACCESS_DENIED`.

**Still open**
1. **Raffle dates aren't validated on update (bug).** `PATCH /raffles/:id` accepted `endDate` 2020-01-01, which is before `startDate`. With both `startDate: 5 Dec` and `endDate: 4 Dec` it also returned `200 Raffle updated`. Please reject `endDate <= startDate`, and probably an `endDate` in the past. (We restored our QA raffle.)
2. **An archived activity can be republished.** After `PATCH /routes/:id/archive` (status `cancelled`), `PATCH /routes/:id {status:"published"}` returned `200` and made it live again. Is that intended? If not, block it, or add an explicit "unarchive".
3. **`eventDate` and `eventTime` can disagree.** `PATCH /events/:id {eventDate}` alone left `eventTime` unchanged ("9:30 AM" while the date was 11:00 AM local), and the reverse is also true. Which field is the source of truth? Please keep them in sync, or derive `eventTime` from `eventDate`. (The app always sends both.)
4. **Still need answers:**
   - What happens to RSVPs, check-ins, raffle participants and raffles that use the activity as a task when it is deleted or archived?
   - Does a raffle with `endDate` = start of 3 Dec (user's time zone) close at the start or at the end of 3 Dec?
   - Is `reservation | walk_in | reservation_and_walk_in | private_booking` the full `availabilityType` list? The validator suggests yes.

## 6. Questions

1. Are all the new Community endpoints live on `https://api.lociapp.io`, or only on the local server? We have only tested local.
2. The local server seems to use the live database (same businesses, posts and users). Is that right?
3. Data quality from the first report: are the two `"betopta"` businesses duplicates? Has anything been done about random names (e.g. `smgpyft6kh`) on existing Apple "Hide my email" accounts?
