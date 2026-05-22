# Onboarding Persona Notes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an optional free-text "notes" step to onboarding that captures anything the structured pickers miss (e.g. "fan of Real Madrid", "loves true crime podcasts") and threads it into both the one-time backstory generation and every chat/proactive system prompt.

**Architecture:** A new `notes` string flows from a new `PersonaNotesView` onboarding step → `PersonaInput`/`Snapshot` → the `onboardCreatePersona` callable, where it is validated, stored on the persona doc, and folded into the backstory prompt. It also round-trips Firestore → iOS `Persona` → SwiftData → the chat/proactive persona-context payloads → `buildSystemPrompt`, so specific facts stay true in conversation.

**Tech Stack:** SwiftUI (iOS 26.2), SwiftData, Firebase Functions (TypeScript), OpenAI/Replicate server-side. Cloud tests use `node:test`; iOS uses Swift Testing.

**Reference spec:** `docs/superpowers/specs/2026-05-22-onboarding-persona-notes-design.md`

---

## File Structure

**Cloud (TypeScript, run from `cloud-functions-my/functions/`):**
- Modify `src/persona/types.ts` — add `notes` to `PersonaInput` + `PersonaDoc`.
- Modify `src/persona/onboardCreatePersona.ts` — validate + return `notes`.
- Modify `src/persona/generateBackstory.ts` — fold `notes` into the prompt.
- Modify `src/chat/types.ts` — add `notes?` to `PersonaContext`.
- Modify `src/chat/buildSystemPrompt.ts` — render the notes fact line.
- Modify `src/chat/buildSystemPrompt.test.ts` — assert render/absence.
- Modify `src/proactive/validateProactiveContext.ts` — carry `notes` through.

**iOS (Swift):**
- Modify `My/Models/PersonaInput.swift` — `notes` field, `trimmedNotes`, snapshot.
- Modify `My/Models/Persona.swift` — `notes: String?`.
- Modify `My/Features/Onboarding/OnboardingViewModel.swift` — `.notes` step, progress indices, `seed`.
- Modify `My/Features/Onboarding/OnboardingFlow.swift` — wire `.notes` destination.
- Create `My/Features/Onboarding/PersonaNotesView.swift` — the new step UI.
- Modify `My/Features/Onboarding/PersonaReviewView.swift` — optional notes row.
- Modify `My/Services/PersonaJobObserver.swift` — parse `notes` from the doc.
- Modify `My/Persistence/PersonaEntity.swift` — persist `notes`.
- Modify `My/Services/FirebaseChatStreamer.swift` — include `notes` in chat payload.
- Modify `My/Services/ProactiveDTO.swift` — include `notes` in proactive payload.

**Ordering rationale:** Cloud first (Tasks 1–4) — the wire contract and server behavior are the foundation and have fast unit tests. Then iOS capture (Tasks 5–7), then iOS read-back/persistence (Tasks 8–10), then the chat/proactive payloads (Task 11). Build the iOS app once at the end (Task 12).

---

## Task 1: Add `notes` to the cloud wire types

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/types.ts`

- [ ] **Step 1: Add `notes` to `PersonaInput`**

In `interface PersonaInput`, add `notes` right after `appearancePrompt`:

```typescript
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
  /** Optional free-text the user typed about the persona during onboarding
   *  ("fan of Real Madrid", "loves true crime podcasts"). 0–280 chars.
   *  Empty string when the user skipped the step. */
  notes: string;
  /** IANA timezone the iOS client read off the user's device. Used as a
   *  fallback when `backstory.currentCity` doesn't resolve to a known city. */
  userTimezone: string;
}
```

- [ ] **Step 2: Add `notes` to `PersonaDoc`**

In `interface PersonaDoc`, add the optional field after `appearancePrompt`:

```typescript
  appearancePrompt: string;
  /** Optional free-text notes captured at onboarding. Absent on personas
   *  created before this field landed. */
  notes?: string;
  backstory?: PersonaBackstory;
```

- [ ] **Step 3: Verify it compiles**

Run: `cd cloud-functions-my/functions && npm run build`
Expected: `tsc` exits 0 (no type errors).

- [ ] **Step 4: Commit**

```bash
cd cloud-functions-my/functions && git add src/persona/types.ts && git commit -m "Add notes field to persona wire types"
```

---

## Task 2: Validate, store, and return `notes` in onboardCreatePersona

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/onboardCreatePersona.ts`

- [ ] **Step 1: Parse and validate `notes` in `validate()`**

In `validate()`, after the `appearance` block and before the `userTimezone` block, add:

```typescript
  const notes = String(data.notes ?? "").trim();
  if (notes.length > 280) {
    throw new HttpsError(
      "invalid-argument",
      "notes must be 0–280 chars."
    );
  }
```

- [ ] **Step 2: Include `notes` in the returned `PersonaInput`**

In the `return { ... }` object at the end of `validate()`, add `notes` after `appearancePrompt`:

```typescript
    appearancePrompt: appearance,
    notes,
    userTimezone,
```

- [ ] **Step 3: Verify it builds**

Run: `cd cloud-functions-my/functions && npm run build`
Expected: `tsc` exits 0.

Note: `notes` is persisted onto the persona doc automatically — `runOnboard` writes `docRef.set({...input, ...})`, which now includes `notes`. No additional write needed.

- [ ] **Step 4: Commit**

```bash
cd cloud-functions-my/functions && git add src/persona/onboardCreatePersona.ts && git commit -m "Validate and persist persona notes in onboardCreatePersona"
```

---

## Task 3: Fold `notes` into the backstory prompt

**Files:**
- Modify: `cloud-functions-my/functions/src/persona/generateBackstory.ts`

- [ ] **Step 1: Add the notes line to the prompt array**

In `generateBackstory`, the `prompt` array begins with persona facts. Add a conditional notes line right after the `Interests:` line. Replace:

```typescript
    `Personality: ${traits || "(unspecified)"}.`,
    `Interests: ${interests || "(unspecified)"}.`,
    `Variation seed (use to vary names and details across re-rolls; do not mention): ${salt}.`,
```

with:

```typescript
    `Personality: ${traits || "(unspecified)"}.`,
    `Interests: ${interests || "(unspecified)"}.`,
    input.notes ?
      `Additional details the user gave about this person (weave in naturally where it fits, do not restate verbatim): ${input.notes}.` :
      "",
    `Variation seed (use to vary names and details across re-rolls; do not mention): ${salt}.`,
```

(An empty string in the array is harmless — the array is joined with `"\n"`; an extra blank line in the prompt has no effect.)

- [ ] **Step 2: Verify it builds**

Run: `cd cloud-functions-my/functions && npm run build`
Expected: `tsc` exits 0.

- [ ] **Step 3: Commit**

```bash
cd cloud-functions-my/functions && git add src/persona/generateBackstory.ts && git commit -m "Fold persona notes into backstory generation prompt"
```

---

## Task 4: Inject `notes` into the chat system prompt (TDD)

**Files:**
- Modify: `cloud-functions-my/functions/src/chat/types.ts`
- Modify: `cloud-functions-my/functions/src/chat/buildSystemPrompt.ts`
- Test: `cloud-functions-my/functions/src/chat/buildSystemPrompt.test.ts`

- [ ] **Step 1: Write the failing tests**

In `buildSystemPrompt.test.ts`, add these two tests at the end of the file:

```typescript
test("renders the notes fact line when persona.notes is set", () => {
  const out = buildSystemPrompt(
    {...persona, notes: "lifelong fan of Real Madrid"},
    [], [], 4, sameTzContext
  );
  assert.match(out, /Also true about you: lifelong fan of Real Madrid\./);
});

test("omits the notes line when persona.notes is empty or undefined", () => {
  const out = buildSystemPrompt(persona, [], [], 4, sameTzContext);
  assert.doesNotMatch(out, /Also true about you:/);
});
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `cd cloud-functions-my/functions && npx tsx --test src/chat/buildSystemPrompt.test.ts`
Expected: the two new tests FAIL (the "Also true about you" line is never produced; the type also lacks `notes`).

If `tsx` is unavailable, run: `npm run build && node --test lib/chat/buildSystemPrompt.test.js`. Use whichever the repo's other test commands use; check `package.json` `scripts.test`.

- [ ] **Step 3: Add `notes` to `PersonaContext`**

In `src/chat/types.ts`, in `interface PersonaContext`, add after `interests`:

```typescript
export interface PersonaContext {
  displayName: string;
  relationship: Relationship;
  age?: number;
  gender: Gender;
  personalityTraits: string[];
  interests: string[];
  textingStyle: TextingStyle;
  textingFrequency: TextingFrequency;
  /** Optional free-text notes captured at onboarding. */
  notes?: string;
  backstory?: PersonaBackstory;
}
```

- [ ] **Step 4: Render the notes line in `buildSystemPrompt`**

In `buildSystemPrompt.ts`, find the existing lines that compute `interests` and emit the opening identity lines. After:

```typescript
  const traits = persona.personalityTraits.join(", ");
  const interests = persona.interests.join(", ");
```

add:

```typescript
  const notesLine = persona.notes && persona.notes.trim().length > 0 ?
    `Also true about you: ${persona.notes.trim()}.` :
    "";
```

Then in the returned array, add `notesLine` right after the `interests` line:

```typescript
    traits ? `Your personality: ${traits}.` : "",
    interests ? `You care about: ${interests}.` : "",
    notesLine,
    "",
```

(`notesLine` is `""` when absent and is dropped by the existing `.filter((line) => line !== "")`.)

- [ ] **Step 5: Run the tests to verify they pass**

Run: `cd cloud-functions-my/functions && npx tsx --test src/chat/buildSystemPrompt.test.ts`
Expected: all tests PASS, including the two new ones.

- [ ] **Step 6: Commit**

```bash
cd cloud-functions-my/functions && git add src/chat/types.ts src/chat/buildSystemPrompt.ts src/chat/buildSystemPrompt.test.ts && git commit -m "Inject persona notes into chat system prompt"
```

---

## Task 5: Carry `notes` through the proactive context validator

**Files:**
- Modify: `cloud-functions-my/functions/src/proactive/validateProactiveContext.ts`

- [ ] **Step 1: Pass `notes` into the constructed `PersonaContext`**

In `validateContextBundle`, in the `const persona: PersonaContext = { ... }` object, add `notes` after `interests` (mirroring how it's read leniently — proactive never rejects on it):

```typescript
    interests: Array.isArray(p.interests) ? p.interests.map(String) : [],
    notes: typeof p.notes === "string" ? p.notes.trim() : undefined,
    textingStyle: p.textingStyle as TextingStyle,
    textingFrequency: p.textingFrequency as TextingFrequency,
```

- [ ] **Step 2: Verify it builds**

Run: `cd cloud-functions-my/functions && npm run build`
Expected: `tsc` exits 0.

- [ ] **Step 3: Run lint**

Run: `cd cloud-functions-my/functions && npm run lint`
Expected: eslint exits 0.

- [ ] **Step 4: Commit**

```bash
cd cloud-functions-my/functions && git add src/proactive/validateProactiveContext.ts && git commit -m "Carry persona notes through proactive context validation"
```

---

## Task 6: Add `notes` to `PersonaInput` and its snapshot

**Files:**
- Modify: `My/Models/PersonaInput.swift`

- [ ] **Step 1: Add the stored property and trimmed accessor**

After `var appearancePrompt: String = ""` add:

```swift
    var appearancePrompt: String = ""
    var notes: String = ""
```

After the `trimmedAppearance` computed property add:

```swift
    var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }
```

- [ ] **Step 2: Add `notes` to `snapshot`**

In the `snapshot` computed property, add `notes: trimmedNotes` after `appearancePrompt`:

```swift
            appearancePrompt: trimmedAppearance,
            notes: trimmedNotes
```

- [ ] **Step 3: Add `notes` to the `Snapshot` struct**

In `struct Snapshot`, add after `appearancePrompt`:

```swift
        let appearancePrompt: String
        let notes: String
```

Note: `isValid` is intentionally NOT changed — the notes step is optional.

- [ ] **Step 4: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add My/Models/PersonaInput.swift && git commit -m "Add optional notes to PersonaInput"
```

---

## Task 7: Add the `.notes` onboarding step and progress indices

**Files:**
- Modify: `My/Features/Onboarding/OnboardingViewModel.swift`

- [ ] **Step 1: Add the enum case**

In `enum OnboardingStep`, add `case notes` after `case interests`:

```swift
    case interests
    case notes
    case style
```

- [ ] **Step 2: Bump total steps and renumber `progressIndex`**

Replace the `extension OnboardingStep` body's `totalProgressSteps` and `progressIndex` with:

```swift
extension OnboardingStep {
    static let totalProgressSteps: Int = 10

    var progressIndex: Int {
        switch self {
        case .ageGate: return 1
        case .name: return 2
        case .relationship: return 3
        case .personality: return 4
        case .interests: return 5
        case .notes: return 6
        case .style: return 7
        case .palette: return 8
        case .appearance: return 9
        case .review: return 10
        case .generating, .done, .notify: return 0
        }
    }
}
```

- [ ] **Step 3: Seed `notes` in `seed(input:)`**

In `func seed(input snapshot:)`, add after the `appearancePrompt` line:

```swift
        input.appearancePrompt = snapshot.appearancePrompt
        input.notes = snapshot.notes
```

- [ ] **Step 4: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add My/Features/Onboarding/OnboardingViewModel.swift && git commit -m "Add .notes onboarding step and renumber progress indices"
```

---

## Task 8: Create `PersonaNotesView`

**Files:**
- Create: `My/Features/Onboarding/PersonaNotesView.swift`

- [ ] **Step 1: Write the view**

This mirrors `PersonaAppearanceView` but Continue is always enabled and moderation runs only when the trimmed note is non-empty.

```swift
import SwiftUI

struct PersonaNotesView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(ModerationService.self) private var moderation
    @FocusState private var focused: Bool
    @State private var isChecking = false
    @State private var moderationError: String?
    let onNext: () -> Void

    private let maxLength = 280

    var body: some View {
        @Bindable var input = vm.input
        OnboardingScreen(
            step: OnboardingStep.notes.progressIndex,
            title: "Anything else?",
            subtitle: "Optional. Add anything that makes them them — a team they support, something they love, a quirk."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $input.notes)
                    .focused($focused)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(minHeight: 140)
                    .background(Theme.Ink.card)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Theme.Ink.separator, lineWidth: 0.6)
                    )
                    .overlay(alignment: .topLeading) {
                        if input.notes.isEmpty {
                            Text("Fan of Real Madrid… loves true crime podcasts… terrible at cooking…")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.Ink.placeholder)
                                .padding(.top, 20)
                                .padding(.leading, 16)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: input.notes) { _, new in
                        if new.count > maxLength {
                            input.notes = String(new.prefix(maxLength))
                        }
                        if moderationError != nil { moderationError = nil }
                    }

                if let moderationError {
                    Text(moderationError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                HStack {
                    Spacer()
                    Text("\(input.notes.count)/\(maxLength)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Ink.textTertiary)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    focused = true
                }
            }
        } footer: {
            PrimaryButton(
                title: isChecking ? "Checking…" : "Continue",
                isEnabled: !isChecking,
                action: handleContinue
            )
        }
    }

    private func handleContinue() {
        focused = false
        let trimmed = vm.input.trimmedNotes
        guard !trimmed.isEmpty else {
            onNext()
            return
        }
        isChecking = true
        moderationError = nil
        Task {
            defer { isChecking = false }
            do {
                try await moderation.check(trimmed)
                onNext()
            } catch let ModerationError.flagged(categories) {
                HapticFeedback.error()
                moderationError = "This note can't be used"
                    + (categories.isEmpty ? "." : " (\(categories.joined(separator: ", "))).")
                    + " Please revise it and try again."
            } catch {
                // Fail open: don't block onboarding on a flaky moderation
                // round-trip — the server does its own filtering downstream.
                onNext()
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaNotesView(onNext: {})
            .environment(OnboardingViewModel.preview())
            .environment(ModerationService())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
```

- [ ] **Step 2: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add My/Features/Onboarding/PersonaNotesView.swift && git commit -m "Add PersonaNotesView onboarding step"
```

---

## Task 9: Wire `.notes` into the onboarding flow

**Files:**
- Modify: `My/Features/Onboarding/OnboardingFlow.swift`

- [ ] **Step 1: Repoint Interests → Notes and add the Notes destination**

In `destinationView(for:)`, change the `.interests` case to push `.notes`, and add a `.notes` case that pushes `.style`:

```swift
        case .interests:
            PersonaInterestsView { path.append(.notes) }
        case .notes:
            PersonaNotesView { path.append(.style) }
        case .style:
            PersonaStyleView { path.append(.palette) }
```

- [ ] **Step 2: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add My/Features/Onboarding/OnboardingFlow.swift && git commit -m "Wire .notes step into onboarding flow"
```

---

## Task 10: Show notes in the Review screen

**Files:**
- Modify: `My/Features/Onboarding/PersonaReviewView.swift`

- [ ] **Step 1: Add a conditional notes row**

In the `VStack` of summary rows, after the `summaryRow(label: "Looks like", ...)` line, add:

```swift
                summaryRow(label: "Looks like", value: vm.input.trimmedAppearance, multiline: true)
                if !vm.input.trimmedNotes.isEmpty {
                    summaryRow(label: "Notes", value: vm.input.trimmedNotes, multiline: true)
                }
```

- [ ] **Step 2: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add My/Features/Onboarding/PersonaReviewView.swift && git commit -m "Show optional notes row in onboarding review"
```

---

## Task 11: Add `notes` to the iOS `Persona` model and Firestore parse

**Files:**
- Modify: `My/Models/Persona.swift`
- Modify: `My/Services/PersonaJobObserver.swift`

- [ ] **Step 1: Add `notes` to `Persona`**

In `struct Persona`, add the stored property after `appearancePrompt`:

```swift
    var appearancePrompt: String
    /// Optional free-text notes captured at onboarding. `nil` for personas
    /// created before this field landed (not backfilled, same policy as
    /// `backstory` and `timezone`).
    var notes: String? = nil
```

Place it in the member-wise call sites that follow. Because `notes` has a default (`nil`), the existing `Persona(...)` call in `static let preview` does not need updating, but add `notes: "huge Real Madrid fan"` to `preview` for coverage (insert after the `appearancePrompt:` argument):

```swift
        appearancePrompt: "warm smile, brown hair, soft lighting, candid",
        notes: "huge Real Madrid fan",
```

- [ ] **Step 2: Parse `notes` in `PersonaJobObserver.persona(from:)`**

In `persona(from:)`, after the line `let interests = (data["interests"] as? [String]) ?? []`, add:

```swift
        let interests = (data["interests"] as? [String]) ?? []
        let notes = data["notes"] as? String
```

Then in the `return Persona(...)` call, add `notes: notes` after the `appearancePrompt:` argument:

```swift
            appearancePrompt: appearancePrompt,
            notes: notes,
            backstory: backstory,
```

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add My/Models/Persona.swift My/Services/PersonaJobObserver.swift && git commit -m "Add notes to Persona model and Firestore parse"
```

---

## Task 12: Persist `notes` in `PersonaEntity`

**Files:**
- Modify: `My/Persistence/PersonaEntity.swift`

- [ ] **Step 1: Add the stored property**

After `var appearancePrompt: String` add:

```swift
    var appearancePrompt: String
    /// Optional free-text notes mirrored from the persona doc; `nil` for rows
    /// written before this field was introduced.
    var notes: String?
```

- [ ] **Step 2: Add `notes` to the designated initializer**

Add a parameter after `appearancePrompt: String,` in the `init(...)` signature:

```swift
        appearancePrompt: String,
        notes: String?,
```

and the assignment after `self.appearancePrompt = appearancePrompt`:

```swift
        self.appearancePrompt = appearancePrompt
        self.notes = notes
```

- [ ] **Step 3: Pass `notes` in `convenience init(from:)`**

In `convenience init(from persona:)`'s `self.init(...)` call, add after `appearancePrompt: "",`:

```swift
            appearancePrompt: "",
            notes: nil,
```

(The real value is set immediately after by the `update(from:)` call.)

- [ ] **Step 4: Set `notes` in `update(from:)`**

After `appearancePrompt = persona.appearancePrompt`:

```swift
        appearancePrompt = persona.appearancePrompt
        notes = persona.notes
```

- [ ] **Step 5: Map `notes` in `toPersona()`**

In the `return Persona(...)` call, add after `appearancePrompt: appearancePrompt,`:

```swift
            appearancePrompt: appearancePrompt,
            notes: notes,
```

- [ ] **Step 6: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add My/Persistence/PersonaEntity.swift && git commit -m "Persist persona notes in SwiftData entity"
```

---

## Task 13: Include `notes` in the chat and proactive payloads

**Files:**
- Modify: `My/Services/FirebaseChatStreamer.swift`
- Modify: `My/Services/ProactiveDTO.swift`

- [ ] **Step 1: Add `notes` to the chat persona dictionary**

In `FirebaseChatStreamer.personaContextDictionary(_:)`, after the `if let age = persona.age { ... }` block and before the backstory block, add:

```swift
        if let age = persona.age {
            dict["age"] = age
        }
        if let notes = persona.notes, !notes.isEmpty {
            dict["notes"] = notes
        }
        if let backstory = persona.backstory {
            dict["backstory"] = backstoryDictionary(backstory)
        }
```

- [ ] **Step 2: Add `notes` to `PersonaContextDTO`**

In `ProactiveDTO.swift`, in `struct PersonaContextDTO`, add after `let interests: [String]`:

```swift
    let interests: [String]
    let notes: String?
```

and in `init(_ persona: Persona)`, after `self.interests = persona.interests`:

```swift
        self.interests = persona.interests
        self.notes = persona.notes
```

- [ ] **Step 3: Commit**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add My/Services/FirebaseChatStreamer.swift My/Services/ProactiveDTO.swift && git commit -m "Include persona notes in chat and proactive payloads"
```

---

## Task 14: Build the iOS app and fix any compile errors

**Files:**
- None (verification only).

- [ ] **Step 1: Build for the simulator**

Run:

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'generic/platform=iOS Simulator' build
```

Expected: `** BUILD SUCCEEDED **`.

If the build fails, the most likely cause is a `Persona(...)` or `PersonaEntity(...)` call site missing the new argument — `xcodebuild` will name the file and line. Fix each call site to pass `notes` (use `nil` where no value is available), then rebuild.

Note: `Persona.notes` and `PersonaEntity.notes` are optional, so most call sites compile without changes; only the designated `PersonaEntity.init` (no default) requires the new argument, which Task 12 already handles.

- [ ] **Step 2: Commit any fixes**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add -A && git commit -m "Fix call sites for persona notes field"
```

(Skip this commit if the build succeeded with no further edits.)

---

## Task 15: Full verification

**Files:**
- None (verification only).

- [ ] **Step 1: Run the cloud test suite**

Run: `cd cloud-functions-my/functions && npm run lint && npm run build`
Then run the test runner the repo uses (check `package.json` `scripts.test`); ensure `buildSystemPrompt.test.ts` passes.
Expected: lint clean, `tsc` clean, all tests pass.

- [ ] **Step 2: Run the iOS test suite**

Run:

```bash
xcodebuild -project /Users/federico/Projects/SwiftProjects/My/My.xcodeproj \
  -scheme My -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
```

Expected: `** TEST SUCCEEDED **`.

- [ ] **Step 3: Manual smoke test (simulator)**

1. Launch onboarding. Confirm a new step "Anything else?" appears between Interests and Style, with a 6/10 progress indicator.
2. Leave it blank, tap Continue → proceeds to Style. Confirm Continue is enabled on a blank field.
3. Go back, type "huge Real Madrid fan", reach Review → confirm a "Notes" row shows the text.
4. Complete generation. Confirm no crash and the persona is created.

- [ ] **Step 4: Final commit (if any verification fixes were needed)**

```bash
cd /Users/federico/Projects/SwiftProjects/My && git add -A && git commit -m "Verification fixes for persona notes feature"
```

(Skip if nothing changed.)

---

## Self-Review Notes

- **Spec coverage:** UI step (Tasks 7–10), optional/always-enabled Continue + moderation-skip-on-empty (Task 8), `PersonaInput`/`Snapshot`/`seed` (Tasks 6–7), iOS `Persona` + Firestore parse (Task 11), `PersonaEntity` persistence (Task 12), chat payload (Task 13), proactive payload (Tasks 5 + 13), cloud validate+store (Task 2), backstory prompt (Task 3), chat system prompt + tests (Task 4), proactive validator (Task 5). All spec sections map to a task.
- **Field name consistency:** `notes` everywhere — Swift property, TS interfaces, Firestore doc key, payload dictionary key.
- **Optional semantics:** `isValid` untouched; Continue always enabled; moderation skipped when blank; `notes` optional/defaulted on both `Persona` and `PersonaEntity`.
