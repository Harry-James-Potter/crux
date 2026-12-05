# Crux: notes for Claude

Crux is an iPhone and iPad app for a table tennis footwork drill with BlazePod lights and the camera: each ball lights a
pod on the far half (where it comes from) and one on yours (where it bounces); the camera follows the player and a tracker
light moves from pod to pod; the player brings it onto the target before the swing, and each ball is judged. The app is
called Crux; the pods keep their name, BlazePod. It follows Orion's design (the owner's other app) with a teal accent.

## Hard rules

- Never write to the pods' firmware update (Nordic's buttonless DFU, `8E400001-F315-4F60-9FB8-838830DAEA50`), from the
  app, tests or tools, and never start a firmware update. Writes are built by `PodProtocol` only (the unlock and the
  colour), `PodProtocol.validate` checks every write, and `PodProtocolTests.testFirmwareUpdateCanNeverBeWritten` proves
  the rest can't go out. Discover only the UART, colour and tap services.
- No personal data (email addresses, real names) in code, commits, logs or fixtures. Pod identifiers in examples are made
  up.

## Where things are

- `CruxKit/` (Swift package, no UI, builds on Linux): `Geometry.swift` (points, the picture-to-table homography,
  `TableCamera`: where the camera is, from the corners and the lens, so your hips are placed at their height),
  `Table.swift` (the table, the two layouts and their spots, which pod is on which spot, the pods that keep their
  place from one layout to the other), `TableFinder.swift` (the table's corners named from their shape, in any order:
  the camera is behind the far end, facing you; the table among the quadrilaterals Vision finds, by how like a table
  seen from the tripod each is (`TableCamera.misfit`), two halves joined at the net; the person playing among several), `Shot.swift` (a ball: contact
  point, zone, stroke, where to stand), `Tracking.swift` (the tracker light, judging by the hitting zone along the ball's path (`HittingZone`, from
  the stance just before the swing), the hips' track, swings),
  `DrillMachine.swift` (a set, HIIT's rounds and rests, or a game's turns: lights, judging, counts, each ball's points and
  record, on a clock you give it), `Game.swift` (a game's rules: the warm-up, lives, combos, levels; players, turns,
  standings, what to beat, the high scores), `Scoring.swift` (`BallScore`: a ball's points out of 100, position 60, speed 30, balance 10;
  `BallRecord`: a ball kept with its set, with where you stood against the spot), `ProgressReport.swift` (Progress:
  sets over time, weeks, the parts of the score, weak spots, strokes, where you stood stroke by stroke, days in a row;
  `SampleHistory`: the demo player's sets over weeks, for tests and screenshots), `Settings.swift` (settings, words, the planner, the stance calibrator), `Lights.swift` (what pods show,
  stats, records and CSV; sets that can't be read are skipped, not lost), `PodProtocol.swift` (the pods' Bluetooth
  messages), `SimulatedPlayer.swift` (the demo player, also used by the tests), `Remote.swift` (following a set from
  another device: `LiveSet`, what the set screen shows; the messages; `RemoteWire`, their framing).
- `ios/` (the app): `project.yml` (XcodeGen; `Crux.xcodeproj` is generated, not committed), `Config/Crux.xcconfig`
  (bundle id, team; `Local.xcconfig` overrides it and isn't committed), `Crux/App` (`CruxApp`, `AppModel`),
  `Crux/Pods` (`PodCentral`: Core Bluetooth), `Crux/Camera` (`CameraService`: capture, Vision's body pose for everyone in the
  frame (the app follows the player), a still frame on request; `TableDetector`: Vision's rectangles, and a drawn table
  for the UI tests; `CameraPreview`), `Crux/Drill` (`DrillEngine`: the set on a 60 Hz clock; `Tones`: the lock and HIIT's sounds), `Crux/Remote`
  (`RemoteHost`: Bonjour `_crux._tcp`, peer to peer, the set 15 times a second and the camera's pictures; `RemoteFollower`;
  `LoopbackLink` for the UI tests, `-Following`), `Crux/Views` (`DashboardView`: Progress, with Swift Charts; the set
  screen and the drill page have an iPad layout, by horizontal size class), `Crux/Resources`. The iPhone is portrait
  only; the iPad turns any way except while its camera is in use (`AppModel.needsPortrait`, `Orientation`).
- `design/icon.py` draws the app icon into the asset catalog. `docs/PROTOCOL.md`: the pods' protocol.
- `.github/workflows/release.yml` sends a build to TestFlight; `tools/release/asc.py` makes and removes its signing
  certificate and profile through the App Store Connect API (`test_asc.py` tests it against a stand-in, in CI on Linux).
  `docs/RELEASING.md`: setting it up and using it.

## Working on it

- `swift test` in `CruxKit/` runs on Linux too; use it first. CI tests CruxKit on Linux on every push, and builds the
  app for the simulator when the commit message has `[ios]`: the UI tests run on an iPhone and an iPad simulator, and
  their screenshots (the iPad's named `ipad-…`) go to the `ci/screens` branch. UI tests launch with `-UITesting`
  (nothing saved, the demo player, no opening, the drawn table for Camera), and `-HIIT`, `-Game` (two players, a short
  warm-up), `-Dark`, `-Following`, `-History` (sets over the last weeks, and two games), `-Launch` (the opening, held
  until tapped).
- `[testflight]` in a commit message sends that commit to TestFlight once CI passes (release.yml). The repository is
  public and so are the workflow's logs: keep names, the team ID and anything from the build out of them.
- The drill's geometry comes from the interactive prototype made before the app (the shot, zones, stances, tracker bias
  8 cm and hold 6 cm, tolerance 10 cm). Judging has moved on from it: a ball is good in the hitting zone, where your
  stroke crosses the ball's path (1.5× the tolerance across, 2× nearer to 5× further back), not within the tolerance
  of one spot; the target is green as soon as you're in it. Balls are judged on the beat by default (80% of the time between balls,
  no swing needed); at your swing as a choice, where a swing out of the zone doesn't end the ball while another can come. Where to stand is beside the ball and behind it along the ball's path, so a
  diagonal ball comes in front of you. Change core.js and `Shot` together, with the reference values in `TableTests`.
- Swift 5 language mode, minimal concurrency checking, iOS 17. Classes aren't `@MainActor`: Core Bluetooth runs on the
  main queue and camera results are passed to the main queue.

## Look and words

- iOS 26 design (Liquid Glass), system font. The CRUX wordmark is Futura Medium in capitals spaced 0.42 em. The app opens
  on the prototype's opening (`LaunchView`, about 2 s, a tap skips it): the night sky (`#040508` to `#14151D`, also the
  system's launch screen), Crux's stars, a pod lighting up, the wordmark.
- Light by default; Settings › Appearance chooses Light, Dark or Automatic. Teal `#00827C` (`#4DA8A3` as a tint in Dark)
  is the one accent: the tint of every control and the fill of primary actions (`ProminentButtonStyle`). The table is
  black on the floor (`#EEF1F5` light, `#161D2A` dark). Pod colours, on the pods and on screen: the ball's line blue
  (where it comes from and the target), you (the tracker) white, locked and good green, miss red; every pod flashes white
  at the end of a HIIT rest. White on the floor or the camera picture gets a dark ring.
- Plain, short words in sentence case; buttons say what they do. Dynamic Type, a VoiceOver label on every control.
