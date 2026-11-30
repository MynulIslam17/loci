# Subscriptions — backend requirements for iOS transaction recovery

Date: 29 Nov 2026 · Client branch: `feat/iap-store-verification`

The backend repository was not available for review. This document lists
what the Flutter client now **relies on** and what the backend **should
change**. The client contract was reviewed from
`SUBSCRIPTION_GUIDE.md`, `data/models/verify_result.dart`,
`data/models/purchase_evidence.dart`, `subscription_repository.dart`, and
live responses from `https://api.lociapp.io/api/v1` on a Sandbox iPhone.

## What changed in the client

- At launch, on resume, and through `Transaction.updates`, StoreKit 2 may
  hand the app many unfinished transactions of **one** subscription (every
  renewal; hourly in Sandbox). The client now groups them by
  `originalTransactionId + environment` and sends `POST /subscriptions/verify`
  **only for the newest one**.
- After a **definitive** answer for that newest transaction, the client
  finishes the older, superseded transactions **without sending them**:
  - `200` finishes all of them.
  - `400/409 INVALID_PURCHASE` also finishes all of them.
- After `409 PURCHASE_PENDING`, `503 RETRYABLE_STORE_ERROR`, any other 5xx, a
  timeout, or no network, every transaction stays unfinished and the request
  is retried on the next launch, resume, or reconnect.
- Refunded (revoked) transactions, transactions from another Loci account
  (`appAccountToken` mismatch), Restore, and the user's own purchase are
  **not** grouped. They are handled one by one, as before.
- Background answers are silent. Only the store's reply to the purchase on
  screen, or a restored item, shows a message.

## Required (client correctness depends on these)

1. **Verify must answer for the whole subscription, not one renewal.**
   For an Apple transaction, resolve the current state of its
   `originalTransactionId` with the App Store Server API (*Get All
   Subscription Statuses*), and return:
   - `200` + subscription when the subscription is entitled right now,
     **including the billing grace period**, even if the specific transaction
     sent has an `expiresDate` in the past;
   - `INVALID_PURCHASE` only when the subscription is definitively not
     entitled: expired with no grace, revoked or refunded, owned by another
     Loci account, bad signature, wrong bundle or environment;
   - `PURCHASE_PENDING` for Ask to Buy or deferred;
   - `503 RETRYABLE_STORE_ERROR` when Apple or the network fails. **Never**
     answer `INVALID_PURCHASE` for a temporary failure, because the client
     finishes transactions on that answer.

   Observed today: `"This subscription has expired." / INVALID_PURCHASE` is
   returned per transaction, based on that transaction's own `expiresDate`.
   That is correct for a lapsed subscription. Confirm it is **not** returned
   for an old renewal while the subscription is still active or in grace.
2. **Idempotent and side-effect-free for old transactions.** Verifying any
   transaction of an already-linked subscription must not grant credits
   again, must not move the subscription to another business, and must not
   reset `currentPeriodEnd` backwards.
3. **`503` vs `400` discipline** (as above). The client keeps 5xx and
   transport errors open and queued, and treats `INVALID_PURCHASE` as final.
4. **`GET /subscriptions/my` must stay owner-scoped.** The client now
   prefers a business whose `owner._id` equals the signed-in user (from
   `GET /businesses/me`) and falls back to the first business. The backend
   must still resolve the business's owner and authorize the caller, so a
   manager never sees or uses another owner's entitlement.

## Recommended

5. **Machine-readable rejection reason.** Add, for example,
   `"reason": "EXPIRED" | "REVOKED" | "ACCOUNT_MISMATCH" | "INVALID_SIGNATURE" | "ENVIRONMENT_MISMATCH"`
   next to `code: INVALID_PURCHASE`. The client currently detects the
   cross-account case by matching message text
   (`(another|different).*account`).
6. **Accept `transactionId` without `signedTransactionJws`.** It would be
   looked up through the App Store Server API. StoreKit's `Transaction.all`
   and `Transaction.currentEntitlements` give transaction ids, but the plugin
   gives no JWS for already-finished transactions. With this, the client
   could check entitlement for a subscription whose newest renewal was
   already finished.
7. **An account-scoped status endpoint** (`GET /subscriptions/me`) so the
   client no longer needs a `businessId` at all.
8. **App Store Server Notifications V2** remain the source of truth for
   renewals, expiry, refunds, and revocation. The client no longer sends
   every historical renewal, so the backend must not depend on receiving
   them from the app.

## Resolved: why the plan showed Free (device test on 29 Nov)

The Sandbox subscription `originalTransactionId 2000001271648274` **is**
linked to this user. It lives in a user-level record (`_id
6b080d6cc415bafed311022b`, `business: null`, created 26 Nov). While that
subscription had lapsed, `GET /subscriptions/my?businessId=…` returned the
business's Free placeholder record (`6b07f69328c77a5baee176b9`). After a new
purchase on 29 Nov it returned the Monthly record. So Free was correct, and
there is no cross-account problem.

Suggestion: two records per owner (a business-scoped Free placeholder and a
user-scoped store record) are easy to confuse. Return one owner-level
answer, or `data: null` when nothing is entitled.
