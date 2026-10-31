# AI data-sharing consent

Issue: https://github.com/federicoramos77/My/issues/4

The disclosure precedes onboarding and appears once for existing installations without current permission. A local record stores the explicit choice, disclosure version (`2026-10-31.1`) and timestamp. Onboarding completion is never treated as consent. “Not now” records a decline: users who have not completed onboarding stay on the disclosure until they grant permission. Existing users can read saved conversations and access Settings. Settings → AI data sharing offers review, withdrawal and re-consent. Chat, moderation, custom creation, image regeneration and proactive uploads are gated at their transport boundaries.

OpenAI receives submitted text and chat photos, conversation and enabled memories, persona context, time-zone/local-time context and a random user identifier. Replicate receives derived image prompts, generated reference images and the random user identifier. The bundled privacy policy has been corrected to describe chat-photo forwarding and proactive-context storage; the previous policy incorrectly said this content never left the device.

## Server coordination

A cloud function is an implementation choice, not a storage mechanism prescribed by App Review Guideline 5.1.2(i). My needs a server-visible choice because the proactive scheduler runs when the app is closed. `setAIConsent` stores only the latest permission metadata at `users/{uid}/privacy/aiConsent`; it also deletes proactive context on withdrawal. The local record remains the source for the UI. No consent history or user content is included in the permission record.

Persona replacement and Settings → Delete all data preserve the account-level permission record while removing old persona context. This keeps an existing choice intact, including a decline or withdrawal, and avoids deleting a granted permission behind the app's cached server acknowledgement.

The app serializes permission updates, waits for acknowledgement before sending content, and checks that the choice has not changed while awaiting acknowledgement. Timestamps are monotonically increasing to reject delayed older updates. Withdrawal immediately blocks new local requests even offline. The metadata update is retried at startup, on foregrounding, or using the review screen's Retry connection button. Server-side scheduled activity cannot be stopped while the device is disconnected; the review screen explains pending synchronization. Requests already in progress may finish.

Backend provider transports recheck permission before each OpenAI/Replicate request, including SDK retries and later image-generation stages. Context uploads check permission inside the same Firestore transaction that stores the context, preventing a concurrent withdrawal from leaving old context behind. Missing or outdated permission fails closed, including for old app versions. Catalog seeding is an admin-only operation using curated content and does not require an individual user's consent.

## Coordinated release

The backend changes are committed as `1b69b40` in a separate worktree at `/private/tmp/my-ai-consent-backend`, on `feat/ai-data-sharing-consent`, based on backend commit `9847786`. The existing backend checkout and its branch are preserved. Neither repository's task branch has been pushed.

Deploy the backend changes together before distributing the new app: `setAIConsent`, `moderate`, `chat`, `onboardCreatePersona`, `regeneratePersonaImages`, `setProactiveContext`, `tickProactiveLifeClock`, and `deleteUserData`. Older app versions without recorded permission will be unable to use AI after that deployment; plan the release accordingly. Both bundled legal pages (`My/Resources/Legal/privacy-policy.html` and `terms-of-service.html`) describe the permission flow, decline and withdrawal behavior, and data deletion. Federico will copy these updates to the separately maintained website before release. No website update, production deployment, or paid generation was performed during development.

Keep the disclosure version in `AIConsentRecord.swift` and `privacy/aiConsent.ts` aligned. Bump it for material changes to providers, shared data, or processing purposes. Do not bump it for cosmetic wording changes or translations.

## Verification

Automated coverage includes fresh/legacy local state, persisted grant/decline/withdrawal/re-consent, outdated/corrupt records, offline synchronization, delayed grant versus withdrawal, clock rollback, provider transport blocking, endpoint rejection, and transactional proactive-context deletion. `AIConsentStoreTests` uses isolated defaults and a fake metadata transport; backend tests do not invoke paid AI services.

The disclosure is previewed in Xcode at standard and accessibility text sizes. Full production callable delivery, paid generation and background push delivery require a signed-device check after coordinated deployment. The existing three generic UI tests did not run in the full Xcode test invocation; unit tests completed successfully.

Verified on 2026-10-31: final app/test build passed; the full iOS run passed 182 unit-test cases (three generic UI tests had no result), and the final focused run passed all 18 cases, including the additional failed-grant/withdrawal race. Backend unit tests passed 113/113, ESLint passed, and the Firestore emulator transaction test passed. Standard and AX 3 disclosure previews were rendered and visually inspected.

The legal-document follow-up checked both HTML documents for balanced markup and resolving local links. Reviewing cleanup against the retention wording uncovered that persona replacement and Delete all data would remove the new permission record. Both cleanup paths now preserve it. The backend build and ESLint passed; all 7 Firestore/Storage emulator tests passed, including preservation of grants, declines and withdrawals through both cleanup paths. The app was not rebuilt for the HTML-only follow-up.

Before committing, a reported Swift concurrency warning in `AIConsentView` was fixed by resolving the shared consent store inside the main-actor initializer instead of in its default argument. The app and test targets rebuilt successfully, and Xcode reported no diagnostics in that file.

To repeat the backend integration check after installing dependencies and building, run from the backend repository:

```sh
firebase emulators:exec --only firestore,storage --project demo-ai-consent 'node --test functions/lib/privacy/aiConsent.spec.js'
```
