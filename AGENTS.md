# Working agreement

- Work on a dedicated task branch, never directly on `main`, `master`, or `develop`, unless explicitly requested for this task.
- Do not create commits unless the user explicitly asks for a commit in the current request. Earlier commit permission does not carry forward.
- Review the complete diff before reporting work complete. Builds, tests, and preview checks support the review; they do not replace it.

## Code navigation

When Ix is available and this checkout is indexed, use it first for code navigation.
Use `ix_context` to explore unfamiliar code, `ix_search` to find symbols, and
`ix_neighbors` or `ix_impact` to trace dependencies. Use the equivalent `ix`
CLI commands when only the CLI is available. Use `rg` for literal text and
as a fallback when Ix is unavailable or its results are stale or incomplete.

# Live Activity conventions

- Use Avanti’s `Avanti/Views/Generate/GenerationActivityArtwork.swift` in the sibling Avanti project as the reference for Live Activity artwork.
- Bundle dedicated, presentation-sized icon assets, including smaller compact/minimal variants. Use original image rendering and rounded rectangular clipping. Never feed a full-size app icon to ActivityKit and rely on `.frame` to resize it; that can produce gray placeholders.
- My’s Live Activity must use the selected vibe’s actual app icon and accent color. Keep the icon unbadged while creating; use a filled circular status badge at the bottom right for other states and the generated headshot when ready.
- Keep the branding header and timer removed, and descriptions limited to two lines.
- Details and asset sizes are in `docs/optional-custom-persona.md`. Verify actual rendered previews, not just successful builds.
