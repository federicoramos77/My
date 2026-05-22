# Onboarding free-text persona notes — design

**Date:** 2026-05-22
**Status:** Approved (pending spec review)

## Goal

Add an optional free-text step to onboarding where the user can describe
anything about the persona that the structured pickers don't capture —
"fan of Real Madrid", "loves true crime podcasts", "grew up in Naples",
"terrible at cooking". The note shapes who the persona *is*: it feeds the
one-time backstory generation **and** is injected verbatim into every chat
(and proactive) turn so specific facts stay true in conversation rather than
being diluted away by the backstory model.

Empty is allowed — the step is fully optional, Continue is always enabled.

## Non-goals

- Not a structured tag picker (interests already cover that). One free-text field.
- Not shown in any user-facing surface after onboarding except the Review screen.
- No change to image generation prompts (headshot / full-body / reference).

## User-facing flow

New step **`.notes`** inserted between `.interests` and `.style`. The flow
becomes: Age → Name → Relationship → Personality → Interests → **Notes** →
Style → Palette → Appearance → Review.

`PersonaNotesView` mirrors `PersonaAppearanceView`:

- Title: **"Anything else?"**, subtitle: *"Optional. Add anything that makes
  them them — a team they support, something they love, a quirk."*
- Multi-line `TextEditor` on `Theme.Ink.card`, placeholder
  *"Fan of Real Madrid… loves true crime podcasts… terrible at cooking…"*.
- Character counter, cap **280** (matches the Appearance step's `maxLength`).
- **Continue always enabled** (optional). If the trimmed text is non-empty,
  Continue runs the same `ModerationService.check(...)` flow the Appearance
  step uses — fail-open on a moderation round-trip error, block with an inline
  message on an explicit `.flagged`. If empty, skip the check and proceed.
- Auto-focus the editor on appear, same 0.15s delay as the Appearance step.

`PersonaReviewView` gains a "Notes" summary row, rendered only when the
trimmed note is non-empty (multiline).

## Data flow (the note must reach generation to matter)

The note is threaded exactly like `appearancePrompt` and `interests` already
are. Field name is `notes` everywhere (Swift + TS + Firestore doc).

### iOS — capture & persist

1. `PersonaInput`: add `var notes: String = ""`, a `trimmedNotes` computed
   property, and `notes: trimmedNotes` in `snapshot`. **`isValid` is
   unchanged** — the note is optional.
2. `PersonaInput.Snapshot`: add `let notes: String`.
3. `OnboardingViewModel.seed(input:)`: copy `notes` (crash-recovery snapshot).
4. `OnboardingStep`: add `case notes`; `progressIndex` becomes
   interests = 5, **notes = 6**, style = 7, palette = 8, appearance = 9,
   review = 10; `totalProgressSteps` 9 → **10**.
5. `OnboardingFlow.destinationView`: `.interests` now pushes `.notes`;
   `.notes` renders `PersonaNotesView { path.append(.style) }`.

### iOS — read back from the persona doc (so chat/proactive can use it)

Chat and proactive build their persona context from the local `Persona`
model, so the note must round-trip Firestore → `Persona`:

6. `Persona`: add `var notes: String? = nil` (optional — pre-existing personas
   lack it; not backfilled, same policy as `backstory`/`timezone`).
7. `PersonaJobObserver.persona(from:)`: parse `data["notes"] as? String`.
8. `PersonaEntity`: add `var notes: String?` plus mapping in the designated
   init, `convenience init(from:)`, the `update(from:)` path, and `toPersona()`.
   Additive optional property — lightweight SwiftData migration, CloudKit-safe.
9. `FirebaseChatStreamer.personaContextDictionary(_:)`: include
   `"notes"` when `persona.notes` is non-empty.
10. `PersonaContextDTO` (proactive, `ProactiveDTO.swift`): add `let notes: String?`
    and set it from `persona.notes` in `init(_:)`.

### Cloud — validate, persist, generate

11. `persona/types.ts`: `PersonaInput` gains `notes: string`; `PersonaDoc`
    gains `notes?: string`.
12. `onboardCreatePersona.validate()`: parse `notes` — optional, trimmed,
    `0–280` chars (reject only if `> 280`). It auto-persists onto the persona
    doc via the existing `docRef.set({...input, ...})` spread.
13. `generateBackstory.ts`: when `input.notes` is non-empty, add a prompt line,
    e.g. *"Additional details the user gave about this person (weave in
    naturally where it fits, don't restate verbatim): {notes}."*
14. `chat/types.ts`: `PersonaContext` gains `notes?: string`.
15. `chat/buildSystemPrompt.ts`: when `persona.notes` is non-empty, emit a
    standalone fact line near the interests line, e.g.
    `` `Also true about you: ${persona.notes}.` ``.
16. `proactive/validateProactiveContext.ts`: carry `notes` through into the
    `PersonaContext` it constructs (line ~53), so proactive pings honor it.

## Testing

- `buildSystemPrompt.test.ts`: add a case asserting the "Also true about you"
  line appears when `notes` is set and is absent when it's empty/undefined.
- `validateProactiveContext` test (if present): assert `notes` passes through.
- iOS: extend any `PersonaInput.Snapshot` / `PersonaEntity` round-trip test to
  cover `notes`. Manual: run onboarding, type a note, confirm it surfaces in
  Review, completes generation, and shows up in the persona's chat behavior.

## Risks / notes

- The `...input` spread in `onboardCreatePersona` already writes `userTimezone`
  to the doc (an extra field not in `PersonaDoc`); adding `notes` follows the
  same harmless-extra-field pattern but `notes` *is* declared on `PersonaDoc`.
- Don't gate Continue on the note — gating an "optional" field is the obvious
  bug to avoid.
- Keep the moderation check skip-on-empty; running moderation on an empty
  string is wasteful and could false-positive.
