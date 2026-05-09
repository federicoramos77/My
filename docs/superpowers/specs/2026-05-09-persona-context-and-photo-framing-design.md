# Persona Situational Context + Photo Framing — Design

**Status:** Approved 2026-05-09
**Scope:** Server-side prompt construction (`cloud-functions-my/functions/src/chat/`) + `ChatRequest` wire shape + iOS client context computation.

## Problem

Two related gaps make the persona feel less situated than it should:

1. **No situational context.** `buildSystemPrompt` receives the persona descriptor, on-device memories, and persona self-facts — but no time, no date, no awareness of how long it's been since the user texted. The model can't pick a time-of-day greeting, can't react to a weekend vibe, can't notice that the user's been away for a week.
2. **Photo generation always attaches the reference image.** `generateChatPhoto` unconditionally passes the persona reference sheet as `inputImages`, even when the persona's natural reply would be a first-person POV photo of what they're looking at (their coffee, the view out the window, a pet). The reference image is wasted compute and warps POV results because the model tries to inject the persona's face into a no-face shot.

Both are about making the persona feel **embodied in a real moment** — they share the system-prompt path, the persona doc shape, and the photo path, so they ship together.

## Non-goals

- Region-specific holiday detection. v1 ships a tiny universal-ish set (Dec 24/25, Dec 31, Jan 1, Feb 14).
- Weather awareness. Out of scope.
- Persona "moves cities" UX. Already handled implicitly by regenerate; we just re-resolve timezone when `currentCity` changes.
- Letting the persona reuse a photo the user previously sent (`[photo:reuse: ...]` etc.). Out of scope; can be a follow-up if the framing infra proves out.
- Long-distance scenarios where the user explicitly authors a persona living elsewhere. v1 handles this naturally because the persona's timezone is derived from `currentCity`, but no UX is added to let the user pick a city directly.

## Section 1 — Persona timezone resolution

### Storage

- Add `timezone: string` (IANA, e.g. `"America/Argentina/Buenos_Aires"`) to:
  - The Firestore persona doc at `users/{uid}/persona/main`.
  - The SwiftData `Persona` model.
  - The `PersonaDoc` TypeScript type in `cloud-functions-my/functions/src/persona/types.ts`.

### Resolution

A new server-side helper `resolvePersonaTimezone(currentCity: string, fallback: string): string` lives in `cloud-functions-my/functions/src/persona/resolveTimezone.ts`:

1. Use the [`city-timezones`](https://www.npmjs.com/package/city-timezones) npm package (~17k cities, no network calls). Lookup is fuzzy:
   - Try the full string verbatim.
   - Strip trailing `, <country>` and try the city alone.
   - Try each whitespace-split token alone.
2. On miss, return `fallback` (the user's device timezone, sent up by the client).
3. Always log a single structured `logger.info` line with `{currentCity, resolvedTimezone, hit: true|false}` so we can grow a hand-curated overrides table over time if misses are common.

### When resolution runs

- **`onboardCreatePersona`** — after the backstory is generated, before the persona doc is written. The client passes `userTimezone` in the onboarding payload as the fallback.
- **`regeneratePersonaImages`** — does not touch backstory, so it does not re-resolve.
- **Lazy backfill in `chat`** — at the top of the callable, if `personaDoc.timezone` is missing, run resolution using `userTimezone` from the request as fallback and write it back to Firestore in the background (fire-and-forget; don't block the chat reply).

No batch migration. Existing users get a timezone the first time they chat after the deploy.

### Failure mode

`city-timezones` returning empty + missing `userTimezone` → fall back to `"UTC"`. Logged as a warning.

## Section 2 — Situational context block

### Wire shape

`ChatRequest` (cloud-functions-my/functions/src/chat/types.ts) gains:

```ts
export interface ChatRequest {
  // ... existing fields ...
  userTimezone: string;        // IANA, from TimeZone.current.identifier
  userNowISO: string;          // ISO 8601 with offset, e.g. "2026-05-09T23:14:00-03:00"
  lastMessageISO?: string;     // ISO 8601 with offset; omitted on first conversation
}
```

All three are computed by `ChatRepository` immediately before the call:
- `userTimezone`: `TimeZone.current.identifier`
- `userNowISO`: `Date().ISO8601Format(.iso8601WithTimeZone())` (or equivalent)
- `lastMessageISO`: timestamp of the previous assistant or user message in the local SwiftData chat store. Undefined if the store is empty.

### Server computation

Inside `chat`, before calling `buildSystemPrompt`:

```ts
const personaTz = personaDoc.timezone;            // resolved or backfilled above
const personaNow = formatInTimeZone(input.userNowISO, personaTz);
const userNow = formatInTimeZone(input.userNowISO, input.userTimezone);
const minutesSince = input.lastMessageISO
  ? minutesBetween(input.userNowISO, input.lastMessageISO)
  : undefined;

const context = {
  personaNowISO: personaNow,
  personaTimezoneLabel: prettyTzLabel(personaTz),         // "Buenos Aires"
  userNowISO: userNow,
  userTimezoneLabel: prettyTzLabel(input.userTimezone),   // "Madrid"
  minutesSinceLastMessage: minutesSince,
};
```

Helpers live in `cloud-functions-my/functions/src/chat/contextFormat.ts`:
- `formatInTimeZone(iso, tz): string` — uses `Intl.DateTimeFormat` with a fixed locale (`en-US`) so the model sees consistent strings.
- `prettyTzLabel(tz): string` — drops the `Continent/` prefix, replaces underscores with spaces (`"America/Argentina/Buenos_Aires"` → `"Buenos Aires"`).
- `dayPart(date, tz): string` — `"early morning" | "morning" | "midday" | "afternoon" | "early evening" | "late evening" | "night" | "late night"`.
- `holiday(date, tz): string | null` — small static map: `12-24 → "Christmas Eve"`, `12-25 → "Christmas Day"`, `12-31 → "New Year's Eve"`, `01-01 → "New Year's Day"`, `02-14 → "Valentine's Day"`.

### Prompt block

`buildSystemPrompt` gains a `context: PersonaContextBlock` param and renders this just after `backstoryBlock` and before `selfFactsBlock`:

```
Right now:
- Where you are: Buenos Aires. It's Saturday, May 9, 2026, around 11pm. Late evening.
- Where your friend is: Madrid. It's around 4am there (Sunday). Late night.
- Last time you texted: 3 days ago. Pick up naturally.
```

Variants:
- **Same timezone (within ±1h):** drop the "Where your friend is" line.
- **First conversation (`minutesSinceLastMessage` undefined):** replace last line with `"This is your first conversation."`.
- **Recent (< 60min):** omit the last line entirely (mid-conversation noise).
- **Holiday on either side:** append `"It's Christmas Eve."` to the relevant location line.

A new line in the existing `Rules:` section: `"Don't recite the date or time unless directly asked. Use them to color your tone, greetings, and what you'd plausibly be doing."`

### Time-since-last-message bucketing

Server-side, into natural-language buckets:

| Minutes | Rendered as |
|---|---|
| < 60 | (omitted) |
| 60–179 | "a couple of hours ago" |
| 180–479 | "earlier today" |
| 480–1439 | "earlier today" / "yesterday" — boundary is local midnight in the persona's timezone |
| 1440–2879 | "yesterday" |
| 2880–10079 | "N days ago" |
| 10080–43199 | "N weeks ago" |
| ≥ 43200 | "over a month ago" |

## Section 3 — Photo framing branching

### Marker grammar

The persona writes:
- `[photo:selfie: <scene>]` — face/body in frame. Server attaches reference image.
- `[photo:pov: <scene>]` — first-person POV of what the persona is looking at. Server omits reference image.
- `[photo: <scene>]` (legacy, no tag) — treated as `selfie` for back-compat. Logged with `logger.info({legacyPhotoMarker: true})`. Not shown in prompt examples anymore; the parser keeps handling it only so that in-flight replies from the previous prompt don't fail.

### Parser

`extractPhotoIntent` in `cloud-functions-my/functions/src/chat/photoPrompt.ts:166` updates:

```ts
export function extractPhotoIntent(text: string): {
  cleaned: string;
  scene: string | null;
  framing: "selfie" | "pov";  // NEW; defaults to "selfie"
}
```

Regex: `/\[photo(?::(selfie|pov))?:\s*([^\]\n]+?)\s*\]/i`.

If the optional capture group is missing, framing is `"selfie"`. The cleaning regex (which strips all matches from the cleaned text) is updated in lockstep.

### Server branching

`ChatPhotoIntent` wire type (cloud-functions-my/functions/src/chat/types.ts:75) gains:
```ts
export interface ChatPhotoIntent {
  id: string;
  scene: string;
  framing: "selfie" | "pov";   // NEW
}
```

`generateChatPhoto`'s request payload also gains `framing: "selfie" | "pov"` (validated; defaults to `"selfie"` if omitted, for back-compat with already-in-flight clients).

In `generateChatPhoto.ts`:
- `framing === "selfie"` → existing code path. `inputImages: [referenceURI]`, prompt = `buildChatPhotoPrompt(persona, scene)`.
- `framing === "pov"` → new code path. Skip the reference download entirely. `inputImages: undefined`. Prompt = new `buildChatPhotoScenePrompt(persona, scene)` (Section 3.4 below). Sanitize-retry still applies.

### `buildChatPhotoScenePrompt`

A new function in `cloud-functions-my/functions/src/chat/photoPrompt.ts`. Drops:
- The whole `=== IDENTITY LOCK ===` block.
- The whole `=== PHOTO-TAKING LOGIC ===` framings (a/b/d). Keeps only framing (c) POV.
- The "subject's face/body" mentions throughout.

Keeps:
- The `VIBE REFERENCE` block.
- The `=== HARD RULES ===` block, but rewritten to forbid showing the persona at all rather than forbidding scrolling-on-phone shots.
- `=== CAMERA AND LENS ===`, `=== LIGHTING ===`, `=== COMPOSITION ===`, `=== ENVIRONMENT ===`.
- `=== FAILURE STATE ===` and `=== HARD EXCLUSIONS ===`.

Opening line:
> A casual, mundane first-person phone snapshot from the perspective of a {age}-year-old {subject}. They held up their phone and took a quick shot of what they're looking at right now to send to a friend. The photographer is NOT in frame except possibly their hand holding something at the bottom edge.

### iOS client

- The new `framing` field on `ChatPhotoIntent` is decoded on receive and persisted alongside the `scene` on the SwiftData chat-image record so a regenerate replays the same framing.
- `FunctionsClient.generateChatPhoto(...)` is updated to forward `framing` in the payload.
- No UI change in this scope. The persona decides framing via the marker; the user just sees a photo.

### Prompt teaching

In `buildSystemPrompt`'s `Photos:` block, replace the photo examples and add framing guidance:

```
- To send a photo, end your reply with one of these markers on its own line:
  - [photo:selfie: <scene>] — for a photo where you're in frame (front camera, mirror, or someone else snapped you).
  - [photo:pov: <scene>] — for a first-person view of what you're looking at right now, with no part of you visible (your coffee, the view out the window, your dog, food on the table).
- When the user asks "what does X look like" or you want to show them what you're seeing, use [photo:pov: ...].
- When you'd send a selfie or a snap of yourself doing something, use [photo:selfie: ...].
- Scene examples:
  - [photo:selfie: at my kitchen counter making coffee, soft morning light, casual mirror selfie]
  - [photo:pov: the coffee i just made, on the counter, morning light, my hand in frame]
- Describe the scene only — for selfies, never your face, hair, body, age, or outfit; your appearance is locked in automatically.
```

The existing ABSOLUTE RULE about never refusing a photo request stays exactly as-is (it's about the refusal pattern, not about framing).

## Files touched

### `cloud-functions-my/functions/src/`
- `chat/types.ts` — extend `ChatRequest`, `ChatPhotoIntent`, `GenerateChatPhotoRequest`.
- `chat/buildSystemPrompt.ts` — add `context` param, render `Right now:` block, update `Photos:` block, add date-recital rule.
- `chat/contextFormat.ts` (new) — formatting helpers.
- `chat/photoPrompt.ts` — extend `extractPhotoIntent` for framing, add `buildChatPhotoScenePrompt`.
- `chat/generateChatPhoto.ts` — branch on framing, skip reference for pov.
- `chat/chat.ts` — read context fields off request, lazy-backfill timezone, pass context into `buildSystemPrompt`, return `framing` on `photoIntent`.
- `persona/types.ts` — add `timezone: string` to `PersonaDoc`.
- `persona/resolveTimezone.ts` (new) — `city-timezones`-backed resolver.
- `persona/onboardCreatePersona.ts` — call resolver, write timezone on doc.
- `package.json` — add `city-timezones` dep.

### iOS app
- `Models/Persona.swift` (or wherever the SwiftData model lives) — add `timezone: String?`.
- `Repositories/PersonaRepository.swift` — read/write the new field on the doc.
- `Repositories/ChatRepository.swift` — compute `userTimezone`, `userNowISO`, `lastMessageISO`; pass them through to `FunctionsClient.chat`.
- `Services/FunctionsClient.swift` (or whichever file holds the `chat` callable wrapper) — extend the request payload.
- `Models/ChatPhotoIntent.swift` (or equivalent) — add `framing` field, default `.selfie`.
- `Services/FunctionsClient.swift` — extend `generateChatPhoto` payload with `framing`.
- `Services/MockChatBackend.swift` / `MockPersonaBackend.swift` — update mock payloads.

### Tests
- `MyTests/` — `ChatRepository` tests for context computation, `ChatPhotoIntent` decoding tests for framing default.
- `cloud-functions-my/functions/test/` (or wherever) — `extractPhotoIntent` framing parsing, `resolvePersonaTimezone` hit/miss/fallback, `buildSystemPrompt` rendering for same-tz / cross-tz / first-conversation / recent variants, `dayPart`/`holiday` boundary cases.

## Open questions deferred

- Whether the holiday set should grow per-locale (could read user locale from device and switch tables). Defer until users complain.
- Whether to push the persona's day-part further into "what you're plausibly doing right now" (cooking dinner / commuting / asleep). Tempting but speculative; let the model improvise off the day-part for now.
- Whether `[photo:pov: ...]` results should optionally include the persona's hands as a subtle identity anchor (skin tone matching the reference). Skipping for v1; the prompt mentions hands generically.
