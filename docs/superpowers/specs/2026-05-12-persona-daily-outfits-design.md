# Persona Daily Outfits — Design

**Status:** Drafted 2026-05-12
**Scope:** Server-side persona generation + chat photo prompt construction in `cloud-functions-my/functions/src/`. No iOS client changes (the wardrobe profile rides along on the existing persona doc; daily outfit selection is entirely server-side).

## Problem

Chat-time photos always show the persona in the **same outfit** — the one baked into the reference sheet at onboarding. Three causes:

1. `referencePrompt.ts` produces a body turnaround that necessarily shows specific clothes (the model has to pick something).
2. `generateChatPhoto.ts` feeds that whole reference image into `gpt-image-2` as `inputImages` to lock identity.
3. `buildChatPhotoPrompt` says "lived-in clothes" but never names an outfit and never tells the model to ignore the reference's clothing.

Result: the strongest visual signal in the prompt (the reference's full-body shot) dominates, so every chat photo recycles those clothes. The persona doesn't feel like they're living a life — they feel like a paper doll.

We want chat photos to **vary realistically across days** while staying **stable within a day** (back-to-back photos shouldn't show wardrobe-jumping). When the scene implies a dress code — gym, beach, formal dinner, bed — the outfit should match the scene instead.

## Non-goals

- Weather-aware outfits. Persona timezone is known but local weather is not, and pulling it in is its own infra problem. Out of scope; the daily-outfit LLM call can use season-by-hemisphere implicitly if it wants to, but we don't pass weather data.
- Regenerating the reference sheet to show different clothes. The reference exists for face/hair/skin/build identity locking, and we don't want to spend a fresh gpt-image-2 call per outfit change.
- Regenerating `headshotURL` / `fullBodyURL` (the persona profile images shown in the Settings UI). They derive from the reference sheet and will keep showing the reference's outfit. That's fine: think of them as the persona's profile pic; chat photos are "today's life".
- User-facing "change the persona's style" flow. Wardrobe is generated once at onboarding and stays constant. A regenerate-wardrobe callable can be added later if it turns out to matter.
- POV photos (`framing: "pov"`). Body not in frame → no outfit needed. Untouched.

## Architecture

```
Onboarding (one-time)
└─ generateBackstory.ts
   └─ backstory + wardrobeProfile (single LLM call, joint JSON schema)
      └─ persisted to users/{uid}/persona/main

Each chat photo
└─ generateChatPhoto.ts
   ├─ check users/{uid}/usage/main.dailyOutfit
   │  ├─ if date matches today (persona-tz) → reuse cached description
   │  └─ else → mini LLM call → cache → use
   ├─ if scene matches a dress-code rule → swap to scene-appropriate variant
   └─ feed outfit + "ignore reference clothing" instruction into prompt
```

## Section 1 — Wardrobe profile (persona-doc, one-time)

### Wire shape

`PersonaBackstory` in `cloud-functions-my/functions/src/persona/types.ts` gains a sibling field on `PersonaDoc` (NOT inside `PersonaBackstory` itself, since wardrobe is a visual/styling concern rather than a life-history concern, and we want it accessible independently):

```ts
export interface PersonaWardrobe {
  /** 2–4 sentence prose description of the persona's typical clothing style.
   *  Includes everyday default, cool-weather layering hint, and a "going out"
   *  alternative. Coherent with personality + interests + age + currentCity. */
  profile: string;

  /** Short outfits for specific dress-code scenes. The keys are the exact
   *  string tokens matched by the scene classifier in §3. Values are
   *  one-sentence outfit descriptions consistent with `profile`. */
  sceneOutfits: {
    gym: string;
    beach: string;
    formal: string;
    sleep: string;
    swim: string;
  };
}

export interface PersonaDoc extends PersonaImageSet {
  // ...existing fields...
  wardrobe?: PersonaWardrobe;  // optional only for backfill (see §5)
}
```

### Generation

Wardrobe lives in the same `generateBackstory.ts` JSON-schema response as the rest of the backstory. One call, one parsed blob.

- The prompt is extended with a "Wardrobe" section instructing the model to:
  - Anchor the style on personality + interests + age + likely cultural background (the same anchors already used for names).
  - Avoid stereotypes ("not every artist wears all black") and avoid brand names.
  - Match the gender-presentation implied by `appearancePrompt`.
- The strict JSON schema enforces:
  - `wardrobe.profile`: string, 80–500 chars.
  - `wardrobe.sceneOutfits.{gym,beach,formal,sleep,swim}`: each string, 20–200 chars.
- `coerceBackstory` stays named that way and continues to return `PersonaBackstory`. A new sibling `coerceWardrobe(parsed: unknown): PersonaWardrobe | null` validates the wardrobe block; `generateBackstory.ts` calls both coercers on the same parsed JSON and returns `{ backstory, wardrobe }`. Missing/malformed wardrobe is a hard failure for new onboardings, same as missing backstory.

### Where it's stored

`users/{uid}/persona/main.wardrobe`. Mirrors backstory: server-only write, lives on the persona doc the iOS app already mirrors into SwiftData. The Swift `Persona` model gains a corresponding `wardrobe: PersonaWardrobe?` field (purely for completeness — the iOS client doesn't use it; we don't strip server-only fields out of the doc mirroring path).

### `regeneratePersonaImages`

Already preserves backstory; same treatment for wardrobe. Wardrobe regenerates only if the user goes through a future "rebuild persona" flow that isn't in this spec.

## Section 2 — Daily outfit selection

### Cache shape

`users/{uid}/usage/main` (already used for `dailyImages` and `recentImageIntents`) gains:

```ts
{
  // ...existing fields...
  dailyOutfit?: {
    date: string;        // "YYYY-MM-DD" in persona's local timezone
    description: string; // one sentence, ≤200 chars
  }
}
```

The `usage` doc is the right home: it's already keyed by date, already short-lived (wiped on `deleteUserData`), and already lives at the same place we read for the daily image cap and dedup ring. No new doc, no new path.

### Selection algorithm

In `generateChatPhoto.ts`, immediately after the existing `usageSnap.get()`:

1. Compute `personaToday`:
   - Read `personaDoc.timezone` (already loaded for selfie path; load lazily for pov if we ever extend pov to need it — pov doesn't, so skip).
   - Format `new Date()` as `YYYY-MM-DD` in that zone using `Intl.DateTimeFormat`.
2. If `usageData.dailyOutfit?.date === personaToday`, set `outfit = usageData.dailyOutfit.description` and skip the LLM call.
3. Else, call `pickDailyOutfit({ openai, wardrobe: personaDoc.wardrobe, personaToday, uid })` → returns a one-sentence outfit string. Write back to the usage doc as part of the same `usageRef.set({...}, {merge: true})` that already writes `dailyImages` and `recentImageIntents` (one combined write at the end of the function).

### `pickDailyOutfit` helper

New file: `cloud-functions-my/functions/src/chat/dailyOutfit.ts`.

```ts
export async function pickDailyOutfit(args: {
  openai: OpenAI;
  wardrobe: PersonaWardrobe;
  personaToday: string;       // "YYYY-MM-DD"
  uid: string;
}): Promise<string>;
```

- Model: `gpt-5.4-mini` (same as backstory, cheap, structured-output-capable).
- Prompt:
  - System: "You pick a single coherent outfit for the day for a fictional character. One sentence, present tense, concrete garments. No brand names."
  - User: includes `wardrobe.profile` (NOT `sceneOutfits` — those are reserved for scene overrides and shouldn't bias the daily pick), the date, and the day of the week (`Tuesday`, etc., derived server-side from the date string for clarity in the prompt).
- Output: structured JSON `{ "outfit": string }`, max length enforced at 200 chars in the JSON schema.
- Failure: if the call throws or returns junk, fall back to `wardrobe.profile.split(/[.!?]/)[0].trim().slice(0, 200)` (first sentence of the profile, clamped) as a degraded outfit. The chat photo still ships; just less variety today.
- Logged as `logger.info` with `{ uid, date: personaToday, outfitLen }` on success, `logger.warn` with the error on fallback.

### Quick-succession behavior (automatic)

Two photo requests 5 seconds apart on the same persona-local date both read the same `dailyOutfit.description` — first one writes, second one short-circuits at step 2. No racing concerns: even if both photo requests race, both end up with consistent outfits (worst case one extra LLM call wasted on the loser of the race), because the LLM call is deterministic-ish per persona/day and we don't transactionally need exact-once.

### Persona-tz "today" rollover

The first photo after midnight in the persona's timezone triggers a new outfit. Across timezone-shifted users this naturally distributes the load — no thundering herd. Users with a misconfigured persona timezone get UTC "today" via the existing `personaDoc.timezone` fallback chain.

## Section 3 — Scene-aware overrides

The daily outfit is used **unless** the scene implies a specific dress code. Then the corresponding `wardrobe.sceneOutfits[key]` is used instead. Cache is not updated — gym is a context switch, not a closet change.

### Scene classifier

New function in `cloud-functions-my/functions/src/chat/photoPrompt.ts`:

```ts
export type DressCode = "gym" | "beach" | "swim" | "formal" | "sleep" | null;

export function classifyScene(scene: string): DressCode;
```

Keyword matching with word-boundary regexes (`\bword\b`, case-insensitive) against the scene string. Substring matching is intentionally avoided so "runner-up dinner" doesn't trigger `gym` and "shoreline view" doesn't trigger `beach`. Deterministic, no LLM call. Initial rules (order matters — first match wins):

| key       | triggers (word-boundary, case-insensitive)                            |
|-----------|-----------------------------------------------------------------------|
| `swim`    | `pool`, `swimming`, `swimsuit`, `bikini`, `trunks`                    |
| `beach`   | `beach`, `ocean`, `shore`, `boardwalk`                                |
| `gym`     | `gym`, `workout`, `lifting`, `yoga`, `run`, `running`, `jog`, `jogging`, `hike`, `hiking` |
| `formal`  | `wedding`, `gala`, `formal`, `black tie`, `ceremony` (also two-word `fancy dinner`) |
| `sleep`   | `pajamas`, `pjs`, OR (`in bed` AND any of `morning`, `just woke`, `sleep`, `tired`) |
| `null`    | (everything else — use daily outfit)                                  |

`sleep` is the only multi-condition rule because `bedroom` alone is ambiguous (a bedroom selfie at noon is not necessarily a pajamas shot — we let it fall through to the daily outfit). Tests should pin this down.

### Resolution order in the prompt builder

`buildChatPhotoPrompt` becomes:

```ts
export function buildChatPhotoPrompt(
  persona: PersonaContext,
  scene: string,
  outfit: string,           // already resolved per §2 + §3
): string;
```

The caller in `generateChatPhoto.ts`:

1. Resolve daily outfit (§2).
2. Run `classifyScene(scene)`. If non-null, override `outfit` with `personaDoc.wardrobe.sceneOutfits[code]`.
3. Pass resolved `outfit` to `buildChatPhotoPrompt`.

## Section 4 — Prompt rewrite

`buildChatPhotoPrompt` adds two new sections and reframes the "Identity matches" block. Diff (conceptual):

**Add after the `Scene:` line:**

```
Outfit (today): {outfit}.

The reference image is the SOLE source of truth for face, hair, skin tone,
freckles, eye color, age, and build. It is NOT the source of truth for
clothing. Ignore the clothes in the reference image; the persona is wearing
the Outfit described above, not what they wear in the reference.
```

**Remove** the existing `"lived-in clothes"` substring inside the phone-camera-look bullet — it conflicts now that outfit is explicit.

**Keep** everything else (framing options, phone-camera look, forbidden list). The contest line stays.

`buildChatPhotoScenePrompt` (POV variant) is unchanged — no body in frame, no outfit.

## Section 5 — Backfill for existing personas

Existing users have `personaDoc.wardrobe === undefined`. Strategy:

- **Lazy backfill in `generateChatPhoto`.** Before computing the daily outfit, if `personaDoc.wardrobe` is missing, call a new helper `backfillWardrobe({ openai, persona, uid })` that runs the same wardrobe-generation prompt used at onboarding (extracted from `generateBackstory.ts` into a shared helper) and writes the result back to the persona doc with `merge: true`. The chat photo then proceeds using the freshly-generated wardrobe.
- Adds ~600ms to the **first** chat photo for legacy users; subsequent calls hit the cached wardrobe. Acceptable one-time cost.
- If wardrobe backfill fails (LLM hiccup), the function falls back to **no outfit override** — the prompt is built without the Outfit block and with the original "lived-in clothes" line, matching today's behavior. User still gets a photo.

No batch migration cron — the natural traffic pattern will backfill active users within a day or two, and inactive users never need it.

## Section 6 — Failure modes & monitoring

| Failure                              | Behavior                                                   |
|--------------------------------------|------------------------------------------------------------|
| Wardrobe generation fails at onboard | Onboarding aborts (same as backstory failure today)        |
| `pickDailyOutfit` LLM call fails     | Fall back to first sentence of `wardrobe.profile`; warn    |
| Wardrobe backfill fails for legacy   | Skip outfit override entirely; warn                        |
| `personaDoc.timezone` missing        | Use UTC for "today" computation; existing lazy backfill in `chat` resolves it next time |
| `classifyScene` matches a sleep keyword in a non-sleep context | Persona wears pajamas in a weird scene. Test coverage and rule tuning; not a crash |

Logging adds three structured lines:

- `dailyOutfit: cache hit` / `dailyOutfit: generated` — per photo
- `dailyOutfit: fallback (profile first sentence)` — on LLM failure
- `wardrobeBackfill: complete` / `wardrobeBackfill: failed` — once per legacy user

No new metrics dashboards. Existing image-cost telemetry already tracks gpt-image-2 spend; the gpt-5.4-mini outfit calls cost is a rounding error.

## Testing

- `dailyOutfit.test.ts` — pure unit tests for `pickDailyOutfit` with a stubbed OpenAI client. Cover: success path, length clamp, JSON parse failure → fallback, empty response → fallback.
- `classifyScene` tests in `photoPrompt.test.ts` — table-driven, one row per dress code rule plus a handful of negatives (e.g. "in the bedroom at noon doing makeup" must NOT match sleep).
- `buildChatPhotoPrompt` snapshot test — verify the new Outfit block and the "ignore reference clothing" instruction are both present, and that the old "lived-in clothes" substring is gone.
- `generateBackstory.test.ts` (if present, or new) — assert that the parsed wardrobe is required and that missing wardrobe causes a coercion failure.
- `generateChatPhoto` integration is hard to unit-test because of Replicate; manual verification on the emulator with real `REPLICATE_API_TOKEN` is fine. Spot-check: same persona, same scene, twice in 30 seconds → identical outfits in both outputs. Different days (manually rewrite `dailyOutfit.date` in Firestore) → different outfit.

## File-level inventory

New files:
- `cloud-functions-my/functions/src/chat/dailyOutfit.ts`
- `cloud-functions-my/functions/src/chat/dailyOutfit.test.ts`

Modified files (cloud functions):
- `cloud-functions-my/functions/src/persona/types.ts` — `PersonaWardrobe`, extend `PersonaDoc`
- `cloud-functions-my/functions/src/persona/generateBackstory.ts` — extend schema + prompt; rename/split coercer; export wardrobe helper for backfill
- `cloud-functions-my/functions/src/chat/photoPrompt.ts` — new `Outfit` block, `classifyScene`, signature change
- `cloud-functions-my/functions/src/chat/photoPrompt.test.ts` — new classifier tests, updated prompt test
- `cloud-functions-my/functions/src/chat/generateChatPhoto.ts` — daily-outfit resolution, scene classification, legacy backfill, updated `buildChatPhotoPrompt` call
- `cloud-functions-my/functions/src/chat/usage.ts` (or its type definitions) — extend usage doc shape with `dailyOutfit`

Modified files (iOS):

**None required.** The wardrobe is server-only consumed (it never reaches the iOS client because the cloud function reads it directly from Firestore when generating chat photos). The iOS `Persona` Codable decoder will silently drop the unknown `wardrobe` field — that's fine, since the Firestore doc itself retains it for the server. This keeps the iOS change set empty for v1 and aligns with the privacy-first posture (no extra persona data hitting SwiftData). If we ever expose wardrobe in the iOS UI (e.g. a "what's she wearing today" debug view), the iOS model gains a `wardrobe` field then.
