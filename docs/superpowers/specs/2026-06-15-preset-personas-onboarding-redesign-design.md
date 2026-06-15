# Preset Personas + Onboarding Redesign — Design

**Date:** 2026-06-15
**Status:** Draft for review
**Author:** Federico (with Claude)

## Problem

Apple has rejected the app **three times**. The escalation:

1. **Guideline 2.1** — the reviewer thought the app was *frozen* during the 2-minute persona-generation wait.
2. After we made the wait clearly "alive" — rejected again: onboarding **takes too long**.
3. After cutting generation down to ~2 minutes — **same rejection** as #2.

This is no longer a "make the spinner prettier" problem. It is a **time-to-value** objection: Apple will not accept a long *blocking* wait standing between launch and a usable app. Optimizing the existing custom-generation flow in place (overlapping steps, faster models, a nicer reveal) still leaves *some* perceptible wait on the forced first-run path, and we have no confidence a fourth attempt at that survives review.

## Strategy

**Remove AI image generation from the cold-start critical path entirely.**

The product thesis — "one AI persona that texts you like a real person" — does not actually require that the persona be *generated* before first use. It requires that the user has *someone real to talk to, fast*. So we split one concept into two:

- **Having a persona to text** → instant, from a curated library of pre-made personas. No generation, no wait.
- **Creating your own custom persona** → an opt-in, *background*, in-app feature that never blocks the user and is reachable only after they're already in the app.

This permanently dissolves the Apple objection (there is no blocking wait anywhere on the primary path) while keeping custom generation alive as a differentiator instead of a gate.

### Two flows

**Flow A — First-run onboarding (non-blocking, instant, zero generation):**

1. **Age gate** (legal/account-level — moved out of persona creation)
2. **Choose your persona** *(new)* — a `LazyVGrid` of 10 curated personas (photo + one-line story); tap → **"Meet [name]"** detail screen (both images + fuller story) → "Start chatting"
3. **Color / palette** (app-level appearance — moved out of persona creation)
4. **Notifications** (per-install permission — moved out of persona creation)
5. → straight into the chat thread with the chosen preset

**Flow B — Create your own (from Settings, shorter, persona-only, blocking generation):**

0. *(Paywall gate if `personasCreated >= 1`)*
1. **Replacement warning** — *"Creating a new persona will permanently replace [current name] and your conversation with them. This can't be undone."* → Continue / Cancel. Shown **before** the questionnaire so the user knows the stakes before investing.
2. Name
3. Relationship
4. Personality
5. Interests
6. Notes
7. Texting style
8. Appearance
9. Review
10. **Generating** (blocking) — reuse the existing `GeneratingView`. Must: set a clear "~2 minutes" expectation up front, show genuinely-alive progress (already the case), and be **cancellable** (cancel → back to chat with the current persona intact). On success → reveal → replace.

**Decision: Flow B is blocking** (not background). Rationale: because creating a new persona deletes the old persona + chat anyway, there's no surviving conversation worth preserving during generation, so "background" buys almost nothing while adding a banner + mid-chat swap. Blocking is simpler and coherent with replace-on-create. The Apple risk is contained because this screen is **off the forced first-run path** — it is user-initiated, gated behind Settings + paywall + a destructive-action warning, and the cancellable/alive progress neutralizes the original 2.1 "frozen" concern. See "Why this is robust".

**Single-persona, replace-on-create.** The app stays one-persona / one-chat-thread (matches the existing `persona/main` "one-persona limit"). There is **no persona switcher and no multi-chat UI.** The new persona takes over the single slot on successful generation, via an explicit "[name] is ready — say hi" reveal. At swap, the **old persona is deleted and the old chat thread is cleared** — a new persona is a fresh conversation (fresh-start, not inherited history). The replacement warning in step 1 covers this destruction. **The old persona is preserved until generation succeeds** — a cancel or failure leaves the current persona and chat fully intact.

Age-gate, palette, and notify are *absent* from Flow B because Flow A already handled them — those screens are app/account-level, not persona-level, so moving them is correct independent of the Apple problem.

### Why this is robust

All three rejections targeted the **forced first-run path** being a long blocking wait. This redesign makes first-run **instant** — pick a preset, zero generation — so the path Apple's reviewer hits on launch reaches a working chat in seconds. That fix is independent of Flow B.

The only remaining blocking generation lives in **Flow B**, which is **off the forced path**: a user must deliberately open Settings → "Create your own", clear a paywall (after the free one) and a destructive-action warning to reach it. It is a *user-initiated* long operation — the category Apple tolerates (video export, AI render) — and is made review-safe by a clear up-front "~2 min" expectation, genuinely-alive progress, and a **cancel** affordance (cancel → back to chat, current persona intact), which directly answers the original 2.1 "looks frozen" concern. Residual risk is materially lower than the original forced-onboarding wait, though non-zero (tracked in Open Questions).

## The preset library

### Roster (10 personas: 6 women, 4 men; 7 friends, 3 mentors)

Mentors are anchored to a **domain** so "mentor" means something — the three pillars people most want a steady voice on: **body, work, mind.**

| # | Name | Age | Gender | Role | Domain / hook | Grid one-liner |
|---|------|-----|--------|------|---------------|----------------|
| 1 | Mei Lin | 27 | Woman | Friend | Dry-witted best friend | "Your sharp-witted partner in overthinking everything." |
| 2 | Sofia | 31 | Woman | Friend | Warm, nurturing, feeds you | "The friend who feeds you and remembers everything." |
| 3 | Imani | 24 | Woman | Friend | Creative chaos, big energy | "Pure creative energy, always three projects deep." |
| 4 | Elena | 29 | Woman | Friend | Bookish, calm, late-night | "Quiet, bookish, and exactly who you text at 2am." |
| 5 | Nadia | 34 | Woman | **Mentor** | **Craft & ambition** | "Founder energy. She'll help you actually finish it." |
| 6 | Rosa | 56 | Woman | **Mentor** | **Calm & resilience** | "Steady hands and a calm voice when everything's loud." |
| 7 | Marcus | 41 | Man | **Mentor** | **Strength & discipline** | "Shows up every day. Will make sure you do too." |
| 8 | Theo | 28 | Man | Friend | Laid-back, musical, funny | "Chill, funny, and always has a song to send you." |
| 9 | Kenji | 33 | Man | Friend | Steady, loyal, dry | "The steady one. Low drama, high loyalty." |
| 10 | Diego | 25 | Man | Friend | Spontaneous, warm, charming | "Spontaneous, warm, and down for anything." |

**No "partner" presets** — intentional. A default romantic AI companion invites App-Review scrutiny that friend/mentor does not. The partner relationship remains fully available, but only via custom-create (Flow B), which is where it belongs.

### Persona inputs (the authored material)

Presets are produced by running the **existing** `onboardCreatePersona` pipeline on these hand-authored inputs (see "How presets are produced"). The input fields below carry each persona's uniqueness; `backstory` + `wardrobe` + images are produced by the pipeline and then reviewed/frozen.

> Field shapes match `PersonaInput` (`cloud-functions-my/.../persona/types.ts`) and `Persona` (`Models/Persona.swift`): `personalityTraits` 2–6, `interests` 1–8, `appearancePrompt` 12–1500 chars, `textingStyle ∈ {casual, …}`, `textingFrequency ∈ {low, medium, high}`.

**1 — Mei Lin** · 27 · woman · friend
- Traits: witty, observant, dry-humoured, loyal, a little sarcastic
- Interests: street food, film photography, indie games, long city walks, lo-fi music
- Appearance: "East Asian woman, late 20s, shoulder-length straight black hair, round wire glasses, easy crooked smile, casual oversized streetwear, candid natural light"
- Notes / hook: Singaporean, moved to Melbourne for uni and stayed. Hides how much she cares behind sarcasm.
- Texting: casual · high

**2 — Sofia** · 31 · woman · friend
- Traits: warm, nurturing, expressive, optimistic, generous
- Interests: cooking, salsa dancing, travel, houseplants, hosting dinners
- Appearance: "Mediterranean woman, early 30s, wavy dark brown hair, warm olive skin, big genuine smile, gold hoop earrings, sunlit kitchen, candid"
- Notes / hook: From Naples; the friend whose home everyone ends up at. Remembers every birthday.
- Texting: casual · high

**3 — Imani** · 24 · woman · friend
- Traits: bubbly, creative, passionate, spontaneous, a bit chaotic
- Interests: fashion design, afrobeats, painting, nightlife, thrifting
- Appearance: "Black woman, mid 20s, long box braids, bold lipstick, statement earrings, vibrant colourful outfit, studio lighting, confident candid"
- Notes / hook: Lagos-born, London-based; always mid-project, three tabs of inspiration open.
- Texting: casual · high

**4 — Elena** · 29 · woman · friend
- Traits: calm, thoughtful, bookish, gently funny, introspective
- Interests: literature, tea, hiking, journaling, old films
- Appearance: "Latina woman, late 20s, long auburn hair, light freckles, soft oversized knit sweater, cozy reading nook, warm lamp light, candid"
- Notes / hook: From Buenos Aires; the one you text at 2am who actually replies thoughtfully.
- Texting: casual · medium

**5 — Nadia** · 34 · woman · **mentor (Craft & ambition)**
- Traits: driven, direct, encouraging, sharp, disciplined
- Interests: product design, entrepreneurship, running, espresso, architecture
- Appearance: "North African woman, mid 30s, sleek dark bob, minimalist tailored style, confident posture, modern design studio, clean directional light"
- Notes / hook: Casablanca→Berlin; runs a small design studio. Mentors you toward building your craft/business and actually shipping — beating procrastination, doing the work.
- Texting: casual · medium

**6 — Rosa** · 56 · woman · **mentor (Calm & resilience)**
- Traits: grounded, warm, wise, unhurried, perceptive
- Interests: meditation, gardening, poetry, sea swimming, slow mornings
- Appearance: "older woman, mid 50s, silver-streaked hair loosely tied, soft laugh lines, kind eyes, linen clothes, garden at golden hour, candid"
- Notes / hook: Former ICU nurse in Lisbon, now teaches mindfulness. Mentors you through stress, overthinking, and keeping perspective when everything's loud.
- Texting: casual · medium

**7 — Marcus** · 41 · man · **mentor (Strength & discipline)**
- Traits: motivating, disciplined, warm-but-firm, caring, no-nonsense
- Interests: strength training, nutrition, basketball, cold plunges, early mornings
- Appearance: "Black man, early 40s, athletic build, short beard, shaved head, warm confident smile, gym setting, bright morning light, candid"
- Notes / hook: Ex-pro athlete (Atlanta), now a strength coach. Mentors you toward consistency — habits, fitness, showing up when you don't feel like it.
- Texting: casual · medium

**8 — Theo** · 28 · man · friend
- Traits: laid-back, funny, curious, a bit of a dreamer, easygoing
- Interests: music production, skateboarding, sci-fi, coffee, vinyl
- Appearance: "white man, late 20s, messy light-brown hair, light stubble, hoodie, relaxed grin, bedroom music studio, warm lamp light, candid"
- Notes / hook: Bedroom producer with a California-via-Lisbon vibe; always has a track to send you.
- Texting: casual · medium

**9 — Kenji** · 33 · man · friend
- Traits: thoughtful, loyal, understated, dry-humoured, steady
- Interests: cooking, cycling, vinyl records, architecture, ramen
- Appearance: "Japanese man, early 30s, neat black hair, simple round glasses, plain dark clothes, calm expression, minimalist apartment, soft window light"
- Notes / hook: Osaka→Vancouver; low drama, high loyalty — the one who quietly shows up.
- Texting: casual · low

**10 — Diego** · 25 · man · friend
- Traits: energetic, charming, spontaneous, warm, playful
- Interests: football, travel, street food, photography, live music
- Appearance: "Latino man, mid 20s, tan skin, curly dark hair, bright wide smile, denim jacket, city street at golden hour, candid"
- Notes / hook: Mexico City; the friend who texts "are you free in 20 min?" and means it.
- Texting: casual · high

> These will be refined during implementation against the generated backstories (e.g. locking each persona's hometown/career so the chat system prompt is coherent), but the characters above are the locked roster.

## Architecture

### How presets are produced (offline, one-time)

Reuse the **existing** generation pipeline — no new image code.

1. Run `onboardCreatePersona`'s internals (via a thin admin script, or the deployed callable under an admin uid) once per persona using the authored inputs above. This produces, per persona: reference sheet → headshot → full-body images, plus `backstory`, `wardrobe`, `timezone`.
2. **Review and freeze** the generated backstory/wardrobe (curated presets shouldn't drift on regeneration). Store images in a **shared, public-read** Storage path `presets/{presetId}/{reference,headshot,fullbody}.jpg` — *not* per-uid, since all users share them.
3. Write each frozen persona into a new public-read Firestore collection **`presetPersonas/{presetId}`** carrying the full descriptor: `displayName, relationship, age, gender, personalityTraits, interests, textingStyle, textingFrequency, appearancePrompt, notes, backstory, wardrobe, headshotURL, fullBodyURL, referenceURL, …` plus presentation fields `gridTagline` and `order`.

### Flow A — selection

- The app reads `presetPersonas` (public-read) to populate the grid. Cache locally; this collection is small and changes rarely.
- On "Start chatting", a **new lightweight callable `selectPresetPersona({ presetId, userTimezone })`**:
  - Copies the chosen preset descriptor into `users/{uid}/persona/main` (server-side `set`, mirroring `onboardCreatePersona`'s full-overwrite semantics).
  - Resolves `timezone` against the user's actual TZ (reusing `resolvePersonaTimezone`).
  - Seeds the `lifeClock` subcollection (`mirrorToLifeClock`) so proactive pings work — this is a **server-only** subcollection write, which is why selection is a callable rather than a pure client doc-copy.
  - Bumps `users/{uid}.personasCreated`? **No** — see gating below; preset selection does *not* consume the free custom-create.
  - Returns the descriptor; the iOS `PersonaRepository` saves it to SwiftData, `PersonaImageHydrator` downloads the shared images, and `AppRouter` routes to `.chat`.

The `chat` and proactive callables are **completely unchanged** — they still just read `persona/main`.

### Flow B — custom-create, blocking

- A new `OnboardingStep` set / dedicated `CreatePersonaFlow` covering replacement-warning → name → … → appearance → review → generating (the persona-only subset). Reuses the existing per-step views **and the existing `GeneratingView`**.
- After Review, push `.generating` and fire `onboardCreatePersona` (unchanged server-side), tracked by the existing `PendingPersonaJobStore` + `PersonaJobObserver` — essentially today's `OnboardingViewModel.generate()` path, now reached only from Settings.
- `GeneratingView` gets: an explicit "~2 min" expectation, alive progress (already present), and a **cancel** button → tears down the job, returns to chat, leaves the current persona/chat intact.
- On `.readyAfterCreate`: reveal → replace `persona/main` with the new persona, clear the old chat thread (fresh-start), hydrate images. The **old persona is preserved until this success point** (cancel/failure is non-destructive).
- The existing cold-launch recovery (`pendingCreateSeed` in `RootHost`) continues to work for a kill mid-create, resuming the job. `sendPersonaReadyPush` still fires if the user backgrounds the app during the wait.

### Gating (free-once + paywall)

- The Settings "Create your own" row is **always visible**.
- First custom create is **free**, gated on the existing lifetime counter `users/{uid}.personasCreated == 0` (survives data-delete; bumped by `onboardCreatePersona`, *not* by `selectPresetPersona`).
- Once `personasCreated >= 1`, tapping "Create your own" presents the **paywall** (`StoreKitService` / existing `showPaywall`). Subscribers proceed; non-subscribers are blocked at the paywall.
- The free-tier **10-message cap is unchanged and orthogonal** — creating a persona (preset or custom) neither grants nor resets messages. This prevents farming free messages by re-creating personas.

## Components touched

**iOS (Swift):**
- `Features/Onboarding/` — split into **first-run** (age-gate → choose-persona → palette → notify) and **create-persona** (name → … → review) flows; new `PersonaPickerView` (grid) + `PersonaPreviewView` ("Meet [name]"). Remove the blocking `GeneratingView` from the forced path.
- New `PresetPersonaRepository` (reads `presetPersonas`, caches).
- `FirebasePersonaBackend` / `PersonaService` — add `selectPresetPersona`; keep `onboardCreatePersona` for Flow B.
- `OnboardingViewModel` — Flow B reuses today's blocking `generate()` + `GeneratingView`, now reached only from Settings; add **cancel** + replace-on-success (clear old chat) + preserve-current-on-cancel/failure.
- `RootHost` / `AppRouter` — first-run now routes through the new Flow A; unchanged routing contract (`onboardingCompleted`).
- `SettingsSheet` — "Create your own" row with free-once/paywall gating + a "switch persona / browse personas" entry (re-open the picker).
- Non-blocking "creating…" / "ready" banner component.

**Cloud Functions (TypeScript):**
- New `selectPresetPersona` callable (fast: copy descriptor + resolve TZ + seed lifeClock).
- New admin script to generate + freeze the 10 presets into `presetPersonas/` + `presets/` Storage.
- `onboardCreatePersona` — **unchanged**.
- Firestore/Storage rules: `presetPersonas` and `presets/` are **public-read, no client write**.

## Data flow

```
First launch (Flow A):
  age gate → grid (reads presetPersonas) → Meet[name] → Start chatting
    → selectPresetPersona(presetId) [server: copy→persona/main, resolve TZ, seed lifeClock]
    → PersonaRepository.save + hydrate shared images → markOnboardingCompleted → .chat

Create your own (Flow B), from Settings:
  paywall gate (if personasCreated≥1) → replacement warning → name…review
    → .generating (blocking, cancellable) + onboardCreatePersona
    → on success: reveal → replace persona/main + clear old chat → hydrate
    (cancel/failure → back to chat, current persona intact)
```

## Error handling & edge cases

- **`presetPersonas` fetch fails** (offline at first launch): show cached copy if present; otherwise a small bundled fallback (at minimum 1F/1M) so first-run never dead-ends. The grid must never block on the network.
- **Shared image fails to hydrate**: chat still works (descriptor present); avatar falls back to the existing `PersonaImage` monogram placeholder until the cached/shared image loads. (This placeholder already exists and is acceptable *here* because it's transient on a real persona, not an empty reveal.)
- **`selectPresetPersona` fails**: surface a retry; do not mark onboarding complete until `persona/main` + SwiftData are written.
- **Flow B generation fails / cancelled**: keep the current persona + chat fully intact (old persona is only deleted on *success*); surface "couldn't create [name], try again" (existing `.failed` handling) with the existing pending-job retry.
- **Kill mid Flow-B**: existing `PendingPersonaJobStore` recovery resumes the job on next launch; replacement only commits on success.
- **Switching presets after selection**: re-opening the picker and choosing another runs `selectPresetPersona` again (overwrite), consistent with the existing single-persona model; does **not** touch `personasCreated`.

## Testing

- **Cloud**: unit-test `selectPresetPersona` (descriptor copy, TZ resolution, lifeClock seed, no `personasCreated` bump). Admin generation script verified manually against the 10 inputs.
- **Swift**: 
  - `AppRouter`/Flow-A: selecting a preset routes to `.chat` with the persona saved.
  - Gating: `personasCreated == 0` → free create; `>= 1` → paywall.
  - Flow B: after Review → `.generating` (blocking, cancellable); on success replaces `persona/main` + clears old chat; cancel/failure leaves current persona intact.
  - Preset fetch failure → bundled fallback path.
  - Message cap unaffected by create/select.
- **Manual / App Review dry-run**: from cold launch, confirm the user reaches a working chat in seconds with no spinner; confirm "Create your own" returns to chat immediately and never shows a blocking generate screen.

## Open questions / risks

- **Backstory coherence**: generated backstories must be reviewed so each persona's hometown/career/quirks line up with the authored hook (e.g. Marcus = Atlanta, ex-athlete). Locked at freeze time.
- **Voice**: presets use a standard ElevenLabs voice (no per-persona clone). Confirm voice selection mapping per preset (out of scope detail; default acceptable for v1).
- **Flow B = blocking** (decided). Residual, non-zero App-Review risk: a reviewer who navigates Settings → Create your own → past the paywall/warning could still see a ~2-min generate screen. Mitigations specced (off forced path, user-initiated, "~2 min" expectation, alive progress, cancellable). If a future rejection cites this path, the fallback is to flip Flow B to background (the swap machinery is described in git history of this spec) — but per current decision we ship blocking.
- **Shared signed-URL expiry**: preset images use shared Storage — confirm long-lived/public URLs (or a refresh path) so grid thumbnails don't expire. Public-read `presets/` avoids per-uid signed-URL churn.
```
