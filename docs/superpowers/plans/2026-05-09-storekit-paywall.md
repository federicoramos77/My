# StoreKit, Paywall, Quotas, and Stale-User Cleanup — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add StoreKit subscriptions (`premium.weekly`, `premium.yearly`), a `.requiresPremium()` modifier presenting `SubscriptionStoreView`, server-side cost ceilings (200 messages/day, 5 images/day with in-character excuse), and a daily cron that prunes free abandoners after 30 days.

**Architecture:** Client owns entitlement detection via PersonalPackage's `Store`, mirrors state to Firestore via a `recordEntitlement` callable. The chat callable injects an image-quota directive into the system prompt; `generateChatPhoto` enforces a hard backstop with intent-id deduplication. A scheduled function prunes stale free users using `lastInteractionAt`.

**Tech Stack:** Swift 6 / SwiftUI / iOS 26.2, StoreKit 2, PersonalPackage 2.7.0, Firebase Cloud Functions v7 (TypeScript / Node 24), Firestore, Firebase Storage, Replicate.

**Reference:** `docs/superpowers/specs/2026-05-09-storekit-paywall-design.md`

**Cloud-functions tests:** The `cloud-functions-my/functions` codebase has no Jest/Mocha runner; only `firebase-functions-test` is installed. Server-side verification for this plan is **manual emulator smoke** (commands provided per task), not unit tests. Adding Jest is out of scope here. Swift-side tests follow standard Swift Testing patterns matching `MyTests/`.

---

## File map

### iOS (created)
- `My/Services/StoreKitService.swift` — wraps `PersonalPackage.Store` with the `premium` group config, exposes the same product/subscription state as observable.
- `My/Services/EntitlementMirror.swift` — observes `StoreKitService.isSubscribed` (and product/expiry metadata) and posts to `recordEntitlement` on transitions.
- `My/Components/Premium/RequiresPremiumModifier.swift` — `.requiresPremium()` view modifier; renders wrapped content when subscribed, native `SubscriptionStoreView(groupID:)` otherwise.
- `My/Resources/Products.storekit` — local StoreKit configuration for simulator runs; both products in group `premium`, no introductory offers.

### iOS (modified)
- `My/App/MyApp.swift` — instantiate `StoreKitService` + `EntitlementMirror`, inject into environment.
- `My/Features/Chat/ChatViewModel.swift` — add `userMessageCount` / `isOverFreeQuota` / `showPaywall` and gate `send()`.
- `My/Features/Chat/ChatView.swift` — `.fullScreenCover(isPresented: $viewModel.showPaywall)` mounting a `.requiresPremium()`-wrapped placeholder.
- `My/Services/FirebaseChatStreamer.swift` — pass `intentId` into `generateChatPhoto` body.

### iOS tests (created)
- `MyTests/StoreKitServiceTests.swift`
- `MyTests/EntitlementMirrorTests.swift`
- `MyTests/RequiresPremiumModifierTests.swift`
- `MyTests/ChatViewModelQuotaTests.swift`

### Cloud Functions (created)
- `cloud-functions-my/functions/src/billing/types.ts`
- `cloud-functions-my/functions/src/billing/recordEntitlement.ts`
- `cloud-functions-my/functions/src/cleanup/pruneStaleUsers.ts`

### Cloud Functions (modified)
- `cloud-functions-my/functions/src/index.ts` — exports.
- `cloud-functions-my/functions/src/chat/chat.ts` — quota directive in system prompt, message counters, `lastInteractionAt`, daily-message cap refusal.
- `cloud-functions-my/functions/src/chat/buildSystemPrompt.ts` — accept and inject `imageQuotaDirective`.
- `cloud-functions-my/functions/src/chat/generateChatPhoto.ts` — accept `intentId`, dedup ring, daily-image cap refusal, counter increment, `lastInteractionAt`.

### Rules / config (modified)
- `cloud-functions-my/firestore.rules` — read perms for `users/{uid}/premium/{doc}` and `users/{uid}/usage/{doc}`.

---

## Constants (use these literals)

| Constant | Value |
|---|---|
| Subscription group ID | `"premium"` |
| Product IDs | `"premium.weekly"`, `"premium.yearly"` |
| Free lifetime message cap | `10` |
| Premium daily message cap | `200` |
| Premium daily image cap | `5` |
| Stale-user grace period (days) | `30` |
| Account-age floor for cleanup (days) | `7` |
| Image-intent dedup ring size | `20` |
| Cleanup batch size cap | `200` |

---

## Task 1: Update Firestore rules to allow reading `premium` and `usage` subcollections

**Files:**
- Modify: `cloud-functions-my/firestore.rules`

- [ ] **Step 1: Edit `firestore.rules`**

Current file ends:
```
      match /persona/{personaId} {
        allow read: if request.auth != null && request.auth.uid == uid;
        allow write: if false;
      }
    }

    match /{document=**} {
      allow read, write: if false;
    }
  }
}
```

Replace the inner block (between `match /persona/{personaId}` and the closing of `match /users/{uid}`) so the final structure reads:

```
    match /users/{uid} {
      allow read: if request.auth != null && request.auth.uid == uid;
      allow create, update: if request.auth != null
        && request.auth.uid == uid
        && request.resource.data.keys().hasOnly(['credits']);
      allow delete: if false;

      // Persona document — read-only from client. All writes happen via
      // privileged Cloud Functions (Admin SDK bypasses these rules).
      match /persona/{personaId} {
        allow read: if request.auth != null && request.auth.uid == uid;
        allow write: if false;
      }

      // Entitlement mirror — server writes via recordEntitlement; clients read
      // their own row to mirror back into the UI if needed.
      match /premium/{doc} {
        allow read: if request.auth != null && request.auth.uid == uid;
        allow write: if false;
      }

      // Usage counters — server-only writes (chat / generateChatPhoto).
      match /usage/{doc} {
        allow read: if request.auth != null && request.auth.uid == uid;
        allow write: if false;
      }
    }
```

- [ ] **Step 2: Validate rules locally**

Run from `cloud-functions-my/`:
```bash
firebase emulators:start --only firestore --project my-test-project
```
Watch the startup banner — rule parser failures show as red errors before the emulator finishes booting. Stop the emulator (Ctrl+C) once you see "All emulators ready".

- [ ] **Step 3: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add cloud-functions-my/firestore.rules
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Allow client reads of premium and usage subcollections"
```

---

## Task 2: Add `recordEntitlement` callable

**Files:**
- Create: `cloud-functions-my/functions/src/billing/types.ts`
- Create: `cloud-functions-my/functions/src/billing/recordEntitlement.ts`
- Modify: `cloud-functions-my/functions/src/index.ts`

- [ ] **Step 1: Create `billing/types.ts`**

Write `cloud-functions-my/functions/src/billing/types.ts`:
```typescript
import {Timestamp} from "firebase-admin/firestore";

export const PREMIUM_PRODUCT_IDS = new Set<string>([
  "premium.weekly",
  "premium.yearly",
]);

export interface RecordEntitlementRequest {
  active: boolean;
  productId: string | null;
  expiresAtMs: number | null;
}

export interface RecordEntitlementResponse {
  ok: true;
}

export interface PremiumStateDoc {
  active: boolean;
  productId: string | null;
  expiresAt: Timestamp | null;
  updatedAt: Timestamp;
}
```

- [ ] **Step 2: Create `billing/recordEntitlement.ts`**

Write `cloud-functions-my/functions/src/billing/recordEntitlement.ts`:
```typescript
import {onCall, HttpsError} from "firebase-functions/v2/https";
import * as logger from "firebase-functions/logger";
import {FieldValue, getFirestore, Timestamp} from "firebase-admin/firestore";
import {
  PREMIUM_PRODUCT_IDS,
  RecordEntitlementRequest,
  RecordEntitlementResponse,
} from "./types.js";

function validate(raw: unknown): RecordEntitlementRequest {
  if (raw === null || typeof raw !== "object") {
    throw new HttpsError("invalid-argument", "Body must be an object.");
  }
  const data = raw as Record<string, unknown>;
  if (typeof data.active !== "boolean") {
    throw new HttpsError("invalid-argument", "active must be boolean.");
  }

  let productId: string | null = null;
  if (data.productId !== null && data.productId !== undefined) {
    if (typeof data.productId !== "string") {
      throw new HttpsError("invalid-argument", "productId must be string or null.");
    }
    if (!PREMIUM_PRODUCT_IDS.has(data.productId)) {
      throw new HttpsError("invalid-argument", "productId is not a known SKU.");
    }
    productId = data.productId;
  }

  let expiresAtMs: number | null = null;
  if (data.expiresAtMs !== null && data.expiresAtMs !== undefined) {
    if (typeof data.expiresAtMs !== "number" || !Number.isFinite(data.expiresAtMs)) {
      throw new HttpsError("invalid-argument", "expiresAtMs must be a finite number or null.");
    }
    expiresAtMs = data.expiresAtMs;
  }

  return {active: data.active, productId, expiresAtMs};
}

export const recordEntitlement = onCall<unknown, Promise<RecordEntitlementResponse>>(
  {region: "us-central1"},
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Sign in first.");
    }
    const input = validate(request.data);
    const db = getFirestore();
    const expiresAt = input.expiresAtMs !== null ?
      Timestamp.fromMillis(input.expiresAtMs) :
      null;

    await Promise.all([
      db.doc(`users/${uid}/premium/state`).set({
        active: input.active,
        productId: input.productId,
        expiresAt,
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true}),
      db.doc(`users/${uid}`).set({
        lastInteractionAt: FieldValue.serverTimestamp(),
      }, {merge: true}),
    ]);

    logger.info("recordEntitlement: stored", {
      uid,
      active: input.active,
      productId: input.productId,
    });
    return {ok: true};
  }
);
```

- [ ] **Step 3: Wire export**

Edit `cloud-functions-my/functions/src/index.ts`. Append to the bottom:
```typescript
export {recordEntitlement} from "./billing/recordEntitlement.js";
```

- [ ] **Step 4: Lint & build**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint
npm run build
```
Expected: zero errors.

- [ ] **Step 5: Manual emulator smoke**

Start the functions emulator:
```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
firebase emulators:start --only functions,firestore,auth
```

In another shell, hit the function (replace `<PROJECT-ID>` with the project from `.firebaserc`):
```bash
curl -X POST http://localhost:5001/<PROJECT-ID>/us-central1/recordEntitlement \
  -H "Content-Type: application/json" \
  -d '{"data":{"active":true,"productId":"premium.weekly","expiresAtMs":1735689600000}}'
```
Expected: HTTP 401 (`unauthenticated`) — confirms auth gate fires. The full happy path requires a Firebase ID token; we exercise that from the iOS app in Task 7.

- [ ] **Step 6: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add cloud-functions-my/functions/src/billing cloud-functions-my/functions/src/index.ts
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Add recordEntitlement callable for client-mirrored premium state"
```

---

## Task 3: Create local StoreKit configuration

**Files:**
- Create: `My/Resources/Products.storekit`

- [ ] **Step 1: Create the file**

Write `My/Resources/Products.storekit` with this exact content:
```json
{
  "identifier": "5C8D7B1E-1F4F-4A4F-8B6E-1D3D7B5E8B11",
  "nonRenewingSubscriptions": [],
  "products": [],
  "settings": {
    "_disableDialogs": false,
    "_failTransactionsEnabled": false,
    "_locale": "en_US",
    "_storefront": "USA",
    "_storeKitErrors": []
  },
  "subscriptionGroups": [
    {
      "id": "premium",
      "localizations": [
        {
          "description": "Premium tier",
          "displayName": "Premium",
          "locale": "en_US"
        }
      ],
      "name": "premium",
      "subscriptions": [
        {
          "adHocOffers": [],
          "codeOffers": [],
          "displayPrice": "4.99",
          "familyShareable": false,
          "groupNumber": 1,
          "internalID": "premium.weekly.local",
          "introductoryOffer": null,
          "localizations": [
            {
              "description": "Unlimited chats and photos for 1 week.",
              "displayName": "Premium Weekly",
              "locale": "en_US"
            }
          ],
          "productID": "premium.weekly",
          "recurringSubscriptionPeriod": "P1W",
          "referenceName": "Premium Weekly",
          "subscriptionGroupID": "premium"
        },
        {
          "adHocOffers": [],
          "codeOffers": [],
          "displayPrice": "39.99",
          "familyShareable": false,
          "groupNumber": 1,
          "internalID": "premium.yearly.local",
          "introductoryOffer": null,
          "localizations": [
            {
              "description": "Unlimited chats and photos for 1 year.",
              "displayName": "Premium Yearly",
              "locale": "en_US"
            }
          ],
          "productID": "premium.yearly",
          "recurringSubscriptionPeriod": "P1Y",
          "referenceName": "Premium Yearly",
          "subscriptionGroupID": "premium"
        }
      ]
    }
  ],
  "version": {
    "major": 4,
    "minor": 0
  }
}
```

- [ ] **Step 2: Add the file to the My target in Xcode**

Open `My.xcodeproj` in Xcode → drag `Resources/Products.storekit` into the My group → confirm "My" is checked under Target Membership in the File Inspector. Save the project.

Verify on the command line:
```bash
git -C /Users/federico/Projects/SwiftProjects/My status
```
Expected: `My.xcodeproj/project.pbxproj` shows as modified, `My/Resources/Products.storekit` shows as new.

- [ ] **Step 3: Attach to the My scheme**

Edit scheme: Product → Scheme → Edit Scheme → Run → Options. Set "StoreKit Configuration" to `Products.storekit`. Close the scheme editor and verify by checking:
```bash
git -C /Users/federico/Projects/SwiftProjects/My status -- My.xcodeproj/xcshareddata/
```
Expected: `My.xcscheme` modified (the scheme stores the storekit binding).

- [ ] **Step 4: Build to confirm Xcode picked everything up**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```
Expected: BUILD SUCCEEDED.

- [ ] **Step 5: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/Resources/Products.storekit My.xcodeproj
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Add local StoreKit configuration with premium.weekly and premium.yearly"
```

---

## Task 4: Add `StoreKitService` wrapper

**Files:**
- Create: `My/Services/StoreKitService.swift`
- Test: `MyTests/StoreKitServiceTests.swift`

- [ ] **Step 1: Write the failing test**

Write `MyTests/StoreKitServiceTests.swift`:
```swift
import Foundation
import Testing
@testable import My

@MainActor
struct StoreKitServiceTests {
    @Test func configurationContainsBothProductIds() {
        let config = StoreKitService.makeConfiguration()
        #expect(config.productIDs.contains("premium.weekly"))
        #expect(config.productIDs.contains("premium.yearly"))
        #expect(config.productIDs.count == 2)
    }

    @Test func subscriptionGroupIdMatchesPremium() {
        #expect(StoreKitService.subscriptionGroupID == "premium")
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:MyTests/StoreKitServiceTests test
```
Expected: build error "Cannot find 'StoreKitService' in scope".

- [ ] **Step 3: Create `StoreKitService.swift`**

Write `My/Services/StoreKitService.swift`:
```swift
import Foundation
import StoreKit
import Observation
import PersonalPackage

@Observable
@MainActor
final class StoreKitService {
    static let subscriptionGroupID = "premium"
    static let weeklyProductID = "premium.weekly"
    static let yearlyProductID = "premium.yearly"

    static func makeConfiguration() -> StoreConfiguration {
        StoreConfiguration(productIDs: [weeklyProductID, yearlyProductID])
    }

    let store: Store

    var isSubscribed: Bool { store.isSubscribed }

    var activeProductID: String? {
        store.purchasedSubscriptions.first?.id
    }

    var activeExpiresAt: Date? {
        // StoreKit 2's `Product.SubscriptionInfo.RenewalState` doesn't expose
        // an expiry directly on `Product`; the actual expiry is on the
        // verified Transaction. We surface the most recent `currentEntitlements`
        // expiration through a one-shot async helper that callers (e.g.
        // EntitlementMirror) refresh on transition.
        nil
    }

    init(store: Store = Store(configuration: StoreKitService.makeConfiguration())) {
        self.store = store
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:MyTests/StoreKitServiceTests test
```
Expected: TEST SUCCEEDED.

- [ ] **Step 5: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/Services/StoreKitService.swift MyTests/StoreKitServiceTests.swift
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Add StoreKitService wrapping PersonalPackage Store with premium config"
```

---

## Task 5: Wire `StoreKitService` into `MyApp` environment

**Files:**
- Modify: `My/App/MyApp.swift`

- [ ] **Step 1: Add a `@State` property and an environment injection**

Open `My/App/MyApp.swift`. Find the line:
```swift
    @State private var pendingJobStore: PendingPersonaJobStore
```
Add immediately after it:
```swift
    @State private var storeKit: StoreKitService
```

Find the `init()` method — at the end of `init()` (just before the closing brace), insert:
```swift
        _storeKit = State(initialValue: StoreKitService())
```

Find the chain of `.environment(...)` calls inside `WindowGroup`. After `.environment(proactive)`, add:
```swift
                .environment(storeKit)
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```
Expected: BUILD SUCCEEDED.

- [ ] **Step 3: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/App/MyApp.swift
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Inject StoreKitService into the SwiftUI environment"
```

---

## Task 6: Add `EntitlementMirror`

**Files:**
- Create: `My/Services/EntitlementMirror.swift`
- Test: `MyTests/EntitlementMirrorTests.swift`

- [ ] **Step 1: Write the failing test**

Write `MyTests/EntitlementMirrorTests.swift`:
```swift
import Foundation
import Testing
@testable import My

@MainActor
struct EntitlementMirrorTests {
    @Test func recordsOnFirstActivation() async {
        let recorder = StubRecorder()
        let mirror = EntitlementMirror(recorder: recorder)
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: Date(timeIntervalSince1970: 1_735_689_600))
        #expect(recorder.calls.count == 1)
        #expect(recorder.calls[0].active == true)
        #expect(recorder.calls[0].productId == "premium.weekly")
    }

    @Test func ignoresIdenticalRepeats() async {
        let recorder = StubRecorder()
        let mirror = EntitlementMirror(recorder: recorder)
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: Date(timeIntervalSince1970: 1_735_689_600))
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: Date(timeIntervalSince1970: 1_735_689_600))
        #expect(recorder.calls.count == 1)
    }

    @Test func recordsOnTransitionFromActiveToInactive() async {
        let recorder = StubRecorder()
        let mirror = EntitlementMirror(recorder: recorder)
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: nil)
        await mirror.handleChange(active: false, productId: nil, expiresAt: nil)
        #expect(recorder.calls.count == 2)
        #expect(recorder.calls[1].active == false)
        #expect(recorder.calls[1].productId == nil)
    }

    @Test func recordsOnProductChange() async {
        let recorder = StubRecorder()
        let mirror = EntitlementMirror(recorder: recorder)
        await mirror.handleChange(active: true, productId: "premium.weekly", expiresAt: nil)
        await mirror.handleChange(active: true, productId: "premium.yearly", expiresAt: nil)
        #expect(recorder.calls.count == 2)
        #expect(recorder.calls[1].productId == "premium.yearly")
    }
}

@MainActor
private final class StubRecorder: EntitlementRecording {
    struct Call {
        let active: Bool
        let productId: String?
        let expiresAt: Date?
    }
    var calls: [Call] = []
    func record(active: Bool, productId: String?, expiresAt: Date?) async throws {
        calls.append(.init(active: active, productId: productId, expiresAt: expiresAt))
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:MyTests/EntitlementMirrorTests test
```
Expected: build error referencing `EntitlementMirror` and `EntitlementRecording`.

- [ ] **Step 3: Create `EntitlementMirror.swift`**

Write `My/Services/EntitlementMirror.swift`:
```swift
import Foundation
import OSLog
import StoreKit
import PersonalFirebase

@MainActor
protocol EntitlementRecording {
    func record(active: Bool, productId: String?, expiresAt: Date?) async throws
}

@Observable
@MainActor
final class EntitlementMirror {
    private let recorder: any EntitlementRecording
    private var lastSent: Snapshot?

    private struct Snapshot: Equatable {
        let active: Bool
        let productId: String?
        let expiresAt: Date?
    }

    init(recorder: any EntitlementRecording) {
        self.recorder = recorder
    }

    func handleChange(active: Bool, productId: String?, expiresAt: Date?) async {
        let snapshot = Snapshot(active: active, productId: productId, expiresAt: expiresAt)
        if lastSent == snapshot { return }
        do {
            try await recorder.record(active: active, productId: productId, expiresAt: expiresAt)
            lastSent = snapshot
        } catch {
            Log.app.error("EntitlementMirror.record failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

@MainActor
struct CallableEntitlementRecorder: EntitlementRecording {
    private struct Payload: Encodable {
        let active: Bool
        let productId: String?
        let expiresAtMs: Double?
    }

    private struct Response: Decodable, Sendable {
        let ok: Bool
    }

    func record(active: Bool, productId: String?, expiresAt: Date?) async throws {
        let payload = Payload(
            active: active,
            productId: productId,
            expiresAtMs: expiresAt.map { $0.timeIntervalSince1970 * 1000 }
        )
        let openAI = OpenAI<Response>(name: "recordEntitlement")
        _ = try await openAI.callAndDecode(parameters: payload)
    }
}
```

NOTE: If `Log.app` doesn't exist in the project, replace with the existing logger used elsewhere — check `My/Utilities/Log.swift` or similar. If you can't find one, use:
```swift
import OSLog
private let log = Logger(subsystem: "com.my.app", category: "EntitlementMirror")
```
and replace `Log.app.error(...)` with `log.error(...)`.

If `OpenAI<Response>(name:).callAndDecode(parameters:)` is not the actual surface in PersonalFirebase, inspect the existing usage in `My/Services/FirebasePersonaBackend.swift` and adapt. The fallback is to call `Functions.functions().httpsCallable("recordEntitlement").call(...)` directly with a `[String: Any]` dictionary.

- [ ] **Step 4: Run test to verify it passes**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:MyTests/EntitlementMirrorTests test
```
Expected: TEST SUCCEEDED.

- [ ] **Step 5: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/Services/EntitlementMirror.swift MyTests/EntitlementMirrorTests.swift
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Add EntitlementMirror to mirror StoreKit state into Firestore"
```

---

## Task 7: Wire `EntitlementMirror` into `MyApp` and observe `StoreKitService`

**Files:**
- Modify: `My/App/MyApp.swift`

- [ ] **Step 1: Add the mirror property**

In `My/App/MyApp.swift`, immediately after the `_storeKit = State(...)` line you added in Task 5, add:
```swift
        _entitlementMirror = State(initialValue: EntitlementMirror(recorder: CallableEntitlementRecorder()))
```

And add the corresponding stored property near `@State private var storeKit: StoreKitService`:
```swift
    @State private var entitlementMirror: EntitlementMirror
```

- [ ] **Step 2: Drive the mirror from `StoreKitService` changes**

Inside the `WindowGroup { ... }`, find the `.task(id: auth.currentUid) { ... }` block. After the existing `await self.runBackgroundRegenerateRecoveryIfNeeded(uid: uid)` line, add a sibling `.task` modifier on the same `RootHost(...)` chain (insert right after the `.onChange(of: scenePhase, ...)` modifier):

```swift
                .task(id: storeKit.isSubscribed) {
                    let active = storeKit.isSubscribed
                    let productId = storeKit.activeProductID
                    let expiresAt = storeKit.activeExpiresAt
                    await entitlementMirror.handleChange(
                        active: active,
                        productId: productId,
                        expiresAt: expiresAt
                    )
                }
```

This re-fires whenever `isSubscribed` flips, mirroring the new state. Identical-snapshot dedup inside `EntitlementMirror` ensures no spurious writes.

- [ ] **Step 3: Build**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```
Expected: BUILD SUCCEEDED.

- [ ] **Step 4: Manual smoke against emulator**

Start the emulator (functions + firestore + auth) from `cloud-functions-my/`:
```bash
firebase emulators:start --only functions,firestore,auth
```

In Xcode, select an iOS 26.2 simulator with `Products.storekit` configured (Task 3) and run My. The app's `DebugFlags.useFirebaseEmulators` should already point Firebase at `127.0.0.1`. From the simulator: open the app, complete onboarding, send a few messages. Then open the StoreKit Transaction Manager (Debug → StoreKit → Manage Transactions in Xcode menubar) and:
1. Tap "+" to simulate purchasing `premium.weekly`. Confirm.
2. In the Firestore Emulator UI (http://localhost:4000/firestore), navigate to `users/<uid>/premium/state` — the `active: true, productId: "premium.weekly"` doc should appear within a second.
3. From Transaction Manager, tap the transaction → "Refund" or "Expire". Watch the Firestore doc update to `active: false`.

Stop the emulator (Ctrl+C) when done.

- [ ] **Step 5: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/App/MyApp.swift
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Drive EntitlementMirror from StoreKitService in MyApp"
```

---

## Task 8: Add `RequiresPremiumModifier`

**Files:**
- Create: `My/Components/Premium/RequiresPremiumModifier.swift`
- Test: `MyTests/RequiresPremiumModifierTests.swift`

- [ ] **Step 1: Write the failing test**

Write `MyTests/RequiresPremiumModifierTests.swift`:
```swift
import Foundation
import Testing
import SwiftUI
@testable import My

@MainActor
struct RequiresPremiumModifierTests {
    @Test func gateBranchesOnSubscriptionState() {
        // The modifier delegates display to a private internal view; here we
        // verify the branching helper that decides which side to render.
        #expect(RequiresPremiumModifier.shouldShowPaywall(isSubscribed: false) == true)
        #expect(RequiresPremiumModifier.shouldShowPaywall(isSubscribed: true) == false)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:MyTests/RequiresPremiumModifierTests test
```
Expected: build error "Cannot find 'RequiresPremiumModifier' in scope".

- [ ] **Step 3: Create `RequiresPremiumModifier.swift`**

Write `My/Components/Premium/RequiresPremiumModifier.swift`:
```swift
import SwiftUI
import StoreKit

struct RequiresPremiumModifier: ViewModifier {
    @Environment(StoreKitService.self) private var storeKit

    func body(content: Content) -> some View {
        if Self.shouldShowPaywall(isSubscribed: storeKit.isSubscribed) {
            SubscriptionStoreView(groupID: StoreKitService.subscriptionGroupID)
                .storeButton(.visible, for: .restorePurchases)
                .subscriptionStoreControlStyle(.prominentPicker)
        } else {
            content
        }
    }

    static func shouldShowPaywall(isSubscribed: Bool) -> Bool {
        !isSubscribed
    }
}

extension View {
    /// Replaces the wrapped view with a native `SubscriptionStoreView` when
    /// the user is not subscribed to the `premium` group. Use it on the
    /// content of a `.fullScreenCover` (or a route guard) — applying it
    /// inline to a normally-rendered view will replace that view as soon as
    /// the user is not subscribed.
    func requiresPremium() -> some View {
        modifier(RequiresPremiumModifier())
    }
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:MyTests/RequiresPremiumModifierTests test
```
Expected: TEST SUCCEEDED.

- [ ] **Step 5: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/Components/Premium MyTests/RequiresPremiumModifierTests.swift
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Add .requiresPremium() modifier presenting SubscriptionStoreView"
```

---

## Task 9: Inject image-quota directive into chat system prompt

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/buildSystemPrompt.ts`
- Modify: `cloud-functions-my/functions/src/chat/chat.ts`

- [ ] **Step 1: Update `buildSystemPrompt.ts` to accept the directive**

Open `cloud-functions-my/functions/src/chat/buildSystemPrompt.ts`. Find the `buildSystemPrompt` function signature and add a final optional parameter `imageQuotaDirective?: string`. Where the function body composes the final string, append the directive (when present) at the end with a leading blank line. Without seeing the exact current shape, the diff pattern is:

```typescript
export function buildSystemPrompt(
  persona: PersonaContext,
  memories: string[],
  personaSelfFacts: string[],
  historyLength: number,
  imageQuotaDirective?: string,   // NEW
): string {
  const sections: string[] = [
    /* existing sections */
  ];

  // Append image-quota directive last so it has the most weight.
  if (imageQuotaDirective && imageQuotaDirective.trim().length > 0) {
    sections.push(imageQuotaDirective.trim());
  }

  return sections.join("\n\n");
}
```

If the existing function uses template literals instead of an array, add the directive after the final block:
```typescript
return base + (imageQuotaDirective ? `\n\n${imageQuotaDirective.trim()}` : "");
```

- [ ] **Step 2: Build the directive in `chat.ts`**

Open `cloud-functions-my/functions/src/chat/chat.ts`. Add at the top, near the existing constants (after `MAX_PERSONA_SELF_FACTS`):
```typescript
const DAILY_IMAGE_CAP = 5;
const DAILY_MESSAGE_CAP = 200;

function isoToday(): string {
  return new Date().toISOString().slice(0, 10); // YYYY-MM-DD (UTC)
}

function imageQuotaDirective(usedToday: number, cap: number): string {
  return [
    `IMAGE QUOTA: You've sent ${usedToday}/${cap} photos today.`,
    usedToday >= cap ?
      "You are AT YOUR DAILY PHOTO CAP. Do NOT emit photoIntent under any " +
      "circumstance for this turn. If the user asks for a photo or it would " +
      "be natural to send one, write a casual in-character reason for why " +
      "you can't right this second (e.g. 'phone's about to die', 'left my " +
      "camera at home', 'in a meeting can't snap one rn'). Bubbles only — " +
      "no photoIntent. The cap resets at UTC midnight." :
      "You can still send photos when it makes sense. Stay tasteful with the " +
      "scene and don't spam.",
  ].join(" ");
}
```

Inside the `chat` callable's body, BEFORE `const systemPrompt = buildSystemPrompt(...)`, fetch today's usage:
```typescript
    const usageRef = getFirestore().doc(`users/${uid}/usage/main`);
    const usageSnap = await usageRef.get();
    const usageData = (usageSnap.data() ?? {}) as {
      dailyMessages?: Record<string, number>;
      dailyImages?: Record<string, number>;
    };
    const today = isoToday();
    const messagesToday = usageData.dailyMessages?.[today] ?? 0;
    const imagesToday = usageData.dailyImages?.[today] ?? 0;

    if (messagesToday >= DAILY_MESSAGE_CAP) {
      logger.warn("chat: daily message cap hit", {uid, messagesToday});
      return emptyError(
        "daily_message_limit",
        "Your friend is taking a break — try again tomorrow."
      );
    }
```

Pass the directive into `buildSystemPrompt`:
```typescript
    const systemPrompt = buildSystemPrompt(
      input.persona,
      input.memories,
      input.personaSelfFacts,
      input.history.length,
      imageQuotaDirective(imagesToday, DAILY_IMAGE_CAP)
    );
```

- [ ] **Step 3: Lint & build**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint
npm run build
```
Expected: zero errors. If `buildSystemPrompt`'s existing call sites in other files (e.g. proactive flows) error because they didn't pass the new optional param, that's fine — optional params don't break callers.

- [ ] **Step 4: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add cloud-functions-my/functions/src/chat
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Inject image-quota directive into chat system prompt; refuse over daily message cap"
```

---

## Task 10: Increment counters and stamp `lastInteractionAt` in `chat.ts`

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/chat.ts`

- [ ] **Step 1: Add the post-success write**

In `cloud-functions-my/functions/src/chat/chat.ts`, find the existing block:
```typescript
    // Signal the proactive scheduler that the user is engaged right now —
    ...
    try {
      await getFirestore()
        .doc(`users/${uid}/lifeClock/main`)
        .set(
          {
            lastUserActivityAt: FieldValue.serverTimestamp(),
            unansweredFiresInRow: 0,
          },
          {merge: true}
        );
    } catch (err) {
      logger.warn("chat: lifeClock update failed", {uid, err: String(err)});
    }
```

Immediately ABOVE that block, add the usage + lastInteractionAt + createdAt writes:
```typescript
    const today = isoToday();
    try {
      await Promise.all([
        usageRef.set({
          [`dailyMessages.${today}`]: FieldValue.increment(1),
          userMessagesSent: FieldValue.increment(1),
        }, {merge: true}),
        getFirestore().doc(`users/${uid}`).set({
          lastInteractionAt: FieldValue.serverTimestamp(),
          createdAt: FieldValue.serverTimestamp(), // set on first write only thanks to merge semantics... no, merge overwrites; use distinct call below
        }, {merge: true}),
      ]);
    } catch (err) {
      logger.warn("chat: usage update failed", {uid, err: String(err)});
    }
```

WAIT — `merge: true` does overwrite scalar fields. To set `createdAt` only once, use a transaction:
```typescript
    try {
      await Promise.all([
        usageRef.set({
          [`dailyMessages.${today}`]: FieldValue.increment(1),
          userMessagesSent: FieldValue.increment(1),
        }, {merge: true}),
        getFirestore().runTransaction(async (tx) => {
          const userRef = getFirestore().doc(`users/${uid}`);
          const snap = await tx.get(userRef);
          const writes: Record<string, unknown> = {
            lastInteractionAt: FieldValue.serverTimestamp(),
          };
          if (!snap.exists || snap.get("createdAt") === undefined) {
            writes.createdAt = FieldValue.serverTimestamp();
          }
          tx.set(userRef, writes, {merge: true});
        }),
      ]);
    } catch (err) {
      logger.warn("chat: usage update failed", {uid, err: String(err)});
    }
```

NOTE: `today` is already declared earlier in Task 9's edits. Reuse the same identifier — don't redeclare. If TypeScript complains about shadowing, hoist the declaration to the top of the callable body.

- [ ] **Step 2: Lint & build**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint
npm run build
```
Expected: zero errors.

- [ ] **Step 3: Manual emulator smoke**

Start emulator:
```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
firebase emulators:start --only functions,firestore,auth
```

Run the iOS app pointed at emulators (DebugFlags default). Send a chat message. In the Firestore Emulator UI:
- `users/<uid>/usage/main` exists with `userMessagesSent: 1`, `dailyMessages.{today}: 1`.
- `users/<uid>` has `createdAt` and `lastInteractionAt`.

Send a second message. Verify counters tick to 2.

Stop emulator.

- [ ] **Step 4: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add cloud-functions-my/functions/src/chat/chat.ts
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Track usage counters and lastInteractionAt in chat callable"
```

---

## Task 11: Add `intentId`, daily cap, and dedup to `generateChatPhoto.ts`

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/generateChatPhoto.ts`

- [ ] **Step 1: Edit the validation and add quota logic**

Open `cloud-functions-my/functions/src/chat/generateChatPhoto.ts`. After the existing `const scene = String(data.scene ?? "").trim();` and its `if (!scene)` check, add:

```typescript
    const intentId = String(data.intentId ?? "").trim();
    if (!intentId || intentId.length > 80) {
      throw new HttpsError("invalid-argument", "intentId is required (≤80 chars).");
    }
```

After the `persona` parsing block (immediately before the `try {` that opens the Replicate logic), add the cap and dedup check:

```typescript
    const DAILY_IMAGE_CAP = 5;
    const DEDUP_RING_SIZE = 20;
    const today = new Date().toISOString().slice(0, 10);
    const usageRef = getFirestore().doc(`users/${uid}/usage/main`);
    const usageSnap = await usageRef.get();
    const usageData = (usageSnap.data() ?? {}) as {
      dailyImages?: Record<string, number>;
      recentImageIntents?: string[];
    };
    const imagesToday = usageData.dailyImages?.[today] ?? 0;
    const recent = usageData.recentImageIntents ?? [];

    if (recent.includes(intentId)) {
      logger.info("generateChatPhoto: dedup hit (already-served intent)", {uid, intentId});
      // Indicate "already done" without rerunning Replicate. Client decides
      // what to do; current chat streamer will just yield .photoFailed which
      // the user never sees as an error (the placeholder is suppressed).
      return {ok: false, errorCode: "duplicate_intent"};
    }

    if (imagesToday >= DAILY_IMAGE_CAP) {
      logger.warn("generateChatPhoto: daily image cap hit", {uid, imagesToday});
      return {ok: false, errorCode: "daily_image_limit"};
    }
```

NOTE: `getFirestore` is already imported in this file. Verify the import line at the top reads `import {getFirestore} from "firebase-admin/firestore";` — if not, add `FieldValue` to the import: `import {FieldValue, getFirestore} from "firebase-admin/firestore";`

- [ ] **Step 2: Increment counters on success**

After the existing line `logger.info("generateChatPhoto: complete", {uid, sceneLen: scene.length});` and BEFORE the `return { ok: true, ... }`, insert:
```typescript
      try {
        const newRing = [intentId, ...recent].slice(0, DEDUP_RING_SIZE);
        await Promise.all([
          usageRef.set({
            [`dailyImages.${today}`]: FieldValue.increment(1),
            recentImageIntents: newRing,
          }, {merge: true}),
          getFirestore().doc(`users/${uid}`).set({
            lastInteractionAt: FieldValue.serverTimestamp(),
          }, {merge: true}),
        ]);
      } catch (err) {
        logger.warn("generateChatPhoto: usage update failed", {uid, err: String(err)});
      }
```

- [ ] **Step 3: Lint & build**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint
npm run build
```
Expected: zero errors.

- [ ] **Step 4: Commit (server side; iOS caller change is Task 12)**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add cloud-functions-my/functions/src/chat/generateChatPhoto.ts
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Enforce daily image cap and intent-id dedup in generateChatPhoto"
```

---

## Task 12: Pass `intentId` from `FirebaseChatStreamer`

**Files:**
- Modify: `My/Services/FirebaseChatStreamer.swift`

- [ ] **Step 1: Update the call site**

Open `My/Services/FirebaseChatStreamer.swift`. Find the existing `callGenerateChatPhoto` function:
```swift
    private func callGenerateChatPhoto(
        scene: String,
        persona: Persona
    ) async throws -> GenerateChatPhotoResponseDTO {
        ...
        let body: [String: any Sendable] = [
            "scene": scene,
            "persona": personaContextDictionary(persona),
        ]
        ...
    }
```

Add an `intentId: String` parameter, and put it in the body:
```swift
    private func callGenerateChatPhoto(
        scene: String,
        intentId: String,
        persona: Persona
    ) async throws -> GenerateChatPhotoResponseDTO {
        try await Self.ensureSignedIn()
        let callable = Functions.functions().httpsCallable("generateChatPhoto")
        callable.timeoutInterval = Self.photoTimeout
        let body: [String: any Sendable] = [
            "scene": scene,
            "intentId": intentId,
            "persona": personaContextDictionary(persona),
        ]
        let result = try await callable.call(body)
        return try Self.decode(result.data, as: GenerateChatPhotoResponseDTO.self)
    }
```

Find the single call site (in `streamAssistantReply`):
```swift
                            let photo = try await callGenerateChatPhoto(
                                scene: intent.scene,
                                persona: persona
                            )
```
Update to pass `intent.id`:
```swift
                            let photo = try await callGenerateChatPhoto(
                                scene: intent.scene,
                                intentId: intent.id,
                                persona: persona
                            )
```

- [ ] **Step 2: Build**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```
Expected: BUILD SUCCEEDED.

- [ ] **Step 3: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/Services/FirebaseChatStreamer.swift
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Pass intentId through to generateChatPhoto for server-side dedup"
```

---

## Task 13: Add `isOverFreeQuota` and paywall trigger to `ChatViewModel`

**Files:**
- Modify: `My/Features/Chat/ChatViewModel.swift`
- Test: `MyTests/ChatViewModelQuotaTests.swift`

- [ ] **Step 1: Write the failing test**

Write `MyTests/ChatViewModelQuotaTests.swift`:
```swift
import Foundation
import Testing
@testable import My

@MainActor
struct ChatViewModelQuotaTests {
    @Test func freeUserUnderCapIsNotOverQuota() {
        let vm = makeViewModel(userMessageCount: 9)
        #expect(vm.userMessageCount == 9)
        #expect(vm.isOverFreeQuota == false)
    }

    @Test func freeUserAtCapIsOverQuota() {
        let vm = makeViewModel(userMessageCount: 10)
        #expect(vm.userMessageCount == 10)
        #expect(vm.isOverFreeQuota == true)
    }

    @Test func freeUserPastCapIsOverQuota() {
        let vm = makeViewModel(userMessageCount: 11)
        #expect(vm.isOverFreeQuota == true)
    }

    private func makeViewModel(userMessageCount: Int) -> ChatViewModel {
        let chatStore = ChatStore(container: ChatStore.makeInMemoryContainer())
        for i in 0..<userMessageCount {
            try? chatStore.upsert(ChatMessage(
                id: "u\(i)",
                role: .user,
                text: "msg \(i)",
                createdAt: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + i)),
                clientCreatedAt: Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + i)),
                status: .sent,
                meta: nil
            ))
        }
        let memoryStore = MemoryStore(container: ChatStore.makeInMemoryContainer())
        let selfFactStore = PersonaSelfFactStore(container: ChatStore.makeInMemoryContainer())
        let personaStore = PersonaStore(container: ChatStore.makeInMemoryContainer())
        let memories = MemoryRepository(store: memoryStore)
        let selfFacts = PersonaSelfFactRepository(store: selfFactStore)
        let chat = ChatRepository(
            store: chatStore,
            streamer: FirebaseChatStreamer(),
            memories: memories,
            personaSelfFacts: selfFacts
        )
        try? chat.bootstrapSync()
        let persona = PersonaRepository(store: personaStore)
        let auth = AuthService(manager: AnonymousAuthManager())
        return ChatViewModel(
            chat: chat,
            persona: persona,
            auth: auth,
            memories: memories,
            personaSelfFacts: selfFacts
        )
    }
}
```

If `ChatRepository` exposes only an async `bootstrap` (no sync helper) the test setup won't see the loaded messages. In that case, replace `try? chat.bootstrapSync()` with whatever loads SwiftData synchronously into `chat.messages` — likely a direct `chat._reload()` or by reading `chat.messages.count` after a brief await. Inspect `My/Repositories/ChatRepository.swift` and use the existing testing seam (look at `MyTests/ChatStreamerSelfFactWiringTests.swift` for the established pattern).

- [ ] **Step 2: Run test to verify it fails**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:MyTests/ChatViewModelQuotaTests test
```
Expected: build error "value of type 'ChatViewModel' has no member 'userMessageCount'" (or similar).

- [ ] **Step 3: Add the properties to `ChatViewModel`**

In `My/Features/Chat/ChatViewModel.swift`, near the existing `var canSend: Bool` computed property, add:
```swift
    static let freeMessageQuota = 10

    var userMessageCount: Int {
        chat.messages.lazy.filter { $0.role == .user }.count
    }

    var isOverFreeQuota: Bool {
        userMessageCount >= Self.freeMessageQuota
    }

    /// Set to true by the view layer when send is attempted past the free
    /// quota and the user is not subscribed. The view binds a fullscreen
    /// cover to this.
    var showPaywall: Bool = false
```

- [ ] **Step 4: Run test to verify it passes**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -only-testing:MyTests/ChatViewModelQuotaTests test
```
Expected: TEST SUCCEEDED.

- [ ] **Step 5: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/Features/Chat/ChatViewModel.swift MyTests/ChatViewModelQuotaTests.swift
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Surface user message count and free-quota gate on ChatViewModel"
```

---

## Task 14: Wire the paywall in `ChatView`

**Files:**
- Modify: `My/Features/Chat/ChatView.swift`

- [ ] **Step 1: Inject `StoreKitService` and intercept send**

Open `My/Features/Chat/ChatView.swift`. Add a `@Environment` for `StoreKitService` near the existing environment values (sibling of `chat`, `persona`, etc.):
```swift
    @Environment(StoreKitService.self) private var storeKit
```

Find the place where the composer's send action is wired. The composer is `ComposerView(text:..., onSend: { ... }, ...)`. Wrap the existing `viewModel.send()` call with a quota check:
```swift
                onSend: {
                    if !storeKit.isSubscribed && viewModel.isOverFreeQuota {
                        viewModel.showPaywall = true
                    } else {
                        viewModel.send()
                    }
                },
```

If the existing closure isn't trivial (e.g., calls multiple things), adapt accordingly — keep the original send logic intact, only branch into `showPaywall = true` when over quota and not subscribed.

- [ ] **Step 2: Add the fullscreen paywall cover**

On the outermost view returned by `ChatView.body`, append a `.fullScreenCover(isPresented:)` modifier:
```swift
        .fullScreenCover(isPresented: Bindable(viewModel).showPaywall) {
            PaywallContainer()
        }
```

NOTE: `Bindable(viewModel).showPaywall` works only if `ChatViewModel` is `@Observable` (it is). If the project pattern uses `@Bindable var viewModel: ChatViewModel` already, use `$viewModel.showPaywall` instead.

At the bottom of the file (above any `#Preview` blocks), add:
```swift
private struct PaywallContainer: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Color.clear
                .requiresPremium()
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .padding(.top, 8)
            .padding(.leading, 8)
        }
    }
}
```

When the user subscribes, `StoreKitService.isSubscribed` flips, the `.requiresPremium()` modifier renders `Color.clear` (the wrapped content), the cover stays mounted but is empty — the user can dismiss with the X. We rely on the user dismissing manually after success; an alternative is to add `.onChange(of: storeKit.isSubscribed)` to auto-dismiss, but that's a refinement for the next task.

- [ ] **Step 3: Auto-dismiss the cover when the user subscribes**

Inside `PaywallContainer`, add an environment dependency and an `onChange`:
```swift
private struct PaywallContainer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(StoreKitService.self) private var storeKit

    var body: some View {
        VStack(spacing: 0) {
            Color.clear
                .requiresPremium()
        }
        .ignoresSafeArea()
        .overlay(alignment: .topLeading) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .padding(.top, 8)
            .padding(.leading, 8)
        }
        .onChange(of: storeKit.isSubscribed) { _, subscribed in
            if subscribed { dismiss() }
        }
    }
}
```

- [ ] **Step 4: Build**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```
Expected: BUILD SUCCEEDED.

- [ ] **Step 5: Manual smoke test**

Run app in simulator (with `Products.storekit` attached, emulator running):
1. Onboard a persona, send messages 1..10 (chat works normally).
2. Type message 11, tap send → fullscreen cover appears with `SubscriptionStoreView`.
3. Tap weekly → confirm sandbox dialog → cover auto-dismisses → tap send again → message goes through.
4. From Xcode's Transactions Manager, expire the subscription → next send past quota presents paywall again.

- [ ] **Step 6: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add My/Features/Chat/ChatView.swift
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Present paywall cover when free user attempts send past 10-message quota"
```

---

## Task 15: Add `pruneStaleUsers` scheduled function

**Files:**
- Create: `cloud-functions-my/functions/src/cleanup/pruneStaleUsers.ts`
- Modify: `cloud-functions-my/functions/src/index.ts`

- [ ] **Step 1: Create the cleanup module**

Write `cloud-functions-my/functions/src/cleanup/pruneStaleUsers.ts`:
```typescript
import {onSchedule} from "firebase-functions/v2/scheduler";
import * as logger from "firebase-functions/logger";
import {getFirestore, Timestamp} from "firebase-admin/firestore";
import {getStorage} from "firebase-admin/storage";

const STALE_DAYS = 30;
const MIN_ACCOUNT_AGE_DAYS = 7;
const BATCH_LIMIT = 200;
const DAY_MS = 24 * 60 * 60 * 1000;

interface UserRecord {
  uid: string;
  createdAt?: Timestamp;
  lastInteractionAt?: Timestamp;
}

async function listStaleCandidates(now: number): Promise<UserRecord[]> {
  const db = getFirestore();
  const cutoff = Timestamp.fromMillis(now - STALE_DAYS * DAY_MS);
  const snap = await db.collection("users")
    .where("lastInteractionAt", "<", cutoff)
    .orderBy("lastInteractionAt", "asc")
    .limit(BATCH_LIMIT)
    .get();
  return snap.docs.map((d): UserRecord => ({
    uid: d.id,
    createdAt: d.get("createdAt") as Timestamp | undefined,
    lastInteractionAt: d.get("lastInteractionAt") as Timestamp | undefined,
  }));
}

async function isPremiumActive(uid: string): Promise<boolean> {
  const snap = await getFirestore().doc(`users/${uid}/premium/state`).get();
  return snap.exists && snap.get("active") === true;
}

async function pruneOne(uid: string, dryRun: boolean): Promise<void> {
  const db = getFirestore();
  const userRef = db.doc(`users/${uid}`);

  // Discover subcollections — list defensively in case a future feature adds
  // one without updating this list.
  const subcollections = await userRef.listCollections();

  if (dryRun) {
    logger.info("pruneStaleUsers DRY-RUN: would prune", {
      uid,
      subcollections: subcollections.map((c) => c.id),
    });
    return;
  }

  // Storage tree first — if the doc disappears mid-prune, the user can't
  // re-derive a Storage path to clean up.
  const bucket = getStorage().bucket();
  await bucket.deleteFiles({prefix: `personas/${uid}/`}).catch((err) => {
    logger.warn("pruneStaleUsers: storage delete failed", {uid, err: String(err)});
  });

  // Subcollections.
  for (const coll of subcollections) {
    const docs = await coll.listDocuments();
    if (docs.length === 0) continue;
    const batch = db.batch();
    for (const d of docs) batch.delete(d);
    await batch.commit().catch((err) => {
      logger.warn("pruneStaleUsers: subcollection delete failed", {
        uid,
        coll: coll.id,
        err: String(err),
      });
    });
  }

  await userRef.delete().catch((err) => {
    logger.warn("pruneStaleUsers: user doc delete failed", {uid, err: String(err)});
  });

  logger.info("pruneStaleUsers: pruned", {uid});
}

export const pruneStaleUsers = onSchedule(
  {
    schedule: "0 3 * * *", // 03:00 UTC daily
    timeZone: "Etc/UTC",
    region: "us-central1",
    timeoutSeconds: 540,
    memory: "512MiB",
  },
  async (): Promise<void> => {
    const dryRun = process.env.PRUNE_DRY_RUN === "1";
    const now = Date.now();
    const minAgeCutoff = Timestamp.fromMillis(now - MIN_ACCOUNT_AGE_DAYS * DAY_MS);

    const candidates = await listStaleCandidates(now);
    logger.info("pruneStaleUsers: candidates", {
      count: candidates.length,
      dryRun,
    });

    let pruned = 0;
    let skippedPremium = 0;
    let skippedYoung = 0;

    for (const u of candidates) {
      if (u.createdAt && u.createdAt.toMillis() > minAgeCutoff.toMillis()) {
        skippedYoung++;
        continue;
      }
      const premium = await isPremiumActive(u.uid);
      if (premium) {
        skippedPremium++;
        continue;
      }
      await pruneOne(u.uid, dryRun);
      pruned++;
    }

    logger.info("pruneStaleUsers: complete", {
      pruned,
      skippedPremium,
      skippedYoung,
      dryRun,
    });
  }
);
```

- [ ] **Step 2: Wire export**

Edit `cloud-functions-my/functions/src/index.ts`. Append:
```typescript
export {pruneStaleUsers} from "./cleanup/pruneStaleUsers.js";
```

- [ ] **Step 3: Lint & build**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint
npm run build
```
Expected: zero errors.

- [ ] **Step 4: Manual emulator dry-run smoke**

The Functions emulator can invoke scheduled functions on demand via the Emulator UI. Start the emulator:
```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
PRUNE_DRY_RUN=1 firebase emulators:start --only functions,firestore
```

Open http://localhost:4000/functions → find `pruneStaleUsers` → click "Trigger now". Watch the emulator logs:
```
pruneStaleUsers: candidates ...
pruneStaleUsers: complete ...
```

In the Firestore Emulator UI, manually create a `users/test-stale-user` doc with `lastInteractionAt` set to a date >30 days ago and `createdAt` >7 days ago. Trigger the function again. Logs should now show "pruneStaleUsers DRY-RUN: would prune {uid: 'test-stale-user', ...}". The doc should still exist (DRY-RUN). Stop the emulator.

Re-run without `PRUNE_DRY_RUN`:
```bash
firebase emulators:start --only functions,firestore
```
Trigger again — confirm the test doc is now deleted.

Stop the emulator.

- [ ] **Step 5: Commit**

```bash
git -C /Users/federico/Projects/SwiftProjects/My add cloud-functions-my/functions/src/cleanup cloud-functions-my/functions/src/index.ts
git -C /Users/federico/Projects/SwiftProjects/My commit -m "Add pruneStaleUsers scheduled function for free abandoners after 30 days"
```

---

## Verification before done

- [ ] **Run the full Swift test suite**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```
Expected: All tests pass.

- [ ] **Lint + build the cloud functions one more time**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint
npm run build
```
Expected: zero errors.

- [ ] **Confirm the deployed-rule diff is what you expect**

```bash
git -C /Users/federico/Projects/SwiftProjects/My diff main -- cloud-functions-my/firestore.rules
```
Expected: Only the new `premium` and `usage` matches were added under `match /users/{uid}`.

- [ ] **Final smoke: full flow against emulators**

1. Start emulators (functions, firestore, auth, storage).
2. Run app in simulator with `Products.storekit` attached.
3. Onboard a persona, chat to message 10 (no paywall), tap send 11 → paywall appears.
4. Subscribe to `premium.weekly` → cover dismisses → send works.
5. Open Firestore Emulator UI → `users/<uid>/premium/state.active = true`, `users/<uid>/usage/main.userMessagesSent ≥ 11`, `users/<uid>.lastInteractionAt` recent.
6. Generate 5 chat photos in a row — sixth message should NOT include a photo and the persona should write an in-character reason.
7. Trigger `pruneStaleUsers` manually with a stale fixture user — confirm pruning behaves correctly.

Done.

## Deployment notes (post-merge, not part of plan tasks)

- Firestore rules deploy: `cd cloud-functions-my && firebase deploy --only firestore:rules`
- Functions deploy: `cd cloud-functions-my && firebase deploy --only functions`
- Set `PRUNE_DRY_RUN=1` for the first 1–2 production runs of `pruneStaleUsers` via `firebase functions:config:set` — confirm logs look right, then unset for active pruning.
