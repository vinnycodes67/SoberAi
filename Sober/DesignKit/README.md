# DesignKit

The canonical visual system for Sober. Every type is prefixed `DS`, allowing legacy screens to coexist while the app migrates one approved screen at a time.

Every screen draws its colour, type, buttons and cards from here. Home and Result are built to the "G Native" redesign; the rest inherit the look and keep their layout. `DESIGN.md` at the repository root is the full rule set.

## Files

| File | Contains |
| --- | --- |
| `DSTokens.swift` | `DSSpace`, `DSRadius`, `DSHit`, `DSMotion` |
| `DSPalette.swift` | Semantic colour roles, each a light and dark pair |
| `DSHeader.swift` | The orange or graphite header, the scrolling page that opens with it, the orbit mark |
| `DSHomePlaceMap.swift` | Apple Maps view of the saved place, and the orange home pin |
| `DSFont.swift` | SF Pro type roles, all Dynamic Type text styles |
| `DSComponents.swift` | Buttons, cards, rows, sections, badges, progress, and page modifiers |
| `DSStatusChip.swift` | A short state label with a tone and no success colour; also marks a session that did not count |
| `DSCountdownRing.swift` | A draining ring for time being spent |
| `DSTabBar.swift` | Floating glass tab bar with a gliding pill |
| `DSBaselinePortrait.swift` | Per-measure baseline portrait and legend |
| `DSGallery.swift` | Debug-only live component gallery |
| `Screens/DSIntegratedHomeScreen.swift` | Production Home surface backed by `AppModel` environment state |
| `Screens/DSIntegratedResultScreen.swift` | Production result and intervention surface |

## Rules

1. **Paper or near-black, full-ink type, one orange that means attention.** Orange is the header on Home and on a "Changes detected" result, the home pin, and a measured value outside the usual range.
2. **Use tokens.** Screen spacing, radii, motion, and hit targets come from DesignKit primitives.
3. **Type by role.** The same semantic job uses the same `DSFont` style on every screen. No grey text: hierarchy is size and weight.
4. **One main button.** Ink on the page, white on a header. Everything else is a soft fill or plain text.
5. **Cards carry one soft shadow; glass is for the tab bar only.**
6. **Model capture state.** Unmeasured values are explicit data, not inferred from display strings, and are never orange.
7. **The eye tasks stay dark.** See `ScreeningFlowView` and `DESIGN.md`.

## Accessibility

- Colours meet the contrast figures recorded in `DSPalette.swift`, in light and in dark.
- Type styles scale with Dynamic Type.
- Reduce Motion turns the header sweep, settling content, count-ups, the drifting aura and the pin's halo into short fades or stillness.
- Reduce Transparency replaces the tab bar's material with a solid surface.
- Touch targets are at least 44 pt; primary actions are 56 pt.
- Colour is never the only cue for task stimuli or measurement state: reading tags differ in shape as well.

## Safety invariants

- No green or safe-to-drive state.
- No composite person-level score.
- Every data portrait is per measure and captioned.
- An absent reading is an outlined "Not measured", never an orange concern.
