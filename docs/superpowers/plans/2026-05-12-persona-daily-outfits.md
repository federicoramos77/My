# Persona Daily Outfits Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make chat-time photos show realistically varying outfits across days (stable within a day, scene-aware) instead of always recycling the reference sheet's clothes.

**Architecture:** At onboarding, a new `generateWardrobe` LLM call (parallel to the existing backstory call) produces a `wardrobe` blob with a free-form `profile` + 5 fixed `sceneOutfits` (gym/beach/swim/formal/sleep). The wardrobe lives on `users/{uid}/persona/main`. On each `generateChatPhoto` call, the function picks (or reuses, from a daily cache on the usage doc) an "outfit of the day" via a `gpt-5.4-mini` call seeded with the wardrobe profile + persona-local date. A keyword-based scene classifier can override the daily outfit with a scene-appropriate one. The resolved outfit is injected into the photo prompt with an explicit "ignore the clothes in the reference image" instruction.

**Tech Stack:** TypeScript / Firebase Functions v2 (Node 24, NodeNext modules) + `openai` SDK + Node's built-in `node --test` test runner. No iOS changes.

**Spec:** `docs/superpowers/specs/2026-05-12-persona-daily-outfits-design.md`

---

## Working directory and commands

Run all build / test / lint commands from `cloud-functions-my/functions/`.

- Lint: `npm run lint`
- Build: `npm run build` (TypeScript → `lib/`)
- Test: `npm test` (builds then runs `node --test 'lib/**/*.test.js'`)

The TS sources use NodeNext ESM, so internal imports use the `.js` extension even when the source is `.ts` (`import {x} from "./foo.js"`). Match this convention.

---

## Task 1: Add `PersonaWardrobe` type and extend `PersonaDoc`

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/types.ts`

- [ ] **Step 1: Open the file and add the `PersonaWardrobe` interface**

Open `cloud-functions-my/functions/src/persona/types.ts`. Just below the `PersonaBackstory` interface (around line 93), add:

```ts
/**
 * Server-only persona styling info. Generated once at onboarding alongside
 * the backstory; consumed by chat-photo generation to pick coherent outfits.
 *
 * `profile` is free-form prose used as a seed for the daily-outfit LLM call.
 * `sceneOutfits` are fixed, pre-baked outfits for scenes with a dress code
 * (gym/beach/swim/formal/sleep) — the scene classifier in `photoPrompt.ts`
 * decides when to swap them in for the daily outfit.
 *
 * iOS clients never read this field (it's silently dropped by the Codable
 * decoder); it lives on the persona doc purely so the cloud function can
 * read it without a separate doc.
 */
export interface PersonaWardrobe {
  /** 2-4 sentence prose: everyday default, cool-weather layering, going-out. */
  profile: string;
  sceneOutfits: {
    gym: string;
    beach: string;
    swim: string;
    formal: string;
    sleep: string;
  };
}
```

- [ ] **Step 2: Add the optional `wardrobe` field to `PersonaDoc`**

Find the `PersonaDoc` interface (around line 128). Below the `timezone?: string;` field and above `job?: PersonaJob;`, add:

```ts
  /**
   * Per-persona wardrobe used by chat-photo generation. Optional because
   * personas created before this field landed get a lazy backfill the
   * first time `generateChatPhoto` runs for them.
   */
  wardrobe?: PersonaWardrobe;
```

- [ ] **Step 3: Build to make sure the types compile**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
```

Expected: clean build, no TS errors. (Nothing consumes the new types yet, so the addition is non-breaking.)

- [ ] **Step 4: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/types.ts
git commit -m "$(cat <<'EOF'
Add PersonaWardrobe type and optional wardrobe field on PersonaDoc

Foundation for the daily-outfit feature. No consumers yet; the field
will be populated at onboarding (Task 4) and read by generateChatPhoto
(Task 8).

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 2: Build the scene classifier with TDD

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/photoPrompt.ts`
- Modify: `cloud-functions-my/functions/src/chat/photoPrompt.test.ts`

- [ ] **Step 1: Add the failing tests to `photoPrompt.test.ts`**

Append to the bottom of `cloud-functions-my/functions/src/chat/photoPrompt.test.ts`:

```ts
import {classifyScene} from "./photoPrompt.js";

test("classifyScene: swim keywords win over beach", () => {
  assert.equal(classifyScene("at the beach pool with friends"), "swim");
  assert.equal(classifyScene("trying on a new bikini"), "swim");
});

test("classifyScene: beach keywords match plain shore words", () => {
  assert.equal(classifyScene("walking on the beach at sunset"), "beach");
  assert.equal(classifyScene("at the boardwalk eating ice cream"), "beach");
});

test("classifyScene: gym keywords match common workout words", () => {
  assert.equal(classifyScene("post-yoga selfie"), "gym");
  assert.equal(classifyScene("just finished a run"), "gym");
  assert.equal(classifyScene("hiking up the trail"), "gym");
});

test("classifyScene: formal keywords match wedding-ish scenes", () => {
  assert.equal(classifyScene("at my cousin's wedding"), "formal");
  assert.equal(classifyScene("fancy dinner downtown"), "formal");
});

test("classifyScene: sleep requires pj keyword OR in-bed + tired word", () => {
  assert.equal(classifyScene("just woke up in bed"), "sleep");
  assert.equal(classifyScene("morning vibes in bed"), "sleep");
  assert.equal(classifyScene("in my pajamas reading"), "sleep");
  // Bedroom alone doesn't trigger sleep — fall through to null:
  assert.equal(classifyScene("in the bedroom doing makeup"), null);
});

test("classifyScene: word boundaries — substrings don't trigger", () => {
  // "shore" must match the word, not "offshoreline"
  assert.equal(classifyScene("offshore wind farm visible from the deck"), null);
  // "run" must match the word, not "runner-up"
  assert.equal(classifyScene("at a runner-up ceremony"), "formal");
});

test("classifyScene: nothing matches → null", () => {
  assert.equal(classifyScene("having coffee at the corner cafe"), null);
  assert.equal(classifyScene(""), null);
});
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: build error or test failures like `classifyScene is not a function` / `Module '"./photoPrompt.js"' has no exported member 'classifyScene'`.

- [ ] **Step 3: Implement `classifyScene` in `photoPrompt.ts`**

Open `cloud-functions-my/functions/src/chat/photoPrompt.ts`. At the top of the file (after the existing imports), add the `DressCode` type:

```ts
export type DressCode = "gym" | "beach" | "swim" | "formal" | "sleep";
```

Then append (at the end of the file, after `buildChatPhotoScenePrompt`):

```ts
// Order matters: swim before beach so a "pool at the beach" goes to swim.
// All matchers use word boundaries to avoid "shoreline" → beach,
// "runner-up" → gym, etc.
const SCENE_RULES: ReadonlyArray<{code: DressCode; pattern: RegExp}> = [
  {
    code: "swim",
    pattern: /\b(pool|swimming|swimsuit|bikini|trunks)\b/i,
  },
  {
    code: "beach",
    pattern: /\b(beach|ocean|shore|boardwalk)\b/i,
  },
  {
    code: "gym",
    pattern: /\b(gym|workout|lifting|yoga|run|running|jog|jogging|hike|hiking)\b/i,
  },
  {
    code: "formal",
    pattern: /\b(wedding|gala|formal|black tie|ceremony)\b|fancy dinner/i,
  },
];

// Sleep is two-condition. "Pajamas"/"pjs" alone always matches; otherwise the
// scene needs both "in bed" AND one of {morning, just woke, sleep, tired}.
const SLEEP_PJ_PATTERN = /\b(pajamas|pjs)\b/i;
const SLEEP_IN_BED_PATTERN = /\bin bed\b/i;
const SLEEP_DROWSY_PATTERN = /\b(morning|just woke|sleep|tired)\b/i;

/**
 * Returns the dress-code key for the given scene, or `null` if no scene
 * rule matches and the daily outfit should be used.
 *
 * Pure, deterministic, no LLM call.
 */
export function classifyScene(scene: string): DressCode | null {
  for (const {code, pattern} of SCENE_RULES) {
    if (pattern.test(scene)) return code;
  }
  if (SLEEP_PJ_PATTERN.test(scene)) return "sleep";
  if (SLEEP_IN_BED_PATTERN.test(scene) && SLEEP_DROWSY_PATTERN.test(scene)) {
    return "sleep";
  }
  return null;
}
```

- [ ] **Step 4: Run the tests to verify they pass**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all `classifyScene` tests pass; existing `extractPhotoIntent` tests still pass.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/photoPrompt.ts cloud-functions-my/functions/src/chat/photoPrompt.test.ts
git commit -m "$(cat <<'EOF'
Add classifyScene helper for dress-code scene overrides

Word-boundary regex matcher returning gym/beach/swim/formal/sleep or
null. Used in Task 8 to swap in scene-appropriate outfits over the
daily outfit. Sleep is the only multi-condition rule because "bedroom"
alone is ambiguous.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 3: Build the `generateWardrobe` helper with TDD

**Files:**
- Create: `cloud-functions-my/functions/src/persona/generateWardrobe.ts`
- Create: `cloud-functions-my/functions/src/persona/generateWardrobe.test.ts`

- [ ] **Step 1: Add the failing tests**

Create `cloud-functions-my/functions/src/persona/generateWardrobe.test.ts`:

```ts
import {test} from "node:test";
import assert from "node:assert/strict";
import {coerceWardrobe} from "./generateWardrobe.js";

test("coerceWardrobe: valid input returns the object", () => {
  const input = {
    profile: "Casual streetwear: oversized graphic tees, baggy light-wash jeans, white sneakers. Cooler days she layers a thrifted denim jacket. Evening out: a slip dress or vintage blazer.",
    sceneOutfits: {
      gym: "matching athletic set in muted olive, white running shoes",
      beach: "high-waisted bikini and an oversized linen shirt over it",
      swim: "one-piece swimsuit in deep red, hair up",
      formal: "black slip dress with strappy heels and gold hoops",
      sleep: "oversized band tee and cotton shorts",
    },
  };
  const out = coerceWardrobe(input);
  assert.notEqual(out, null);
  assert.equal(out?.profile, input.profile);
  assert.equal(out?.sceneOutfits.gym, input.sceneOutfits.gym);
});

test("coerceWardrobe: missing profile returns null", () => {
  const input = {
    sceneOutfits: {
      gym: "x", beach: "x", swim: "x", formal: "x", sleep: "x",
    },
  };
  assert.equal(coerceWardrobe(input), null);
});

test("coerceWardrobe: missing one sceneOutfits key returns null", () => {
  const input = {
    profile: "a profile sentence long enough to pass minLength rules.",
    sceneOutfits: {
      gym: "x", beach: "x", swim: "x", formal: "x",
      // sleep is missing
    },
  };
  assert.equal(coerceWardrobe(input), null);
});

test("coerceWardrobe: non-string values return null", () => {
  const input = {
    profile: 42,
    sceneOutfits: {gym: "x", beach: "x", swim: "x", formal: "x", sleep: "x"},
  };
  assert.equal(coerceWardrobe(input), null);
});

test("coerceWardrobe: trims whitespace from strings", () => {
  const input = {
    profile: "  Casual streetwear with a hint of thrift-store flair, very specific.  ",
    sceneOutfits: {
      gym: "  athletic set  ",
      beach: "bikini",
      swim: "swimsuit",
      formal: "dress",
      sleep: "pj set",
    },
  };
  const out = coerceWardrobe(input);
  assert.equal(out?.profile, "Casual streetwear with a hint of thrift-store flair, very specific.");
  assert.equal(out?.sceneOutfits.gym, "athletic set");
});
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: build error (`Cannot find module './generateWardrobe.js'`).

- [ ] **Step 3: Implement `generateWardrobe.ts`**

Create `cloud-functions-my/functions/src/persona/generateWardrobe.ts`:

```ts
import * as logger from "firebase-functions/logger";
import {HttpsError} from "firebase-functions/v2/https";
import OpenAI from "openai";
import {PersonaInput, PersonaWardrobe} from "./types.js";

const WARDROBE_MODEL = "gpt-5.4-mini";

const GENDER_NOUN: Record<string, string> = {
  woman: "woman",
  man: "man",
  nonbinary: "non-binary person",
};

/**
 * One LLM call that produces a coherent wardrobe for a persona. Runs in
 * parallel with `generateBackstory` at onboarding under the same wall
 * clock as the reference-image generation. Also called standalone during
 * the legacy-user backfill path in `generateChatPhoto`.
 *
 * Failure mode: throws. New onboardings abort rather than persist a
 * persona doc missing wardrobe. The backfill path catches and degrades.
 */
export async function generateWardrobe(args: {
  input: PersonaInput;
  uid: string;
  openai: OpenAI;
}): Promise<PersonaWardrobe> {
  const {input, uid, openai} = args;
  const noun = GENDER_NOUN[input.gender] ?? "person";
  const traits = input.personalityTraits.join(", ") || "(unspecified)";
  const interests = input.interests.join(", ") || "(unspecified)";

  const prompt = [
    `Generate a coherent personal wardrobe for ${input.displayName}, a ${input.age}-year-old ${noun}.`,
    `Personality: ${traits}.`,
    `Interests: ${interests}.`,
    `Physical appearance description (for gender-presentation hint): ${input.appearancePrompt}.`,
    "",
    "Hard constraints:",
    "- No brand names ever (no Nike, Patagonia, Lululemon, etc).",
    "- Avoid one-note stereotype outfits (\"all black because she's an artist\",",
    "  \"yoga pants and Starbucks because she's a mom\"). Specific, varied,",
    "  lived-in.",
    "- Match the gender-presentation implied by personality + appearance.",
    "- Profile is prose, 2-4 sentences. Cover everyday default, cool-weather",
    "  layering, and a going-out alternative.",
    "- Each sceneOutfit is one sentence, present-tense, concrete garments.",
    "  Coherent with the overall profile (a punk-leaning persona's formal",
    "  outfit is not a tuxedo; a corporate persona's gym outfit is not raver",
    "  pants).",
    "",
    "Format constraints:",
    "- Use straight ASCII apostrophes and quotes (' and \"), never curly.",
    "- Never use em-dashes (—) or en-dashes (–). Use commas, periods,",
    "  or split sentences.",
  ].join("\n");

  let result;
  try {
    result = await openai.responses.create({
      model: WARDROBE_MODEL,
      input: [
        {role: "system", content: "You are a precise JSON-only wardrobe stylist."},
        {role: "user", content: prompt},
      ],
      stream: false,
      user: uid,
      text: {
        format: {
          type: "json_schema",
          name: "persona_wardrobe",
          schema: {
            type: "object",
            additionalProperties: false,
            required: ["profile", "sceneOutfits"],
            properties: {
              profile: {type: "string", minLength: 80, maxLength: 500},
              sceneOutfits: {
                type: "object",
                additionalProperties: false,
                required: ["gym", "beach", "swim", "formal", "sleep"],
                properties: {
                  gym: {type: "string", minLength: 20, maxLength: 200},
                  beach: {type: "string", minLength: 20, maxLength: 200},
                  swim: {type: "string", minLength: 20, maxLength: 200},
                  formal: {type: "string", minLength: 20, maxLength: 200},
                  sleep: {type: "string", minLength: 20, maxLength: 200},
                },
              },
            },
          },
          strict: true,
        },
      },
    });
  } catch (err) {
    logger.error("generateWardrobe: OpenAI call failed", {uid, err: String(err)});
    throw new HttpsError("internal", "Could not generate persona wardrobe.");
  }

  const raw = result.output_text;
  if (!raw) {
    logger.error("generateWardrobe: empty output", {uid});
    throw new HttpsError("internal", "Persona wardrobe generation returned no text.");
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch (err) {
    logger.error("generateWardrobe: bad JSON", {uid, raw: raw.slice(0, 300), err: String(err)});
    throw new HttpsError("internal", "Persona wardrobe generation returned invalid JSON.");
  }

  const wardrobe = coerceWardrobe(parsed);
  if (!wardrobe) {
    logger.error("generateWardrobe: coercion failed", {uid, raw: raw.slice(0, 300)});
    throw new HttpsError("internal", "Persona wardrobe generation produced an unusable result.");
  }
  return wardrobe;
}

/**
 * Validates the parsed wardrobe JSON. Returns a trimmed `PersonaWardrobe`
 * or `null` on any structural issue. Pure / synchronous so tests don't
 * need a stubbed OpenAI client.
 */
export function coerceWardrobe(parsed: unknown): PersonaWardrobe | null {
  if (parsed === null || typeof parsed !== "object") return null;
  const o = parsed as Record<string, unknown>;
  const profile = typeof o.profile === "string" ? o.profile.trim() : "";
  if (!profile) return null;

  const so = o.sceneOutfits;
  if (so === null || typeof so !== "object") return null;
  const s = so as Record<string, unknown>;
  const keys: (keyof PersonaWardrobe["sceneOutfits"])[] = [
    "gym", "beach", "swim", "formal", "sleep",
  ];
  const sceneOutfits = {} as PersonaWardrobe["sceneOutfits"];
  for (const k of keys) {
    const v = s[k];
    if (typeof v !== "string" || !v.trim()) return null;
    sceneOutfits[k] = v.trim();
  }
  return {profile, sceneOutfits};
}
```

- [ ] **Step 4: Run the tests to verify they pass**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all `coerceWardrobe` tests pass. Existing tests still pass.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/generateWardrobe.ts cloud-functions-my/functions/src/persona/generateWardrobe.test.ts
git commit -m "$(cat <<'EOF'
Add generateWardrobe + coerceWardrobe helpers

One LLM call that produces a coherent wardrobe (profile + 5 scene
outfits). Used by onboarding (next task) and the legacy-user backfill
path in generateChatPhoto.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 4: Wire wardrobe into `onboardCreatePersona`

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/onboardCreatePersona.ts`

- [ ] **Step 1: Import `generateWardrobe`**

Open `cloud-functions-my/functions/src/persona/onboardCreatePersona.ts`. Near the existing `import {generateBackstory} from "./generateBackstory.js";` (line 19), add:

```ts
import {generateWardrobe} from "./generateWardrobe.js";
```

- [ ] **Step 2: Add `generateWardrobe` to the parallel `Promise.all`**

Find the existing parallel block (around line 266):

```ts
const [referenceBytes, backstory] = await Promise.all([
  generateReferenceWithSanitizeRetry({replicate, openai, input, uid}),
  generateBackstory({input, uid, openai}),
]);
```

Replace it with:

```ts
const [referenceBytes, backstory, wardrobe] = await Promise.all([
  generateReferenceWithSanitizeRetry({replicate, openai, input, uid}),
  generateBackstory({input, uid, openai}),
  generateWardrobe({input, uid, openai}),
]);
```

Also update the log line just above it from `"generating reference + backstory"` to `"generating reference + backstory + wardrobe"`.

- [ ] **Step 3: Persist `wardrobe` on the persona doc**

Find the `docRef.update({...})` call (around line 324). Add `wardrobe` to the update payload, next to `backstory`:

```ts
docRef.update({
  backstory,
  wardrobe,
  timezone: personaTimezone,
  // ...rest unchanged
}),
```

- [ ] **Step 4: Build and verify**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
```

Expected: clean build, no TS errors. (`PersonaDoc.wardrobe` is now populated.)

- [ ] **Step 5: Run all tests to confirm nothing regressed**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all existing tests pass; the wardrobe coercion tests pass.

- [ ] **Step 6: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/persona/onboardCreatePersona.ts
git commit -m "$(cat <<'EOF'
Generate and persist wardrobe at onboarding

Runs in parallel with backstory + reference image so wall-clock cost is
unchanged. New persona docs now ship with wardrobe populated; legacy
docs will be backfilled lazily in Task 8.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 5: Build `pickDailyOutfit` helper with TDD

**Files:**
- Create: `cloud-functions-my/functions/src/chat/dailyOutfit.ts`
- Create: `cloud-functions-my/functions/src/chat/dailyOutfit.test.ts`

- [ ] **Step 1: Add the failing tests**

Create `cloud-functions-my/functions/src/chat/dailyOutfit.test.ts`:

```ts
import {test} from "node:test";
import assert from "node:assert/strict";
import {fallbackOutfitFromProfile} from "./dailyOutfit.js";

test("fallbackOutfitFromProfile: returns first sentence trimmed", () => {
  const profile = "Casual streetwear: oversized tees and baggy jeans. Cooler days: a thrifted flannel.";
  assert.equal(
    fallbackOutfitFromProfile(profile),
    "Casual streetwear: oversized tees and baggy jeans"
  );
});

test("fallbackOutfitFromProfile: handles profile with no punctuation by clamping to 200 chars", () => {
  const profile = "x".repeat(400);
  const out = fallbackOutfitFromProfile(profile);
  assert.equal(out.length, 200);
});

test("fallbackOutfitFromProfile: handles empty profile", () => {
  assert.equal(fallbackOutfitFromProfile(""), "");
});

test("fallbackOutfitFromProfile: respects question marks and exclamations", () => {
  const profile = "Always wearing something colorful! Maybe a yellow trench, maybe a green skirt.";
  assert.equal(fallbackOutfitFromProfile(profile), "Always wearing something colorful");
});
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: build error (`Cannot find module './dailyOutfit.js'`).

- [ ] **Step 3: Implement `dailyOutfit.ts`**

Create `cloud-functions-my/functions/src/chat/dailyOutfit.ts`:

```ts
import * as logger from "firebase-functions/logger";
import OpenAI from "openai";
import {PersonaWardrobe} from "../persona/types.js";

const OUTFIT_MODEL = "gpt-5.4-mini";
const MAX_OUTFIT_LEN = 200;

/**
 * Asks gpt-5.4-mini to pick today's outfit for a persona, seeded with
 * their wardrobe profile + the persona-local date. Caller is responsible
 * for caching the result on the usage doc.
 *
 * NEVER throws. On any failure, returns the first sentence of the
 * wardrobe profile (clamped to 200 chars) so the chat photo still ships
 * — just with less daily variety.
 */
export async function pickDailyOutfit(args: {
  openai: OpenAI;
  wardrobe: PersonaWardrobe;
  personaToday: string;        // "YYYY-MM-DD"
  uid: string;
}): Promise<string> {
  const {openai, wardrobe, personaToday, uid} = args;
  const date = new Date(personaToday + "T12:00:00Z"); // noon-UTC anchor; only used for weekday
  const weekday = date.toLocaleDateString("en-US", {weekday: "long", timeZone: "UTC"});

  const prompt = [
    `Today is ${weekday}, ${personaToday}.`,
    "Here is the persona's wardrobe profile:",
    wardrobe.profile,
    "",
    "Pick one specific outfit they're wearing today. One sentence. Present",
    "tense. Concrete garments (top + bottom + shoes, plus one accessory or",
    "layer if it fits). Coherent with the wardrobe profile. No brand names.",
  ].join("\n");

  try {
    const result = await openai.responses.create({
      model: OUTFIT_MODEL,
      input: [
        {role: "system", content: "You pick a single coherent outfit for a fictional character. JSON only."},
        {role: "user", content: prompt},
      ],
      stream: false,
      user: uid,
      text: {
        format: {
          type: "json_schema",
          name: "daily_outfit",
          schema: {
            type: "object",
            additionalProperties: false,
            required: ["outfit"],
            properties: {
              outfit: {type: "string", minLength: 20, maxLength: MAX_OUTFIT_LEN},
            },
          },
          strict: true,
        },
      },
    });
    const raw = result.output_text;
    if (!raw) {
      logger.warn("pickDailyOutfit: empty output, using fallback", {uid, personaToday});
      return fallbackOutfitFromProfile(wardrobe.profile);
    }
    const parsed = JSON.parse(raw) as {outfit?: unknown};
    if (typeof parsed.outfit !== "string" || !parsed.outfit.trim()) {
      logger.warn("pickDailyOutfit: bad JSON shape, using fallback", {uid, personaToday});
      return fallbackOutfitFromProfile(wardrobe.profile);
    }
    const outfit = parsed.outfit.trim().slice(0, MAX_OUTFIT_LEN);
    logger.info("pickDailyOutfit: generated", {uid, personaToday, outfitLen: outfit.length});
    return outfit;
  } catch (err) {
    logger.warn("pickDailyOutfit: LLM call failed, using fallback", {uid, personaToday, err: String(err)});
    return fallbackOutfitFromProfile(wardrobe.profile);
  }
}

/**
 * Degraded fallback: first sentence of the profile, trimmed and clamped to
 * 200 chars. Exported for unit testing.
 */
export function fallbackOutfitFromProfile(profile: string): string {
  const firstSentence = profile.split(/[.!?]/)[0].trim();
  return firstSentence.slice(0, MAX_OUTFIT_LEN);
}
```

- [ ] **Step 4: Run the tests to verify they pass**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all `fallbackOutfitFromProfile` tests pass; existing tests still pass.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/dailyOutfit.ts cloud-functions-my/functions/src/chat/dailyOutfit.test.ts
git commit -m "$(cat <<'EOF'
Add pickDailyOutfit helper + fallback

gpt-5.4-mini call that picks one outfit for the day given a wardrobe
profile and the persona-local date. Never throws — degrades to the
first sentence of the profile on any LLM failure so the chat photo
still ships.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 6: Add `isoTodayInZone` helper with TDD

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/usage.ts`
- Create: `cloud-functions-my/functions/src/chat/usage.test.ts`

- [ ] **Step 1: Add the failing tests**

Create `cloud-functions-my/functions/src/chat/usage.test.ts`:

```ts
import {test} from "node:test";
import assert from "node:assert/strict";
import {isoTodayInZone} from "./usage.js";

test("isoTodayInZone: returns a YYYY-MM-DD string", () => {
  const out = isoTodayInZone("UTC");
  assert.match(out, /^\d{4}-\d{2}-\d{2}$/);
});

test("isoTodayInZone: same calendar day in two close zones", () => {
  // At any instant, Europe/Madrid and Africa/Casablanca are within an hour;
  // most of the time they share a date. Just assert the format.
  const madrid = isoTodayInZone("Europe/Madrid");
  const casa = isoTodayInZone("Africa/Casablanca");
  assert.match(madrid, /^\d{4}-\d{2}-\d{2}$/);
  assert.match(casa, /^\d{4}-\d{2}-\d{2}$/);
});

test("isoTodayInZone: invalid zone falls back to UTC without throwing", () => {
  const out = isoTodayInZone("Not/A_Real_Zone");
  assert.match(out, /^\d{4}-\d{2}-\d{2}$/);
});

test("isoTodayInZone: fixed-instant cross-zone difference", () => {
  // Inject a known instant: 2026-05-12T23:00:00Z (11pm UTC).
  // In Europe/Madrid (UTC+2 in May), local time is 01:00 next day → 2026-05-13.
  // In UTC, it's still 2026-05-12.
  const instant = new Date("2026-05-12T23:00:00Z");
  assert.equal(isoTodayInZone("UTC", instant), "2026-05-12");
  assert.equal(isoTodayInZone("Europe/Madrid", instant), "2026-05-13");
});
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: build error (`Module '"./usage.js"' has no exported member 'isoTodayInZone'`).

- [ ] **Step 3: Extend `usage.ts`**

Open `cloud-functions-my/functions/src/chat/usage.ts`. Append to the bottom:

```ts
/**
 * Formats `instant` (default: now) as `YYYY-MM-DD` in the given IANA
 * timezone. Falls back to UTC if the zone is unknown or invalid.
 *
 * Used to key the daily-outfit cache on the persona's local date, so two
 * photo requests on the same persona-local date reuse the same outfit
 * even if they cross UTC midnight.
 */
export function isoTodayInZone(zone: string, instant: Date = new Date()): string {
  let parts: Intl.DateTimeFormatPart[];
  try {
    parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: zone,
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).formatToParts(instant);
  } catch {
    parts = new Intl.DateTimeFormat("en-CA", {
      timeZone: "UTC",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
    }).formatToParts(instant);
  }
  const y = parts.find((p) => p.type === "year")?.value ?? "1970";
  const m = parts.find((p) => p.type === "month")?.value ?? "01";
  const d = parts.find((p) => p.type === "day")?.value ?? "01";
  return `${y}-${m}-${d}`;
}

/**
 * Shape of the cached daily outfit stored on `users/{uid}/usage/main`.
 * Read + (re)written by `generateChatPhoto`.
 */
export interface DailyOutfitCache {
  date: string;        // YYYY-MM-DD in persona's local timezone
  description: string; // one sentence, ≤200 chars
}
```

- [ ] **Step 4: Run the tests to verify they pass**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all `isoTodayInZone` tests pass; existing tests still pass.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/usage.ts cloud-functions-my/functions/src/chat/usage.test.ts
git commit -m "$(cat <<'EOF'
Add isoTodayInZone + DailyOutfitCache type

Persona-local "today" computation is what keys the daily outfit cache
— without it the rollover would be at UTC midnight regardless of where
the persona "lives". Invalid zones fall back to UTC instead of
throwing so a misconfigured persona doc still produces a date.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 7: Rewrite `buildChatPhotoPrompt` to accept `outfit`

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/photoPrompt.ts`
- Modify: `cloud-functions-my/functions/src/chat/photoPrompt.test.ts`

- [ ] **Step 1: Add the failing tests**

Append to the bottom of `cloud-functions-my/functions/src/chat/photoPrompt.test.ts`:

```ts
import {buildChatPhotoPrompt} from "./photoPrompt.js";

test("buildChatPhotoPrompt: includes the outfit section", () => {
  const prompt = buildChatPhotoPrompt(
    {gender: "woman", age: 27} as any,
    "in the kitchen making coffee",
    "oversized white tee, light-wash baggy jeans, white sneakers"
  );
  assert.ok(prompt.includes("Outfit (today): oversized white tee"));
  assert.ok(prompt.includes("Ignore the clothes in the reference image"));
});

test("buildChatPhotoPrompt: drops the old 'lived-in clothes' phrase", () => {
  const prompt = buildChatPhotoPrompt(
    {gender: "man", age: 30} as any,
    "at the cafe",
    "navy henley, dark jeans, brown loafers"
  );
  assert.equal(prompt.includes("lived-in clothes"), false);
});

test("buildChatPhotoPrompt: includes scene and identity instructions", () => {
  const prompt = buildChatPhotoPrompt(
    {gender: "nonbinary", age: 24} as any,
    "on the rooftop at sunset",
    "linen jumpsuit and white slip-ons"
  );
  assert.ok(prompt.includes("on the rooftop at sunset"));
  assert.ok(prompt.includes("face, hair, skin tone"));
});
```

- [ ] **Step 2: Run the tests to verify they fail**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: TypeScript error — `buildChatPhotoPrompt` takes 2 args, not 3.

- [ ] **Step 3: Update the `buildChatPhotoPrompt` signature and body**

Open `cloud-functions-my/functions/src/chat/photoPrompt.ts`. Replace the entire `buildChatPhotoPrompt` function (lines ~13-54) with:

```ts
// Builds the Replicate prompt for a chat-time photo. Identity (face, hair,
// skin tone, age) is locked by the reference image fed in as `inputImages`,
// so this prompt focuses on framing, scene, the specific outfit for the day,
// and a casual phone-camera look. The outfit is sourced from the persona's
// wardrobe (daily pick, or scene override) — see `generateChatPhoto` and
// `dailyOutfit.ts`.
export function buildChatPhotoPrompt(
  persona: PersonaContext,
  scene: string,
  outfit: string
): string {
  const subject = persona.age ?
    `${persona.age} year old ${GENDER_SUBJECT[persona.gender] ?? "person"}` :
    GENDER_SUBJECT[persona.gender] ?? "person";
  return [
    `A casual phone snapshot of a ${subject} — the same exact person as in ` +
      "the reference image — taken just now and texted to a friend. Vibe: " +
      "BeReal, iMessage between friends, photo dump. Not Instagram, not " +
      "magazine, not fashion shoot.",
    "",
    `Scene: ${scene}.`,
    "",
    `Outfit (today): ${outfit}.`,
    "",
    "The reference image is the SOLE source of truth for face, hair, skin " +
      "tone, freckles, eye color, age, and build. It is NOT the source of " +
      "truth for clothing. Ignore the clothes in the reference image; the " +
      "persona is wearing the Outfit described above, not what they wear " +
      "in the reference.",
    "",
    "Pick ONE framing that fits the scene best:",
    "- selfie: front camera, face and upper body close to the lens, mild " +
      "wide-angle distortion, the arm holding the phone may peek into frame.",
    "- mirror selfie: subject visible in a mirror with the phone held in " +
      "front of them — the phone IS the camera taking this picture.",
    "- candid: subject doing the activity, captured a moment ago by a " +
      "friend they're with. No phone in frame.",
    "If a phone is visible at all, it must be the camera taking the photo — " +
      "never the subject scrolling a separate phone.",
    "",
    "Phone-camera look: wide-ish lens (24-28mm), auto-exposure, slightly " +
      "tilted and off-center, visible skin texture, natural hair flyaways. " +
      "One dominant ambient light source (window, lamp, restaurant pendant, " +
      "screen glow) — never studio, never ring light. Mild exposure " +
      "imperfections are realistic.",
    "",
    "If the result could enter a photography contest, you've failed. Aim " +
      "for forgettable — the kind of photo a user swipes past in iMessage.",
    "",
    "Forbidden: watermarks, text overlays, logos, model pose, beauty-filter " +
      "smoothing, tripod, selfie stick, HDR over-processing, AI-typical " +
      "'overcooked' look.",
  ].join("\n");
}
```

Note: this replaces the previous block; the old "Identity matches the reference exactly..." paragraph is gone (its content is folded into the new "SOLE source of truth" paragraph that also says ignore clothes). The "lived-in clothes" phrase is gone from the phone-camera-look bullet.

- [ ] **Step 3.5: Add a temporary literal outfit at the call site so the build stays green**

Open `cloud-functions-my/functions/src/chat/generateChatPhoto.ts`. Find the two existing `buildChatPhotoPrompt(persona, scene)` calls inside `generateChatPhotoWithSanitizeRetry` (one in the `try`, one in the `catch`). Change them to:

```ts
buildChatPhotoPrompt(persona, scene, "casual everyday clothes")
// and in the catch path:
buildChatPhotoPrompt(persona, sanitizedScene, "casual everyday clothes")
```

This is a placeholder; Task 8 replaces it with the resolved daily/scene outfit.

- [ ] **Step 4: Run build + tests to verify everything passes**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
npm test
```

Expected: clean build (the placeholder keeps the call site compiling); new `buildChatPhotoPrompt` tests pass; all existing tests still pass.

- [ ] **Step 5: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/photoPrompt.ts cloud-functions-my/functions/src/chat/photoPrompt.test.ts cloud-functions-my/functions/src/chat/generateChatPhoto.ts
git commit -m "$(cat <<'EOF'
Inject outfit into chat photo prompt + override reference clothing

Adds an Outfit (today) block and an explicit instruction that the
reference image is for face/hair/skin/build only, not clothing.
Removes the now-contradictory "lived-in clothes" phrase from the
phone-camera-look bullet. Call site in generateChatPhoto receives a
placeholder outfit string which Task 8 replaces with the resolved
daily/scene outfit.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

(Note: the call site in `generateChatPhoto.ts` is updated in Step 3.5 below so this commit stays bisect-clean — build does not break.)

---

## Task 8: Wire daily-outfit + scene override + backfill into `generateChatPhoto`

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/generateChatPhoto.ts`

This is the integration task. It loads the wardrobe (with lazy backfill for legacy users), computes persona-local today, fetches or generates the daily outfit, applies a scene override if applicable, passes the resolved outfit to the prompt, and writes the cache back at the end alongside existing usage fields.

- [ ] **Step 1: Add and extend imports**

Open `cloud-functions-my/functions/src/chat/generateChatPhoto.ts`.

Extend the existing `import {buildChatPhotoPrompt, buildChatPhotoScenePrompt} from "./photoPrompt.js";` to also import `classifyScene`:

```ts
import {buildChatPhotoPrompt, buildChatPhotoScenePrompt, classifyScene} from "./photoPrompt.js";
```

Extend the existing `import {DAILY_IMAGE_CAP, isoToday} from "./usage.js";` to also import `DailyOutfitCache` and `isoTodayInZone`:

```ts
import {DAILY_IMAGE_CAP, DailyOutfitCache, isoToday, isoTodayInZone} from "./usage.js";
```

Add two new imports:

```ts
import {pickDailyOutfit} from "./dailyOutfit.js";
import {generateWardrobe} from "../persona/generateWardrobe.js";
```

Extend the existing `import {Gender, GENDERS, PersonaDoc} from "../persona/types.js";` to also import `PersonaWardrobe`:

```ts
import {Gender, GENDERS, PersonaDoc, PersonaWardrobe} from "../persona/types.js";
```

- [ ] **Step 2: Extend the `usageData` typing for `dailyOutfit`**

Find the existing typed read (around line 162):

```ts
const usageData = (usageSnap.data() ?? {}) as {
  dailyImages?: Record<string, number>;
  recentImageIntents?: string[];
};
```

Change it to:

```ts
const usageData = (usageSnap.data() ?? {}) as {
  dailyImages?: Record<string, number>;
  recentImageIntents?: string[];
  dailyOutfit?: DailyOutfitCache;
};
```

- [ ] **Step 3: Add a helper for backfilling missing wardrobe**

Above the `generateChatPhoto` export (around line 100), add:

```ts
/**
 * Pulls the wardrobe off the persona doc. If it's missing (legacy
 * persona created before this field existed), generates one inline and
 * writes it back. On any backfill failure, returns `null` and the
 * caller skips the outfit override (degrading to today's default
 * photo behavior).
 */
async function loadOrBackfillWardrobe(args: {
  uid: string;
  personaDoc: PersonaDoc;
  openai: OpenAI;
}): Promise<PersonaWardrobe | null> {
  const {uid, personaDoc, openai} = args;
  if (personaDoc.wardrobe) return personaDoc.wardrobe;

  try {
    const wardrobe = await generateWardrobe({
      input: {
        displayName: personaDoc.displayName,
        relationship: personaDoc.relationship,
        age: personaDoc.age,
        gender: personaDoc.gender,
        personalityTraits: personaDoc.personalityTraits,
        interests: personaDoc.interests,
        textingStyle: personaDoc.textingStyle,
        textingFrequency: personaDoc.textingFrequency,
        appearancePrompt: personaDoc.appearancePrompt,
        userTimezone: personaDoc.timezone ?? "UTC",
      },
      uid,
      openai,
    });
    await getFirestore()
      .doc(`users/${uid}/persona/main`)
      .set({wardrobe}, {merge: true});
    logger.info("wardrobeBackfill: complete", {uid});
    return wardrobe;
  } catch (err) {
    logger.warn("wardrobeBackfill: failed", {uid, err: String(err)});
    return null;
  }
}
```

This requires `PersonaDoc` to already be imported — it is (line 12 of the existing file).

- [ ] **Step 4: Resolve the outfit in the selfie branch**

The current selfie path (around line 187-205) reads the persona doc, downloads the reference image, and calls `generateChatPhotoWithSanitizeRetry`. Replace that block with:

```ts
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

  // Resolve today's outfit. Order:
  // 1. If scene matches a dress-code rule (gym/beach/swim/formal/sleep),
  //    use the corresponding sceneOutfit. Daily cache is NOT updated.
  // 2. Else, reuse cached dailyOutfit if its date == persona-today.
  // 3. Else, call pickDailyOutfit and stage it to be cached at write-back.
  // On wardrobe backfill failure we skip override entirely (degraded mode).
  const wardrobe = await loadOrBackfillWardrobe({uid, personaDoc, openai});
  const personaToday = isoTodayInZone(personaDoc.timezone ?? "UTC");
  const sceneCode = classifyScene(scene);
  let resolvedOutfit = "casual everyday clothes"; // degraded fallback
  let nextDailyCache: DailyOutfitCache | undefined = undefined;
  if (wardrobe) {
    if (sceneCode) {
      resolvedOutfit = wardrobe.sceneOutfits[sceneCode];
    } else if (usageData.dailyOutfit?.date === personaToday) {
      resolvedOutfit = usageData.dailyOutfit.description;
      logger.info("dailyOutfit: cache hit", {uid, personaToday});
    } else {
      resolvedOutfit = await pickDailyOutfit({
        openai, wardrobe, personaToday, uid,
      });
      nextDailyCache = {date: personaToday, description: resolvedOutfit};
    }
  }

  bytes = await generateChatPhotoWithSanitizeRetry({
    replicate,
    openai,
    persona,
    scene,
    outfit: resolvedOutfit,
    referenceURI,
    uid,
  });

  // Stash for the post-success usage doc write below.
  if (nextDailyCache) {
    pendingDailyOutfit = nextDailyCache;
  }
}
```

A new closure-scoped variable (`pendingDailyOutfit`) is referenced. Declare it just above this `if (framing === "selfie")` block, alongside the existing `let bytes: Buffer;` declaration:

```ts
let pendingDailyOutfit: DailyOutfitCache | undefined = undefined;
```

- [ ] **Step 5: Pass `outfit` through `generateChatPhotoWithSanitizeRetry`**

Find the existing signature of `generateChatPhotoWithSanitizeRetry` (around line 66) and add `outfit: string` to the args:

```ts
async function generateChatPhotoWithSanitizeRetry(args: {
  replicate: Replicate;
  openai: OpenAI;
  persona: PersonaContext;
  scene: string;
  outfit: string;
  referenceURI: string;
  uid: string;
}): Promise<Buffer> {
  const {replicate, openai, persona, scene, outfit, referenceURI, uid} = args;
  // ...
}
```

Inside the function, both `buildChatPhotoPrompt` calls (originally `buildChatPhotoPrompt(persona, scene)` / `buildChatPhotoPrompt(persona, sanitizedScene)` — or the Task-7 placeholder versions with `"casual everyday clothes"`) become:

```ts
buildChatPhotoPrompt(persona, scene, outfit)
// and
buildChatPhotoPrompt(persona, sanitizedScene, outfit)
```

- [ ] **Step 6: Write `dailyOutfit` back to the usage doc on success**

Find the post-success `usageRef.set({...})` call (around line 219). Change it to merge in the cache if we generated a new one this call:

```ts
const usagePayload: Record<string, unknown> = {
  dailyImages: {[today]: FieldValue.increment(1)},
  recentImageIntents: newRing,
};
if (pendingDailyOutfit) {
  usagePayload.dailyOutfit = pendingDailyOutfit;
}
await Promise.all([
  usageRef.set(usagePayload, {merge: true}),
  getFirestore().doc(`users/${uid}`).set({
    lastInteractionAt: FieldValue.serverTimestamp(),
  }, {merge: true}),
]);
```

- [ ] **Step 7: Build and lint**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run build
npm run lint
```

Expected: clean build, no lint errors.

- [ ] **Step 8: Run all tests**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all tests pass. (No new unit tests for the integration glue — it's exercised manually below.)

- [ ] **Step 9: Manual verification on the emulator**

Start the functions emulator and exercise the path. From `cloud-functions-my/functions`:

```bash
npm run serve
```

In another terminal, run the iOS app against the emulator (the default `DebugFlags.useFirebaseEmulators` is `true` in DEBUG). Confirm in the emulator logs:

- First chat photo of the day logs `dailyOutfit: generated`.
- Second chat photo within ~30 seconds logs `dailyOutfit: cache hit` and the photo's outfit matches the first.
- Sending the persona a scene that classifies (e.g. "send me a pic of you at the gym") produces a photo where the outfit visibly differs from previous photos.
- Manually editing `users/{uid}/usage/main.dailyOutfit.date` in Firestore (via the emulator UI at `http://localhost:4000`) to a stale date triggers a fresh `dailyOutfit: generated` log on the next photo.
- For a legacy persona doc with `wardrobe` removed in Firestore: first chat photo logs `wardrobeBackfill: complete`, persists wardrobe to the doc, then proceeds normally.

The Replicate calls are real (no emulator for Replicate), so each manual verification consumes real image-gen credits. Plan for ~5-6 photo calls minimum.

- [ ] **Step 10: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git add cloud-functions-my/functions/src/chat/generateChatPhoto.ts
git commit -m "$(cat <<'EOF'
Resolve daily outfit + scene override in generateChatPhoto

Loads (or backfills) the persona's wardrobe, computes persona-local
today, uses the cached daily outfit if the date matches or generates
a fresh one otherwise. Scene classifier swaps in a dress-code outfit
without touching the cache. Resolved outfit is fed to
buildChatPhotoPrompt; new daily outfit is persisted on the usage doc
in the same batched merge as dailyImages and recentImageIntents.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 9: Final verification

**Files:** none (verification only).

- [ ] **Step 1: Run the full test suite**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm test
```

Expected: all tests pass — `extractPhotoIntent` (existing), `classifyScene` (Task 2), `coerceWardrobe` (Task 3), `fallbackOutfitFromProfile` (Task 5), `isoTodayInZone` (Task 6), `buildChatPhotoPrompt` (Task 7).

- [ ] **Step 2: Run lint**

```bash
cd /Users/federico/Projects/SwiftProjects/My/cloud-functions-my/functions
npm run lint
```

Expected: zero errors, zero warnings on touched files.

- [ ] **Step 3: Run the iOS build to confirm no iOS-side break**

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: clean build. Wardrobe is server-only; the iOS Codable decoder silently drops the new field, so this is a sanity check.

- [ ] **Step 4: Sanity-check git log**

```bash
cd /Users/federico/Projects/SwiftProjects/My
git log --oneline -10
```

Expected: 8 new commits on top of the spec-amend commit, one per task (Tasks 1-8). No backups, no temp files.

- [ ] **Step 5: Final commit (if Step 4 surfaces any leftover staging)**

If `git status` shows any unintended files, address them. Otherwise no commit needed — this task is verification.

---

## Self-review notes (resolved during plan writing)

- Spec §1 originally called for a joint backstory+wardrobe LLM call. Plan amends this (committed mid-plan) to two parallel calls; cheaper to maintain, same wall-clock cost.
- Spec §3 sleep rule was "in bed + (morning|just woke|sleep|tired)" — kept verbatim; the plan also exempts `bedroom` from triggering sleep (it falls through to the daily outfit).
- Spec §5 backfill: spec says "extracted from `generateBackstory.ts` into a shared helper" — this is now superseded by the spec amendment (separate `generateWardrobe.ts` from the start; no extraction needed). Backfill calls it directly.
- Plan Task 7 has a known TS-build-breaking commit boundary; explicit placeholder (`"casual everyday clothes"`) added so each commit is bisect-clean.
- POV path is untouched per spec non-goals.
