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

## 5. Chat attachments: optional improvements (nothing is broken)

Chat attachments, block and report already work with the current backend; nothing
here is required. These are improvements for when the team has time.

The app now sends photos, videos, voice messages and files in chat through
`POST /conversations/:id/messages` (multipart, field `attachments`, with `tempId`).
Tested against the local backend on 19 Dec 2026: WAV, JPEG and PDF are stored with the
right type, and a retry with the same `tempId` returns the same message. Suggestions:

1. **Accept the phones' native audio and photo formats** in `upload.middleware.ts`
   (`MIME_TYPE_MAP`): `audio/mp4`, `audio/x-m4a`, `audio/aac` (AUDIO) and
   `image/heic`, `image/heif` (IMAGE). Today iOS's own voice format is refused
   ("File type audio/mp4 is not allowed"), so the app records 16 kHz mono WAV instead,
   about 1.9 MB a minute. With m4a accepted, voice notes would be roughly 10× smaller.
   The app already turns HEIC photos into JPEG, so HEIC is only a nice-to-have.
2. **Return 413, not 500, for a file over 50 MB.** Multer's `LIMIT_FILE_SIZE` /
   `LIMIT_FILE_COUNT` errors are not handled in `error.middleware.ts`. The app checks
   the size before uploading, so users don't see this, but other clients would.
3. **Optional: a `duration` field on audio attachments.** The app puts the length in the
   voice note's file name (`voice-12345ms-<time>.wav`) so the other phone can show it
   before playing; a real field would be cleaner.

4. **Add `GET /config` so smaller voice notes can be turned on without an app release.**
   The next app release after 1.9.2 asks for it at launch and when it comes back to
   the foreground. It needs no sign-in and should answer:

   ```json
   { "success": true, "data": { "voice_m4a": false } }
   ```

   The app records m4a only while `voice_m4a` is exactly `true`. A missing endpoint
   (today's 404), an error or any other value keeps WAV. Steps, in this order:
   1. Accept `audio/mp4`, `audio/x-m4a` and `audio/aac` (item 1) and deploy.
   2. Check that an m4a upload gets an answer (see the next point).
   3. Only then set `voice_m4a: true`.

   **Production does not answer m4a uploads today.** On 19 Dec 2026 an iPhone sent
   a small m4a voice note to `POST /conversations/:id/messages` on api.lociapp.io:
   every byte went out, then no reply for at least 25 seconds. The same request to
   this repository's code answers at once with
   `400 File type audio/mp4 is not allowed`. Something in front of or inside
   production (proxy, multer error handling, a different build) swallows the
   rejection. Please find out why before step 3.

   **Keep the `tempId` duplicate check.** If the server refuses an m4a, or doesn't
   answer within 60 seconds, the app converts the note to WAV and sends it again
   with the **same `tempId`**. If the m4a was stored after all, the server must
   return that message instead of saving a second copy. This repository does that
   (`findMessageByTempId` plus the unique `{ sender, tempId }` index). Please confirm
   production runs that code.

Push text for an attachment-only message is "Sent an attachment". "Sent a voice message"
or "Sent a photo" (from the first attachment's `type`) would read better in the tray.
