# Loci: open backend issues (updated 6 Dec 2026)

Every backend problem found so far is fixed in the backend code (`Marcel-Backend`, branch
`dev`, not committed yet). Each fix was tested on the local server with its own database and on
the iOS simulator; the join links and notification taps were also tested on a real iPhone.
Backend: `tsc` clean, **490 tests** pass. App: **499 tests** pass. Fixed items have been
removed from this file.

What is left can only be done on production or answered by the team.

---

## 1. Deploy the fixes to production

None of the fixes are on production yet. With the next backend release:

- **Environment:**
  - Set `JOBS_ENABLED=false` on every server except the one that should run the cron jobs.
    On 3 Dec a local server sharing the database wrote to a real subscription
    (`iap-reconcile synced 1 subscription(s)`).
  - The other new settings are in `.env.example`, and their defaults work:
    `COMMUNITY_JOIN_LINK_BASE`, `IOS_APP_IDS`, `ANDROID_PACKAGE_NAME`,
    `ANDROID_SHA256_CERT_FINGERPRINTS`, `APP_STORE_URL`, `APP_STORE_ID`, `PLAY_STORE_URL`.
- **Indexes:**
  - Build the new unique index on reports. Mongoose builds it automatically
    (`autoIndex`); if that is off, create it by hand.
  - Build the TTL index on the new `businessnamelocks` collection, the same way.
  - Confirm these unique indexes exist: `businesses.googlePlaceId` (sparse) and
    `communities.business`.
- **Migrations:** run both scripts as a dry run first, read what they would change, then run
  them with `--apply`:
  - `npx ts-node -r tsconfig-paths/register scripts/backfill-poll-option-businesses.ts`
  - `npx ts-node scripts/migrate-apple-relay-names.ts`

  Both were checked on the local database: they changed only the rows they should, and a
  second run changed nothing.
- **Older routes:** these work on local but return `Route … not found` on production. They
  arrive with this deploy:
  - `DELETE /community-announcements/:id/poll-options/:optionId`
  - `DELETE /questions/:id/poll-options/:optionId`
  - `DELETE /communities/:id/members/me`
  - `GET /communities/:id/preview`
- **App:** older app builds keep working with every change. Release builds use production and
  debug builds use the local server (see the README, "Backend: local or production").

## 2. Join links from the phone camera (production domain and signing)

The app opens `https://lociapp.io/c/<code>` and `loci://c/<code>`, asks before joining, and
waits for sign-in if needed. The backend now serves everything the domain needs (tested on
local):

| Path | What it serves |
|---|---|
| `/.well-known/apple-app-site-association` | JSON for iOS: app `7CUZU6N28R.ui.neatboutique.jacobi`, links `/c/*` |
| `/.well-known/assetlinks.json` | JSON for Android, once `ANDROID_SHA256_CERT_FINGERPRINTS` is set (404 until then) |
| `/c/<code>` | Invitation page: "I have Loci" opens the app; the store button copies the invite, and the newly installed app offers to join it |

Tested on a real iPhone against the local server (5 Dec):
- `loci://c/<code>` from the Camera joins with the app open or closed.
- The invitation page in Safari: "I have Loci" opens the app and joins.
- After the store button, a fresh install asks to paste and shows "Join community?".

`https://lociapp.io/c/<code>` from the Camera can't be tested until the domain below is live.

Still to do on production:

1. **Domain:** route `lociapp.io/.well-known/*` and `lociapp.io/c/*` to the backend, or point
   the domain at it. Apple needs HTTPS with no redirect.
2. **Store links:** set `APP_STORE_URL` and `APP_STORE_ID` (the Smart App Banner) once the
   app is in the App Store, and `PLAY_STORE_URL` for Google Play.
3. **Android:** set `ANDROID_SHA256_CERT_FINGERPRINTS` to the app-signing key's SHA-256
   (Play Console → App integrity).

## 3. Before publishing: legal pages and account deletion

The app loads Privacy Policy, Terms and About from the backend (`GET /legal/:type`) and
deletes accounts with an emailed code and 30 days to change your mind. Tested on local and
the iOS simulator on 6 Dec. Still to do on production:

1. **Fill in the legal text.** The built-in drafts have parts in [square brackets]: company
   name and address, support email, minimum age (13 or 16), country, date, and the hosting
   and email providers. Have them reviewed, then save each page with
   `PATCH /admin/legal/<type>` (`privacy-policy`, `terms`, `about`).
2. **Privacy Policy URL for the stores:** route `lociapp.io/privacy` (and `/terms`,
   `/about`) to the backend, then enter `https://lociapp.io/privacy` in App Store Connect
   and Google Play Console.
3. **Account erasure:** the new hourly `account-erasure` job must run on exactly one
   server (the one where `JOBS_ENABLED` is not `false`). Google Play also asks for an
   account deletion web link; the app's own flow covers Apple.

## 4. Questions for the team

1. Is the `marcel` database on Atlas the production database? A local server was connected
   to it until 3 Dec.
2. **Are the two "betopta" businesses duplicates? If so, which one should stay?** We only
   looked at the code; production data wasn't read or changed.
   - The code fix stops new duplicates. It now also covers two "Create" requests sent at the
     same instant (tested: four at once leave one business).
   - Rows that already exist have to be merged by hand: move the community, members,
     activities and poll links to the row that stays.
