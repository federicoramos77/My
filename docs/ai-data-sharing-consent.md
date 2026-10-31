# AI data-sharing consent

Issue: https://github.com/federicoramos77/My/issues/4

The app opens normally, with no permission prompt at launch. New users can pass the age screen, choose a vibe, and browse personas first. The disclosure appears when they tap Start chatting or Create your own. Existing users can read saved conversations and open Settings; attempting a message or camera action requests permission if needed. Explicit retry and regeneration actions also request permission when needed. A local record stores the explicit choice, disclosure version (`2026-10-31.1`) and timestamp. Onboarding completion is never treated as consent. “Not now” records a decline and dismisses the sheet, preserving the current screen and any chat draft. Accepting resumes the requested action once the sheet has closed; cancelling or swiping it away does not run that action. Settings → AI data sharing offers review, withdrawal and re-consent. Chat, moderation, custom creation, image regeneration and proactive uploads remain gated at their transport boundaries.

OpenAI receives submitted text and chat photos, conversation and enabled memories, persona context, time-zone/local-time context and a random user identifier. Replicate receives derived image prompts, generated reference images and the random user identifier. The bundled privacy policy has been corrected to describe chat-photo forwarding and proactive-context storage; the previous policy incorrectly said this content never left the device.

## Enforcement and registration

Consent is enforced in the iOS app. Existing backend functions do not read consent records or require new fields in their requests. Chat, moderation, custom creation, image generation, proactive-context upload, scheduled processing, and cleanup match backend commit `9847786` (the Sol/image-evaluation branch). Older App Store versions continue using the same backend contract. OpenAI and Replicate clients have no consent wrappers; the existing content-moderation checks remain intact.

The only new production endpoint is authenticated `setAIConsent`. It records the latest choice, disclosure version, client timestamp, and server receipt timestamp at `aiConsentRecords/{uid}`. It derives the UID from authentication and discards extra payload fields. It records the supplied disclosure version without deciding whether that version authorizes AI. The app owns that decision. Existing Firestore rules deny direct client access to this collection.

The record lives outside the persona tree so persona replacement and Delete all data preserve it without modifications to either existing cleanup function. The superseded implementation used `users/{uid}/privacy/aiConsent`; those records are no longer consulted. The app sends its current local choice at the next authenticated launch, creating the new account-level record.

On decline or withdrawal, the registration transaction also removes saved proactive context. This is a one-time cleanup when recording the choice, not a check in the scheduler or AI request path. Work already submitted can finish. If a context upload started before withdrawal finishes afterward, the new app repeats the refusal after the upload returns to clear that late snapshot. An ambiguous network failure or app termination can leave server work in progress; the next launch retries the recorded choice. Older clients remain compatible even if a record exists.

The app serializes metadata updates and checks permission locally at each transport boundary. It waits for the first successful registration of a changed choice before sending content, then reuses that acknowledgement during the session; normal chat turns do not re-register or query consent. Timestamps increase monotonically so delayed updates cannot overwrite a later choice. Withdrawal immediately blocks new local requests even offline. Pending registration is retried at authenticated startup, on foregrounding, or from Settings. The review screen reports synchronization failures.

## Release

The emergency deployment was performed by Federico from `chore/gpt-6-1-sol-image-evaluation` (`9847786`). The correction is committed as `df1b95b` and merged into local backend `main`. Compared with `9847786`, its only additions are `setAIConsent`, its export, and tests. The backend checkout is on `main`; this correction has not been pushed or deployed by the agent.

After the emergency rollback, deploy only the new registration endpoint before distributing the new app:

```sh
firebase deploy --only functions:setAIConsent --project my-da130
```

Existing functions need no further change from `9847786`. The bundled privacy policy and terms describe app-level permission, registration, withdrawal, and the limits of stopping already-submitted work. Federico will copy these documents to the separately maintained website before release.

Bump `AIConsentRecord.currentVersion` when providers, shared data, or processing purposes materially change. The backend records this version as metadata and does not need a matching release. Do not bump it for cosmetic wording or translations.

## Verification

Verified on 2026-10-31: 94 existing backend files match `9847786` byte for byte, with only the registration export added to `index.ts`. Backend build, lint, all 111 unit tests, and all 7 Firestore/Storage emulator tests passed. The app and test targets built successfully; all 27 focused consent/onboarding tests passed. No diagnostics were emitted for the consent, proactive-upload, or preview files in that build.

The review compares every existing backend file with `9847786`, checks all app AI transport boundaries, and checks disclosure/legal wording against the implementation. Backend tests cover metadata validation, authentication, field filtering, stale/conflicting updates, legacy moderation with mocked provider responses, and existing persona-creation payloads. Emulator tests cover legacy context uploads without consent, one-time context removal, retrying a withdrawal after a late upload, and consent-record retention through unchanged cleanup functions. Tests do not invoke paid AI providers.

App tests cover fresh and upgraded state, persisted choices, invalid/outdated records, offline registration, withdrawal races, avoiding repeated registration on normal actions, action-triggered prompts, cancellation, Not now, draft preservation, and resuming a requested action once after dismissal.

To repeat the backend checks after installing dependencies:

```sh
npm --prefix functions test
npm --prefix functions run lint
firebase emulators:exec --only firestore,storage --project demo-ai-consent 'node --test functions/lib/privacy/aiConsent.spec.js'
```

The original disclosure was rendered and inspected at standard and accessibility sizes. The later first-launch preview attempt timed out; the revised action-triggered presentation has automated coverage but no successful rendered preview yet. Production message delivery and background push delivery still need a signed-device check after deployment.
