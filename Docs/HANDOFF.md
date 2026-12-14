# Handoff: what is not done, not tested, or unchanged

Written 2026-10-07 by Aadi for Vinay and Shrey. This lists only what is
**left**. What is done, with evidence, is in
[`NEWEST_PLAN.md`](NEWEST_PLAN.md) section 1. File-and-line detail is in
[`ENGINEERING_AUDIT.md`](ENGINEERING_AUDIT.md).

## State at handoff

- `main` includes PRs #9, #10 and #11, plus the commit that adds this file.
  Build `1.0 (4)`.
- **Updated 2026-10-07 by Shrey** after reviewing #9–#12, on Xcode 27:
  **308 unit tests and 40 UI tests pass** (1 UI test skips on the simulator
  because camera calibration needs a TrueDepth camera). Metadata check,
  `check-public-binary.sh`, the archive rehearsal and `release-ops` (18/18)
  all pass. Fixed in review:
  - A camera lost mid eye-task now shows in live quality, so the recovery
    screen appears instead of the task running on with no way to end it.
  - Head guidance no longer sticks on "Hold that position" when one axis is
    clearly out and the other hovers on its limit.
  - Home "Ready" counts only the baseline for the version of the check this
    iPhone runs next.
  - "No changes detected" can no longer sit above mostly orange rows.
- **App Store status unchanged.** It is still rejected, for the same reason
  (section 4.1 below).

Owners follow `RESUBMISSION_PLAN.md` §5. **Shrey**: face tracking, capture, the
model. **Vinay**: App, Screening, engine, Scripts, release.

---

## 1. Built but never run on a real iPhone (Shrey)

The simulator has no TrueDepth camera, so none of this has been seen working.
Use a Face ID iPhone, with the internal build for the model items.

| # | Change | How to check it | If it fails |
|---|---|---|---|
| 1.1 | Mirror transform removed, `FaceCameraPreview.swift` | Move your head right. The picture should move right, like a mirror. | Restore `view.transform = CGAffineTransform(scaleX: -1, y: 1)` and record what you saw |
| 1.2 | ARKit interruption and failure handlers, `FaceTrackingService.swift` | During the eye task, pull down Control Center, or take a FaceTime call and decline it. You should see "Camera interrupted…", the recovery screen within about 3 s, and the result should not count. | Check `sessionWasInterrupted` actually fires; these are only unit-tested by calling the handlers directly |
| 1.3 | Head guidance, `HeadPositionGuide.swift` | Hold the phone too close, then too far: the two messages should differ and be correct. Rest your head on the edge of the oval: the message should not flicker. | Tune `Thresholds`, `smoothing` and `framesToSwitch` |
| 1.4 | Distance band 0.25–0.75 m | Note the real distance where "too close" and "too far" start | Adjust both `HeadPositionGuide.Thresholds` and the gate in `FaceTrackingService.ingest`, keeping them in step |
| 1.5 | Float32 pupil model, `Sober/Resources/PupilSegmentation.mlpackage` | Time one inference in `PupilCaptureService`. Float32 may run on the GPU instead of the Neural Engine. | If it's too slow, re-export at `--precision float16`. That costs about 2 points of iris IoU (see the model README). |
| 1.6 | Pupil model on real iPhone eye images | **Never measured.** Every published number comes from infrared VR-headset footage. | See section 3 |
| 1.7 | Second face, `FaceTrackingService` (tracks up to 3, follows the nearest) | During the eye task, have someone lean into frame for a few seconds. "Only you should be in view…" should appear and the run should not count. A one-frame glimpse should not end it. | Check `trackedFaceCount` really exceeds 1; ARKit needs an A12 or later for more than one face |
| 1.8 | Directional words, `DirectionalGuidance` (built, **off**) | Set `isEnabled = true` in a local build, move your head to your right: it must say "Move left". Then up/down. | If backwards, flip the sign in `mirroredOffset`, record why, and update `CaptureDiagnosticsTests` |
| 1.9 | Image brightness/sharpness thresholds, `CaptureImageStats` | Note the verdict line on camera setup in a dim room, facing a window, and with a smudged lens | Tune `darkMeanLuma`, `clippedLimit`, `blurLimit`. They only ever mark a capture *degraded* |
| 1.10 | Capture benchmark, Research screen (internal build) | After a few eye tasks it shows detection rate, tracking losses, recovery time and processing delay | Those are the first real vision numbers; quote nothing before it shows them |
| 1.11 | Screen-gaze up/down direction, `ScreenGazeGeometry.screenDownInCamera` (internal build) | Run the full eye task with your head still. On the Research screen, "Gaze on screen" should be most samples and "Up and down follows dot (screen / head-relative)" should have a **positive** first number, as should side to side. Then, with a debugger or a temporary log on `OcularSample.screenGazeY`, look at the top edge of the screen and then the bottom edge: the value should rise toward the bottom (near 0 at the top, near the screen height in points at the bottom). | If it falls toward the bottom, or the up-and-down number is negative and most samples are off screen, flip `screenDownInCamera` to `(-1, 0, 0)`, record what you saw here, and re-run. A negative side-to-side number with a correct up/down one means the left-right mirror is wrong: record it before changing anything. **24 Nov 2026, iPhone 16 Pro, two runs at about 40 cm, before the fix:** side to side was -0.51 both times with gaze still on screen (2% and 50% off), up and down +0.01 and -0.26. Read as ARKit's front-camera space being a left-right mirror, so `ScreenGazeGeometry.frontCameraSpaceIsMirrored` is now true. Re-run once to confirm side to side is now positive |
| 1.12 | Screen-gaze offset and scale, `DisplayGeometry` | Look at the centre of the screen, then each corner, and note `screenGazeX/Y` against the true point. Note the "Viewing distance (median)" row against a tape measure. | A constant offset is expected before calibration (2.6) and comes from the camera-position guess. A wrong *scale* means the pixel-density table is wrong for that model; check `displayIsKnownModel` in the session's telemetry |
| 1.13 | Calibration quality bar, `OcularCalibrationFitter.maximumResidualDegrees` = 1.0° (internal build) | Run the eye task five times, following each of the five calibration dots carefully. On the Research screen note "Calibration points used", "Calibration residual (RMS)" and "Calibration met its quality bar" each time. Then run once staring at the centre throughout (must **not** meet the bar and must show the grey line "Keep your head still and follow the dot with your eyes."), and once skipping one corner (should read 4 of 5 and still meet the bar). | If careful runs do not meet the bar, record the residuals before changing anything: someone who never follows scores about 2.7° at 40 cm and about 1.8° at 60 cm, so a bar much above 1° cannot tell the two apart. If real residuals sit near 1°, the pattern is too small for this bar and that is the finding |
| 1.14 | Calibration timing, `OcularCalibrationSchedule` (1.0 s a point, last 0.6 s scored) | On careful runs "Calibration points used" should be 5 of 5. Watch the first dot: the camera starts when you press Begin, so its unscored 0.4 s also has to cover the camera finding your face. | If the first point is regularly lost, the camera start is eating it: lengthen the lead-in rather than the scored window, and re-state the task length (see 2.6) |
| 1.15 | Calibration to protocol hand-over, `OcularTaskView.start` | After the fifth dot the protocol starts with a restarted capture, exactly as it did before calibration existed. Check the preview does not visibly freeze for long, that the centre dot is steady by the time you look at it, and that the 3 s recovery screen does not appear on a good run. | Record how long the face takes to come back. Keeping the session running across the hand-over would remove the gap, but it changes how the first frames of the scored protocol are captured, so decide it with real numbers |
| 1.16 | Calibrated pursuit and fixation measures and `smoothnessRiskV2`, `OcularCalibratedGazeAnalyzer.swift` (internal build, recorded only) | Needs 1.11 and 1.13 right first. Run the eye task three ways and note the "Calibrated gaze (latest capture)" card each time: (a) following the dot smoothly: gain should be near 1, time in smooth pursuit high, catch-up saccades near 0 per s; (b) following in deliberate jumps: catch-up saccades should rise and time in smooth pursuit fall; (c) staring at the centre: calibration fails, so the card must say "Not measured", never show numbers. | If (a) shows many catch-up saccades or saccades during fixation, the camera's frame noise is being read as saccades: record the numbers and see 1.17 before touching a weight. Every weight in `OcularSmoothnessRiskV2` is a guess; do not tune one on fewer than a few dozen real captures |
| 1.17 | Measured noise floor and adaptive saccade threshold, `OcularDetailedAnalyzer.noiseFloor` (`noiseVelocityMultiplier` = 5, `largestSaccadeStillResolved` = 1.0°; internal build) | Run the eye task five times holding as still as you can, at arm's length and at about 30 cm, in good light and in dim light. Each time note, in both Research cards, "Gaze noise per frame (RMS)", "Gaze noise speed (RMS)", "Saccade threshold used", "Smallest saccade it can see" and "Saccade measures". These are the first real numbers for how noisy ARKit gaze is. On a still run, "Saccades during fixation" and catch-up saccades should be near zero. | If nearly every capture reads "Degraded: too noisy", the camera cannot resolve sub-degree saccades on this protocol and that is the finding: record the noise numbers, do not lower the multiplier to make it go away. If still runs show many saccades at a raised threshold, real noise has a heavier tail than the Gaussian the multiplier was chosen on: record it and raise `noiseVelocityMultiplier` |
| 1.18 | Lateral hold (exploratory), `OcularLateralHold.swift` (internal build only, Research toggle, off by default) | Turn on "Lateral hold (exploratory)" on the Research screen and run the eye task. After the jumps the dot should go to the far left for 3 s, then the far right for 3 s, with the grey line "Lateral hold (exploratory). Recorded only, not part of the result." under the field. On the Research screen note, for each side, the dot's angle from centre, coverage, saccades, velocity reversals and drift. Then cover the camera during the hold: the result must still appear, exactly as it would have without the hold, and the recovery screen must not. Turn the toggle off and check the task ends after the jumps again. | The camera restarts when the hold begins, as it does between calibration and the protocol. If "Left coverage" is regularly low or "Not measured", the restart is eating the first hold: lengthen `settlingSeconds` and the hold with it. If the angle from centre reads much over 6°, the display geometry is wrong (1.12) |
| 1.19 | Device QA screen, `DeviceQAView.swift` (internal build only; Research screen → Device QA) | Open it on a Face ID iPhone. The preview and the eight readouts should come alive: faces in view 1 (2 with a second person), distance within a couple of centimetres of a tape measure, head position changing as you move, frame rate near 60, and live gaze noise settling when you look at one point and hold still. Record a Pass and a Fail with notes, leave the screen and come back: it should reopen on the first step with no outcome. Prepare a research export and check it has a `deviceQA` block with those outcomes. Then walk 1.1 to 1.10 with it. | The readouts come from the same service values the capture uses, so a wrong readout is a finding about the capture, not only the screen: note which one. Faces in view only updates while ARKit still reports a face anchor |

## 2. Not built (open work, in priority order)

### P0 (built 2026-10-08; each needs the device check in section 1)
- **2.1 "Move left / right" wording.** Built in `DirectionalGuidance`, from
  where the face appears on the mirrored preview rather than ARKit's world
  axes. **Off** until 1.8 confirms it.
- **2.2 More than one face in frame.** Built: up to 3 faces tracked, the
  nearest followed; another face in more than 5% of frames makes the capture
  unusable. Needs 1.7.
- **2.3 Camera-quality verdict.** Built: `CaptureAssessment` gives VALID /
  DEGRADED / INVALID with one sentence, using new brightness, clipping and
  sharpness measures (`CaptureImageStats`). Thresholds are guesses until 1.9.

### P1: measurement depth
- **2.4 Score reaction time by median, not mean.** Both are now recorded
  (`reactionMedianMilliseconds`). Don't switch until enough sessions carry
  both values. Switching straight away scores median sessions against
  baselines built from means, and bumping the schema empties everyone's
  baseline instead (`ReviewRegressionTests` guards against that). The error
  types (`reactionIncorrectChoices` / `Anticipations` / `MissedResponses`) are
  recorded but not used in scoring yet.
- **2.5 Eye metrics.** *Recorded, not scored (built 2026-10-08).* Every eye
  task now stores `GazeCaptureSummary.detailed` (`OcularDetailedMetrics`,
  `OcularDetailedAnalyzer`), also in the research export and on the internal
  Research screen ("Eye measures (latest capture)"):
  - each sample labelled valid / lowConfidence / eyesClosed / headMoved /
    missing, with the fraction of each and per-phase coverage (valid time over
    scheduled time). Missing blink telemetry is never "closed";
  - fixation: RMS dispersion, 68% BCEA, longest steady fixation, intrusive
    saccades;
  - pursuit: gain (desaccaded eye velocity over target velocity), lag
    (cross-correlation), catch-up saccades;
  - saccades: per jump latency, first-saccade gain, landing error, corrective
    saccades; medians and the share of jumps with a response;
  - gaze transitions, left/right agreement, blinks (same rule as before).

  Measures come from valid samples only, per phase, even when the capture as
  a whole is unusable; a phase under 25% coverage is nil, never zero.
  `smoothnessRisk`, `isUsable`, `ScreeningEngine` and baselines are
  unchanged, and old sessions decode with `detailed` nil. Thresholds (I-VT
  30 deg/s on median-of-3 gaze, 0.5 deg minimum saccade, lids 0.5 closed,
  head 20 deg/s, 10 deg eye disagreement) are engineering choices in
  `OcularDetailedAnalyzer`, tested only on synthetic gaze. **Needs a Face ID
  iPhone:** (a) ARKit gaze noise at rest: if it exceeds ~0.3 deg per frame,
  fixation will show false intrusive saccades and the I-VT threshold or
  filter needs raising; (b) whether reading eye-vector x/y as radians gives
  sensible degrees; (c) whether the saccade phase supplies a usable
  gaze-to-screen scale (pursuit gain is nil without it); (d) corrective
  saccades under about 1 deg are below what 60 Hz can resolve. Bump
  `OcularDetailedMetrics.currentVersion` when any threshold changes. Don't
  score any of it until real sessions show which measures are stable.
- **2.5b Head-free gaze on the screen.** *Recorded, not scored (built
  2026-11-17).* The scored gaze is eye-in-head only, so following the dot
  partly with the head reads as poor pursuit. Each eye's ray is now also taken
  into the camera's frame (camera⁻¹ × face × eye) and met with the screen
  plane (`ScreenGazeGeometry`, beside `FaceGeometry`), using the display's
  physical size (`DisplayGeometry`, read on the main actor when the capture
  starts). `OcularSample` carries the per-eye and combined point in screen
  points, a validity (on screen / off screen / no intersection) and the
  viewing distance; these stay in the in-memory buffer like the rest of the
  sample. Stored per capture: `OcularDetailedMetrics.screenGaze` (fractions,
  median distance, and how well screen gaze and eye-in-head gaze each follow
  the dot) and `CaptureTelemetry.displayIsKnownModel`. Both are in the
  research export; the first is on the internal Research screen. No new face
  data is read. `smoothnessRisk`, `ScreeningEngine`, baselines, the validity
  labels and every existing detailed measure are unchanged, so
  this change left `currentVersion` at 1 (2.6 raises it to 2). Tests: `ScreenGazeGeometryTests`
  (`testATurningHeadWithEyesOnTheDotKeepsScreenGazeOnTheDot`,
  `testEyesMovingUnderAStillHeadFollowTheOldEyeInHeadReading`,
  `testTheOffScreenMarginIsFifteenMillimetres`,
  `testRaysThatCannotMeetTheScreenHaveNoPoint`,
  `testAnUnusableCameraOrFacePoseGivesNoGaze`,
  `testAnEyeOnTheScreenPlaneHasNoPoint`,
  `testRandomPosesNeverProduceANonFinitePoint`, the display and telemetry
  tests) and `OcularDetailedMetricsTests`
  (`testScreenGazeIsRecordedWithoutChangingAnyExistingMeasure`,
  `testHeadFreeGazeStillFollowsWhenTheHeadHelps`,
  `testScreenGazeFractionsLeaveOutClosedEyes`,
  `testScreenGazePersistsAndOlderRecordsDecodeWithout`). **Needs a Face ID
  iPhone:** 1.11 and 1.12. **Still guesses:**
  - `ScreenGazeGeometry.screenDownInCamera` = camera +x. From Apple's ARCamera
    documentation, never seen on a device (1.11).
  - `ScreenGazeGeometry.offScreenMarginMillimetres` = 15 mm (about 2° at
    40 cm). How far outside the display still counts as on screen.
  - `DisplayGeometry.cameraOffsetFromTopCentreMillimetres` = (0, 0): the
    front camera is assumed to sit at the top centre of the display. Real
    cameras are up to about 7 mm off; calibration (2.6) should absorb it.
  - `DisplayGeometry.pixelsPerInchByNativeHeight` and the 460 ppi fallback.
    Published densities, not measured; a model missing from the table is
    recorded as `displayIsKnownModel == false`.
  - The screen plane is taken to be the camera's z = 0 plane, with ARKit's eye
    transforms taken as true eye position and gaze direction.
- **2.6 Eye calibration.** *Built 2026-11-17, recorded and shown but not
  scored. **Do not merge until the task-length text below is approved.***
  Pressing Begin now runs a 5-second follow-the-dot calibration first
  (`OcularCalibrationSchedule`): the four corners the protocol's jumps use,
  then the centre, 1.0 s each, only the last 0.6 s of each scored. With
  Reduced Motion the dot does not glide between points. It is its own step:
  `FaceTrackingService.finishEyeCalibration` fits it and discards its samples
  before `startOcularProtocol` starts the unchanged 25 s (11 s) protocol with
  a fresh buffer. `OcularCalibrationFitter` drops glances away, fits an
  affine map from raw screen gaze (2.5b) to the dot by least squares, and
  drops one whole point when the other four agree it was missed. Stored per
  capture in `OcularDetailedMetrics.calibration`: points used, RMS residual
  in degrees at the measured viewing distance, viewing distance, rejected
  share, and whether it met the bar (also on the Research screen and in the
  export). Not meeting the bar (residual above 1.0°, or fewer than 4 points)
  marks the capture *degraded*, never invalid, with one grey line: "Keep your
  head still and follow the dot with your eyes." Pursuit gain (2.5) now takes
  its gaze-to-screen scale from a calibration that met the bar, and from the
  saccade phase only otherwise; `gainScaleSource` records which, and
  `OcularDetailedMetrics.currentVersion` is **2**. `smoothnessRisk`,
  `isUsable`, `ScreeningEngine` and baselines are unchanged
  (`testCalibrationNeverReachesTheScore`). There is still no per-person
  profile kept between sessions: calibration is per capture. Tests:
  `OcularCalibrationTests` (schedule, fit, noise, not following, glances, a
  missed point, blinks, missing inputs, the degraded verdict),
  `EyeCalibrationHandoverTests`
  (`testCalibrationSamplesAreGoneBeforeTheProtocolBufferStarts`,
  `testAbandoningOrRestartingDropsTheCalibration`) and
  `OcularDetailedMetricsTests`
  (`testPursuitGainTakesItsScaleFromAPassedCalibration`,
  `testAFailedCalibrationFallsBackToTheJumpPhase`,
  `testCalibrationQualityPersistsAndVersionOneRecordsDecode`). **Needs a Face
  ID iPhone:** 1.13, 1.14, 1.15.

  **Text that must change before this merges** (the eye task becomes 30 s,
  16 s with Reduced Motion; none of it has been changed yet):
  - `OcularTaskView`: "Begin 25-second eye task" → "Begin 30-second eye task".
  - `Docs/APP_REVIEW_TRUEDEPTH_REPLY.md` (two places) and
    `SupportSite/privacy.html`: "11- to 25-second eye task" → "16- to
    30-second eye task".
  - `README.md`: "a 25-second … ocular protocol, with a separate 11-second
    Reduced Motion variant" needs the 5-second calibration added.

  **Still guesses:**
  - `OcularCalibrationFitter.maximumResidualDegrees` = 1.0° (1.13). The
    calibration dots sit only about 3° from the centre at 40 cm and 2° at
    60 cm, which is the same order as the bar. The stored residual lets the
    bar be re-chosen from real captures without re-recording.
  - `minimumPoints` = 4, `minimumSamplesPerPoint` = 12, `sampleOutlierMADs`
    = 3 with a 1 mm floor, `pointOutlierFactor` = 3.
  - `OcularCalibrationSchedule`: 1.0 s a point, 0.6 s scored, 0.25 s glide,
    corners first and centre last (1.14).
  - The stimulus field is taken to stay where it was when Begin was pressed.
    Scrolling the screen during the task moves the dots and is not detected.
- **2.6b Pursuit and fixation on calibrated gaze, `smoothnessRiskV2`.**
  *Built 2026-11-20, recorded and shown but never scored.* When a capture's
  calibration (2.6) met its bar, `OcularCalibratedGazeAnalyzer.swift` maps
  the head-free screen gaze (2.5b) through it and converts gaze and dot to
  degrees at the capture's median viewing distance. Per pursuit phase it
  records gain (eye velocity regressed on target velocity, saccades
  removed), lag (cross-correlation peak), RMS position error after the lag
  is taken out, catch-up saccades per second and the share of judged time in
  smooth pursuit; for fixation, BCEA and saccades per second. They combine
  into `smoothnessRiskV2` (`OcularSmoothnessRiskV2`), stored in
  `OcularDetailedMetrics.calibratedGaze` beside v1, shown as v1 against v2
  on the Research screen and carried in the research JSON export. Nothing
  reads it: `smoothnessRisk`, `ScreeningEngine` and baselines are unchanged
  (`testV2NeverReachesTheScore`). With no calibration that met its bar the
  whole block is nil, and v2 is nil when any measure it needs is missing.
  The block has its own version (`OcularCalibratedGazeMetrics.currentVersion`
  = 1); `OcularDetailedMetrics.currentVersion` is unchanged because no older
  measure changed. Tests: `CalibratedGazeMetricsTests`
  (`testAPerfectFollowerHasUnitGainNoLagAndNoRisk`,
  `testASteadyLagIsPenalisedByV1AndNotByV2`,
  `testALowGainFollowerLooksPerfectToV1AndIsFlaggedByV2`,
  `testStepwisePursuitHasAHighCatchUpRate`, and fixation, head movement, a
  real fitted calibration, viewing distance, missing inputs, shadow mode,
  storage and export, random followers). **Needs a Face ID iPhone:** 1.16.

  **Found on synthetic gaze:** with the fixed 30 deg/s saccade threshold, a
  perfect follower's v2 stays under 0.02 up to 0.1° of frame noise, reaches
  about 0.18 at 0.2° and 0.5 at 0.3°, because noise is read as saccades.
  Real ARKit frame noise is not known. 2.6c measures it.

  **Still guesses** (all of them; none fitted to a person):
  - `OcularSmoothnessRiskV2` weights: fixation 0.2, each pursuit axis 0.4;
    within fixation BCEA 0.5 and saccade rate 0.5; within pursuit gain 0.35,
    smooth-pursuit share 0.25, catch-up rate 0.25, position error 0.15.
  - Its ceilings: BCEA 2.0 deg², 1 fixation saccade per second, gain 0.5
    from 1, 3 catch-up saccades per second, position error equal to the
    dot's own spread.
  - Lag carries no weight at all.
  - Pursuit windows: 0.2 s, at least 4 samples spanning 60%; only windows
    where the dot moves at least half its fastest are judged; "smooth" means
    at least half the dot's speed in its direction with no saccade.
  - Reduced Motion's v2 is fixation alone and is not comparable with the
    full protocol's.
  - A saccade to the pursuit start later than 0.4 s after the phase begins
    is counted as a catch-up saccade.
- **2.6c Measured noise floor.** *Built 2026-11-20, recorded only.* The
  saccade threshold was a fixed 30 deg/s whatever the camera's noise. Each
  capture now estimates its own gaze noise while the target holds still,
  from the protocol's fixation phase pooled with the calibration's centre
  point (`OcularCalibration.eyeInHeadCentreNoise`, `calibratedCentreNoise`:
  numbers, the calibration samples are still discarded): position noise per
  frame in degrees RMS and the RMS speed of the filtered gaze in deg/s, by
  medians so a few real saccades do not count. The capture's I-VT threshold
  is `max(30 deg/s, noiseVelocityMultiplier x noise velocity)`. It is
  estimated twice, once for the eye-in-head gaze of 2.5 and once for the
  calibrated gaze of 2.6b, stored as `OcularNoiseFloor` in the detailed
  metrics and in `CaptureTelemetry` (`eyeInHeadGazeNoise`,
  `calibratedGazeNoise`), and shown on the Research screen. When threshold x
  one frame is over 1.0° the capture cannot resolve sub-degree saccades: its
  detailed saccade measures are marked degraded
  (`OcularDetailedMetrics.saccadeMeasuresDegraded`) and `smoothnessRiskV2`
  is nil. That is for the detailed measures only: the capture's verdict,
  `isUsable`, `smoothnessRisk`, `ScreeningEngine` and baselines do not read
  it (`testANoisyCaptureIsDegradedForDetailedMeasuresOnly`).
  `OcularDetailedMetrics.currentVersion` is now **3** and
  `OcularCalibratedGazeMetrics.currentVersion` **2**; older records decode.
  Tests: `OcularNoiseFloorTests` (the estimate, real saccades not counted as
  noise, the threshold rule, noise no longer read as saccades, real steps
  still seen, degraded for detailed measures only, the calibration centre
  point, pooling, versions and older records) and `NoiseFloorTelemetryTests`
  (`testTheNoiseEstimateIsStoredInTheCapturesTelemetry`). One existing
  assertion changed with it: the version pin in
  `testCalibrationQualityPersistsAndVersionOneRecordsDecode` went from 2 to
  3. **Needs a Face ID iPhone:** 1.17.

  **Found on synthetic gaze:** with the adaptive threshold a perfect
  follower shows no false saccades at any noise level tried (0.15° to 0.5°
  a frame per axis). Per-axis noise above roughly 0.22° a frame at 60 Hz
  puts the threshold over 60 deg/s, which is where sub-degree saccades stop
  being resolvable.

  **Still guesses:**
  - `noiseVelocityMultiplier` = 5, chosen so simulated Gaussian noise
    crosses the threshold about 5 times per million intervals. Real noise is
    not Gaussian.
  - `filteredNoiseRMSOverMedian` = 1.55, from the same simulation.
  - `largestSaccadeStillResolved` = 1.0°, and "threshold x one frame" as the
    smallest saccade a capture can see.
  - `minimumNoiseIntervals` = 20.
  - Three seconds of fixation put the estimate within about a tenth of
    itself, so a capture near the limit can land either side of it.
  - The estimate cannot tell camera noise from an eye that is itself
    unsteady. Both raise the threshold, so an unsteady eye partly hides its
    own small saccades. BCEA and position error do not have this problem.
- **2.6d Lateral hold (exploratory).** *Built 2026-11-20. Internal builds
  only, behind a Research toggle that is off by default. Recorded, never
  scored.* With the toggle on, after the protocol's capture has ended and
  its summary has been computed, the dot holds at the far left and then the
  far right of the stimulus field (x = 0.06 and 0.94), 3 s each, as a
  separate capture (`FaceTrackingService.startLateralHold` /
  `finishLateralHold(after:)`). The first 0.6 s of each hold is not
  measured. Per side it records saccade count, side-to-side velocity sign
  reversals and RMS drift (`OcularLateralHoldMetrics`, stored in
  `OcularDetailedMetrics.lateralHold`, shown on the Research screen and
  carried in the research export). It is measured on calibrated gaze when
  the capture's calibration met its bar and on eye-in-head angles otherwise,
  and says which. Its saccade threshold is the protocol capture's (2.6c),
  never estimated from the hold. The scored capture is finished before the
  hold starts: its summary, verdict and everything the service publishes
  are the same afterwards, and losing the face during the hold cannot raise
  the recovery screen
  (`testTheHoldRunsAfterTheCaptureAndLeavesItAsItWas`). Every line of it is
  inside `#if INTERNAL_BUILD`; the public target has no field, no schedule
  and no string for it (`LateralHoldBoundaryTests`, and
  `Scripts/check-public-binary.sh` still passes). It is named "Lateral hold
  (exploratory)" wherever it appears.

  **What it is not.** A phone at 25 to 75 cm spans only about 10 to 15° of
  gaze to either side even along its long edge at the nearest distance. In
  portrait, where this dot sits, it is about 6° to each side at 25 cm, 4° at
  40 cm and 2° at 75 cm. Roadside protocols move the eyes to roughly 45°.
  Nothing here is measured at an angle where they look, so it is **not
  comparable to any field test** and must never be described as one.

  Its tests live in a new target, `SoberInternalTests`, hosted by
  `SoberInternal`, because `SoberTests` tests the public target and none of
  this code exists there: `LateralHoldTests` (schedule, toggle off by
  default, a steady hold, a beating gaze, noise alone, the threshold's
  source, the eye-in-head fallback, an unseen side, storage) and
  `LateralHoldCaptureTests` (the hold after a capture, abandoning it). Run
  them with `xcodebuild -project Sober.xcodeproj -scheme SoberInternal
  -destination '<simulator>' test -only-testing:SoberInternalTests`. **Needs
  a Face ID iPhone:** 1.18.

  **Still guesses:**
  - Dot positions 0.06 and 0.94, 3 s a side, 0.6 s of settling.
  - Reversals: net movement over a 0.15 s sliding span, a 2 deg/s deadband,
    and three times the frame noise.
  - A side needs half its measured time and 15 samples.
  - With the toggle on the internal eye task is 6 s longer. That changes no
    public text: the public build has no toggle.
  - The toggle lives in `UserDefaults` and is not cleared by "Delete local
    research data".
- **2.6e Device QA screen.** *Built 2026-11-20. Internal builds only.*
  Research screen → Device QA (`DeviceQAView`) walks checks 1.1 to 1.10 of
  section 1 one step at a time: what to do, what to expect, what to do if it
  is wrong, then Pass or Fail and notes. Pinned above the step are live
  readouts from a camera running in setup mode: faces in view, distance,
  head position, frame rate, live gaze noise over the last two seconds and
  the saccade threshold it would set (2.6c), plus the noise floor and
  calibration residual of the last stored eye task. Each recorded outcome
  keeps the readouts as they were at that moment. Results are saved as
  local JSON beside the research sessions (`DeviceQAStore`,
  `device-qa-v1.json`), reopen on the first step with no outcome, are
  removed by "Delete local research data", and are added to the research
  export as `deviceQA`. It stores outcomes, notes, a few derived numbers and
  the hardware and build identifiers; no camera image, depth or per-frame
  face data. It reads no face data the capture did not already read: the
  face count was already computed for the second-face check (2.2) and is
  now also shown. Every line is inside `#if INTERNAL_BUILD`
  (`InternalOnlyBoundaryTests`). Tests, in `SoberInternalTests`:
  `DeviceQATests` (the checklist matches the HANDOFF rows, recording, local
  JSON, a damaged file, the research export, deletion) and
  `DeviceQAReadoutTests` (live gaze noise, head position labels). **Needs a
  Face ID iPhone:** 1.19.

  Not built: it covers 1.1 to 1.10 only, as asked. Checks 1.11 to 1.19 are
  not in the walk-through yet. Several steps (1.2, 1.5, 1.6, 1.8) are done
  elsewhere in the app or in Xcode and only recorded here.

  **Still guesses:**
  - Live gaze noise is read over the newest 2 s, refreshed twice a second.
  - A results file that cannot be read, or that a newer build wrote, is
    started again rather than migrated.
- **2.7 Outlier sessions.** Ineligible sessions are excluded, but there's no
  statistical outlier rule and no allowance for people improving with
  practice over their first sessions.
- **2.8 Further cognitive tasks** (visual search, sustained attention). Each
  needs a cited method and must be labelled an engineering measure, not a
  clinical one.

### P2: app completeness
- **2.9 Several guardian contacts.** Built: up to five `GuardianContact`s on
  `SafetyPlan` (first is primary, per-contact call/text), edited in the Safety
  Plan; the result leads with the primary and folds the rest under "More
  contacts". Old saved plans migrate on decode. Still no UI for `selfPhone`, so
  the own-number rule only fires if something sets it.
- **2.10 "Use current location as Home".** It's typed in today. This needs
  location permission and reverse geocoding (network), so it's tied to 4.2.
- **2.11 Uber fallbacks.** Nothing handles "Uber isn't installed", and
  nothing handles the return to the app.
- **2.12 Benchmark harness.** Built: every eye-task capture records detection
  rate, tracking losses, recovery time, processing delay, second-face frames
  and image quality (`CaptureTelemetry`, kept with the session on the phone),
  summarised on the internal Research screen. **Still don't quote vision
  numbers until real captures have filled it (1.10).**

## 3. Pupil model: unfinished work (Shrey)

- **2026-10-08 run: not shipped.** See
  `Training/PupilSegmentation/results/2026-10-08-phone-domain-run.md`. Much
  more robust on degraded OpenEDS frames, clean iris up, but clean pupil
  0.9685 against a 0.9730 bar, and both it and the shipped model fail on a
  second infrared camera (Kaggle set). The next run needs eye images from
  other cameras, ideally MOBIUS (visible-light phone photos with pupil masks;
  needs a hand-signed request to the University of Ljubljana). Start from
  `results/candidate_phone_domain_epoch8.pt`.


- **The retrain was stopped, and the shipped weights are unchanged.** The
  pipeline now trains on 24 subjects (3,405 frames), up from 8, but this
  Mac (8.6 GB RAM) only managed about 18 s per step on CPU, roughly 8 hours
  an epoch. The GPU path swaps at any batch size above 1. Run it on a
  machine with ≥16 GB, or on a cloud GPU:
  ```bash
  cd Training/PupilSegmentation
  python3 prepare_data.py --split train --shards 0-9
  python3 prepare_data.py --split val --shards 0-3
  python3 train.py --data /tmp/openeds_prepared/train --eval-data /tmp/openeds_prepared/val \
      --epochs 6 --skip-baseline --out new.pt
  # export and score in the torch 2.7 environment (README explains why)
  python3 export_coreml.py --weights new.pt --out New.mlpackage
  python3 verify_coreml.py --package New.mlpackage --weights new.pt \
      --eval-data /tmp/openeds_prepared/val --every 4
  ```
  **Bar to beat**, from the shipped float32 package on the same 10 val
  subjects (scored on every 4th frame): **iris IoU 0.9490, pupil IoU
  0.9730.** Ship only if the new package beats both, and update the README
  table if it does. Score it with `--every 4` as above, so both numbers come
  from the same frames. The PyTorch row in the README (0.9478 / 0.9729) is on
  all 1,349 frames, so it is not directly comparable with the Core ML rows.
  That is why float32 Core ML appears to beat its own weights.
- **The real gap is the domain.** OpenEDS is infrared headset footage. Sober
  sees visible-light iPhone selfie-camera crops. More OpenEDS data won't close
  that gap; collecting and hand-labelling iPhone eye images will. Until that
  happens, the model **stays out of the public build**
  (`check-public-binary.sh` enforces this, and `ScreeningEngineTests` checks
  it).
- `train.py --device mps` is unusable on 8 GB machines (swaps at batch ≥2).
  `--device cpu` works but is slow.

## 4. Waiting on a decision (founders, and counsel for 4.2)

- **4.1 A reviewer path to a real result** (`VINAY 1`). **This is still why
  the app is rejected.** A new user needs five accepted sessions before seeing
  a result, so App Review never sees one. A labelled sample mode was proposed
  and turned down as scoped. Something has to replace it.
- **4.2 Heartbeat, phone-offline and parent alerts.** These need a server and
  push notifications. That changes the App Privacy answer from "Data Not
  Collected", requires changing `check-public-binary.sh`, and needs a privacy
  policy covering continuous location reporting for minors. Note that iOS
  cannot tell that a phone is *off*; the most it can honestly say is "hasn't
  checked in recently".
- **4.3 What "breath" means.** `BreathReferenceMetadata` exists but is always
  `nil`. It models a breathalyzer reading the user types in. Decide: manual
  entry, a paired device, or drop it.
- **4.4 Should iPhones without Face ID be able to install the app?**
  (`SHREY 6`) They now run a camera-free check, so this is less urgent.

## 5. Blocked

| What | Needs |
|---|---|
| TestFlight | An App Store Connect API key for team `CPRVLR97XJ`, then `Scripts/upload-testflight.sh` |
| Calibrating the score thresholds (`VINAY 2` / `SHREY 5`) | Real sessions from real people |
| All of section 1 | A Face ID iPhone |

## 6. Checks to re-run before the next submission

All passed on 2026-10-07 (see the state section). Re-run them on the commit
you submit:

```bash
xcodebuild ... test
Scripts/check-public-binary.sh           # needs an archive
Scripts/rehearse-app-store-package.sh
node --test Scripts/tests/release-ops.test.mjs
```

`check-public-binary.sh` takes a derived-data path, e.g. the one the test
run used.

Code that exists only behind `INTERNAL_BUILD` (2.6d, 2.6e) has its own
bundle, which the commands above do not run:

```bash
xcodebuild -project Sober.xcodeproj -scheme SoberInternal \
  -destination '<simulator>' test -only-testing:SoberInternalTests
```

## 7. Machine notes

- **Disk:** a full build uses about 2.3 GB of derived data. The disk filled
  during this work and stopped everything. Keep ≥5 GB free.
- **Tests under `~/Downloads`:** tests that read source through `#filePath`
  hang there. Copy the tree elsewhere and build from the copy.
- **Load:** run UI suites only when load average is under about 30, and only
  one simulator at a time.
- **Model export:** coremltools 9 crashes (segfault) under torch 2.12. Export
  from a torch 2.7 virtual environment.
