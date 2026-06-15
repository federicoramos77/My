# Preset Personas — Plan 1: Backend Foundation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stand up the server-side foundation for preset personas — a public-read `presetPersonas` Firestore collection backed by shared `presets/{id}/` Storage, a fast `selectPresetPersona` callable that copies a chosen preset into `users/{uid}/persona/main`, security rules, and a one-time seed script that generates the 10 curated personas with the existing image/backstory pipeline.

**Architecture:** Presets are produced once, offline, by reusing `onboardCreatePersona`'s helpers (`runReplicateImage`, `generateBackstory`, `generateWardrobe`) and frozen into `presetPersonas/{id}` + shared Storage. At runtime, `selectPresetPersona` is a thin callable: read the preset doc → `buildPresetSelectionDoc(preset, userTimezone)` (a pure, unit-tested mapper) → `set` it onto `persona/main` (full overwrite, no `job`) → seed `lifeClock`. It deliberately does **not** bump `personasCreated`, so picking a preset never consumes the one free custom-create. The `chat`/proactive callables are untouched — they still read `persona/main`.

**Tech Stack:** TypeScript Cloud Functions (Firebase Functions v2 onCall), firebase-admin Firestore + Storage, `node --test` unit tests, `@firebase/rules-unit-testing` rules specs, Replicate + OpenAI (seed only).

**Spec:** `docs/superpowers/specs/2026-06-15-preset-personas-onboarding-redesign-design.md`

**Working dir for all commands:** `/Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions`

---

## File structure

| File | Responsibility |
|---|---|
| `src/persona/presetTypes.ts` | `PresetPersonaDoc` (stored shape) + `PresetSeed` (authored input shape). |
| `src/persona/presetCatalog.ts` | The 10 authored persona seeds (data only). |
| `src/persona/buildPresetSelection.ts` | Pure mapper `buildPresetSelectionDoc(preset, userTimezone) → PresetSelectionDoc`. |
| `src/persona/buildPresetSelection.test.ts` | Unit tests for the mapper. |
| `src/persona/savePresetImage.ts` | Save bytes to shared public `presets/{id}/...`, return token URL. |
| `src/persona/selectPresetPersona.ts` | The `selectPresetPersona` onCall wrapper. |
| `src/persona/seedPresets.ts` | One-time generator: catalog → images + backstory/wardrobe → `presetPersonas` + Storage. Run via temporary admin callable. |
| `src/index.ts` | Export `selectPresetPersona` (and, temporarily, `seedPresets`). |
| `firestore.rules` | Add public-read `presetPersonas/{id}`. |
| `storage.rules` | Add public-read `presets/{allPaths=**}`. |
| `src/rules/firestoreRules.spec.ts` | Add preset read/write rule assertions. |

---

## Task 1: `PresetPersonaDoc` + `PresetSeed` types

**Files:**
- Create: `src/persona/presetTypes.ts`

- [ ] **Step 1: Write the types**

```typescript
// Shapes for the curated preset-persona library.
//
// `PresetPersonaDoc` is what lives in Firestore at `presetPersonas/{presetId}`
// (public-read). It carries the full persona descriptor — everything the
// `chat`/proactive callables read off `persona/main` — plus the two
// presentation fields the iOS grid needs (`order`, `gridTagline`). Image URLs
// point at the SHARED `presets/{presetId}/...` Storage tree, not per-uid.
//
// `PresetSeed` is the authored *input* for one persona, consumed only by the
// one-time `seedPresets` generator. `backstory`, `wardrobe`, and the images
// are produced by the pipeline from this input, then frozen into a
// `PresetPersonaDoc`.

import {
  Gender,
  PersonaBackstory,
  PersonaInput,
  PersonaWardrobe,
  Relationship,
  TextingFrequency,
  TextingStyle,
} from "./types.js";

export interface PresetPersonaDoc {
  presetId: string;
  /** Sort order in the iOS picker grid (ascending). */
  order: number;
  /** One-line story shown on the grid card. */
  gridTagline: string;

  displayName: string;
  relationship: Relationship;
  age: number;
  gender: Gender;
  personalityTraits: string[];
  interests: string[];
  textingStyle: TextingStyle;
  textingFrequency: TextingFrequency;
  appearancePrompt: string;
  notes?: string;

  backstory: PersonaBackstory;
  wardrobe: PersonaWardrobe;

  referenceStoragePath: string;
  referenceURL: string;
  headshotStoragePath: string;
  headshotURL: string;
  fullBodyStoragePath: string;
  fullBodyURL: string;
}

export interface PresetSeed {
  presetId: string;
  order: number;
  gridTagline: string;
  /** A short notes/hook string folded into backstory generation and stored
   *  on the persona. */
  notes: string;
  input: PersonaInput;
}
```

- [ ] **Step 2: Verify it compiles**

Run: `npm run build`
Expected: `tsc` exits 0 (no emit errors).

- [ ] **Step 3: Commit**

```bash
git add src/persona/presetTypes.ts
git commit -m "feat(presets): add PresetPersonaDoc + PresetSeed types"
```

---

## Task 2: The 10-persona catalog

**Files:**
- Create: `src/persona/presetCatalog.ts`

- [ ] **Step 1: Write the catalog**

> The roster matches the spec: 6 women / 4 men, 7 friends / 3 mentors (Marcus = strength, Nadia = craft/ambition, Rosa = calm/resilience), no `partner`. `userTimezone` is each persona's home city so backstory generation + `resolvePersonaTimezone` have a sensible base.

```typescript
import {PresetSeed} from "./presetTypes.js";

// The curated preset roster. Authored content; images + backstory + wardrobe
// are generated from these by `seedPresets`. Order drives the grid layout.
export const PRESET_CATALOG: PresetSeed[] = [
  {
    presetId: "mei-lin",
    order: 1,
    gridTagline: "Your sharp-witted partner in overthinking everything.",
    notes:
      "Singaporean, moved to Melbourne for uni and stayed. Hides how much " +
      "she cares behind sarcasm.",
    input: {
      displayName: "Mei Lin",
      relationship: "friend",
      age: 27,
      gender: "woman",
      personalityTraits: ["witty", "observant", "dry", "loyal", "sarcastic"],
      interests: ["street food", "film photography", "indie games", "city walks", "lo-fi music"],
      textingStyle: "dry",
      textingFrequency: "high",
      appearancePrompt:
        "East Asian woman, late 20s, shoulder-length straight black hair, " +
        "round wire glasses, easy crooked smile, casual oversized streetwear, " +
        "candid natural light",
      userTimezone: "Australia/Melbourne",
    },
  },
  {
    presetId: "sofia",
    order: 2,
    gridTagline: "The friend who feeds you and remembers everything.",
    notes:
      "From Naples; the friend whose home everyone ends up at. Remembers " +
      "every birthday.",
    input: {
      displayName: "Sofia",
      relationship: "friend",
      age: 31,
      gender: "woman",
      personalityTraits: ["warm", "nurturing", "expressive", "optimistic", "generous"],
      interests: ["cooking", "salsa dancing", "travel", "houseplants", "hosting dinners"],
      textingStyle: "warm",
      textingFrequency: "high",
      appearancePrompt:
        "Mediterranean woman, early 30s, wavy dark brown hair, warm olive " +
        "skin, big genuine smile, gold hoop earrings, sunlit kitchen, candid",
      userTimezone: "Europe/Rome",
    },
  },
  {
    presetId: "imani",
    order: 3,
    gridTagline: "Pure creative energy, always three projects deep.",
    notes:
      "Lagos-born, London-based; always mid-project, three tabs of " +
      "inspiration open.",
    input: {
      displayName: "Imani",
      relationship: "friend",
      age: 24,
      gender: "woman",
      personalityTraits: ["bubbly", "creative", "passionate", "spontaneous", "playful"],
      interests: ["fashion design", "afrobeats", "painting", "nightlife", "thrifting"],
      textingStyle: "playful",
      textingFrequency: "high",
      appearancePrompt:
        "Black woman, mid 20s, long box braids, bold lipstick, statement " +
        "earrings, vibrant colourful outfit, studio lighting, confident candid",
      userTimezone: "Europe/London",
    },
  },
  {
    presetId: "elena",
    order: 4,
    gridTagline: "Quiet, bookish, and exactly who you text at 2am.",
    notes:
      "From Buenos Aires; the one you text at 2am who actually replies " +
      "thoughtfully.",
    input: {
      displayName: "Elena",
      relationship: "friend",
      age: 29,
      gender: "woman",
      personalityTraits: ["calm", "thoughtful", "bookish", "introspective", "warm"],
      interests: ["literature", "tea", "hiking", "journaling", "old films"],
      textingStyle: "casual",
      textingFrequency: "medium",
      appearancePrompt:
        "Latina woman, late 20s, long auburn hair, light freckles, soft " +
        "oversized knit sweater, cozy reading nook, warm lamp light, candid",
      userTimezone: "America/Argentina/Buenos_Aires",
    },
  },
  {
    presetId: "nadia",
    order: 5,
    gridTagline: "Founder energy. She'll help you actually finish it.",
    notes:
      "Casablanca to Berlin; runs a small design studio. Mentors toward " +
      "building your craft and shipping — beating procrastination.",
    input: {
      displayName: "Nadia",
      relationship: "mentor",
      age: 34,
      gender: "woman",
      personalityTraits: ["driven", "direct", "encouraging", "sharp", "disciplined"],
      interests: ["product design", "entrepreneurship", "running", "espresso", "architecture"],
      textingStyle: "casual",
      textingFrequency: "medium",
      appearancePrompt:
        "North African woman, mid 30s, sleek dark bob, minimalist tailored " +
        "style, confident posture, modern design studio, clean directional light",
      userTimezone: "Europe/Berlin",
    },
  },
  {
    presetId: "rosa",
    order: 6,
    gridTagline: "Steady hands and a calm voice when everything's loud.",
    notes:
      "Former ICU nurse in Lisbon, now teaches mindfulness. Mentors through " +
      "stress, overthinking, and keeping perspective.",
    input: {
      displayName: "Rosa",
      relationship: "mentor",
      age: 56,
      gender: "woman",
      personalityTraits: ["grounded", "warm", "wise", "calm", "perceptive"],
      interests: ["meditation", "gardening", "poetry", "sea swimming", "slow mornings"],
      textingStyle: "warm",
      textingFrequency: "medium",
      appearancePrompt:
        "older woman, mid 50s, silver-streaked hair loosely tied, soft laugh " +
        "lines, kind eyes, linen clothes, garden at golden hour, candid",
      userTimezone: "Europe/Lisbon",
    },
  },
  {
    presetId: "marcus",
    order: 7,
    gridTagline: "Shows up every day. Will make sure you do too.",
    notes:
      "Ex-pro athlete (Atlanta), now a strength coach. Mentors toward " +
      "consistency — habits, fitness, showing up.",
    input: {
      displayName: "Marcus",
      relationship: "mentor",
      age: 41,
      gender: "man",
      personalityTraits: ["motivating", "disciplined", "warm", "caring", "direct"],
      interests: ["strength training", "nutrition", "basketball", "cold plunges", "early mornings"],
      textingStyle: "warm",
      textingFrequency: "medium",
      appearancePrompt:
        "Black man, early 40s, athletic build, short beard, shaved head, " +
        "warm confident smile, gym setting, bright morning light, candid",
      userTimezone: "America/New_York",
    },
  },
  {
    presetId: "theo",
    order: 8,
    gridTagline: "Chill, funny, and always has a song to send you.",
    notes:
      "Bedroom producer with a California-via-Lisbon vibe; always has a " +
      "track to send you.",
    input: {
      displayName: "Theo",
      relationship: "friend",
      age: 28,
      gender: "man",
      personalityTraits: ["laid-back", "funny", "curious", "easygoing", "playful"],
      interests: ["music production", "skateboarding", "sci-fi", "coffee", "vinyl"],
      textingStyle: "playful",
      textingFrequency: "medium",
      appearancePrompt:
        "white man, late 20s, messy light-brown hair, light stubble, hoodie, " +
        "relaxed grin, bedroom music studio, warm lamp light, candid",
      userTimezone: "America/Los_Angeles",
    },
  },
  {
    presetId: "kenji",
    order: 9,
    gridTagline: "The steady one. Low drama, high loyalty.",
    notes: "Osaka to Vancouver; low drama, high loyalty — quietly shows up.",
    input: {
      displayName: "Kenji",
      relationship: "friend",
      age: 33,
      gender: "man",
      personalityTraits: ["thoughtful", "loyal", "understated", "dry", "steady"],
      interests: ["cooking", "cycling", "vinyl records", "architecture", "ramen"],
      textingStyle: "dry",
      textingFrequency: "low",
      appearancePrompt:
        "Japanese man, early 30s, neat black hair, simple round glasses, " +
        "plain dark clothes, calm expression, minimalist apartment, soft window light",
      userTimezone: "America/Vancouver",
    },
  },
  {
    presetId: "diego",
    order: 10,
    gridTagline: "Spontaneous, warm, and down for anything.",
    notes:
      "Mexico City; the friend who texts \"are you free in 20 min?\" and " +
      "means it.",
    input: {
      displayName: "Diego",
      relationship: "friend",
      age: 25,
      gender: "man",
      personalityTraits: ["energetic", "charming", "spontaneous", "warm", "playful"],
      interests: ["football", "travel", "street food", "photography", "live music"],
      textingStyle: "warm",
      textingFrequency: "high",
      appearancePrompt:
        "Latino man, mid 20s, tan skin, curly dark hair, bright wide smile, " +
        "denim jacket, city street at golden hour, candid",
      userTimezone: "America/Mexico_City",
    },
  },
];
```

- [ ] **Step 2: Verify it compiles and the roster invariants hold**

Run: `npm run build`
Expected: `tsc` exits 0.

Sanity-check the roster by eye against the table comment: 10 entries, 6 `gender: "woman"`, 4 `gender: "man"`, exactly 3 `relationship: "mentor"` (nadia, rosa, marcus), no `"partner"`.

- [ ] **Step 3: Commit**

```bash
git add src/persona/presetCatalog.ts
git commit -m "feat(presets): author the 10-persona catalog"
```

---

## Task 3: Pure selection mapper (TDD)

**Files:**
- Create: `src/persona/buildPresetSelection.ts`
- Test: `src/persona/buildPresetSelection.test.ts`

- [ ] **Step 1: Write the failing test**

```typescript
import {test} from "node:test";
import assert from "node:assert/strict";
import {buildPresetSelectionDoc} from "./buildPresetSelection.js";
import {PresetPersonaDoc} from "./presetTypes.js";

function fixture(overrides: Partial<PresetPersonaDoc> = {}): PresetPersonaDoc {
  return {
    presetId: "rosa",
    order: 6,
    gridTagline: "Steady hands.",
    displayName: "Rosa",
    relationship: "mentor",
    age: 56,
    gender: "woman",
    personalityTraits: ["grounded", "warm"],
    interests: ["meditation", "gardening"],
    textingStyle: "warm",
    textingFrequency: "medium",
    appearancePrompt: "older woman, silver hair",
    notes: "former ICU nurse",
    backstory: {
      birthday: "1969-03-02",
      birthplace: "Porto, Portugal",
      currentCity: "Lisbon, Portugal",
      family: {
        mother: {name: "Ana", alive: false, occupation: "seamstress", relationship: "close"},
        father: {name: "João", alive: false, occupation: "fisherman", relationship: "quiet"},
        siblings: [],
        extended: "large family in the north",
      },
      education: "Nursing school, Porto.",
      career: "ICU nurse for 30 years, now teaches mindfulness.",
      closeFriends: [{name: "Beatriz", howMet: "nursing school"}],
      currentRelationshipStatus: "widowed",
      formativeMoments: ["lost her husband at 50"],
      quirks: ["swims in the sea year-round"],
    },
    wardrobe: {
      profile: "linen and natural tones.",
      sceneOutfits: {gym: "", beach: "", swim: "", formal: "", sleep: ""},
    },
    referenceStoragePath: "presets/rosa/reference.webp",
    referenceURL: "https://example.com/ref",
    headshotStoragePath: "presets/rosa/headshot.webp",
    headshotURL: "https://example.com/head",
    fullBodyStoragePath: "presets/rosa/fullbody.webp",
    fullBodyURL: "https://example.com/full",
    ...overrides,
  };
}

test("copies descriptor fields verbatim and zeroes regenerateCount", () => {
  const doc = buildPresetSelectionDoc(fixture(), "Europe/Madrid");
  assert.equal(doc.displayName, "Rosa");
  assert.equal(doc.relationship, "mentor");
  assert.equal(doc.age, 56);
  assert.equal(doc.headshotURL, "https://example.com/head");
  assert.equal(doc.referenceStoragePath, "presets/rosa/reference.webp");
  assert.equal(doc.regenerateCount, 0);
  assert.deepEqual(doc.personalityTraits, ["grounded", "warm"]);
});

test("resolves timezone from the preset's currentCity, not the user's", () => {
  const doc = buildPresetSelectionDoc(fixture(), "America/New_York");
  assert.equal(doc.timezone, "Europe/Lisbon");
});

test("falls back to the user's timezone when the city is unresolvable", () => {
  const preset = fixture({
    backstory: {...fixture().backstory, currentCity: "Atlantis"},
  });
  const doc = buildPresetSelectionDoc(preset, "America/New_York");
  assert.equal(doc.timezone, "America/New_York");
});

test("notes defaults to null when absent", () => {
  const preset = fixture({notes: undefined});
  const doc = buildPresetSelectionDoc(preset, "UTC");
  assert.equal(doc.notes, null);
});

test("does not carry presentation fields onto the persona doc", () => {
  const doc = buildPresetSelectionDoc(fixture(), "UTC") as Record<string, unknown>;
  assert.equal(doc.order, undefined);
  assert.equal(doc.gridTagline, undefined);
  assert.equal(doc.presetId, undefined);
});
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `npm test`
Expected: FAIL — `Cannot find module './buildPresetSelection.js'` (or compile error).

- [ ] **Step 3: Write the implementation**

```typescript
import {resolvePersonaTimezone} from "./resolveTimezone.js";
import {PresetPersonaDoc} from "./presetTypes.js";
import {
  Gender,
  PersonaBackstory,
  PersonaWardrobe,
  Relationship,
  TextingFrequency,
  TextingStyle,
} from "./types.js";

/**
 * The fields written to `users/{uid}/persona/main` when a user selects a
 * preset. Mirrors `onboardCreatePersona`'s final doc shape MINUS the `job`
 * field (selection is instant — no running job) and the presentation fields
 * (`order`, `gridTagline`, `presetId`, which are picker-only). Image URLs
 * point at the shared `presets/{id}/...` tree. `createdAt`/`updatedAt` are
 * added by the caller with `serverTimestamp()`.
 */
export interface PresetSelectionDoc {
  displayName: string;
  relationship: Relationship;
  age: number;
  gender: Gender;
  personalityTraits: string[];
  interests: string[];
  textingStyle: TextingStyle;
  textingFrequency: TextingFrequency;
  appearancePrompt: string;
  notes: string | null;
  backstory: PersonaBackstory;
  wardrobe: PersonaWardrobe;
  timezone: string;
  referenceStoragePath: string;
  referenceURL: string;
  headshotStoragePath: string;
  headshotURL: string;
  fullBodyStoragePath: string;
  fullBodyURL: string;
  regenerateCount: 0;
}

export function buildPresetSelectionDoc(
  preset: PresetPersonaDoc,
  userTimezone: string
): PresetSelectionDoc {
  const timezone = resolvePersonaTimezone(
    preset.backstory.currentCity,
    userTimezone
  );
  return {
    displayName: preset.displayName,
    relationship: preset.relationship,
    age: preset.age,
    gender: preset.gender,
    personalityTraits: preset.personalityTraits,
    interests: preset.interests,
    textingStyle: preset.textingStyle,
    textingFrequency: preset.textingFrequency,
    appearancePrompt: preset.appearancePrompt,
    notes: preset.notes ?? null,
    backstory: preset.backstory,
    wardrobe: preset.wardrobe,
    timezone,
    referenceStoragePath: preset.referenceStoragePath,
    referenceURL: preset.referenceURL,
    headshotStoragePath: preset.headshotStoragePath,
    headshotURL: preset.headshotURL,
    fullBodyStoragePath: preset.fullBodyStoragePath,
    fullBodyURL: preset.fullBodyURL,
    regenerateCount: 0,
  };
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `npm test`
Expected: PASS — all 5 `buildPresetSelection` tests green, existing suite still green.

- [ ] **Step 5: Lint + commit**

```bash
npm run lint
git add src/persona/buildPresetSelection.ts src/persona/buildPresetSelection.test.ts
git commit -m "feat(presets): pure preset->persona selection mapper"
```

---

## Task 4: `savePresetImage` helper

**Files:**
- Create: `src/persona/savePresetImage.ts`

- [ ] **Step 1: Write the implementation**

> Mirrors `savePersonaImage` (token-URL approach, works in emulator + prod) but writes to the SHARED `presets/{presetId}/` tree with a stable filename (no per-uid, no random UUID — presets are overwritten in place when re-seeded).

```typescript
import {getStorage} from "firebase-admin/storage";
import {randomUUID} from "crypto";

export type PresetImageKind = "reference" | "headshot" | "fullbody";

export interface SavedPresetImage {
  storagePath: string;
  url: string;
}

/**
 * Save a preset image to the shared, public-read `presets/{presetId}/` tree
 * (not per-uid). Used only by the one-time `seedPresets` generator. Returns a
 * Firebase download-token URL — long-lived and identical in dev/prod, the
 * same scheme `savePersonaImage` uses.
 */
export async function savePresetImage(opts: {
  presetId: string;
  kind: PresetImageKind;
  bytes: Buffer;
}): Promise<SavedPresetImage> {
  const objectName = `presets/${opts.presetId}/${opts.kind}.webp`;
  const file = getStorage().bucket().file(objectName);
  const downloadToken = randomUUID();
  await file.save(opts.bytes, {
    contentType: "image/webp",
    resumable: false,
    metadata: {
      metadata: {
        kind: `preset-${opts.kind}`,
        presetId: opts.presetId,
        firebaseStorageDownloadTokens: downloadToken,
      },
    },
  });
  const bucketName = file.bucket.name;
  const url =
    `https://firebasestorage.googleapis.com/v0/b/${bucketName}` +
    `/o/${encodeURIComponent(objectName)}?alt=media&token=${downloadToken}`;
  return {storagePath: objectName, url};
}
```

- [ ] **Step 2: Verify it compiles**

Run: `npm run build`
Expected: `tsc` exits 0.

- [ ] **Step 3: Commit**

```bash
git add src/persona/savePresetImage.ts
git commit -m "feat(presets): savePresetImage helper for shared preset storage"
```

---

## Task 5: `selectPresetPersona` callable

**Files:**
- Create: `src/persona/selectPresetPersona.ts`
- Modify: `src/index.ts`

- [ ] **Step 1: Write the callable**

```typescript
import {onCall, HttpsError} from "firebase-functions/v2/https";
import * as logger from "firebase-functions/logger";
import {getFirestore, FieldValue} from "firebase-admin/firestore";
import {buildPresetSelectionDoc} from "./buildPresetSelection.js";
import {PresetPersonaDoc} from "./presetTypes.js";
import {mirrorToLifeClock} from "../proactive/lifeClockOps.js";

/**
 * Apply a chosen preset persona to the caller's `persona/main`. Fast (no
 * generation): read the public preset doc, map it, `set` it (full overwrite,
 * no `job`), and seed the lifeClock so proactive pings work.
 *
 * Deliberately does NOT bump `users/{uid}.personasCreated` — selecting a
 * preset must not consume the one free custom-create (that counter is bumped
 * only by `onboardCreatePersona`).
 */
export const selectPresetPersona = onCall(
  {region: "us-central1", memory: "256MiB"},
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");

    const data = (request.data ?? {}) as Record<string, unknown>;
    const presetId = String(data.presetId ?? "").trim();
    if (presetId.length === 0) {
      throw new HttpsError("invalid-argument", "presetId is required.");
    }
    const userTimezone = String(data.userTimezone ?? "").trim();

    const presetSnap = await getFirestore()
      .doc(`presetPersonas/${presetId}`)
      .get();
    if (!presetSnap.exists) {
      throw new HttpsError("not-found", "Unknown preset.");
    }
    const preset = presetSnap.data() as PresetPersonaDoc;

    const selection = buildPresetSelectionDoc(preset, userTimezone);
    const now = FieldValue.serverTimestamp();

    // Full overwrite (set, not merge): a fresh persona is born here, so drop
    // any prior fields/job — mirrors onboardCreatePersona's `set`.
    await getFirestore()
      .doc(`users/${uid}/persona/main`)
      .set({...selection, createdAt: now, updatedAt: now});

    await mirrorToLifeClock(uid, {
      textingFrequency: selection.textingFrequency,
      userTimeZone: selection.timezone,
    });

    logger.info("selectPresetPersona: applied", {uid, presetId});

    // Return the descriptor so iOS can save straight into SwiftData without a
    // doc round-trip. iOS fills createdAt/updatedAt locally (= now).
    return {personaId: "main", ...selection};
  }
);
```

- [ ] **Step 2: Export it from index**

In `src/index.ts`, add alongside the other persona exports:

```typescript
export {selectPresetPersona} from "./persona/selectPresetPersona.js";
```

- [ ] **Step 3: Build + lint**

Run: `npm run build`
Then: `npm run lint`
Expected: both exit 0.

- [ ] **Step 4: Emulator smoke test (manual)**

The repo has no firebase-functions-test harness for callables; verify wiring against the emulator instead. With at least one seeded preset present (Task 7) OR a hand-written `presetPersonas/mei-lin` doc:

```bash
firebase emulators:start --only functions,firestore
```

In another shell, from `cloud-functions-my/functions`, open the functions shell and invoke:

```bash
firebase functions:shell
# then at the prompt:
selectPresetPersona({presetId: "mei-lin", userTimezone: "Europe/Madrid"}, {auth: {uid: "tester"}})
```

Expected: returns `{personaId: "main", displayName: "Mei Lin", timezone: "Australia/Melbourne", ...}`; the Emulator UI shows `users/tester/persona/main` populated (no `job` field) and `users/tester/lifeClock/main` created. `users/tester` has **no** `personasCreated` field.

- [ ] **Step 5: Commit**

```bash
git add src/persona/selectPresetPersona.ts src/index.ts
git commit -m "feat(presets): selectPresetPersona callable"
```

---

## Task 6: Security rules — public-read presets

**Files:**
- Modify: `firestore.rules`
- Modify: `storage.rules`
- Test: `src/rules/firestoreRules.spec.ts`

- [ ] **Step 1: Write failing rules specs**

Append to `src/rules/firestoreRules.spec.ts` (before the final closing of the file, alongside the other `describe` blocks):

```typescript
describe("presetPersonas — public catalog", () => {
  test("any signed-in user can read a preset", async () => {
    await admin((db) =>
      setDoc(doc(db, "presetPersonas", "mei-lin"), {displayName: "Mei Lin"})
    );
    await assertSucceeds(getDoc(doc(as(OWNER), "presetPersonas", "mei-lin")));
  });

  test("a different signed-in user can also read it (shared, not per-uid)", async () => {
    await admin((db) =>
      setDoc(doc(db, "presetPersonas", "marcus"), {displayName: "Marcus"})
    );
    await assertSucceeds(getDoc(doc(as(STRANGER), "presetPersonas", "marcus")));
  });

  test("clients cannot write a preset", async () => {
    await assertFails(
      setDoc(doc(as(OWNER), "presetPersonas", "mei-lin"), {displayName: "x"})
    );
  });
});
```

- [ ] **Step 2: Run rules specs to verify they fail**

Run: `npm run test:rules`
Expected: the two read tests FAIL (default `match /{document=**}` denies reads); the write test already passes.

- [ ] **Step 3: Add the Firestore rule**

In `firestore.rules`, inside `match /databases/{database}/documents {` and **before** the catch-all `match /{document=**}`, add:

```
    // Curated preset-persona catalog. Public-read to any signed-in user
    // (shared across all users); writes only via the Admin SDK (seedPresets).
    match /presetPersonas/{presetId} {
      allow read: if request.auth != null;
      allow write: if false;
    }
```

- [ ] **Step 4: Add the Storage rule**

In `storage.rules`, inside `match /b/{bucket}/o {` and **before** the catch-all `match /{allPaths=**}`, add:

```
    // Shared preset-persona images. Public-read to any signed-in user;
    // writes only via the Admin SDK (seedPresets).
    match /presets/{allPaths=**} {
      allow read: if request.auth != null;
      allow write: if false;
    }
```

- [ ] **Step 5: Run rules specs to verify they pass**

Run: `npm run test:rules`
Expected: all preset rule tests PASS; existing rule tests still PASS.

- [ ] **Step 6: Deploy the rules**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
firebase deploy --only firestore:rules,storage:rules
```

Expected: deploy succeeds.

- [ ] **Step 7: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
git add firestore.rules storage.rules functions/src/rules/firestoreRules.spec.ts
git commit -m "feat(presets): public-read rules for presetPersonas + presets storage"
```

---

## Task 7: Seed script — generate the 10 presets

**Files:**
- Create: `src/persona/seedPresets.ts`
- Modify: `src/index.ts` (temporary export)

> This is a one-time ops generator that makes real Replicate + OpenAI calls and costs money. It reuses the existing pipeline helpers. It runs as a temporary admin-gated callable (so the bound secrets are available the same way `onboardCreatePersona` gets them), is invoked once, verified, then removed in Task 8. There is no unit test — verification is by inspecting the resulting collection + Storage.

- [ ] **Step 1: Write the seed module**

```typescript
import {onCall, HttpsError} from "firebase-functions/v2/https";
import {defineSecret} from "firebase-functions/params";
import * as logger from "firebase-functions/logger";
import {getFirestore} from "firebase-admin/firestore";
import OpenAI from "openai";
import {buildReferencePrompt} from "./referencePrompt.js";
import {buildHeadshotPrompt, buildFullBodyPrompt} from "./portraitPrompts.js";
import {
  makeReplicateClient,
  runReplicateImage,
  SensitiveContentError,
} from "./personaImageGen.js";
import {bytesToDataURI} from "./personaReference.js";
import {generateBackstory} from "./generateBackstory.js";
import {generateWardrobe} from "./generateWardrobe.js";
import {savePresetImage} from "./savePresetImage.js";
import {PRESET_CATALOG} from "./presetCatalog.js";
import {PresetSeed, PresetPersonaDoc} from "./presetTypes.js";

const REPLICATE_API_TOKEN = defineSecret("REPLICATE_API_TOKEN");
const OPENAI_API_KEY = defineSecret("OPENAI_API_KEY");

// Hardcode the developer's anonymous uid here before running; only this uid
// may invoke the seeder. Find it in the Firebase Auth console / app logs.
const ADMIN_UID = "REPLACE_WITH_ADMIN_UID";

async function seedOne(
  seed: PresetSeed,
  replicate: ReturnType<typeof makeReplicateClient>,
  openai: OpenAI
): Promise<void> {
  const {presetId, input} = seed;
  logger.info("seedPresets: generating", {presetId});

  // Reference sheet + backstory + wardrobe in parallel (same as onboard).
  const [referenceBytes, backstory, wardrobe] = await Promise.all([
    runReplicateImage(replicate, {
      prompt: buildReferencePrompt(input),
      aspectRatio: "3:2",
      quality: "medium",
      uid: presetId,
    }),
    generateBackstory({input, uid: presetId, openai}),
    generateWardrobe({input, uid: presetId, openai}),
  ]);

  const reference = await savePresetImage({
    presetId,
    kind: "reference",
    bytes: referenceBytes,
  });
  const referenceInputURI = bytesToDataURI(referenceBytes);

  const [headshotBytes, fullBodyBytes] = await Promise.all([
    runReplicateImage(replicate, {
      prompt: buildHeadshotPrompt(input),
      aspectRatio: "1:1",
      quality: "low",
      inputImages: [referenceInputURI],
      uid: presetId,
    }),
    runReplicateImage(replicate, {
      prompt: buildFullBodyPrompt(input),
      aspectRatio: "2:3",
      quality: "low",
      inputImages: [referenceInputURI],
      uid: presetId,
    }),
  ]);

  const [headshot, fullBody] = await Promise.all([
    savePresetImage({presetId, kind: "headshot", bytes: headshotBytes}),
    savePresetImage({presetId, kind: "fullbody", bytes: fullBodyBytes}),
  ]);

  const docData: PresetPersonaDoc = {
    presetId,
    order: seed.order,
    gridTagline: seed.gridTagline,
    displayName: input.displayName,
    relationship: input.relationship,
    age: input.age,
    gender: input.gender,
    personalityTraits: input.personalityTraits,
    interests: input.interests,
    textingStyle: input.textingStyle,
    textingFrequency: input.textingFrequency,
    appearancePrompt: input.appearancePrompt,
    notes: seed.notes,
    backstory,
    wardrobe,
    referenceStoragePath: reference.storagePath,
    referenceURL: reference.url,
    headshotStoragePath: headshot.storagePath,
    headshotURL: headshot.url,
    fullBodyStoragePath: fullBody.storagePath,
    fullBodyURL: fullBody.url,
  };

  await getFirestore().doc(`presetPersonas/${presetId}`).set(docData);
  logger.info("seedPresets: wrote doc", {presetId});
}

/**
 * One-time generator for the preset catalog. Admin-gated. Invoke with
 * `{ only?: string[] }` to (re)generate a subset by presetId, or no args for
 * all 10. Remove this export once the catalog is seeded (Task 8).
 */
export const seedPresets = onCall(
  {
    region: "us-central1",
    secrets: [REPLICATE_API_TOKEN, OPENAI_API_KEY],
    timeoutSeconds: 600,
    memory: "1GiB",
  },
  async (request) => {
    if (request.auth?.uid !== ADMIN_UID) {
      throw new HttpsError("permission-denied", "Admin only.");
    }
    const only = Array.isArray((request.data as {only?: unknown})?.only) ?
      ((request.data as {only: string[]}).only) :
      null;

    const replicate = makeReplicateClient(REPLICATE_API_TOKEN.value());
    const openai = new OpenAI({apiKey: OPENAI_API_KEY.value()});

    const seeds = only ?
      PRESET_CATALOG.filter((s) => only.includes(s.presetId)) :
      PRESET_CATALOG;

    const results: {presetId: string; ok: boolean; error?: string}[] = [];
    // Sequential: keep within memory + Replicate rate limits, and make
    // per-persona failures easy to retry via `only`.
    for (const seed of seeds) {
      try {
        await seedOne(seed, replicate, openai);
        results.push({presetId: seed.presetId, ok: true});
      } catch (err) {
        const msg = err instanceof SensitiveContentError ?
          "sensitive-content" :
          err instanceof Error ? err.message : "unknown";
        logger.error("seedPresets: failed", {presetId: seed.presetId, msg});
        results.push({presetId: seed.presetId, ok: false, error: msg});
      }
    }
    return {results};
  }
);
```

- [ ] **Step 2: Set `ADMIN_UID`**

Replace `REPLACE_WITH_ADMIN_UID` with the developer's anonymous-auth uid (from the Firebase Auth console, or printed in the app's auth logs). Commit-time value is fine since the function is removed in Task 8.

- [ ] **Step 3: Temporarily export + deploy**

In `src/index.ts` add:

```typescript
export {seedPresets} from "./persona/seedPresets.js";
```

Then:

```bash
npm run lint
npm run build
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
firebase deploy --only functions:seedPresets
```

Expected: deploy succeeds (secrets already set: `REPLICATE_API_TOKEN`, `OPENAI_API_KEY`).

- [ ] **Step 4: Run the seeder once**

Invoke `seedPresets` as the admin uid. Easiest path: temporarily call it from the app while signed in as the admin uid, or use the gcloud identity token flow. Run with no args to generate all 10.

Expected return: `{results: [{presetId: "mei-lin", ok: true}, … all 10 ok: true]}`. Re-run with `{only: ["<id>"]}` for any that failed (e.g. `sensitive-content` → tweak that persona's `appearancePrompt` in the catalog, redeploy, re-run that one).

- [ ] **Step 5: Verify the output**

In the Firebase console:
- Firestore: `presetPersonas/` has 10 docs, each with `backstory`, `wardrobe`, three `*URL` fields, `order`, `gridTagline`.
- Storage: `presets/<id>/reference.webp`, `headshot.webp`, `fullbody.webp` for all 10.
- Open a few `headshotURL`s in a browser (unauthenticated) — they load (token URLs are public).

Eyeball each headshot/full-body for quality + identity match; re-seed any weak ones via `{only: [...]}`.

- [ ] **Step 6: Commit the seed module**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
git add functions/src/persona/seedPresets.ts functions/src/index.ts
git commit -m "feat(presets): one-time seedPresets generator (temporary)"
```

---

## Task 8: Retire the seeder

**Files:**
- Modify: `src/index.ts`
- Delete: `src/persona/seedPresets.ts`

- [ ] **Step 1: Remove the export and module**

Remove the `export {seedPresets} …` line from `src/index.ts` and delete `src/persona/seedPresets.ts`:

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
git rm src/persona/seedPresets.ts
```

Then delete the `seedPresets` export line in `src/index.ts`.

- [ ] **Step 2: Build + delete the deployed function**

```bash
npm run lint && npm run build
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
firebase deploy --only functions
```

When prompted that `seedPresets` will be deleted, confirm. (`firebase functions:delete seedPresets` also works.)

Expected: `seedPresets` no longer listed in `firebase functions:list`; `selectPresetPersona` remains.

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my
git add functions/src/index.ts
git commit -m "chore(presets): retire one-time seedPresets generator"
```

---

## Done criteria for Plan 1

- `presetPersonas/` holds 10 verified preset docs; `presets/` Storage holds their 3 images each, publicly readable.
- `selectPresetPersona` copies a chosen preset into `persona/main` (no `job`, no `personasCreated` bump) and seeds `lifeClock`.
- Public-read rules for `presetPersonas` + `presets/` deployed and covered by rules specs.
- `npm test` and `npm run test:rules` green.
- No `seedPresets` function remains deployed.

This unblocks **Plan 2 (Flow A — instant first-run)**, which reads `presetPersonas` for the grid and calls `selectPresetPersona` on selection.
```
