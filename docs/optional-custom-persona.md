# Optional custom persona onboarding

The picker keeps the ready-made personas as the immediate route into chat. “Create your own” is a separate, optional choice, also available later in Settings. Both the introduction and final confirmation explain that generation usually takes about two minutes and may take longer. Users can leave the questionnaire, cancel generation, or return to presets after an error.

## Disable the onboarding alternative

In Firebase Console → Remote Config, add or edit the Boolean parameter `onboarding_custom_persona_enabled` and publish `false`. Use the same value for all users. The default in the app is `true`; `FeatureFlags.onboardingCustomPersonaDefault` is also a single build-time switch.

The app loads the last activated value immediately, fetches without blocking onboarding, and listens for real-time changes. A device must reach Firebase to receive a new value; an offline device keeps its last activated value (or the bundled default). The flag hides the onboarding entry and adjusts the picker text. Settings and an already-started creation/recovery remain available. No production Remote Config template was changed by this implementation.

## Creation allowance

Free users get one successful custom creation per retained anonymous Firebase user ID, shared between onboarding and Settings. Subscribers can create more, with a server-enforced allowance of ten successful creations per UTC calendar month. Successful free creations also count toward that month when upgrading. The UI describes the subscriber benefit without publishing a numeric cap. Choosing a preset does not consume it. A Firestore transaction publishes the generated persona and increments the lifetime and monthly counters together. Old and new apps use the same callable and allowance; older payloads without a request ID receive a server-generated ID. Concurrent creation requests are serialized; the local consumed flag is set when success is observed, before the final screen is dismissed. The existing delete-data flow preserves the counter and local flag. This is not identity verification across different accounts/devices.

Failed/cancelled attempts do not consume the allowance. Cancellation is acknowledged by the backend before exiting; a request ID fences delayed completion and survives app relaunch. Cancellation may not stop an image provider request already executing, but its result cannot replace the current persona. If completion wins the race, the app displays the completed persona and consumes the allowance.

## Creation Live Activity

Creation starts a Live Activity when iOS allows it, with creating, finishing photos, ready, failed, and cancelled states. The Lock Screen card and Dynamic Island use the user-selected vibe’s app icon and accent color, captured in the activity attributes. Artwork has rounded rectangular corners; creating shows the app icon alone, other phases add a filled status badge at the bottom right, and ready uses the headshot when available. There is no branding header or timer. Descriptions use at most two lines. The ready state includes the generated headshot as a tiny JPEG inside the activity state; it does not depend on the widget downloading an image. Thumbnail bytes are capped at 1,800 and the combined attributes/state stay below ActivityKit's 4 KB limit.

Image assets follow Avanti’s `GenerationActivityArtwork` pattern: dedicated Live Activity icon images, a separate smaller asset for compact/minimal presentations, `.renderingMode(.original)`, and rounded rectangular clipping. Do not pass the original 1024-pixel app icon directly to the widget: oversized assets can render as gray placeholders even after `.frame` or `.resizable`. The widget bundles 64-point and 24-point variants at 1x/2x/3x in its own asset catalog, resized from the corresponding app icons. Asset-directory symlinks did not bundle correctly in this project; keep real widget image sets. Regenerate these variants when app icons change. See [Apple’s image-size constraints](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities).

The app registers the activity token with the backend, which sends FCM/APNs progress and completion updates while the app is suspended. Late token registration reads the current request state. Push failures never fail persona creation. Local completion also ends the activity. Ready/failed cards remain on the Lock Screen for up to 15 minutes; cancellation dismisses immediately. Tapping a ready card opens My using a request-specific URL and immediately dismisses that activity. Other requests and activities still generating are left alone. Stale activities prompt the user to open My. Devices with Live Activities disabled still complete the normal in-app flow.

Open `PersonaActivity/PersonaActivityPreviews.swift` in Xcode for the state previews: creating, finishing photos, ready with headshot, failed, cancelled, stale, missing headshot, and expanded/compact/minimal Dynamic Island. Each Dynamic Island preview contains all five generation phases in its timeline. The stale preview uses the same widget with a preview-only override. Five additional vibe previews cover Coral, Amber, Sage, Sky, and Iris; Rose is the default in the state previews.

A Debug launch argument, `-PersonaActivityDemo`, exposes local start/update/end controls using a bundled sample portrait, without invoking paid generation. Real background FCM/APNs delivery still needs a signed physical-device check after deploying the backend functions.

When replacing a persona, local conversation cleanup runs before the new persona is saved. Backend cleanup captures old files/documents before generation and checks document versions, so it cannot delete newly generated images or newer context.

## Backend release dependency

The iOS app requires the updated `onboardCreatePersona` and new `cancelPersonaCreation` and `registerPersonaActivity` functions. Deploy all three from `cloud-functions-my` before releasing the app:

```sh
firebase deploy --only functions:onboardCreatePersona,functions:cancelPersonaCreation,functions:registerPersonaActivity
```

The Firebase backend is a separate repository reached by the `cloud-functions-my` symlink. Both repositories use the `feat/onboarding-live-activity` branch for this feature, targeting `develop`. No production functions were deployed during implementation.

## Suggested App Review notes

“Onboarding offers ready-made personas that let users start without AI generation. Creating a custom persona is an optional alternative, also available later in Settings. Before starting, the app explains that generation usually takes about two minutes and may take longer. Users can cancel generation and choose a ready-made persona instead. The first custom creation is free; subscribers can create more.”

Keep the feature configuration consistent for review and normal users, and describe the optional route explicitly. This addresses the reported onboarding-delay concern but cannot guarantee approval. See Apple's App Review Guidelines, sections 2.1 and 2.3: https://developer.apple.com/app-store/review/guidelines/.

## Checks

```sh
# From the iOS repository
xcodebuild -project My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:MyTests test

# From cloud-functions-my/functions; use running Firestore and Storage emulators
npm run build
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9199 FUNCTIONS_EMULATOR=true node --test lib/persona/customCreation.spec.js
npm test
npm run lint
```

The transaction tests use isolated `demo-custom-creation` emulator users and no image-generation APIs.

Validation on 2026-10-25: the app and widget build succeeded; all 133 iOS tests, 91 backend tests, seven emulator integration tests, and backend lint passed. The unrelated timestamp-format and free-chat-quota tests are fixed. All ten named Live Activity previews rendered successfully and were visually inspected, including the real sample headshot. Live Firebase Auth access had network/TLS failures, so end-to-end production generation and remote APNs delivery were not exercised. No paid image-generation request was made for validation.

Vibe artwork update (2026-10-25): app/widget build and five focused activity tests passed. Rendered previews verified the Rose app icon, Sage icon with matching status badge, ready headshot, and compact-sized artwork in the minimal Dynamic Island. The selected hue survives attribute encoding, and older attributes without a hue still decode.

Final review (2026-10-25): all 140 iOS tests passed using the JSON `project.xcproj` project and PersonalPackage 4.0.1. A simulator ActivityKit test verified that a ready activity already ended with a delayed dismissal is immediately dismissed by its link, that another request is unaffected, and that late local completion does not restore the delay. The test exposed and fixed a race where the app's activity content can lag behind the ready widget. URL parsing tests reject unrelated and malformed links. Backend validation passed all 91 unit tests and lint; the earlier seven emulator integration checks remain applicable. Remote APNs delivery and tapping from a physical device's Lock Screen still require device verification.
