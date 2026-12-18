# Design System — Sober

## Product context

- **What this is:** A private iPhone impairment-awareness and ride-home intervention prototype.
- **Who it is for:** Someone in a noisy, low-light, time-sensitive moment who needs calm guidance and obvious actions.
- **Boundary:** The UI must never imply clinical validation, sobriety, or safe-to-drive clearance.
- **Canonical implementation:** `Sober/DesignKit` (`DS`-prefixed tokens and components).

## Aesthetic direction

- **Direction:** "G Native". A polished consumer app in the Life360 family, not a dark cockpit. Approved 2026-11-24, built 2026-12-17. Prototype: `~/.gstack/projects/vinnycodes67-SoberAi/designs/home-result-r3-20261120/prototype.html`.
- **Mood:** Calm, private, precise, and protective.
- **Appearance:** Light and dark both, following the system setting. Warm paper in light, near-black in dark.
- **Header:** An orange header runs across the top of Home and of a "Changes detected" result, with the main button in white on it. "No clear read" is graphite with hatching and "No changes detected" is plain graphite. No result is ever green.
- **Cards:** White (or raised graphite) rounded rectangles with one soft shadow, on the page.
- **Glass:** Reserved for the floating tab bar. Do not nest glass or use it for scrolling content.
- **The eye tasks stay dark.** `ScreeningFlowView` locks the dark scheme for every step except the result, and the dark page ground (`#0B0B0C`) is unchanged, because screen brightness moves the measurement and stored baselines were recorded on that ground. Changing either is a measurement change, not a design change.

## Typography

- **UI face:** SF Pro, through `DSFont`. Every token is a system text style with a weight, so Dynamic Type and Bold Text work everywhere.
- **Full ink:** All text is `textPrimary`. Hierarchy comes from size and weight: heavy for the headline, semibold for anything that titles something, medium or regular for what explains it. The only grey text in the app is an unselected tab (`DSPalette.idle`).
- **Headlines:** 34 pt heavy (`DSFont.hero`); 36 to 40 pt heavy on a header, via `dsDisplayFont`.
- **Data:** Use `monospacedDigit()` for measurements, progress, dates, and timers.
- **On a header:** White. Nothing smaller than 16 pt semibold, because white on the orange is about 3:1.
- **Rule:** Choose type by semantic role, never by one-off visual preference.

## Colour

- **Grounds:** `DSPalette.background` (paper `#F3F1ED` / near-black `#0B0B0C`), `surface` for cards, `surfaceRaised` for soft fills.
- **Text:** `textPrimary`. `textSecondary` and `textMuted` are the same ink and remain only as names.
- **Attention:** One orange. As a fill it is `DSPalette.accent`: the header, the home pin, progress, a filled meter segment. As text or an icon it is `DSPalette.accentInk`, a deeper shade in light mode that passes 4.5:1 on paper and on its own wash. Orange marks the header, a measured value outside the usual range, and something that needs a person to look.
- **Main button:** Ink (`primaryFill`): black on paper, white on near-black. On a header it is white, via `DSHeaderButtonStyle`.
- **Reading tags:** "Outside usual" is orange ink on an orange wash, "Usual range" is ink on a soft fill, "Not measured" is ink in an outline. Three shapes, so colour is never the only cue. An unmeasured reading is never orange.
- **No green:** There is no pass colour because the product never says someone is safe to drive.
- **Contrast, measured:** ink on paper 16.1:1; orange ink 5.2:1 on paper, 4.6:1 on its wash; white on the orange header 3.0:1 at its lightest point. The header is a shade deeper than the prototype, which measured 2.5:1 there.

## Spacing and shape

- Use `DSSpace`, `DSRadius`, and `DSHit` for canonical screens.
- Buttons have 14 pt corners, cards 22 pt, the header's bottom corners 36 pt.
- Primary actions are full width and at least 56 pt high. All other controls meet the 44 pt minimum target.
- Stat cards sit 16 pt below the header, never crowding it.
- One main button per screen. Supporting actions are soft fills or plain text.
- Icons are real SF Symbols, and only where an icon does a job. No info or avatar buttons in a header; Sober's orbit mark sits at the top of Home.

## Maps

- Real Apple Maps inside the ride card, shown only for a place the person confirmed with Find on Apple Maps.
- An orange home pin with a white ring and a soft breathing halo. The map never shows where the phone is.
- MapKit's attribution and Legal link stay visible in the bottom-left corner.

## Motion

- The header sweeps down when a screen opens (`DSMotion.sweep`), then content settles in order (`dsSettle`). Numbers count up (`DSCountUp`). The tab pill glides.
- Reduce Motion turns all of it into short fades: nothing travels, drifts, or pulses.
- Never celebrate a safety result or animate concern states playfully.
- Respect Reduce Transparency on every material surface.
- The eye tasks and their setup keep the plain fade (`dsAppear`). Nothing there travels.

## Haptics

- A light tap on filled buttons, a selection tick on tabs, a warning on "Changes detected".
- Nothing on "No clear read" or "No changes detected": a buzz there would be the phone making a point it cannot make.
- Not built yet: the soft tick per check step.

## Safety invariants

- Never show a safe-to-drive or pass state.
- Never collapse the person into a composite score.
- Explicitly distinguish measured, outside-range, inside-range, and unmeasured values in the data model.
- Every result keeps a ride/contact path and the safety disclaimer visible.
- Guardian messaging shares the minimum alert state, never biometric measurements or the result score.

## Migration state

Home and Result are built to the redesign: header, stat cards, ride card with the map, reading tags, motion and haptics.

Every other screen (onboarding, History, Settings, Privacy, How results work, Safety Plan, Guardian, Curfew) has the new colours, SF Pro, buttons and cards through the shared tokens and components, in light and dark, but keeps its old layout. None has a header yet. They are next, one at a time.

The check itself (setup, the tasks, the interruption and recovery screens) is dark on purpose and stays that way. Its layout is unchanged.

The legacy vocabulary (`SoberCard`, `ScreenHeader`, `PrimaryActionButtonStyle`, `soberBackground()`, `soberEntrance()`) delegates to its `DS` counterpart. Don't add new styling to those names.

Circle Map and the Research Center are internal-only and still carry bespoke layout.

Satoshi is no longer used. Its font files are still in the bundle and can be removed.

## Decisions log

| Date | Decision | Rationale |
| --- | --- | --- |
| 2026-12-17 | Build "G Native": light and dark, SF Pro, orange header, ink buttons, shadowed cards | The approved redesign, built into DesignKit so every screen inherits it. Home and Result are restructured; the rest keep their layout for now. |
| 2026-12-17 | The check stays dark in light mode; only its result follows the system | A bright page changes pupil size and how a lit target reads, so a check on paper is not comparable with a baseline recorded on black. The result has no measurement left to protect. |
| 2026-12-17 | The header orange is a shade deeper than the prototype | White on the prototype's lightest orange measured 2.5:1. The built header is 3.0:1 at its lightest, the minimum for large text, and small text is kept off it. |
| 2026-12-17 | Orange text uses a deeper orange in light mode (`accentInk`) | `#FF6B1F` on paper is 2.6:1. Fills keep the bright orange; text and icons use `#B53A08` in light mode and the same orange as before in dark. |
| 2026-12-17 | The tab bar is glass again, over a 70% tint | Bare material smeared whatever scrolled behind it across the labels, which is why it was made opaque. A tint keeps the labels' contrast fixed and the page fades out beneath the bar. |
| 2026-12-17 | No "Done" chip on a result header | The prototype had one. A result can only be left through "Return home", which waits for the safety message and the acknowledgement. A second way out would skip both. |
| 2026-12-17 | "Last check" on Home reads "Locked" while Privacy Lock is locked | History is behind the lock. The date of a check is part of History. |
| 2026-11-24 | Apple Maps shows the Safety Plan destination, only after Find on Apple Maps | People wanted a real map of home. The tap is the consent: it sends only the typed address. The map never shows where the phone is, so no Location permission. A match without the typed house number is rejected, and editing the address drops the map, so it can never show somewhere the ride does not go. |
| 2026-11-24 | The home pin is white until the redesign ships | Orange marks only the primary action and out-of-range measures in the current system. The orange pin with a halo belongs to the approved redesign. Superseded 2026-12-17: the redesign is built and the pin is orange. |
| 2026-11-24 | Approve the "G Native" redesign; reject the dark cockpit proposal | The cockpit read as the same app as before. G keeps the orange header and white button contrast people liked, and adds light mode, SF Pro, and real Apple Maps. |
| 2026-08-04 | Preserve iOS 17 support | Founder devices remain supported; newer iOS versions receive availability-gated system effects. |
| 2026-08-04 | Make all motion accessibility-aware | A safety flow must remain usable with Reduce Motion and Reduce Transparency. |
| 2026-08-06 | Adopt matte black, grey, and safety orange as the canonical UI | It creates a quieter hierarchy and makes attention states unmistakable. |
| 2026-08-08 | Treat DesignKit as the source of truth | Home, result, and Guardian now share one tokenized visual language; legacy screens are explicitly transitional. |
| 2026-08-16 | Legacy components delegate to DesignKit rather than being restyled | One implementation each; a padding or press state fixed in `DS` reaches every screen instead of two copies drifting apart. |
| 2026-09-16 | Curfew status is never green, and the countdown ring drains | A green chip on a guardian's screen reads as "they're fine" — the one claim no state in this product may make. A filling ring reads as an achievement; this measures time being spent. See `DSStatusChip` and `DSCountdownRing`. |
| 2026-09-19 | A baseline session that did not count is marked "not added", never "failed" | Someone stuck at "0 of 5" needs to see why the number is not moving; "failed" blames the person for a capture problem. Quiet grey in History, attention orange once on Home where they are looking. Both use `DSStatusChip`, and both ask the engine rather than restating its rules. |
| 2026-09-28 | A camera-free session reads "without eye task", never a capture band | On an iPhone with no TrueDepth camera the eye task never runs, so there is no capture to grade. The detail line previously inherited a default and announced "strong capture" about a recording that never happened. Same quiet, factual register as "not added": it states what the session was, not how the person did. |
| 2026-09-28 | A camera-free check says what it leaves out before it starts | Without the eye task the check has one fewer signal, so "No changes detected" from it covers less. That goes on the self-report screen, in secondary grey, while the person is still deciding how much weight to give the result, not after it. Capture quality reads "Not measured" whenever the eye task did not run, including a check that ended at the self-report question, on the same rule as the gaze row. |
| 2026-09-28 | "No changes detected" never sits above mostly orange rows | The headline came from a composite alone, so one far-out measure averaged against ordinary ones read "No changes detected" above two "Outside usual range" rows. Half or more of the measured rows out of range now says changes were detected; a quiet result with one orange row says beside the rows why that alone is not enough. A reaction row flagged by errors shows the errors. Home's "Ready" counts only the baseline for the version of the check this iPhone runs next. |
| 2026-10-08 | A marginal capture gets one grey line, never a warning | Capture now has three levels. Unusable keeps the orange warning, because the run will not count. Usable-but-marginal (dark, overexposed, soft, slow, brief dropouts) gets a single grey sentence on camera setup saying what would make it clearer: it still counts, so orange would overstate it. A second face in view is unusable, with its own sentence. "Move left / right" exists but stays off until a Face ID iPhone confirms the directions. |
| 2026-10-08 | Several contacts, one lead; the rest wait under "More contacts" | The primary keeps today's Call and Message buttons on a result. Everyone else sits behind one collapsed grey line, with plain white Call/Message text when opened, so the ride stays the only orange action and the card still has one obvious next step. Each contact can be limited to call or message, never neither: a contact with both off would look like a safety net and never appear. Primary is a toggle in the contact editor rather than a flag you can clear; someone always leads. |
| 2026-09-19 | Row accessories move under the text at accessibility sizes | Beside a `DSRow`, a chip or badge took half the width at AX5 and the title wrapped a word per line. Matches `DSValueRow`, which already stacked. |
