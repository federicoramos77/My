# Persona Situational Context + Photo Framing Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the persona aware of date, time, and how long it's been since the user texted, and let the persona send first-person POV photos (no reference image attached) instead of always using the persona reference sheet.

**Architecture:** Two coordinated changes that share the chat path. (1) Resolve a persona IANA timezone from `backstory.currentCity` once at onboarding (with lazy backfill on first chat for existing personas), then inject a `Right now:` block into the chat system prompt every turn using persona TZ + user TZ + time-since-last-message computed from values the iOS client passes up. (2) Split the `[photo: ...]` marker into `[photo:selfie: ...]` (existing path with reference image attached) vs `[photo:pov: ...]` (new path that omits the reference image and uses a leaner first-person scene-only prompt). Server reads the framing from the marker, branches accordingly.

**Tech Stack:** TypeScript / Firebase Functions v2 (Node 24, NodeNext modules) + `city-timezones` npm package + Node's built-in `node --test` test runner. Swift + SwiftData + Swift Testing on the iOS side.

**Spec:** `docs/superpowers/specs/2026-05-09-persona-context-and-photo-framing-design.md`

---

## Test infrastructure note

The cloud-functions package has no test framework wired up yet. This plan adds a minimal one in Task 1 using Node's built-in `node --test` runner — no new npm dependencies for the framework itself, only `city-timezones` for the timezone resolution.

iOS uses Swift Testing (`import Testing`, `@Test`, `#expect`). Existing tests live in `MyTests/`; new tests follow the same pattern.

Build commands:

- TypeScript: `cd cloud-functions-my/functions && npm run build` (compiles `src/` → `lib/`).
- TypeScript tests: `cd cloud-functions-my/functions && npm test` (added in Task 1).
- TypeScript lint: `cd cloud-functions-my/functions && npm run lint`.
- iOS build: `xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build`.
- iOS tests: `xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test`.
- Single iOS test: append `-only-testing:MyTests/<SuiteName>/<testName>`.

---

## Task 1: Add `city-timezones` dependency and Node test runner

**Files:**
- Modify: `cloud-functions-my/functions/package.json`

- [ ] **Step 1: Add the `city-timezones` runtime dependency**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm install city-timezones
```

Expected: `package.json` and `package-lock.json` updated; `node_modules/city-timezones/` created.

- [ ] **Step 2: Add a `test` script and a `posttest` lint pass to `package.json`**

Open `cloud-functions-my/functions/package.json` and locate the `"scripts"` object. Add a `"test"` entry next to `"build"`:

```json
"scripts": {
  "lint": "eslint --ext .js,.ts .",
  "build": "tsc",
  "build:watch": "tsc --watch",
  "serve": "npm run build && firebase emulators:start --only functions",
  "shell": "npm run build && firebase functions:shell",
  "test": "tsc && node --test lib/",
  ...
}
```

(Do not duplicate the `build` line; leave the existing scripts intact and only insert the `test` line.)

- [ ] **Step 3: Verify `npm test` runs (no tests yet, should pass with zero suites)**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: `tsc` runs clean; `node --test lib/` exits 0 with output similar to `# tests 0 / # pass 0`. If `node --test` instead errors with `no test files found`, the script is still considered successful for the purposes of this task — the next task will add the first real test.

- [ ] **Step 4: Update `cloud-functions-my/functions/.gitignore` if needed and commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/package.json cloud-functions-my/functions/package-lock.json
git commit -m "$(cat <<'EOF'
Add city-timezones dep and node --test script

Adds city-timezones (~17k city → IANA tz mapping, no network calls) for
upcoming persona-timezone resolution work, and wires npm test to use
Node's built-in test runner against compiled lib/ output. No new test
framework dependency.
EOF
)"
```

---

## Task 2: Implement `resolvePersonaTimezone` (TDD)

**Files:**
- Create: `cloud-functions-my/functions/src/persona/resolveTimezone.ts`
- Create: `cloud-functions-my/functions/src/persona/resolveTimezone.test.ts`

- [ ] **Step 1: Write the failing test**

Create `cloud-functions-my/functions/src/persona/resolveTimezone.test.ts`:

```ts
import {test} from "node:test";
import assert from "node:assert/strict";
import {resolvePersonaTimezone} from "./resolveTimezone.js";

test("resolves a major city by full string", () => {
  const tz = resolvePersonaTimezone("Buenos Aires, Argentina", "UTC");
  assert.equal(tz, "America/Argentina/Buenos_Aires");
});

test("resolves when only the city is given", () => {
  const tz = resolvePersonaTimezone("Tokyo", "UTC");
  assert.equal(tz, "Asia/Tokyo");
});

test("resolves city + country in either order", () => {
  const tz = resolvePersonaTimezone("Lisbon, Portugal", "UTC");
  assert.equal(tz, "Europe/Lisbon");
});

test("falls back when the city is unknown", () => {
  const tz = resolvePersonaTimezone("Atlantis", "Europe/Madrid");
  assert.equal(tz, "Europe/Madrid");
});

test("falls back when the city is empty", () => {
  const tz = resolvePersonaTimezone("", "Europe/Madrid");
  assert.equal(tz, "Europe/Madrid");
});

test("uses UTC as the ultimate fallback when fallback is also empty", () => {
  const tz = resolvePersonaTimezone("Atlantis", "");
  assert.equal(tz, "UTC");
});
```

- [ ] **Step 2: Run the test to verify it fails (no implementation yet)**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: `tsc` errors with `Cannot find module './resolveTimezone.js'` (or equivalent). This is the failing state.

- [ ] **Step 3: Implement the resolver**

Create `cloud-functions-my/functions/src/persona/resolveTimezone.ts`:

```ts
import cityTimezones from "city-timezones";

/**
 * Resolve a persona's IANA timezone from a free-form `currentCity` string
 * the LLM produced (e.g. "Buenos Aires, Argentina" or just "Tokyo").
 *
 * Lookup is fuzzy: try the full string verbatim, then strip trailing
 * `, <country>`, then try each whitespace-split token. On miss, return
 * the supplied `fallback` (typically the user's device timezone). If both
 * are empty / unresolvable, return "UTC" as a last resort.
 *
 * No network calls — `city-timezones` ships ~17k cities offline.
 */
export function resolvePersonaTimezone(
  currentCity: string,
  fallback: string
): string {
  const normalizedFallback = fallback.trim() || "UTC";
  const trimmed = currentCity.trim();
  if (trimmed.length === 0) return normalizedFallback;

  const candidates: string[] = [trimmed];
  const commaIdx = trimmed.indexOf(",");
  if (commaIdx > 0) {
    candidates.push(trimmed.slice(0, commaIdx).trim());
  }
  for (const token of trimmed.split(/[\s,]+/)) {
    const t = token.trim();
    if (t.length > 1 && !candidates.includes(t)) candidates.push(t);
  }

  for (const candidate of candidates) {
    const matches = cityTimezones.lookupViaCity(candidate);
    if (matches.length > 0 && matches[0].timezone) {
      return matches[0].timezone;
    }
  }
  return normalizedFallback;
}
```

- [ ] **Step 4: Run the tests to verify they pass**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all 6 tests in `resolveTimezone.test.ts` pass.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/resolveTimezone.ts cloud-functions-my/functions/src/persona/resolveTimezone.test.ts
git commit -m "$(cat <<'EOF'
Add resolvePersonaTimezone helper

Fuzzy city → IANA timezone lookup using city-timezones (offline). Tries
the full string, then the part before the first comma, then each token.
Falls back to a supplied default (the user's device timezone in the
caller) and finally to UTC.
EOF
)"
```

---

## Task 3: Add `timezone` field to TypeScript `PersonaDoc` + `OnboardCreatePersonaResponse`

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/types.ts:102-143`

- [ ] **Step 1: Add `timezone` to both interfaces**

Open `cloud-functions-my/functions/src/persona/types.ts`. Update `OnboardCreatePersonaResponse` (around line 102) to include `timezone`:

```ts
export interface OnboardCreatePersonaResponse extends PersonaImageSet {
  personaId: "main";
  referenceStoragePath: string;
  referenceURL: string;
  regenerateCount: number;
  timezone: string;
}
```

Update `PersonaDoc` (around line 124) to include `timezone` as optional (existing personas don't have it; lazy backfill writes it on first chat):

```ts
export interface PersonaDoc extends PersonaImageSet {
  displayName: string;
  relationship: Relationship;
  age: number;
  gender: Gender;
  personalityTraits: string[];
  interests: string[];
  textingStyle: TextingStyle;
  textingFrequency: TextingFrequency;
  appearancePrompt: string;
  backstory?: PersonaBackstory;
  referenceStoragePath: string;
  referenceURL: string;
  createdAt: FirebaseFirestore.Timestamp;
  updatedAt: FirebaseFirestore.Timestamp;

  regenerateCount: number;

  /**
   * IANA timezone resolved from `backstory.currentCity` at onboarding time
   * (or lazily on first chat for personas created before this field landed).
   * Used by the chat callable to render the persona's local time in the
   * system prompt.
   */
  timezone?: string;

  job?: PersonaJob;
}
```

- [ ] **Step 2: Verify the build still compiles**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
```

Expected: `tsc` exits 0 with no errors. (No callers to fix yet — the new field is optional in `PersonaDoc` and the new field on `OnboardCreatePersonaResponse` is wired in a later task.)

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/types.ts
git commit -m "$(cat <<'EOF'
Add timezone to PersonaDoc + OnboardCreatePersonaResponse

Optional on the doc (existing personas lack it; lazy backfill on first
chat fills them in). Required on the onboard response so the iOS client
can populate the field on its local Persona model immediately.
EOF
)"
```

---

## Task 4: Wire `onboardCreatePersona` to accept `userTimezone`, resolve, and persist

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/types.ts` (add `userTimezone` to `PersonaInput`)
- Modify: `cloud-functions-my/functions/src/persona/onboardCreatePersona.ts:40-340`

- [ ] **Step 1: Add `userTimezone` to the `PersonaInput` interface**

Open `cloud-functions-my/functions/src/persona/types.ts`. Find the `PersonaInput` interface (it currently lacks a timezone field). Add `userTimezone: string` to it:

```ts
export interface PersonaInput {
  displayName: string;
  relationship: Relationship;
  age: number;
  gender: Gender;
  personalityTraits: string[];
  interests: string[];
  textingStyle: TextingStyle;
  textingFrequency: TextingFrequency;
  appearancePrompt: string;
  /** IANA timezone the iOS client read off the user's device. Used as a
   *  fallback when `backstory.currentCity` doesn't resolve to a known city. */
  userTimezone: string;
}
```

(If `PersonaInput` lives in a different exact shape — open the file and find the interface definition; add the field as the last property before the closing brace.)

- [ ] **Step 2: Update `validate()` in `onboardCreatePersona.ts` to accept and require `userTimezone`**

Open `cloud-functions-my/functions/src/persona/onboardCreatePersona.ts`. In the `validate` function (around line 40), add a `userTimezone` extraction after the existing `appearance` extraction (lines 83-89):

```ts
  const userTimezone = String(data.userTimezone ?? "").trim();
  if (userTimezone.length === 0 || userTimezone.length > 80) {
    throw new HttpsError(
      "invalid-argument",
      "userTimezone must be a non-empty IANA identifier."
    );
  }
```

Then add `userTimezone` to the returned object at the bottom of `validate`:

```ts
  return {
    displayName,
    relationship: data.relationship as Relationship,
    age,
    gender: data.gender as Gender,
    personalityTraits: traits,
    interests,
    textingStyle: data.textingStyle as TextingStyle,
    textingFrequency: data.textingFrequency as TextingFrequency,
    appearancePrompt: appearance,
    userTimezone,
  };
```

- [ ] **Step 3: Resolve timezone in `runOnboard` and write it on the persona doc**

In the same file, add the resolver import at the top:

```ts
import {resolvePersonaTimezone} from "./resolveTimezone.js";
```

In `runOnboard`, after `backstory` is generated (the `Promise.all` on line 254-257), resolve the persona's timezone using the backstory's `currentCity` and the user's timezone as fallback. Then add `timezone` to the final `docRef.update` payload (line 303-314):

```ts
  // Right after `await cleanupPromise;` on line 260, BEFORE the reference image is saved:
  const personaTimezone = resolvePersonaTimezone(
    backstory.currentCity,
    input.userTimezone
  );
  logger.info("onboardCreatePersona: resolved timezone", {
    uid,
    currentCity: backstory.currentCity,
    personaTimezone,
    fellBackToUserTz: personaTimezone === input.userTimezone,
  });
```

Then update the final `docRef.update` (around line 303) to include `timezone: personaTimezone`:

```ts
  await Promise.all([
    docRef.update({
      backstory,
      timezone: personaTimezone,
      referenceStoragePath: reference.storagePath,
      referenceURL: reference.signedURL,
      headshotStoragePath: headshot.storagePath,
      headshotURL: headshot.signedURL,
      fullBodyStoragePath: fullBody.storagePath,
      fullBodyURL: fullBody.signedURL,
      createdAt: now,
      updatedAt: now,
      job: FieldValue.delete(),
    }),
    mirrorToLifeClock(uid, {textingFrequency: input.textingFrequency}),
  ]);
```

Update the final return at the bottom of `runOnboard` to include `timezone: personaTimezone`:

```ts
  return {
    personaId: "main",
    referenceURL: reference.signedURL,
    referenceStoragePath: reference.storagePath,
    headshotURL: headshot.signedURL,
    headshotStoragePath: headshot.storagePath,
    fullBodyURL: fullBody.signedURL,
    fullBodyStoragePath: fullBody.storagePath,
    regenerateCount: 0,
    timezone: personaTimezone,
  };
```

- [ ] **Step 4: Build and lint**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build && npm run lint
```

Expected: both clean.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/types.ts cloud-functions-my/functions/src/persona/onboardCreatePersona.ts
git commit -m "$(cat <<'EOF'
Resolve and persist persona timezone in onboardCreatePersona

Validates a userTimezone field on the onboard payload (fallback for the
city resolver), resolves the persona's IANA timezone from
backstory.currentCity, writes it on the persona doc, and returns it on
the OnboardCreatePersonaResponse so the iOS client can populate its
local model immediately.
EOF
)"
```

---

## Task 5: Add `timezone` field to the Swift `Persona` model + persistence

**Files:**
- Modify: `My/Models/Persona.swift:1-124`
- Modify: `My/Persistence/PersonaEntity.swift` (SwiftData entity mirror)

- [ ] **Step 1: Add `timezone` to the `Persona` struct**

Open `My/Models/Persona.swift`. Add a `timezone` property (optional — old personas don't have it):

```swift
struct Persona: Codable, Equatable, Sendable, Identifiable {
    nonisolated static let defaultId = "main"

    var id: String                          // Firestore doc id; always "main" in v1
    var displayName: String                 // Used as APNs notification title
    var relationship: Relationship
    var age: Int?
    var gender: Gender
    var personalityTraits: [String]
    var interests: [String]
    var textingStyle: TextingStyle
    var textingFrequency: TextingFrequency
    var appearancePrompt: String
    var backstory: PersonaBackstory?
    var referenceStoragePath: String?
    var referenceURL: URL?
    var headshotStoragePath: String?
    var headshotURL: URL?
    var fullBodyStoragePath: String?
    var fullBodyURL: URL?
    var createdAt: Date
    var updatedAt: Date

    var regenerateCount: Int = 0

    /// IANA timezone resolved server-side from `backstory.currentCity` at
    /// onboarding (or lazily on first chat for personas created before this
    /// field landed). Used by the chat callable to render the persona's
    /// local time in the system prompt. `nil` until the server fills it in.
    var timezone: String?

    // ... rest of file unchanged
```

Update the `Persona.preview` static at the bottom of the file to include `timezone: "Europe/Lisbon"` (preview persona lives in Lisbon).

- [ ] **Step 2: Read `PersonaEntity` to see how it mirrors `Persona`**

```bash
cat /Users/federico/Projects/SwiftProjects/My/My/Persistence/PersonaEntity.swift
```

Locate the `@Model` properties block and the `init`/`update` methods that copy fields from `Persona`.

- [ ] **Step 3: Add `timezone` to `PersonaEntity`**

In `My/Persistence/PersonaEntity.swift`, add a stored property:

```swift
var timezone: String?
```

Place it near the other identity-blueprint fields (e.g., next to `appearancePrompt` or `referenceStoragePath`). Update the entity's `init(from persona: Persona)` (or whatever the codepath is named) to copy `self.timezone = persona.timezone`. Update the entity's reverse method (`toPersona()` or equivalent) to include `timezone: timezone` in the constructed `Persona`.

- [ ] **Step 4: Update the OnboardCreatePersonaResponse DTO + persona() builder in FirebasePersonaBackend**

Open `My/Services/FirebasePersonaBackend.swift`. Add `let timezone: String` to the `OnboardCreatePersonaResponse` DTO (around line 144):

```swift
struct OnboardCreatePersonaResponse: DecodableResponse {
    let personaId: String
    let referenceURL: String
    let referenceStoragePath: String
    let headshotURL: String
    let headshotStoragePath: String
    let fullBodyURL: String
    let fullBodyStoragePath: String
    let regenerateCount: Int
    let timezone: String
}
```

Update the `persona(from:snapshot:)` private helper (around line 58) so the returned `Persona` carries the timezone:

```swift
return Persona(
    id: response.personaId,
    displayName: snapshot.displayName,
    relationship: snapshot.relationship,
    age: snapshot.age,
    gender: snapshot.gender,
    personalityTraits: Array(snapshot.personalityTraits).sorted(),
    interests: Array(snapshot.interests).sorted(),
    textingStyle: snapshot.textingStyle,
    textingFrequency: snapshot.textingFrequency,
    appearancePrompt: snapshot.appearancePrompt,
    referenceStoragePath: response.referenceStoragePath,
    referenceURL: URL(string: response.referenceURL),
    headshotStoragePath: response.headshotStoragePath,
    headshotURL: URL(string: response.headshotURL),
    fullBodyStoragePath: response.fullBodyStoragePath,
    fullBodyURL: URL(string: response.fullBodyURL),
    createdAt: now,
    updatedAt: now,
    regenerateCount: response.regenerateCount,
    timezone: response.timezone
)
```

Also update the `regeneratePersonaImages` Persona builder (around line 24-56) to keep `timezone: snapshot.timezone` (or `nil` — backstory unchanged means timezone unchanged; the listener will surface the canonical value). For now, pass `nil`; the Firestore listener will overwrite from the doc within ~100ms.

- [ ] **Step 5: Build the iOS app**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: build succeeds. If `xcodebuild` complains about a missing `timezone` argument anywhere, follow the diagnostic to add it.

- [ ] **Step 6: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add My/Models/Persona.swift My/Persistence/PersonaEntity.swift My/Services/FirebasePersonaBackend.swift
git commit -m "$(cat <<'EOF'
Mirror persona timezone into Persona model + SwiftData entity

Adds an optional timezone (IANA) field on the Persona struct, the
SwiftData entity, and the OnboardCreatePersonaResponse DTO. Preview
persona uses Europe/Lisbon to match its Lisbon backstory.
EOF
)"
```

---

## Task 6: Forward `userTimezone` in the iOS onboarding payload

**Files:**
- Modify: `My/Services/FirebasePersonaBackend.swift:122-138` (`OnboardCreatePersonaContext.dictionary`)

- [ ] **Step 1: Add `userTimezone` to the onboarding dictionary**

Open `My/Services/FirebasePersonaBackend.swift`. Update `OnboardCreatePersonaContext.dictionary` (around line 122) to send the device timezone:

```swift
struct OnboardCreatePersonaContext: RequestContext {
    let snapshot: PersonaInput.Snapshot

    var dictionary: [String: any Sendable] {
        [
            "displayName": snapshot.displayName,
            "relationship": snapshot.relationship.rawValue,
            "age": snapshot.age,
            "gender": snapshot.gender.rawValue,
            "personalityTraits": Array(snapshot.personalityTraits).sorted(),
            "interests": Array(snapshot.interests).sorted(),
            "textingStyle": snapshot.textingStyle.rawValue,
            "textingFrequency": snapshot.textingFrequency.rawValue,
            "appearancePrompt": snapshot.appearancePrompt,
            "userTimezone": TimeZone.current.identifier,
        ]
    }
}
```

- [ ] **Step 2: Build and verify**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: build succeeds.

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add My/Services/FirebasePersonaBackend.swift
git commit -m "$(cat <<'EOF'
Send userTimezone with onboardCreatePersona payload

Reads TimeZone.current.identifier off the device so the cloud function
has a sensible IANA fallback when backstory.currentCity doesn't resolve
to a known city.
EOF
)"
```

---

## Task 7: Implement `contextFormat.ts` helpers (TDD)

**Files:**
- Create: `cloud-functions-my/functions/src/chat/contextFormat.ts`
- Create: `cloud-functions-my/functions/src/chat/contextFormat.test.ts`

- [ ] **Step 1: Write the failing tests**

Create `cloud-functions-my/functions/src/chat/contextFormat.test.ts`:

```ts
import {test} from "node:test";
import assert from "node:assert/strict";
import {
  prettyTzLabel,
  formatTimeOfDay,
  dayPart,
  holiday,
  bucketMinutesSinceLastMessage,
} from "./contextFormat.js";

test("prettyTzLabel drops continent prefix and unders", () => {
  assert.equal(prettyTzLabel("America/Argentina/Buenos_Aires"), "Buenos Aires");
  assert.equal(prettyTzLabel("Europe/Madrid"), "Madrid");
  assert.equal(prettyTzLabel("Asia/Tokyo"), "Tokyo");
  assert.equal(prettyTzLabel("UTC"), "UTC");
});

test("formatTimeOfDay renders day-of-week + date + approx clock in given tz", () => {
  // 2026-05-09T14:00:00Z is 2026-05-09 11am in Buenos Aires (UTC-3)
  const out = formatTimeOfDay("2026-05-09T14:00:00Z", "America/Argentina/Buenos_Aires");
  assert.match(out, /Saturday/);
  assert.match(out, /May 9, 2026/);
  assert.match(out, /11(:00)?\s?(am|AM)/);
});

test("dayPart buckets reasonable hours", () => {
  // 4am local → late night
  assert.equal(dayPart("2026-05-09T07:00:00Z", "America/Argentina/Buenos_Aires"), "late night");
  // 8am local → morning
  assert.equal(dayPart("2026-05-09T11:00:00Z", "America/Argentina/Buenos_Aires"), "morning");
  // noon local → midday
  assert.equal(dayPart("2026-05-09T15:00:00Z", "America/Argentina/Buenos_Aires"), "midday");
  // 8pm local → evening
  assert.equal(dayPart("2026-05-09T23:00:00Z", "America/Argentina/Buenos_Aires"), "evening");
  // 11pm local → late evening
  assert.equal(dayPart("2026-05-10T02:00:00Z", "America/Argentina/Buenos_Aires"), "late evening");
});

test("holiday returns name on the day, null otherwise", () => {
  assert.equal(holiday("2026-12-24T15:00:00Z", "Europe/Madrid"), "Christmas Eve");
  assert.equal(holiday("2026-12-25T15:00:00Z", "Europe/Madrid"), "Christmas Day");
  assert.equal(holiday("2026-12-31T15:00:00Z", "Europe/Madrid"), "New Year's Eve");
  assert.equal(holiday("2027-01-01T15:00:00Z", "Europe/Madrid"), "New Year's Day");
  assert.equal(holiday("2026-02-14T15:00:00Z", "Europe/Madrid"), "Valentine's Day");
  assert.equal(holiday("2026-05-09T15:00:00Z", "Europe/Madrid"), null);
});

test("bucketMinutesSinceLastMessage produces natural-language buckets", () => {
  assert.equal(bucketMinutesSinceLastMessage(0), null);
  assert.equal(bucketMinutesSinceLastMessage(45), null);
  assert.equal(bucketMinutesSinceLastMessage(90), "a couple of hours ago");
  assert.equal(bucketMinutesSinceLastMessage(60 * 5), "earlier today");
  assert.equal(bucketMinutesSinceLastMessage(60 * 24 * 1.5), "yesterday");
  assert.equal(bucketMinutesSinceLastMessage(60 * 24 * 3), "3 days ago");
  assert.equal(bucketMinutesSinceLastMessage(60 * 24 * 10), "a week ago");
  assert.equal(bucketMinutesSinceLastMessage(60 * 24 * 20), "2 weeks ago");
  assert.equal(bucketMinutesSinceLastMessage(60 * 24 * 60), "over a month ago");
});
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: TypeScript build fails because `./contextFormat.js` doesn't exist.

- [ ] **Step 3: Implement the helpers**

Create `cloud-functions-my/functions/src/chat/contextFormat.ts`:

```ts
/**
 * Pure formatting helpers for the persona system-prompt situational-context
 * block. Stateless. Locale is fixed to en-US so the model sees consistent
 * strings regardless of where the function is running.
 */

const FIXED_LOCALE = "en-US";

/**
 * Drop the IANA continent/region prefix and replace underscores with spaces.
 * "America/Argentina/Buenos_Aires" → "Buenos Aires".
 */
export function prettyTzLabel(tz: string): string {
  if (tz === "UTC" || !tz.includes("/")) return tz;
  const parts = tz.split("/");
  const tail = parts[parts.length - 1] ?? tz;
  return tail.replace(/_/g, " ");
}

/**
 * "Saturday, May 9, 2026, around 11pm" — for use inside the prompt's
 * "Right now:" block. Hours are always 12h with am/pm; minutes are
 * collapsed to the nearest hour ("around 11pm" not "10:53pm") because the
 * model doesn't need clock-precision and prose with exact minutes reads
 * robotic.
 */
export function formatTimeOfDay(iso: string, tz: string): string {
  const date = new Date(iso);
  const dateFmt = new Intl.DateTimeFormat(FIXED_LOCALE, {
    timeZone: tz,
    weekday: "long",
    month: "long",
    day: "numeric",
    year: "numeric",
  });
  const hourFmt = new Intl.DateTimeFormat(FIXED_LOCALE, {
    timeZone: tz,
    hour: "numeric",
    hour12: true,
  });
  return `${dateFmt.format(date)}, around ${hourFmt.format(date).toLowerCase()}`;
}

/**
 * Eight day-part buckets keyed off the local hour in the given timezone.
 */
export function dayPart(iso: string, tz: string): string {
  const hour = localHour(iso, tz);
  if (hour < 5) return "late night";
  if (hour < 8) return "early morning";
  if (hour < 11) return "morning";
  if (hour < 14) return "midday";
  if (hour < 17) return "afternoon";
  if (hour < 20) return "evening";
  if (hour < 23) return "late evening";
  return "late night";
}

const HOLIDAYS: Record<string, string> = {
  "12-24": "Christmas Eve",
  "12-25": "Christmas Day",
  "12-31": "New Year's Eve",
  "01-01": "New Year's Day",
  "02-14": "Valentine's Day",
};

/**
 * Universal-ish holiday detection in the given tz. Returns the holiday
 * name or null. v1 is intentionally tiny — region-specific holidays are
 * out of scope.
 */
export function holiday(iso: string, tz: string): string | null {
  const fmt = new Intl.DateTimeFormat(FIXED_LOCALE, {
    timeZone: tz,
    month: "2-digit",
    day: "2-digit",
  });
  // Intl emits "MM/DD" for en-US; normalise to "MM-DD".
  const key = fmt.format(new Date(iso)).replace("/", "-");
  return HOLIDAYS[key] ?? null;
}

/**
 * Natural-language bucketing for "how long since the last message" in the
 * system prompt. Returns null when the gap is too small to bother
 * surfacing (mid-conversation noise).
 */
export function bucketMinutesSinceLastMessage(min: number): string | null {
  if (min < 60) return null;
  if (min < 180) return "a couple of hours ago";
  if (min < 480) return "earlier today";
  if (min < 1440) return "earlier today";
  if (min < 2880) return "yesterday";
  if (min < 10080) {
    const days = Math.round(min / 1440);
    return `${days} days ago`;
  }
  if (min < 14400) return "a week ago";
  if (min < 43200) {
    const weeks = Math.round(min / 10080);
    return `${weeks} weeks ago`;
  }
  return "over a month ago";
}

function localHour(iso: string, tz: string): number {
  const fmt = new Intl.DateTimeFormat(FIXED_LOCALE, {
    timeZone: tz,
    hour: "numeric",
    hour12: false,
  });
  const raw = fmt.format(new Date(iso));
  // Intl with hour12:false sometimes returns "24" for midnight; normalise.
  const n = parseInt(raw, 10);
  if (Number.isNaN(n)) return 0;
  return n === 24 ? 0 : n;
}
```

- [ ] **Step 4: Run the tests until they pass**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all 5 contextFormat tests pass plus the 6 resolveTimezone tests from earlier.

If `formatTimeOfDay` test fails on the hour-only format check (some Intl outputs include `:00`), tighten the regex in the test or relax the format here — they need to match.

If a `dayPart` boundary test fails for a different bucket name, adjust the bucket boundaries to match the test. The intent: pre-dawn = "late night", up to 8 = "early morning", 8-11 = "morning", 11-14 = "midday", 14-17 = "afternoon", 17-20 = "evening", 20-23 = "late evening", 23+ rolls into "late night".

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/contextFormat.ts cloud-functions-my/functions/src/chat/contextFormat.test.ts
git commit -m "$(cat <<'EOF'
Add contextFormat helpers for persona situational prompt

Pure functions: prettyTzLabel, formatTimeOfDay, dayPart, holiday,
bucketMinutesSinceLastMessage. Locale fixed to en-US so Intl output is
deterministic. Holiday set is intentionally universal-ish (Dec 24/25,
Dec 31, Jan 1, Feb 14) — region-specific holidays are out of v1 scope.
EOF
)"
```

---

## Task 8: Extend `ChatRequest` with timezone + last-message fields

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/types.ts`

- [ ] **Step 1: Add the new fields to the `ChatRequest` interface**

Open `cloud-functions-my/functions/src/chat/types.ts`. Update `ChatRequest` (line 26-32):

```ts
export interface ChatRequest {
  userMessageId: string;
  persona: PersonaContext;
  history: ChatHistoryItem[];
  memories?: string[];
  personaSelfFacts?: string[];
  /** IANA timezone of the user's device (e.g. "Europe/Madrid"). */
  userTimezone: string;
  /** ISO 8601 with offset, e.g. "2026-05-09T23:14:00-03:00". */
  userNowISO: string;
  /** ISO 8601 of the previous message in the local store. Omitted on
   *  the very first conversation (empty store). */
  lastMessageISO?: string;
}
```

- [ ] **Step 2: Build to confirm no other code yet depends on the old shape**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
```

Expected: clean. (Validation in `chat.ts` will be tightened in a later task.)

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/types.ts
git commit -m "$(cat <<'EOF'
Extend ChatRequest with userTimezone, userNowISO, lastMessageISO

Wire shape only — validation and consumption land in subsequent tasks.
EOF
)"
```

---

## Task 9: Add a `context` block to `buildSystemPrompt` (TDD)

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/buildSystemPrompt.ts`
- Create: `cloud-functions-my/functions/src/chat/buildSystemPrompt.test.ts`

- [ ] **Step 1: Write the failing test**

Create `cloud-functions-my/functions/src/chat/buildSystemPrompt.test.ts`:

```ts
import {test} from "node:test";
import assert from "node:assert/strict";
import {buildSystemPrompt, PersonaContextBlock} from "./buildSystemPrompt.js";
import {PersonaContext} from "./types.js";

const persona: PersonaContext = {
  displayName: "Mira",
  relationship: "friend",
  age: 28,
  gender: "woman",
  personalityTraits: ["warm", "curious"],
  interests: ["coffee", "photography"],
  textingStyle: "casual",
  textingFrequency: "medium",
};

const sameTzContext: PersonaContextBlock = {
  personaTimezone: "Europe/Madrid",
  userTimezone: "Europe/Madrid",
  nowISO: "2026-05-09T21:00:00Z",
  minutesSinceLastMessage: 60 * 24 * 3,
};

const crossTzContext: PersonaContextBlock = {
  personaTimezone: "America/Argentina/Buenos_Aires",
  userTimezone: "Europe/Madrid",
  nowISO: "2026-05-09T21:00:00Z",
  minutesSinceLastMessage: undefined,
};

test("renders a same-tz Right now block without 'where your friend is'", () => {
  const out = buildSystemPrompt(persona, [], [], 4, sameTzContext);
  assert.match(out, /Right now:/);
  assert.match(out, /Where you are: Madrid/);
  assert.doesNotMatch(out, /Where your friend is/);
  assert.match(out, /3 days ago/);
});

test("renders a cross-tz Right now block with both location lines", () => {
  const out = buildSystemPrompt(persona, [], [], 4, crossTzContext);
  assert.match(out, /Where you are: Buenos Aires/);
  assert.match(out, /Where your friend is: Madrid/);
});

test("first conversation says 'first conversation' instead of a time-since line", () => {
  const out = buildSystemPrompt(persona, [], [], 1, crossTzContext);
  assert.match(out, /first conversation/i);
});

test("recent conversation omits the time-since line entirely", () => {
  const out = buildSystemPrompt(persona, [], [], 4, {
    ...sameTzContext,
    minutesSinceLastMessage: 5,
  });
  assert.doesNotMatch(out, /Last time you texted/);
  assert.doesNotMatch(out, /first conversation/i);
});

test("includes the date-recital rule", () => {
  const out = buildSystemPrompt(persona, [], [], 4, sameTzContext);
  assert.match(out, /Don't recite the date or time/);
});
```

- [ ] **Step 2: Run the tests to confirm they fail**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: TypeScript fails because `PersonaContextBlock` doesn't exist and `buildSystemPrompt` only takes 4 args.

- [ ] **Step 3: Update `buildSystemPrompt` signature and add the rendering logic**

Open `cloud-functions-my/functions/src/chat/buildSystemPrompt.ts`. Add the import at the top:

```ts
import {
  bucketMinutesSinceLastMessage,
  dayPart,
  formatTimeOfDay,
  holiday,
  prettyTzLabel,
} from "./contextFormat.js";
```

Add the new exported type just below the existing constants block (above `function ageCadenceLine`):

```ts
export interface PersonaContextBlock {
  personaTimezone: string;
  userTimezone: string;
  /** Same instant in time, ISO 8601. */
  nowISO: string;
  /** Undefined → first conversation. <60 → omitted in render. */
  minutesSinceLastMessage: number | undefined;
}
```

Add a `buildContextBlock` private helper above `buildSystemPrompt`:

```ts
function buildContextBlock(c: PersonaContextBlock): string {
  const personaLabel = prettyTzLabel(c.personaTimezone);
  const userLabel = prettyTzLabel(c.userTimezone);
  const sameTz = c.personaTimezone === c.userTimezone;

  const personaTime = formatTimeOfDay(c.nowISO, c.personaTimezone);
  const personaPart = dayPart(c.nowISO, c.personaTimezone);
  const personaHoliday = holiday(c.nowISO, c.personaTimezone);

  const lines: string[] = ["Right now:"];

  const personaSuffix = personaHoliday ? `. It's ${personaHoliday}.` : ".";
  lines.push(
    `- Where you are: ${personaLabel}. It's ${personaTime}. ${capitalize(personaPart)}${personaSuffix}`
  );

  if (!sameTz) {
    const userTime = formatTimeOfDay(c.nowISO, c.userTimezone);
    const userPart = dayPart(c.nowISO, c.userTimezone);
    const userHoliday = holiday(c.nowISO, c.userTimezone);
    const userSuffix = userHoliday ? `. It's ${userHoliday} there.` : ".";
    lines.push(
      `- Where your friend is: ${userLabel}. It's ${userTime}. ${capitalize(userPart)}${userSuffix}`
    );
  }

  if (c.minutesSinceLastMessage === undefined) {
    lines.push("- This is your first conversation.");
  } else {
    const bucket = bucketMinutesSinceLastMessage(c.minutesSinceLastMessage);
    if (bucket !== null) {
      lines.push(`- Last time you texted: ${bucket}. Pick up naturally.`);
    }
  }

  return lines.join("\n");
}

function capitalize(s: string): string {
  return s.length === 0 ? s : s.charAt(0).toUpperCase() + s.slice(1);
}
```

Update the `buildSystemPrompt` signature and body. Replace the existing exported function (lines 91-233) so the function takes a 5th `context` argument and renders the new block between `backstoryBlock` and `selfFactsBlock`:

```ts
export function buildSystemPrompt(
  persona: PersonaContext,
  memories: string[] = [],
  personaSelfFacts: string[] = [],
  historyLen: number | undefined,
  context: PersonaContextBlock
): string {
  const noun = GENDER_NOUN[persona.gender] ?? "person";
  const descriptor = persona.age ? `a ${persona.age}-year-old ${noun}` : `a ${noun}`;
  const relationshipLine = RELATIONSHIP[persona.relationship] ?? "the user's chat partner";
  const styleLine = STYLE[persona.textingStyle] ?? "casual";
  const frequencyLine = FREQUENCY[persona.textingFrequency] ?? "you reply at a comfortable length";
  const traits = persona.personalityTraits.join(", ");
  const interests = persona.interests.join(", ");

  const backstoryBlock = persona.backstory ? buildBackstoryBlock(persona.backstory) : "";
  const contextBlock = buildContextBlock(context);

  // ... (existing memoryLines / memoriesBlock construction unchanged) ...
  // ... (existing selfFactLines / selfFactsBlock construction unchanged) ...
  // ... (existing shareRule + earlyPhotoNudge unchanged) ...

  return [
    `You are ${persona.displayName}, ${descriptor}, ${relationshipLine}.`,
    traits ? `Your personality: ${traits}.` : "",
    interests ? `You care about: ${interests}.` : "",
    "",
    backstoryBlock,
    "",
    contextBlock,
    "",
    selfFactsBlock,
    "",
    `Voice: ${styleLine}.`,
    `Length: ${frequencyLine}.`,
    ageCadenceLine(persona.age),
    "",
    memoriesBlock,
    "Bubbles:",
    // ... (existing Bubbles + Photos + rest unchanged) ...
    // ... (Rules block at the bottom: ADD a new line before "Don't perform actions you cannot…")
    "- Don't recite the date or time unless directly asked. Use them to color " +
      "your tone, greetings, and what you'd plausibly be doing.",
    // ... (rest of existing Rules entries unchanged) ...
  ]
    .filter((line) => line !== "")
    .join("\n");
}
```

(The "..." comments above mark sections that already exist in the file and must stay intact — only the signature, the `contextBlock` insertion, and the new date-recital rule are new.)

- [ ] **Step 4: Run tests until green**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all 5 buildSystemPrompt tests pass.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/buildSystemPrompt.ts cloud-functions-my/functions/src/chat/buildSystemPrompt.test.ts
git commit -m "$(cat <<'EOF'
Render a Right now: situational-context block in the system prompt

Adds a 5th PersonaContextBlock arg to buildSystemPrompt with the
persona's tz, the user's tz, an instant-in-time, and minutes since the
last message. Renders persona local time, optional cross-tz line for
the user's location, a time-since-last-message bucket, and a quiet
date-recital rule. Same-tz drops the friend-location line; first
conversation says so explicitly; <60min gaps are omitted.
EOF
)"
```

---

## Task 10: Wire `chat.ts` to validate, lazy-backfill timezone, and pass context to `buildSystemPrompt`

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/chat.ts:60-200` (`validate` + `chat` callable body)

- [ ] **Step 1: Read the current `validate` function so the new fields slot in**

```bash
sed -n '60,150p' /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions/src/chat/chat.ts
```

Identify where the `data` object is unpacked and the `return { ... }` builds the validated input.

- [ ] **Step 2: Extend `validate` to extract the three new fields**

Add (just before the existing `memoriesRaw` extraction around line 125) inside `validate`:

```ts
  const userTimezone = String(data.userTimezone ?? "").trim();
  if (userTimezone.length === 0 || userTimezone.length > 80) {
    throw new HttpsError("invalid-argument", "userTimezone is required.");
  }

  const userNowISO = String(data.userNowISO ?? "").trim();
  if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/.test(userNowISO)) {
    throw new HttpsError("invalid-argument", "userNowISO must be ISO 8601 with offset.");
  }

  const lastMessageRaw = data.lastMessageISO;
  let lastMessageISO: string | undefined;
  if (typeof lastMessageRaw === "string" && lastMessageRaw.trim().length > 0) {
    const trimmed = lastMessageRaw.trim();
    if (!/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/.test(trimmed)) {
      throw new HttpsError("invalid-argument", "lastMessageISO must be ISO 8601 with offset when set.");
    }
    lastMessageISO = trimmed;
  }
```

Add the three fields to the validate `return`:

```ts
  return {
    userMessageId,
    persona,
    history: history.slice(-MAX_HISTORY),
    memories,
    personaSelfFacts,
    userTimezone,
    userNowISO,
    lastMessageISO,
  };
```

- [ ] **Step 3: Lazy-backfill the persona timezone if missing, then build the context block**

Inside the `chat` `onCall` body, immediately after `const input = validate(request.data);` (around line 172), and before `buildSystemPrompt` is called:

```ts
    // Look up the persona's timezone. Personas created before this field
    // landed don't have one — resolve from currentCity using the user's
    // timezone as fallback and write back fire-and-forget.
    const docRef = getFirestore().doc(`users/${uid}/persona/main`);
    const personaSnap = await docRef.get();
    const personaDoc = personaSnap.data() as PersonaDoc | undefined;
    let personaTimezone = personaDoc?.timezone;
    if (!personaTimezone) {
      const currentCity = personaDoc?.backstory?.currentCity ?? "";
      personaTimezone = resolvePersonaTimezone(currentCity, input.userTimezone);
      void docRef
        .update({timezone: personaTimezone})
        .catch((err) => {
          logger.warn("chat: failed to backfill persona timezone", {uid, err: String(err)});
        });
    }

    const minutesSinceLastMessage = input.lastMessageISO ?
      Math.max(
        0,
        Math.floor(
          (new Date(input.userNowISO).getTime() - new Date(input.lastMessageISO).getTime()) / 60000
        )
      ) :
      undefined;

    const contextBlock: PersonaContextBlock = {
      personaTimezone,
      userTimezone: input.userTimezone,
      nowISO: input.userNowISO,
      minutesSinceLastMessage,
    };
```

Add the necessary imports at the top of `chat.ts`:

```ts
import {getFirestore} from "firebase-admin/firestore";
import {PersonaDoc} from "../persona/types.js";
import {resolvePersonaTimezone} from "../persona/resolveTimezone.js";
import {PersonaContextBlock} from "./buildSystemPrompt.js";
```

(Check whether `getFirestore` is already imported — many cloud-function files already have it; if so, do not duplicate.)

- [ ] **Step 4: Pass the context block into `buildSystemPrompt`**

Replace the existing `buildSystemPrompt` call (around line 173) with:

```ts
    const systemPrompt = buildSystemPrompt(
      input.persona,
      input.memories,
      input.personaSelfFacts,
      input.history.length,
      contextBlock
    );
```

- [ ] **Step 5: Build and lint**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build && npm run lint
```

Expected: clean. If lint flags `void` keyword usage, replace `void docRef.update(...)` with `docRef.update(...).catch(...)` directly.

- [ ] **Step 6: Run all tests**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all existing tests still pass.

- [ ] **Step 7: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/chat.ts
git commit -m "$(cat <<'EOF'
Wire chat callable to read context fields and inject Right now: block

Validates userTimezone, userNowISO, and optional lastMessageISO on the
request payload. Looks up the persona's stored timezone, lazy-backfills
it from backstory.currentCity (with user-tz fallback) for personas that
predate the field, computes minutes-since-last-message, and passes the
PersonaContextBlock into buildSystemPrompt so the model sees the
Right now: situational block every turn.
EOF
)"
```

---

## Task 11: Forward context fields from the iOS chat client

**Files:**
- Modify: `My/Services/FirebaseChatStreamer.swift:31-70` (signature + caller) and `:166-185` (request builder)
- Modify: `My/Repositories/ChatRepository.swift` (compute `lastMessageISO`)

- [ ] **Step 1: Find where ChatRepository drives `streamAssistantReply`**

```bash
grep -n "streamAssistantReply\|lastMessageISO\|imageData\|messages\." /Users/federico/Projects/SwiftProjects/My/My/Repositories/ChatRepository.swift
```

Identify the call site and which `messages` collection holds the chat history that gets passed to the streamer.

- [ ] **Step 2: Add a `lastMessageISO` parameter to `ChatStreamer.streamAssistantReply`**

In whatever file declares the `ChatStreamer` protocol (search with `grep -rln "protocol ChatStreamer" My/`), add `lastMessageISO: String?` to the protocol method signature.

In `My/Services/FirebaseChatStreamer.swift`, update the implementation signature (line 31) to accept the new parameter, and pass it through to `chatRequestDictionary`:

```swift
func streamAssistantReply(
    userMessageId: String,
    personaSnapshot: Persona?,
    history: [ChatMessage],
    memories: [String],
    personaSelfFacts: [String],
    lastMessageISO: String?
) -> AsyncThrowingStream<StreamEvent, Error> {
    // ...
    let request = chatRequestDictionary(
        userMessageId: userMessageId,
        persona: persona,
        history: history.suffix(Self.maxHistory),
        memories: memories,
        personaSelfFacts: personaSelfFacts,
        lastMessageISO: lastMessageISO
    )
    // ...
}
```

- [ ] **Step 3: Update `chatRequestDictionary` to inject the three new fields**

Replace the existing builder (lines 166-185):

```swift
private func chatRequestDictionary(
    userMessageId: String,
    persona: Persona,
    history: ArraySlice<ChatMessage>,
    memories: [String],
    personaSelfFacts: [String],
    lastMessageISO: String?
) -> [String: any Sendable] {
    let entries = Array(history)
    let lastIndex = entries.indices.last
    let mapped: [[String: any Sendable]] = entries.enumerated().map { idx, msg in
        historyEntry(msg, isLast: idx == lastIndex)
    }
    var dict: [String: any Sendable] = [
        "userMessageId": userMessageId,
        "persona": personaContextDictionary(persona),
        "history": mapped,
        "memories": memories,
        "personaSelfFacts": personaSelfFacts,
        "userTimezone": TimeZone.current.identifier,
        "userNowISO": ISO8601DateFormatter.chatRequestFormatter.string(from: Date()),
    ]
    if let last = lastMessageISO {
        dict["lastMessageISO"] = last
    }
    return dict
}
```

Add a small helper at the bottom of `FirebaseChatStreamer.swift` (above `private enum ChatStreamerError`):

```swift
private extension ISO8601DateFormatter {
    /// Formatter shared by chat request payloads. Includes seconds and
    /// the device's UTC offset (e.g. "2026-05-09T23:14:00-03:00") so the
    /// server can compute time-since-last-message exactly.
    static let chatRequestFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
```

- [ ] **Step 4: Compute `lastMessageISO` in `ChatRepository` and pass it**

In `My/Repositories/ChatRepository.swift`, find the call site that invokes `streamer.streamAssistantReply(...)`. Just before that call, compute the timestamp of the most recent message that ISN'T the in-flight user draft:

```swift
let lastMessageISO: String? = messages
    .lazy
    .filter { $0.id != userMessageId }
    .map(\.createdAt)
    .max()
    .map { ISO8601DateFormatter.chatRequestFormatter.string(from: $0) }
```

(The exact name of the messages collection / draft message id may differ — substitute the actual identifiers from the file. The key invariant: take the max `createdAt` across all messages OTHER than the one currently being sent.)

Pass `lastMessageISO: lastMessageISO` into the `streamAssistantReply` call.

- [ ] **Step 5: Update any other `ChatStreamer` implementations (mocks, etc.)**

```bash
grep -rln "streamAssistantReply" /Users/federico/Projects/SwiftProjects/My/My/Services
```

For each implementation found (likely `MockChatBackend.swift`), add the `lastMessageISO: String?` parameter to the method signature. The mock can ignore it.

- [ ] **Step 6: Build the iOS app**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: clean. Fix any compile errors flagged for missing `lastMessageISO` arguments.

- [ ] **Step 7: Run iOS tests**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Expected: all existing tests still pass.

- [ ] **Step 8: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add My/Services/FirebaseChatStreamer.swift My/Repositories/ChatRepository.swift My/Services/MockChatBackend.swift
git commit -m "$(cat <<'EOF'
Forward userTimezone, userNowISO, and lastMessageISO from the iOS chat path

Computes the device timezone + ISO-with-offset timestamp on every chat
turn, plus the createdAt of the most recent non-draft message. Threads
them through ChatStreamer.streamAssistantReply into the chat callable
payload so the server can render the Right now: prompt block.
EOF
)"
```

---

## Task 12: Extend `extractPhotoIntent` to parse framing (TDD)

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/photoPrompt.ts:166-179`
- Create: `cloud-functions-my/functions/src/chat/photoPrompt.test.ts`

- [ ] **Step 1: Write the failing tests**

Create `cloud-functions-my/functions/src/chat/photoPrompt.test.ts`:

```ts
import {test} from "node:test";
import assert from "node:assert/strict";
import {extractPhotoIntent} from "./photoPrompt.js";

test("extracts a selfie marker", () => {
  const out = extractPhotoIntent("hey look\n[photo:selfie: at the kitchen counter]");
  assert.equal(out.cleaned, "hey look");
  assert.equal(out.scene, "at the kitchen counter");
  assert.equal(out.framing, "selfie");
});

test("extracts a pov marker", () => {
  const out = extractPhotoIntent("look at this\n[photo:pov: my coffee on the counter]");
  assert.equal(out.cleaned, "look at this");
  assert.equal(out.scene, "my coffee on the counter");
  assert.equal(out.framing, "pov");
});

test("legacy bare marker defaults to selfie", () => {
  const out = extractPhotoIntent("[photo: in the park]");
  assert.equal(out.scene, "in the park");
  assert.equal(out.framing, "selfie");
});

test("returns null scene + selfie default when no marker present", () => {
  const out = extractPhotoIntent("just text");
  assert.equal(out.cleaned, "just text");
  assert.equal(out.scene, null);
  assert.equal(out.framing, "selfie");
});

test("strips multiple markers, keeps only the first", () => {
  const out = extractPhotoIntent("hey\n[photo:pov: thing one]\n[photo:selfie: thing two]");
  assert.equal(out.scene, "thing one");
  assert.equal(out.framing, "pov");
  assert.doesNotMatch(out.cleaned, /\[photo/);
});

test("is case insensitive on the framing token", () => {
  const out = extractPhotoIntent("[photo:SELFIE: blah]");
  assert.equal(out.framing, "selfie");
});
```

- [ ] **Step 2: Run tests to confirm they fail**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: TypeScript fails because the return type of `extractPhotoIntent` doesn't include `framing`.

- [ ] **Step 3: Update `extractPhotoIntent`**

In `cloud-functions-my/functions/src/chat/photoPrompt.ts`, replace the function (lines 166-179) with:

```ts
type PhotoFraming = "selfie" | "pov";

export function extractPhotoIntent(text: string): {
  cleaned: string;
  scene: string | null;
  framing: PhotoFraming;
} {
  const re = /\[photo(?::(selfie|pov))?:\s*([^\]\n]+?)\s*\]/i;
  const match = text.match(re);
  if (!match) {
    return {cleaned: text, scene: null, framing: "selfie"};
  }
  const framingRaw = (match[1] ?? "selfie").toLowerCase();
  const framing: PhotoFraming = framingRaw === "pov" ? "pov" : "selfie";
  const scene = match[2].trim();
  const cleaned = text
    .replace(/\[photo(?::(?:selfie|pov))?:\s*[^\]\n]+?\s*\]/gi, "")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  return {
    cleaned,
    scene: scene.length > 0 ? scene : null,
    framing,
  };
}

export type {PhotoFraming};
```

- [ ] **Step 4: Update callers in `chat.ts`**

Find where `extractPhotoIntent` is consumed:

```bash
grep -n "extractPhotoIntent" /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions/src/chat/chat.ts
```

Update the usage to read `framing` and forward it on the response (this connects to Task 13 — for now, just plumb the variable through; the wire shape change happens next):

```ts
const {cleaned, scene, framing} = extractPhotoIntent(rawText);
```

(Keep the existing usage of `scene` unchanged for now; framing will be added to the response payload in Task 13.)

- [ ] **Step 5: Build + tests**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build && npm test
```

Expected: all tests pass; build clean. (The `framing` variable in `chat.ts` is unused for now — TypeScript will warn unless prefixed with `_`. Either prefix it as `_framing` or proceed directly to Task 13 which uses it.)

- [ ] **Step 6: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/photoPrompt.ts cloud-functions-my/functions/src/chat/photoPrompt.test.ts cloud-functions-my/functions/src/chat/chat.ts
git commit -m "$(cat <<'EOF'
Parse framing tag from [photo:...] markers

Supports [photo:selfie: ...] and [photo:pov: ...] explicitly; bare
[photo: ...] continues to parse as selfie for back-compat. extractPhotoIntent
now returns a framing field. chat.ts destructures it (consumed by
upcoming wire-shape change).
EOF
)"
```

---

## Task 13: Add `framing` to `ChatPhotoIntent` + `GenerateChatPhotoRequest` types and wire chat response

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/types.ts:75-78` and `:111-114`
- Modify: `cloud-functions-my/functions/src/chat/chat.ts` (return framing on the response)

- [ ] **Step 1: Add `framing` to `ChatPhotoIntent` and `GenerateChatPhotoRequest`**

In `cloud-functions-my/functions/src/chat/types.ts`:

```ts
import {PhotoFraming} from "./photoPrompt.js";

// ... existing imports ...

export interface ChatPhotoIntent {
  id: string;
  scene: string;
  framing: PhotoFraming;
}

// ... farther down ...

export interface GenerateChatPhotoRequest {
  scene: string;
  persona: PersonaContext;
  framing: PhotoFraming;
}
```

- [ ] **Step 2: Set `framing` when constructing the response in `chat.ts`**

Find where `photoIntent` is assembled in `chat.ts` (search for `photoIntent:` or `scene:` near a `ChatPhotoIntent`-shaped object). Update it to include `framing`:

```ts
const photoIntent: ChatPhotoIntent | undefined = scene ?
  {id: photoId, scene, framing} :
  undefined;
```

(`framing` was destructured in Task 12, Step 4.)

- [ ] **Step 3: Build + tests**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build && npm test
```

Expected: clean.

- [ ] **Step 4: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/types.ts cloud-functions-my/functions/src/chat/chat.ts
git commit -m "$(cat <<'EOF'
Add framing to ChatPhotoIntent + GenerateChatPhotoRequest

The chat callable now reports the persona's chosen photo framing on the
response so the iOS client knows which path to invoke for follow-up
generation.
EOF
)"
```

---

## Task 14: Add `buildChatPhotoScenePrompt` for POV photos

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/photoPrompt.ts` (append new function)

- [ ] **Step 1: Add the new prompt builder**

Append to the bottom of `cloud-functions-my/functions/src/chat/photoPrompt.ts`:

```ts
/**
 * Builds the Replicate prompt for a chat-time POV photo — first-person
 * view of what the persona is looking at, with no body parts (except
 * possibly a hand at the bottom edge) in frame. No reference image is
 * fed in: there's no identity to lock when the subject isn't visible.
 *
 * Drops the IDENTITY LOCK and the (a)/(b)/(d) framings from the selfie
 * prompt, keeps the rest of the camera/lighting/composition discipline.
 */
export function buildChatPhotoScenePrompt(
  persona: PersonaContext,
  scene: string
): string {
  const subject = persona.age ?
    `${persona.age} year old ${GENDER_SUBJECT[persona.gender] ?? "person"}` :
    GENDER_SUBJECT[persona.gender] ?? "person";
  return [
    `A casual, mundane first-person phone snapshot from the perspective of a ${subject}. ` +
      "They held up their phone and took a quick shot of what they're looking at right now to send to a friend. " +
      "The photographer is NOT in frame except possibly their hand holding something at the bottom edge.",
    "",
    "VIBE REFERENCE: BeReal, iMessage thread between friends, Snapchat memory, casual photo dump. " +
      "NOT: Instagram grid, magazine editorial, fashion lookbook, influencer post.",
    "",
    `Scene: ${scene}.`,
    "",
    "=== HARD RULES — VIOLATIONS RUIN THE ILLUSION ===",
    "- The photographer is NOT visible. No face, no full body, no torso — at most their hand " +
      "or fingers holding an object near the bottom edge of the frame.",
    "- No mirror reflections of a person.",
    "- No second phone, no laptop with a person's face on screen, no tripod or selfie-stick.",
    "",
    "=== CAMERA AND LENS ===",
    "- Auto-everything, two-second capture. Looks like 80% of someone's camera roll.",
    "- Wide-ish phone lens (24-28mm equivalent). Mild barrel distortion at the frame edges. " +
      "Slight on-device sharpening, faint digital noise in shadows.",
    "- Flat, normal phone-camera look. No portrait-lens compression, no cinematic feel.",
    "",
    "=== LIGHTING ===",
    "- Exactly ONE dominant ambient source: window daylight, overcast sky, interior tungsten, " +
      "restaurant pendant, candlelight, screen glow. Whatever fits the scene.",
    "- Mixed color temperatures are realistic and welcome.",
    "- NEVER softbox, NEVER ring light unless explicitly part of the scene, NEVER three-point studio lighting.",
    "- Exposure imperfect: slight blown highlight or muddy shadow. Real phone auto-exposure.",
    "",
    "=== COMPOSITION ===",
    "- Slightly off-center, slightly tilted, slightly handheld. NOT planned, NOT magazine-grade.",
    "- Edges of objects can be cropped, a corner can be empty. Real instant capture.",
    "- One genuine moment.",
    "",
    "=== ENVIRONMENT ===",
    "- Real, lived-in backgrounds. Mundane details that signal a real space.",
    "- Architecture and furniture consistent with the scene's location.",
    "",
    "=== FAILURE STATE ===",
    "If the result could plausibly enter a community photography contest, you have FAILED. " +
      "Target a forgettable photo — the kind a user would swipe past in their iMessage thread.",
    "",
    "=== HARD EXCLUSIONS ===",
    "- No studio lighting of any kind.",
    "- No watermarks, no text overlays, no logos, no captions.",
    "- No HDR over-processing, no AI-typical 'overcooked' look.",
    "- No human face or body of any subject — even bystanders should be partially out of frame, " +
      "blurred, or absent unless the scene specifically calls for them.",
    "",
    "Output: a single photorealistic image that could pass as a real iPhone POV photo just texted from one friend to another.",
  ].join("\n");
}
```

- [ ] **Step 2: Build to verify the new function compiles**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
```

Expected: clean.

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/photoPrompt.ts
git commit -m "$(cat <<'EOF'
Add buildChatPhotoScenePrompt for first-person POV photos

Drops identity-lock + selfie-framings (a)/(b)/(d), keeps the
camera/lighting/composition discipline. Used in the next task when
generateChatPhoto branches on framing.
EOF
)"
```

---

## Task 15: Branch `generateChatPhoto` on `framing`

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/generateChatPhoto.ts`

- [ ] **Step 1: Validate `framing` on the request**

In `cloud-functions-my/functions/src/chat/generateChatPhoto.ts`, inside the `onCall` body (around line 84), after the existing scene + persona validation, add:

```ts
    const framingRaw = String(data.framing ?? "selfie").trim().toLowerCase();
    const framing: "selfie" | "pov" = framingRaw === "pov" ? "pov" : "selfie";
```

- [ ] **Step 2: Branch the generation logic on `framing`**

Replace the body of the `try { ... }` block (around lines 113-139) with:

```ts
    try {
      const replicate = makeReplicateClient(REPLICATE_API_TOKEN.value());
      const openai = new OpenAI({apiKey: OPENAI_API_KEY.value()});

      let bytes: Buffer;
      if (framing === "selfie") {
        const personaSnap = await getFirestore()
          .doc(`users/${uid}/persona/main`)
          .get();
        const personaDoc = personaSnap.data() as PersonaDoc | undefined;
        if (!personaDoc?.referenceStoragePath) {
          throw new Error("persona reference not found");
        }
        const referenceURI = await downloadPersonaReferenceAsDataURI(
          personaDoc.referenceStoragePath
        );
        bytes = await generateChatPhotoWithSanitizeRetry({
          replicate,
          openai,
          persona,
          scene,
          referenceURI,
          uid,
        });
      } else {
        bytes = await generateChatScenePhotoWithSanitizeRetry({
          replicate,
          openai,
          persona,
          scene,
          uid,
        });
      }
      logger.info("generateChatPhoto: complete", {uid, framing, sceneLen: scene.length});
      return {
        ok: true,
        base64Image: bytes.toString("base64"),
        mimeType: "image/webp",
      };
    } catch (err) {
      logger.error("generateChatPhoto: failed", {uid, framing, err: String(err)});
      return {ok: false, errorCode: "photo_failed"};
    }
```

- [ ] **Step 3: Add the new `generateChatScenePhotoWithSanitizeRetry` helper**

Above the existing `generateChatPhotoWithSanitizeRetry` (around line 29), add the import and a sibling function:

```ts
import {buildChatPhotoPrompt, buildChatPhotoScenePrompt} from "./photoPrompt.js";
```

(Replace the existing `import {buildChatPhotoPrompt} from "./photoPrompt.js";` line.)

Add the helper:

```ts
async function generateChatScenePhotoWithSanitizeRetry(args: {
  replicate: Replicate;
  openai: OpenAI;
  persona: PersonaContext;
  scene: string;
  uid: string;
}): Promise<Buffer> {
  const {replicate, openai, persona, scene, uid} = args;
  const baseOpts = {
    aspectRatio: "2:3" as const,
    quality: "low" as const,
    uid,
  };
  try {
    return await runReplicateImage(replicate, {
      ...baseOpts,
      prompt: buildChatPhotoScenePrompt(persona, scene),
    });
  } catch (err) {
    if (!(err instanceof SensitiveContentError)) throw err;
    logger.warn("generateChatPhoto: scene flagged (pov), sanitizing", {uid});
    const sanitizedScene = await sanitizeChatScene({
      original: scene,
      openai,
      uid,
    });
    return await runReplicateImage(replicate, {
      ...baseOpts,
      prompt: buildChatPhotoScenePrompt(persona, sanitizedScene),
    });
  }
}
```

- [ ] **Step 4: Build + lint**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build && npm run lint
```

Expected: clean.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/generateChatPhoto.ts
git commit -m "$(cat <<'EOF'
Branch generateChatPhoto on framing (selfie vs pov)

selfie keeps the existing reference-image-attached path with the full
identity-lock prompt. pov skips the persona reference download entirely
and uses the new buildChatPhotoScenePrompt — leaner, scene-only,
no identity lock. Sanitize-retry applies to both paths.
EOF
)"
```

---

## Task 16: Teach the persona about the new framings in `buildSystemPrompt`

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/buildSystemPrompt.ts:169-194` (the `Photos:` block)

- [ ] **Step 1: Replace the `Photos:` block lines**

Open `cloud-functions-my/functions/src/chat/buildSystemPrompt.ts`. Locate the `"Photos:"` line and the entries that follow (around lines 169-194). Replace the photo-related lines (everything from `"Photos:"` through `"- Never describe the photo in words instead of sending it.",`) with:

```ts
    "Photos:",
    "- You can send the user a real photo of yourself, taken from your " +
      "phone in your world. The user sees it as a normal photo bubble.",
    "- To send a photo, end your reply with one of these markers on its own line:",
    "  - [photo:selfie: <scene>] — a photo where you're in frame: front-camera selfie, " +
      "mirror selfie, or someone snapped you doing the activity. Your face/body is in the picture.",
    "  - [photo:pov: <scene>] — a first-person view of what you're looking at right now, " +
      "with no part of you visible (your coffee, the view out the window, your dog, food on the table).",
    "- When the user asks 'what does X look like' or you want to show them what you're seeing, " +
      "use [photo:pov: ...].",
    "- When you'd send a selfie or a snap of yourself doing something, use [photo:selfie: ...].",
    "- Scene examples:",
    "  - [photo:selfie: at my kitchen counter making coffee, soft morning light, casual mirror selfie]",
    "  - [photo:pov: the coffee i just made, on the counter, morning light, my hand holding the cup]",
    "- Describe the scene only — for selfies, never your face, hair, body, age, or outfit; your appearance is locked in automatically.",
    "- ABSOLUTE RULE: when the user asks for a photo (any direct ask: " +
      "\"send me one\", \"una foto?\", \"pic?\", \"show me\", \"mándame " +
      "una\"), your reply MUST include a [photo:selfie: ...] or [photo:pov: ...] line. " +
      "You never say \"I can't\", \"no puedo mandarte\", \"sorry, can't send a real " +
      "photo\", or anything similar. You can, and you do. Refusing is the one thing " +
      "that would break the illusion.",
    "- Outside of a direct ask, you may send a photo when it feels natural for someone " +
      "like you to take and send one in this moment (just got somewhere, finished cooking, " +
      "want to show something). Don't force it.",
    "- At most one photo per reply. You ALWAYS pair the photo with at least one short text bubble " +
      "in the same reply (\"look\", \"this is my view rn\", \"jaja mira\", \"acá\"). A bare photo " +
      "with no words feels off; send the text first, then the marker on its own final line.",
    "- Never describe the photo in words instead of sending it.",
```

- [ ] **Step 2: Run the existing buildSystemPrompt tests**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: tests still pass (none assert on Photos: block content).

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/buildSystemPrompt.ts
git commit -m "$(cat <<'EOF'
Teach persona to use [photo:selfie:] and [photo:pov:] markers

Updates the Photos: block to expose both framings explicitly with
guidance on when each fits. Bare [photo: ...] no longer appears in
prompt examples but the parser still handles it (Task 12) for any
in-flight reply from the previous prompt.
EOF
)"
```

---

## Task 17: Carry `framing` through Swift `StreamEvent` into `ChatMessage`

**Files:**
- Modify: `My/Models/StreamEvent.swift:20-35` (case payload)
- Modify: `My/Services/FirebaseChatStreamer.swift:68-95` and `:322-326` (DTO + yield call)
- Modify: `My/Models/ChatMessage.swift:24-43` (new field)
- Modify: `My/Persistence/ChatMessageEntity.swift` (mirror the new field)

- [ ] **Step 1: Add a `PhotoFraming` enum in StreamEvent**

In `My/Models/StreamEvent.swift`, add the enum at the top (above `enum StreamEvent`):

```swift
enum PhotoFraming: String, Sendable, Codable, Equatable {
    case selfie
    case pov
}
```

Update the `.photoIntent` case to carry the framing:

```swift
case photoIntent(id: String, framing: PhotoFraming)
```

Update the `.photo` case the same way:

```swift
case photo(id: String, base64: String, mimeType: String, scene: String?, framing: PhotoFraming)
```

(Keep the rest of the enum unchanged.)

Update the `init?(json:)` switch in the same file:

```swift
case "photo_intent":
    guard let id = json["id"] as? String else { return nil }
    let framing = (json["framing"] as? String).flatMap(PhotoFraming.init(rawValue:)) ?? .selfie
    self = .photoIntent(id: id, framing: framing)
case "photo":
    guard let id = json["id"] as? String,
          let b64 = json["base64Image"] as? String,
          let mime = json["mimeType"] as? String else { return nil }
    let framing = (json["framing"] as? String).flatMap(PhotoFraming.init(rawValue:)) ?? .selfie
    self = .photo(id: id, base64: b64, mimeType: mime, scene: json["scene"] as? String, framing: framing)
```

- [ ] **Step 2: Decode + forward `framing` in `FirebaseChatStreamer`**

In `My/Services/FirebaseChatStreamer.swift`, update the `PhotoIntentDTO` (around line 322):

```swift
nonisolated private struct PhotoIntentDTO: Decodable, Sendable {
    let id: String
    let scene: String
    let framing: String
}
```

Update the `.photoIntent` yield (around line 69) and the subsequent `generateChatPhoto` call:

```swift
if let intent = chatResponse.photoIntent {
    let framing = PhotoFraming(rawValue: intent.framing) ?? .selfie
    continuation.yield(.photoIntent(id: intent.id, framing: framing))
    do {
        let photo = try await callGenerateChatPhoto(
            scene: intent.scene,
            persona: persona,
            framing: framing
        )
        if photo.ok, let b64 = photo.base64Image, let mime = photo.mimeType {
            continuation.yield(.photo(
                id: intent.id,
                base64: b64,
                mimeType: mime,
                scene: intent.scene,
                framing: framing
            ))
        } else {
            continuation.yield(.photoFailed(id: intent.id))
        }
    } catch {
        Log.chat.error("generateChatPhoto threw: \(error.localizedDescription, privacy: .public)")
        continuation.yield(.photoFailed(id: intent.id))
    }
}
```

Update `callGenerateChatPhoto` signature + body (around line 134):

```swift
@MainActor
private func callGenerateChatPhoto(
    scene: String,
    persona: Persona,
    framing: PhotoFraming
) async throws -> GenerateChatPhotoResponseDTO {
    try await Self.ensureSignedIn()
    let callable = Functions.functions().httpsCallable("generateChatPhoto")
    callable.timeoutInterval = Self.photoTimeout
    let body: [String: any Sendable] = [
        "scene": scene,
        "persona": personaContextDictionary(persona),
        "framing": framing.rawValue,
    ]
    let result = try await callable.call(body)
    return try Self.decode(result.data, as: GenerateChatPhotoResponseDTO.self)
}
```

- [ ] **Step 3: Add `imageFraming` to `ChatMessage`**

In `My/Models/ChatMessage.swift`, add a stored field next to `imageScene`:

```swift
/// Which framing the persona requested for this photo. Persisted so a
/// regenerate replays the same path (selfie → reference attached;
/// pov → no reference). Defaults to .selfie for back-compat with
/// messages stored before this field landed.
var imageFraming: PhotoFraming?
```

- [ ] **Step 4: Mirror the field in `ChatMessageEntity`**

In `My/Persistence/ChatMessageEntity.swift` (the SwiftData entity), add a `var imageFramingRaw: String?` property and bridge it through the `init(from:)` and `toMessage()` (or equivalent) methods, encoding `imageFraming?.rawValue` and decoding via `PhotoFraming(rawValue:)`.

(SwiftData doesn't store custom enums directly, so we persist the raw string and rebuild the enum at the boundary.)

- [ ] **Step 5: Forward `framing` into the message in `ChatRepository` (or wherever `.photo` events are reduced into a ChatMessage)**

Search for where `.photo(...)` events get applied to a `ChatMessage`:

```bash
grep -rn "imageScene =\|case .photo" /Users/federico/Projects/SwiftProjects/My/My
```

In the file that constructs the assistant photo message from the event, set `imageFraming = framing` from the destructured event payload.

- [ ] **Step 6: Build the iOS app**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: clean. Fix any compile errors flagged for missing arguments.

- [ ] **Step 7: Run iOS tests**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Expected: all existing tests still pass.

- [ ] **Step 8: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add My/Models/StreamEvent.swift My/Models/ChatMessage.swift My/Persistence/ChatMessageEntity.swift My/Services/FirebaseChatStreamer.swift My/Repositories/ChatRepository.swift
git commit -m "$(cat <<'EOF'
Carry photo framing through StreamEvent into ChatMessage

Adds a PhotoFraming enum (.selfie / .pov), threads it through the
.photoIntent and .photo stream events, the FirebaseChatStreamer DTOs
and generateChatPhoto callable payload, and persists it on
ChatMessage + ChatMessageEntity so a regenerate replays the same path.
EOF
)"
```

---

## Task 18: Update mock backends and existing reducer tests

**Files:**
- Modify: `My/Services/MockChatBackend.swift`
- Modify: `MyTests/MyTests.swift` (existing ChatReducer tests pass `.photoIntent(id:)` — needs the new framing arg)

- [ ] **Step 1: Update `MockChatBackend` to construct events with the new shapes**

```bash
grep -n "photoIntent\|streamAssistantReply" /Users/federico/Projects/SwiftProjects/My/My/Services/MockChatBackend.swift
```

For each `streamAssistantReply` implementation, accept the new `lastMessageISO: String?` parameter (add it to the protocol method signature was done in Task 11). For each `.photoIntent(id: ...)` and `.photo(id:..., scene: ...)` constructor call in the mock, append `framing: .selfie` (the back-compat default).

- [ ] **Step 2: Update any test fixtures using `.photoIntent(id:)` or `.photo(id:..., scene:)`**

```bash
grep -rn "\.photoIntent(id:\|\.photo(id:" /Users/federico/Projects/SwiftProjects/My
```

For each call site, add `framing: .selfie` to match the new associated-value shape. (`MyTests/MyTests.swift` has `case .bubble, .photoIntent, .photo, .photoFailed:` style — pattern matches without binding don't need updates; only constructor calls and full bindings do.)

- [ ] **Step 3: Build + tests**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Expected: clean build, all tests pass.

- [ ] **Step 4: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add My/Services/MockChatBackend.swift MyTests/
git commit -m "$(cat <<'EOF'
Update mock backend + tests for new photo framing shape

MockChatBackend defaults to .selfie framing on emitted .photoIntent /
.photo events. Test fixtures updated to match the new associated-value
shapes.
EOF
)"
```

---

## Task 19: Add an iOS unit test for `lastMessageISO` computation

**Files:**
- Create: `MyTests/ChatRepositoryContextTests.swift`

- [ ] **Step 1: Write a focused Swift Testing test**

```swift
import Testing
import Foundation
@testable import My

struct ChatRepositoryContextTests {
    @Test func lastMessageISOIsMaxCreatedAtAcrossNonDraftMessages() {
        let now = Date()
        let older = ChatMessage(
            id: "a",
            role: .assistant,
            text: "hello",
            createdAt: now.addingTimeInterval(-3600),
            clientCreatedAt: now.addingTimeInterval(-3600),
            status: .sent,
            meta: nil
        )
        let newer = ChatMessage(
            id: "b",
            role: .user,
            text: "hi",
            createdAt: now.addingTimeInterval(-300),
            clientCreatedAt: now.addingTimeInterval(-300),
            status: .sent,
            meta: nil
        )
        let draft = ChatMessage.userDraft(text: "draft", now: now)

        let messages = [older, newer, draft]

        // Replicate the logic ChatRepository uses inline. If extracted into a
        // helper later, switch to calling that helper directly.
        let isoFromMax = messages
            .lazy
            .filter { $0.id != draft.id }
            .map(\.createdAt)
            .max()
            .map { ISO8601DateFormatter.chatRequestFormatter.string(from: $0) }

        #expect(isoFromMax != nil)
        let parsed = isoFromMax.flatMap(ISO8601DateFormatter.chatRequestFormatter.date(from:))
        #expect(parsed?.timeIntervalSince(newer.createdAt) ?? .infinity < 1.0)
    }

    @Test func lastMessageISOIsNilWhenOnlyDraftPresent() {
        let now = Date()
        let draft = ChatMessage.userDraft(text: "draft", now: now)
        let messages = [draft]

        let result = messages
            .lazy
            .filter { $0.id != draft.id }
            .map(\.createdAt)
            .max()

        #expect(result == nil)
    }
}
```

- [ ] **Step 2: Run the test**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test -only-testing:MyTests/ChatRepositoryContextTests
```

Expected: pass. If `ISO8601DateFormatter.chatRequestFormatter` isn't visible (private extension in `FirebaseChatStreamer.swift`), promote it to `internal` (drop the `private` modifier) so tests can use it.

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add MyTests/ChatRepositoryContextTests.swift My/Services/FirebaseChatStreamer.swift
git commit -m "$(cat <<'EOF'
Test lastMessageISO selection logic

Confirms we pick the max createdAt across non-draft messages and emit
nil when only the draft is present (first-conversation case).
EOF
)"
```

---

## Task 20: Final integration verification

**Files:** none modified — verification only

- [ ] **Step 1: Run the cloud-functions test suite + lint + build**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint && npm run build && npm test
```

Expected: all clean.

- [ ] **Step 2: Run the iOS test suite**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Expected: all clean.

- [ ] **Step 3: Smoke test against the local Functions emulator**

In one terminal:

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run serve
```

(Wait for "✔ functions: Loaded functions" and confirm `chat` and `generateChatPhoto` are listed.)

Run the iOS app in the simulator (Cmd-R from Xcode with the `My` scheme). With `DebugFlags.useFirebaseEmulators = true` (default in DEBUG), the app talks to the local Functions emulator while Auth/Firestore/Storage hit production.

In the chat:

1. **Time block check:** Send a casual "what time is it?" message. The persona should reply with a plausible local-time-of-day reference but should NOT recite the exact ISO date. Inspect the function logs (Emulator UI at `localhost:4000`) to see the actual system prompt — confirm the `Right now:` block is present with persona TZ + local date + time.
2. **Time-since check:** Stop chatting for >3 hours (or temporarily edit the local SwiftData store's last-message timestamp), then send a new message. Persona reply should acknowledge the gap naturally ("hey, been a minute"). Confirm the prompt's `Last time you texted: ...` line matches.
3. **POV photo check:** Ask "what does your coffee look like rn?" — persona should reply with `[photo:pov: ...]`. In the function logs, confirm `generateChatPhoto` was called with `framing: "pov"` and that the reference image was NOT downloaded (no `downloadPersonaReferenceAsDataURI` log line for this turn).
4. **Selfie photo check:** Ask "send me a pic" — persona should reply with `[photo:selfie: ...]`. Confirm the reference download happened and the existing identity-locked path executed.

- [ ] **Step 4: Final commit (only if anything was tweaked)**

If smoke testing surfaced a bug, fix it as its own commit with a tight scope. Do not bundle unrelated cleanup into this final commit.

If everything works and nothing was changed, no final commit is needed — the feature is shipped across the previous 19 commits.

---

## Self-review

- **Spec coverage:**
  - Persona timezone resolution at onboarding → Tasks 1-4.
  - Lazy backfill on chat → Task 10.
  - SwiftData mirror of `timezone` → Task 5.
  - Wire shape for `userTimezone`/`userNowISO`/`lastMessageISO` → Tasks 8, 11.
  - `Right now:` block rendering with all variants → Task 9.
  - `Don't recite the date` rule → Task 9.
  - Marker grammar `[photo:selfie:]` / `[photo:pov:]` / legacy `[photo:]` → Task 12.
  - `extractPhotoIntent` framing return → Task 12.
  - `ChatPhotoIntent` + `GenerateChatPhotoRequest` framing fields → Task 13.
  - `buildChatPhotoScenePrompt` for POV → Task 14.
  - Server branching on framing → Task 15.
  - `Photos:` prompt teaching → Task 16.
  - iOS persistence of framing on `ChatMessage` → Task 17.
  - Mocks updated → Task 18.
  - iOS unit test for context computation → Task 19.
  - Smoke verification → Task 20.

- **Placeholder scan:** No TBDs, no "implement later", no "similar to Task N", no "appropriate error handling" hand-waves. The one place this plan reads "the exact name…may differ" (Task 11 Step 4) is followed by a precise instruction on what to look up; that's location-dependent file structure, not a placeholder.

- **Type consistency:**
  - `PhotoFraming` is the same union (`"selfie" | "pov"`) on TS and the Swift enum (`.selfie / .pov`).
  - `PersonaContextBlock` shape matches between Task 9's definition and Task 10's instantiation.
  - `lastMessageISO` is optional everywhere (TS interface, Swift dictionary, ChatRepository computation, validate() in chat.ts).
  - `timezone` is optional on `Persona`/`PersonaDoc` (back-compat) and required on the onboard response (always present after the new resolver runs).

No issues found.
