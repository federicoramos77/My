# Live Activity conventions

- Use Avanti’s `Avanti/Views/Generate/GenerationActivityArtwork.swift` in the sibling Avanti project as the reference for Live Activity artwork.
- Bundle dedicated, presentation-sized icon assets, including smaller compact/minimal variants. Use original image rendering and rounded rectangular clipping. Never feed a full-size app icon to ActivityKit and rely on `.frame` to resize it; that can produce gray placeholders.
- My’s Live Activity must use the selected vibe’s actual app icon and accent color. Keep the icon unbadged while creating; use a filled circular status badge at the bottom right for other states and the generated headshot when ready.
- Keep the branding header and timer removed, and descriptions limited to two lines.
- Details and asset sizes are in `docs/optional-custom-persona.md`. Verify actual rendered previews, not just successful builds.
