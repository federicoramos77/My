# My: translator context

## App: what it does and for whom

My is an iOS app (SwiftUI, dark-only) where the user creates one AI persona (friend, partner, mentor or sibling) that texts them like a real person. The chat is the only primary screen. The user picks a ready-made persona or builds a custom one (name, relationship, personality, interests, appearance, texting style, texting frequency, accent "vibe"), then chats, receives proactive texts and can ask for photos. The app is for adults only (age gate, 18+). Its store description calls it "Your Personal AI Companion" and says it is "an experimental companion app" whose persona is a simulation, not a real person.

Main features and screens:
- Welcome and onboarding: "my." welcome, age gate, relationship, personality, style, interests, notes, appearance, palette, review, generating screen (with a Live Activity), "Meet <name>" reveal, notification permission.
- Chat: message list, composer ("Message" placeholder), typing indicator, welcome banner ("Say hi to <name>"), camera for photos, "Jump to latest message".
- Chat delivery: a message that fails shows "Not delivered: ..." with a "Retry" button; a persona reply that fails shows "%@ couldn't reply" with "Try again"; a daily limit shows "%@ is taking a break. Try again tomorrow." (no error tone). Blocked messages show a content-policy error.
- Create persona (from Settings or Chat): warning screen, then the same creation flow as onboarding.
- Settings: Premium row, Vibe (accent palette), persona details, Texting frequency, Notifications status, Memories, Backstory, Persona photos, Privacy, Terms, Delete all data, Version.
- Premium paywall: messaging, more photos, more custom personas, auto-renewing subscriptions (Weekly and Yearly).
- Live Activity for persona creation (Lock Screen / Dynamic Island): "You can leave My. Follow progress on your Lock Screen."
- AI data sharing consent: a first-run screen ("Your choice about AI", "Agree & Continue") and a Settings row ("AI data sharing") that grants or withdraws permission for third-party AI services (Firebase, OpenAI, Replicate). Withdrawing shows "AI features are paused"; the copy names the providers, so keep them as Latin brand names.

## Voice and tone

- Warm, intimate, casual, short. The persona's messages are written as a friend would text, lowercase and informal. UI copy is plain and friendly, not corporate.
- Second person ("you", "your") is used throughout. Refer to the persona by name with "%@" or a pronoun, never "the AI" in the app UI, except in the legal and subscription copy ("conversations are processed by AI").
- Mostly neutral-casual, not formal. Keep the register of the target language's everyday texting or friendly UI, not a bureaucratic register. Use "tú / du / tu" style informal address where the language has one and the existing catalog uses it; check the existing translation of "Settings" or "Continue" in that locale for the register it already uses.
- Emoji: none in the English copy. Do not add emoji.
- Exclamation marks: none in the English copy. Do not add them.
- Ellipses: the app uses "…" (single character) in some loading copy ("Lighting the spark…", "Dreaming up a past…") and "..." in one ("This usually takes just a few minutes..."). Keep the ellipsis character the source uses.
- Em dashes "—" are used in several sentences (e.g. "not buried in the app", "Keep the conversation going"). Keep the same dash style.
- Curly apostrophe "’" appears in "Create a persona that’s uniquely yours."; straight "'" appears in most other strings. Keep each string's apostrophe as it is.
- Sentences often end with periods; short labels and buttons have no period.

## Where strings appear

- Buttons, toolbar items and nav titles ("Done", "Cancel", "Save", "Delete", "Continue", "Send", "Retake", "Not now", "OK", "Open settings"): very short. Keep the translation to one or two words where the language allows.
- Navigation titles ("Settings", "Notifications", "Texting frequency", "Vibe", "Memories", "Privacy", "Terms of Service"): short, title-style in the target language's convention.
- Segmented controls, option rows and chips (relationship: Friend, Partner, Mentor, Sibling; style: Casual, Formal, Warm, Playful, Dry; frequency: Rarely, Sometimes, A lot; gender: Woman, Man, Non-binary; age groups; hue names Coral, Amber, Sage, Sky, Iris, Rose; "Auto", "Pinned", "Active"): one or two words. Must fit a narrow pill or row.
- Section headers in uppercase ("VOICE", "HOW OFTEN %1$@ %2$@ FIRST", "HOW OFTEN THEY TEXT FIRST", "PERSONALIZED"): the source is ALL CAPS. Keep the target's uppercase form; short.
- Placeholders in text fields ("e.g. Lives in Lisbon", "Brown hair, soft smile, freckles…", "Fan of Real Madrid… loves true crime podcasts… terrible at cooking…", "Message"): examples of input. Keep them as example text, do not make them commands. Keep the ellipsis.
- Alerts and confirmation dialogs ("Delete \"%@\"?", "Forget everything?", "Delete all memories?", "Are you absolutely sure?"): the body text states the consequence; keep both lines consistent with the title. Destructive actions must be unambiguous.
- Error text ("Please try again.", "Couldn't save your preference", "Message can't be sent", "Not delivered", "Failed"): short, no blame.
- Onboarding and creation copy (multi-line body text under titles): full sentences. Preserve line breaks ("\n" in "They text first. They remember.\nThey're yours.").
- Chat: the welcome banner and the typing copy. The chat message bubbles themselves are produced by the persona and are not translated by this catalog.
- Notifications (system permission sheet copy is Apple's; the app's own copy is in NotifyView): "Let %@ text you", "Turn on notifications so %@'s texts reach you the moment they're sent".
- Live Activity (Lock Screen and Dynamic Island, very small): "We'll notify you when %@ is ready.", "Ready with headshot", "Sending a photo", "Finishing photos", "Status". Keep to one short line; the Dynamic Island space is tiny.
- App Store listing (not in the catalog; see Do not translate and the store listing section below): long description and keywords, with the subscription legal text. Subscription wording must match Apple's terms in the target language.
- Paywall / Premium: "Keep the conversation going", "Create more custom personas with Premium.", "Subscribe to create more", "Premium". Subscription legal lines (auto-renew, cancel 24 hours before the period ends, charged to Apple ID) are in the store listing and must stay accurate.
- Siri / App Intents / widgets: none in this app (no AppIntents, AppShortcuts, or WidgetKit code found).
- Share cards and posters: none.

## Terminology

Use the exact English term from the list in terms.json. Key concept relations:

- Persona: the one AI character the user has. There is exactly one at a time. "Custom persona" = built by the user. "Ready-made persona" (also "preset persona", shown as "Meet <name>" in the first-run picker) = a built-in one. The store listing calls it a "companion"; the app UI calls it "persona". Use "persona" in the app UI strings; do not switch to a different word for companion.
- Creating a persona replaces the current one and clears the chat. The Premium paywall limits custom personas.
- Relationship: Friend, Partner, Mentor, Sibling. A label in the persona's settings (e.g. "Friend · Casual" in Settings is "relationship · texting style").
- Texting style / "VOICE": Casual, Formal, Warm, Playful, Dry. "VOICE" is the section heading for this; it is not audio.
- Texting frequency: how often the persona texts first. Labels: Rarely ("Texts a few times a week"), Sometimes ("Texts most days"), A lot ("Texts throughout the day"). "Texts first" is a proactive message.
- Proactive messages / notifications: the persona texts the user first. The notification permission screen asks to "Let <name> text you".
- Vibe: the accent color theme. Settings row "Vibe" opens a hue picker titled "Vibe"; the hue names are Coral, Amber, Sage, Sky, Iris, Rose. The chat surface stays dark; only the accent changes. Translate "Vibe" as the app's accent color choice, not as "mood" or "atmosphere". "Palette" is a separate catalog string for the same picker.
- Memories: facts the persona keeps about the user (cap of %lld). Each memory is either "Pinned" (the user wrote it; never evicted) or "Auto" (extracted from chat). "Memory full — delete one to add" when at the cap.
- Backstory: facts the persona invented about itself at creation. "Backstory" is the screen; "No backstory yet." is its empty state. "Self-facts" is an internal/debug term (DEBUG-only screens); do not expose it in user copy.
- Persona photos / chat photos: images the persona sends in chat. "Regenerate" makes new portraits for the persona (limited by "Regenerate limit reached."). "Headshot" and "portrait" are the same kind of image. "After this, the photos are locked." appears on the onboarding photo-review screen.
- Retake: take the photo again (camera).
- Forget all / Clear: remove all memories or self-facts. "Forget all" is the destructive memory action.
- Delete all data: erases the persona, portrait and conversation history. "Tap Delete everything to confirm." is the confirmation step.
- Premium: the subscription. "Premium" as a label and "Active" as the status when subscribed. Plans: Premium Weekly, Premium Yearly (store only).
- Status (notifications): the notification permission state shown in Settings > Notifications. Not "state of mind".
- Typing: the persona is typing (the three-dot indicator). Not "typing" as in keyboard entry.
- Message: a chat message (noun). The composer placeholder "Message" means "write a message". "Send" is the composer button.
- Generating / creating: the persona is being generated server-side (about 2 minutes). Generation can be cancelled while it runs. "Creating" in Settings and onboarding is the same process.
- Onboarding: the first-run flow that creates the first persona. Settings "Create someone new" starts it again.
- Notify / "Not now": the notification permission screen. "Not now" declines without settings change.
- My: the app name. The lowercase wordmark "my." appears on the welcome screen.

Apple system terms the app relies on (use the platform's own translation of these, not a new word): Lock Screen, Dynamic Island, Live Activity, Apple ID, Settings, Notifications, Camera, Photos, Done, Cancel, Delete.

## Do not translate

- "My" (the app name) is a brand. Keep it as "My" in Latin letters in every language, as the existing catalog does ("My هو تطبيق تجربة مرافق", "My és una aplicació de company experimental").
- "my." (welcome wordmark) is a logo lockup. The existing catalog localizes it to a short word plus period (de "meine.", fr "moi.", ja "私の。"). Follow the existing value for that locale; if none exists, keep "my." as the wordmark.
- "Apple ID", "Lock Screen", "Dynamic Island", "Live Activity", "Premium Weekly", "Premium Yearly".
- "Terms" and "Privacy Policy" are the exception to keeping names in English: always translate them, with the wording the catalog's consent sentence already uses.
- "Premium" as a product tier name: keep the English word unless the locale already uses a localized form in the catalog (fr, de, and ja currently keep or localize; check the existing value).
- "AI" in the store copy and legal text.
- Persona names are user data, never translated. Format strings with %@ are filled with the user's persona name.
- Hue names (Coral, Amber, Sage, Sky, Iris, Rose) are translated, not brand names.
- Store listing: the keyword field and listing title "My — Your Personal AI Companion" are localized per locale on the store. The store listings for other languages could not be fetched in this run (store-fetch returned English only), so do not infer their subtitle from this file.

## Formatting

- Placeholders: %@ (strings, e.g. names and text), %lld (integer, e.g. the memory cap and selected counts), and positional %1$@ %2$@ in "HOW OFTEN %1$@ %2$@ FIRST" (pronoun and verb). Keep every placeholder, the same count, and the same type. Reorder with %1$@ / %2$@ only when the grammar requires it. Do not change %lld to %@.
- Interpolations in the source are shown as %@ in the catalog: "%lld/%lld" (counter), "%lld selected", "%@ · %@" (relationship and style), "turn %@", "imp %@" (DEBUG).
- Plurals: "%lld selected" and "%lld/%lld" and "Your persona keeps up to %lld memories" use integers and need plural forms where the language needs them. Use the plural rules of the locale.
- Pronoun and verb agreement: the "HOW OFTEN" line uses gendered forms. "Let %@ text you" and "Meet %@" depend only on the name, so grammar must work for any name.
- Emoji: none in source. Do not add.
- Punctuation: keep the source's em dashes "—", the "…" ellipsis, the curly "’" in "that’s", and the straight "'" elsewhere. Keep question marks and exclamation marks as in source (only "?" and ".").
- Capitalization: English Title Case does NOT carry over. Only the first word (and proper nouns) is capitalized in most labels ("Texting frequency", "Create your own persona", "Delete all data"). Uppercase only where the source is uppercase (section headings "VOICE", "HOW OFTEN ... FIRST", "HOW OFTEN THEY TEXT FIRST"). Use sentence case in the target language's convention.
- Line breaks: keep "\n" in strings that contain them (welcome tagline).
- Quotes: the source uses straight double quotes around names in alerts ("Delete \"%@\"?"); use the target's standard quotes around the placeholder.
- Numbers: "18 - 29 years" style ranges use a spaced hyphen in source; keep the spacing and dash form.
- Brand text is not capitalized differently from the source.
