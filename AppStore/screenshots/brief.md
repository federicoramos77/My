# My — App Store Brief

## Detected platforms
- **iPhone** — universal iOS target (build settings list `TARGETED_DEVICE_FAMILY = 1,2`), but per user direction the App Store listing ships **iPhone screenshots only**. 6 hero screens.

Skipped:
- iPad — supported in code but excluded from the marketing pipeline this run.
- Mac (Designed for iPad on Mac) — `SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = YES` only, not a native Mac build.

## Main features (grounded in code/UI)

- **Texting-style AI persona** — bubble-paced chat that arrives like real messages (server-emitted whole bubbles, locally paced) via the `chat` callable + `ChatReducer` typing/thinking states.
- **Customisable persona** — at onboarding the user picks relationship type (friend / partner / mentor), personality traits, interests, texting style + frequency, palette, and an appearance prompt. The persona stays consistent thereafter.
- **AI-generated portrait + full-body** — a reference sheet is generated server-side (Replicate, gpt-image-2) and a portrait + full-body are derived from it; both render inline in chat, settings, and a zoomable photos screen.
- **Persona-sent photos in chat** — the persona can send POV ("here's my view") or selfie images as chat-time messages. Bytes live on-device only.
- **On-device memory system** — up to 50 user-facts (pinned by user or auto-extracted by the persona); importance dots and source badges; full delete-all and per-item controls.
- **Palette + per-persona accent** — accent hue is user-selectable; the entire UI tints to that hue.
- **Privacy-first** — chat messages, generated chat-time images, and memories live in SwiftData on-device. Only the persona descriptor and reference image leave the device.

## Narrative arc

Customise personality → Customise interests → Reveal (Meet Mira) → Use (texting Mira with POVs + emoji) → Variety (a different persona, selfie attachment) → They know you (memories). The six screens read top-to-bottom as the customise-to-use journey, with two onboarding shots up front so the customisation pitch lands before the chat hero, and a second chat slot showing that this isn't a one-persona app.

## Screens — iPhone

### 01 — personality
**View:** `PersonaPersonalityView` (`My/Features/Onboarding/PersonaPersonalityView.swift`)
**Preview source:** `My/AppStorePreviews/iPhone/PersonaPersonalityView+AppStore.swift` (index 0 — "AppStore – Personality")
**What it shows:** "How would you describe them?" chip selector with **4 randomly-chosen traits** highlighted in pink (varies per render — the last render landed on Ambitious / Sarcastic / Supportive / Mysterious), the remaining 14 traits dimmed. Bold serif title, "4 selected" footer, and the "Continue" CTA. Front-loads the customisation pitch.
**Suggested headline copy:**
- DESIGN THE ONE YOU TALK TO
- YOU PICK WHO THEY ARE
- THEIRS BY DESIGN

### 02 — interests
**View:** `PersonaInterestsView` (`My/Features/Onboarding/PersonaInterestsView.swift`)
**Preview source:** `My/AppStorePreviews/iPhone/PersonaInterestsView+AppStore.swift` (index 0 — "AppStore – Interests")
**What it shows:** "What are they into?" chip selector with **5 randomly-chosen interests** highlighted in pink (last render: Photography / Reading / Hiking / Cooking / Sports), the remaining 16 dimmed. Same chip pattern as slot 1 but with concrete things — reinforces that you're shaping a whole person, not just toggling a vibe.
**Suggested headline copy:**
- THEY HAVE A LIFE
- HOBBIES, OPINIONS, FAVES
- DESIGNED FROM THE INSIDE

### 03 — persona-ready
**View:** `DoneView` (`My/Features/Onboarding/DoneView.swift`)
**Preview source:** `My/AppStorePreviews/iPhone/DoneView+AppStore.swift` (index 0 — "AppStore – Persona ready")
**What it shows:** "Meet Mira" — full-body generated portrait, circular headshot inset, italic tagline ("Junior product designer at a small startup. Always orders her coffee black."), and a single "Say hi to Mira" CTA. The reveal moment.
**Suggested headline copy:**
- MEET YOUR PERSON
- GENERATED, JUST FOR YOU
- ONE-OF-A-KIND, FROM SCRATCH

### 04 — chat (Mira + POV)
**View:** `ChatView` (`My/Features/Chat/ChatView.swift`)
**Preview source:** `My/AppStorePreviews/iPhone/ChatView+AppStore.swift` (index 0 — "AppStore – Chat")
**What it shows:** Mid-evening exchange with Mira. Persona portrait pinned in the nav bar, a **full-bleed sunset POV photo** ("look at the sky right now from my balcony 🌅") followed by a double-bubble exchange: "come over then 😏" → "tempting" → "what are you making for dinner?". Demonstrates double bubbles, emoji, and persona-sent POV image attachments in a single shot.
**Suggested headline copy:**
- A FRIEND WHO TEXTS FIRST
- PHOTOS, JOKES, ALL OF IT
- THEY MESSAGE LIKE A PERSON

### 05 — chat (John + selfie)
**View:** `ChatView` (`My/Features/Chat/ChatView.swift`)
**Preview source:** `My/AppStorePreviews/iPhone/ChatView+AppStore.swift` (index 1 — "AppStore – Chat selfie")
**What it shows:** A different persona — **John**, the male example-4 — pinned in the nav bar, a **full-bleed post-gym kitchen selfie** ("just got back from the gym, finally tried that new coffee place 😅"), then user reactions ("okay look at you 💪" / "I haven't even left the house") and John's playful "lol / you said the same thing last saturday 😂". Sells two ideas in one shot: (a) the app makes different personas, not just one, and (b) selfies join POVs as a real chat-time attachment.
**Suggested headline copy:**
- NOT A CHATBOT, A PERSON
- ANY PERSONA YOU DESIGN
- SELFIES, BANTER, BACK-AND-FORTH

### 06 — memories
**View:** `MemoriesListView` (`My/Features/Settings/MemoriesListView.swift`)
**Preview source:** `My/AppStorePreviews/iPhone/MemoriesListView+AppStore.swift` (index 0 — "AppStore – Memories")
**What it shows:** Populated memory list — pinned "Lives in Lisbon, Portugal", auto "Has a dog named Maple", coffee preference, with importance dots and source badges. "Your persona keeps up to 50 memories about you" footer.
**Suggested headline copy:**
- THEY ACTUALLY REMEMBER
- SO YOU NEVER REPEAT YOURSELF
- 50 THINGS, KEPT ON-DEVICE

## Notes for the renderer

- Preview Swift files live in `My/AppStorePreviews/iPhone/` (not `AppStore/Previews/iPhone/`) because the Xcode project uses Xcode 16+ synchronized file groups rooted at `My/`. Files outside `My/` are not automatic target members. All files are `#if DEBUG` so they don't ship.
- Rendered PNGs are 689×1500 — the default `RenderPreview` canvas. An explicit `.frame(width: 1170, height: 2532)` on the preview view leaves the snapshot region at 689×1500 while expanding the view, so the visible region became a near-empty top-left slice. Downstream decoration/resize must upscale to Apple's App Store minimums (1290×2796 for 6.9", 1170×2532 for 6.1").
- Persona portrait + full-body inject via `AppStorePreviewHost.makePersonaRepo(persona:assets:)`. Slots 3, 4 use `PersonaAssets.mira` (`example-1-headshot|fullbody`); slot 5 uses `PersonaAssets.john` (`example-4-headshot|fullbody`). Without that injection, the chat header, photos screen, and persona-ready reveal fall back to the `PersonaMark` glyph.
- Chat-time image attachments use raw PNG bytes from `Assets.xcassets/Chats/...` injected into `ChatMessage.imageData`. Slot 4 uses `Chats/povs/02-persona-pov` (sunset balcony); slot 5 uses `Chats/selfies/01-chad-selfie` (which visually matches the John portrait — same curly hair + beard).
- `ChatView` opens scrolled to the bottom. The hero attachment in each chat fixture must live in the last ~6 messages — anything earlier is above the fold in the snapshot.
- The chat host is recreated locally (`AppStoreChatHost` inside `ChatView+AppStore.swift`) because `ChatPreviewHost` in `ChatView.swift` is `private` and can't be reused across files.

## Caveats

- Build was verified with `mcp__xcode__BuildProject` → green. Previews compile.
- All 6 PNGs rendered via `mcp__xcode__RenderPreview` and live in `AppStore/screenshots/iphone/`. MD5s verified unique per render — no temp-file collision.
- Source content is **689×1500** (RenderPreview default canvas). The downstream decoration/resize step must upscale to ASC minimums.
- Slots 1 and 2 randomise their selection per render (`.shuffled().prefix(4)` and `.prefix(5)` respectively); re-rendering will produce a different chip selection, which is intentional — it demonstrates that the user picks from a real catalog of 18 traits / 21 interests.
- The slot-4 chat preview opens scrolled to the bottom. The top portion of the conversation — opening "okay so / I finally tried the bookshop café ☕" run with its coffee-mug POV photo — is above the visible fold. If you want that visible in the hero shot, consider pinning the scroll position via a wrapper or rendering at a taller canvas; the conversation fixture has both halves.
