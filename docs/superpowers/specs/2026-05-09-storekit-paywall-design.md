# StoreKit, Paywall, Quotas, and Stale-User Cleanup

**Date:** 2026-05-09
**Status:** Design approved; implementation pending plan.

## Goal

Add monetization to My via two auto-renewable subscriptions (`premium.weekly`, `premium.yearly`, group `premium`, both already configured in App Store Connect, no introductory offer). Gate the chat behind a 10-message lifetime free trial, present a native paywall when free users hit the wall, and add server-enforced cost ceilings that protect the OpenAI/Replicate bill regardless of subscription state. Add a daily cleanup cron that prunes abandoned free-tier accounts.

## Non-goals

- App Store Server Notifications V2 webhook integration. Entitlement state is mirrored client → Firestore as a best-effort copy used only by the cleanup cron. The chat callable does not refuse service based on premium state.
- Cross-device persistence of free-trial counters. Anonymous auth is per-install; reinstalling resets counters. Acknowledged trade-off until non-anonymous auth lands.
- A custom paywall UI. We use Apple's native `SubscriptionStoreView(groupID:)` from StoreKit. Theming is the default.
- Free-tier daily caps on top of the lifetime cap. Free is gated by the lifetime 10-message cap only; daily caps exist for cost protection on heavy premium users.
- Receipt validation server-side.

## Architecture

### iOS app

| Component | Purpose |
|---|---|
| `Services/StoreKitService.swift` (new) | Wraps PersonalPackage's `Store` with the `premium` group config and product IDs. Single `@Observable @MainActor` instance injected into the environment from `MyApp`. |
| `Components/Premium/RequiresPremiumModifier.swift` (new) | `.requiresPremium()` view modifier. When `Store.isSubscribed == false`, replaces wrapped content with `SubscriptionStoreView(groupID: "premium")`. When subscribed, renders the wrapped content unmodified. |
| `Services/EntitlementMirror.swift` (new) | Observes `Store.isSubscribed` and `purchasedSubscriptions`. On any transition, calls `recordEntitlement` to mirror state into Firestore. Uses `OpenAI<Response>` (PersonalFirebase) for the callable invocation, picking up its retry/backoff. |
| `Resources/Products.storekit` (new) | Local StoreKit configuration: subscription group `premium`, products `premium.weekly` (1 week) and `premium.yearly` (1 year). Attached to the My scheme's Run options for simulator iteration. |
| `Features/Chat/ChatViewModel.swift` (modified) | Adds `isOverFreeQuota: Bool` derived from `chat.userMessageCount >= 10`. `send()` checks `!storeKit.isSubscribed && isOverFreeQuota` and sets `showPaywall = true` instead of calling the chat callable. |
| `Features/Chat/ChatView.swift` (modified) | Adds `.fullScreenCover(isPresented: $showPaywall)` whose content is a placeholder view wrapped in `.requiresPremium()`. |

### Cloud Functions

| Function | Purpose |
|---|---|
| `recordEntitlement` (new callable) | Validates payload `{ active: bool, productId: string?, expiresAt: number? }`. Writes `users/{uid}/premium/state`. Stamps `lastInteractionAt` on the parent `users/{uid}` doc. |
| `chat.ts` (modified) | (a) Reads `users/{uid}/usage/main` to get today's `dailyImages` count. Injects `IMAGE_QUOTA_DIRECTIVE` into the system prompt: "you have sent N/5 photos today; if N >= 5, do not emit photoIntent and write an in-character reason." (b) On entry, refuses with `{ ok: false, errorCode: "daily_message_limit" }` if today's `dailyMessages` count >= 200. (c) On success, atomically increments `dailyMessages.{YYYY-MM-DD}` and `userMessagesSent` via `FieldValue.increment(1)`; stamps `lastInteractionAt`. |
| `generateChatPhoto.ts` (modified) | (a) Accepts a new required `intentId: string` parameter, populated by the client from `photoIntent.id` returned by the prior `chat` call. (b) On entry, refuses with `{ ok: false, errorCode: "daily_image_limit" }` if today's `dailyImages` count >= 5. (c) Dedupes by `intentId` against a ring buffer at `usage/main.recentImageIntents` (last 20). If already-seen, returns success without re-generating or re-incrementing. (d) On successful generation, atomically increments `dailyImages.{YYYY-MM-DD}` and pushes intent ID into the ring. Stamps `lastInteractionAt`. The Swift `FunctionsClient` callsite (in `Services/FirebasePersonaBackend.swift` or wherever generateChatPhoto is invoked) is updated to pass `intentId`. |
| `pruneStaleUsers` (new scheduled function) | Runs daily at 03:00 UTC. Queries `users` where `lastInteractionAt < now - 30 days` AND `createdAt < now - 7 days`. For each, fetches `users/{uid}/premium/state.active`; if not true, deletes Storage tree at `personas/{uid}/`, all known subcollections (`persona`, `lifeClock`, `proactivePings`, `usage`, `premium`, `fcmTokens`), and the `users/{uid}` doc itself. Discovery uses `db.collection('users').doc(uid).listCollections()` to also catch any subcollections added later — defensive against this list going stale. Honors `PRUNE_DRY_RUN` env var (logs without acting). Batch limit 200 users per invocation. |

### Firestore data model additions

```
users/{uid}                          (existing, extended)
├─ credits: number                   (existing, owned by AnonymousAuthManager)
├─ createdAt: Timestamp              (NEW, server-stamped on first chat callable)
├─ lastInteractionAt: Timestamp      (NEW, server-stamped on chat / generateChatPhoto / recordEntitlement)
├─ premium/                          (NEW subcollection)
│  └─ state                          (server-only writes via recordEntitlement)
│     ├─ active: bool
│     ├─ productId: string
│     ├─ expiresAt: Timestamp
│     └─ updatedAt: Timestamp
├─ usage/                            (NEW subcollection)
│  └─ main                           (server-only writes via chat / generateChatPhoto)
│     ├─ userMessagesSent: number    (lifetime, monotonic)
│     ├─ dailyMessages: { "YYYY-MM-DD": number }
│     ├─ dailyImages: { "YYYY-MM-DD": number }
│     └─ recentImageIntents: string[] (ring buffer, last 20)
├─ persona/                          (existing, unchanged)
├─ lifeClock/                        (existing, unchanged)
└─ proactivePings/                   (existing, unchanged)
```

`createdAt` is a defense-in-depth so the cleanup cron skips brand-new accounts even if `lastInteractionAt` is somehow missing.

### Firestore rules updates

```
match /users/{uid}/premium/{doc} {
  allow read: if request.auth != null && request.auth.uid == uid;
  allow write: if false;
}

match /users/{uid}/usage/{doc} {
  allow read: if request.auth != null && request.auth.uid == uid;
  allow write: if false;
}
```

The existing `users/{uid}` create/update rule (`hasOnly(['credits'])`) stays as-is; the new fields (`createdAt`, `lastInteractionAt`) are server-written via the Admin SDK and bypass rules. We do NOT add `premium` or `usage` to the client-writable allowlist — clients write to those only via the new callable.

### App Store Connect

Already configured by the user. Both products live in the `premium` subscription group. No introductory offer. Code references the group ID and product IDs as constants in `StoreKitService.swift`.

## Data flow

### Free user journey

1. Onboard → create persona → land in chat. Send messages 1..10 normally. Server increments `userMessagesSent` and `dailyMessages.today` per turn.
2. On the 11th send tap, `ChatViewModel.isOverFreeQuota` is true and `storeKit.isSubscribed` is false. `send()` sets `showPaywall = true` instead of calling `chat`. The fullscreen cover presents a `.requiresPremium()`-wrapped view, which renders `SubscriptionStoreView(groupID: "premium")`.

   The UI gate uses the local SwiftData count (`chat.userMessages.count`), not the server's `usage/main.userMessagesSent`. This avoids a round-trip on every send. The two values can diverge by ±1 across a failed-mid-turn edge case, which only causes the paywall to appear one message early or late — acceptable since the server doesn't enforce the lifetime cap anyway (entitlement is not validated server-side per non-goals).
3. Subscribe path: native sheet → `Store.purchase` succeeds → `Store.subscriptionGroupStatus` flips to `.subscribed` → `EntitlementMirror` fires `recordEntitlement({ active: true, productId, expiresAt })` → cover dismisses (driven by `Store.isSubscribed` going true, observed by the modifier) → composer re-enabled.
4. Cancel path: cover dismisses, `showPaywall = false`, message stays in composer, no chat call made.

### Premium user, image quota

1. Chat callable reads `usage/main.dailyImages.today`. Builds system prompt with `you have sent N/5 photos today` block. If N >= 5, prompt instructs the model to omit `photoIntent` and write a casual in-character reason ("phone's about to die", "out for a walk and forgot my phone in the bag", etc.).
2. Model output:
   - N < 5: may emit `photoIntent`. Client calls `generateChatPhoto`. Server checks cap, generates, increments counter.
   - N >= 5: no `photoIntent` in response. Client never knows there was a quota; the user sees a natural reply.
3. Backstop: if a stale or buggy client somehow calls `generateChatPhoto` over cap, server returns `{ ok: false, errorCode: "daily_image_limit" }`. Client suppresses the missing-image placeholder.

### Premium user, message daily cap

Hit at 200 messages/day. Server returns `{ ok: false, errorCode: "daily_message_limit", errorMessage: "..." }`. Client surfaces a system bubble: "Your friend is taking a break — try again tomorrow." This is purely a runaway-cost protection; expected to fire approximately never.

### Stale free user, day 31

`pruneStaleUsers` cron wakes 03:00 UTC, finds users matching the criteria, deletes their Storage tree and Firestore subtree. The auth account itself is preserved (cheap to leave; deleting it is a separate Admin SDK call we'd need to add). On next app open, `AnonymousAuthManager` restores the existing UID from Keychain, `PersonaRepository` finds no persona, app routes to onboarding — same as fresh install.

## Error handling

### StoreKit
- `Store.requestProducts` failure → native `SubscriptionStoreView` displays its built-in "Couldn't load" state. We do not intervene.
- `Store.purchase` verification failure → `AlertManager` toast: "Purchase couldn't be verified. Try again."
- No App Store account on device → native sheet handles the prompt.

### Entitlement mirror races
- Subscribe-while-offline → `Store.isSubscribed` flips locally; `recordEntitlement` queues, retries on reconnect via `OpenAI<R>`'s built-in retry/backoff. In the worst case (offline 30+ days after subscribing), the cleanup cron could prune a paying user. Realistic rarity ~zero; not worth designing around for v1.
- New UID after reinstall → StoreKit re-emits entitlement on first `Transaction.currentEntitlements` walk, `EntitlementMirror` re-mirrors. Old UID's `premium/state` is orphaned; eventually pruned by another cron pass.

### Quota races
- Atomic `FieldValue.increment(1)` for both message and image counters. The cap check (`if today.count >= cap`) runs before the increment; in a tight race two requests may both pass at `cap - 1`, producing a single-request overshoot. Acceptable.
- `generateChatPhoto` retry on network blip → dedup by `photoIntent.id` (client passes it in). Server checks `recentImageIntents` ring buffer (last 20); already-seen returns success without re-generating or re-incrementing.

### Cleanup cron safety
- `PRUNE_DRY_RUN` env var: logs intended deletions without acting. Default-on for first deploys; flip off after one or two clean dry-runs.
- Batch cap: ≤200 users per invocation, sorted by oldest `lastInteractionAt` first. Avoids Cloud Function timeouts.
- 7-day account-age floor: skip users with `createdAt > now - 7 days` regardless of `lastInteractionAt`. Defense against clock skew or a missing-field bug deleting brand-new users.

### Subscription expiration
- `Store.subscriptionGroupStatus` → `.expired` → `EntitlementMirror` posts `recordEntitlement({ active: false, ... })`. User drops back to free.
- Local chat history (SwiftData) is preserved — they can re-read what was said.
- On next send, if past the 10-message lifetime cap, paywall presents again. They can resubscribe.

## Testing

### Swift Testing (`MyTests`)
- `StoreKitServiceTests` — uses `Products.storekit` config in the test target's scheme. Verifies product IDs, group, and that `isSubscribed` flips correctly through purchase/expire transitions using StoreKitTest framework primitives (`Transaction.deleteAll`, `setSimulatedError`, etc.).
- `RequiresPremiumModifierTests` — snapshot wrapped content in two states (subscribed → renders content; not subscribed → renders paywall).
- `EntitlementMirrorTests` — mock the callable; assert it fires only on transitions, not on identical re-emissions; assert payload shape.
- `ChatViewModelQuotaTests` — feed `ChatRepository` with 9, 10, 11 user messages; assert `isOverFreeQuota` flips at the right boundary; assert `send()` triggers paywall instead of calling backend when over quota and not subscribed.

### Cloud Functions (Jest)
- `chat.test.ts` extensions — assert the system-prompt injection includes the daily-image-count line; assert refusal at 200 messages/day; assert counter shape; assert `lastInteractionAt` and `createdAt` stamps.
- `generateChatPhoto.test.ts` — assert refusal at cap; assert dedup via intent-id ring buffer; assert counter increments only on first call.
- `recordEntitlement.test.ts` — assert auth required; assert payload validation; assert doc shape at `users/{uid}/premium/state`.
- `pruneStaleUsers.test.ts` — fixture users (premium, recent-free, stale-free, brand-new); assert only stale-free with `active != true` and `createdAt < now - 7d` gets deleted; assert dry-run mode logs but does not delete; assert batch cap honored.

### Manual smoke
- Local `Products.storekit` config attached to scheme → simulator → reach 10 messages → verify paywall presents → "Subscribe" goes through StoreKit's sandbox dialog → returns to chat unblocked. Then with the StoreKit configuration's "Manage Transactions" UI, expire the subscription and verify the gate re-engages on the next send past the lifetime cap.
- Functions emulator + Firestore emulator → seed a `lastInteractionAt` 31 days ago → run `pruneStaleUsers` manually → assert deletion.

## Open questions

None. All clarifying questions resolved during the brainstorming session.

## Constants

| Constant | Value | Where |
|---|---|---|
| Subscription group ID | `premium` | `StoreKitService.swift`, `recordEntitlement` validation |
| Product IDs | `premium.weekly`, `premium.yearly` | `StoreKitService.swift`, `Products.storekit` |
| Free lifetime user-message cap | 10 | `ChatViewModel.isOverFreeQuota` |
| Premium daily user-message cap | 200 | `chat.ts` |
| Premium daily image-generation cap | 5 | `chat.ts` system-prompt directive + `generateChatPhoto.ts` backstop |
| Stale free-user grace period | 30 days | `pruneStaleUsers` |
| Account-age floor for cleanup | 7 days | `pruneStaleUsers` |
| Intent-ID dedup ring size | 20 | `generateChatPhoto.ts` |
| Cleanup batch size cap | 200 | `pruneStaleUsers` |
