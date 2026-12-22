# BreaksNBricks

An original iPhone brick-breaker designed around a 1990s New York subway and hip hop vibe: a tiled station wall, a black station sign, bricks in amber and red, and stops counted up the street numbers. It has its own levels and art, and it implements the mechanics of the brick-breaker genre.

Not affiliated with or endorsed by the MTA or any transit authority.

<p align="center">
  <img src="docs/images/5th-st-balls-in-flight.png" width="280" alt="5th St: a volley of white balls hits numbered orange and red bricks, some of them triangles, with white rings to collect.">
  &nbsp;&nbsp;
  <img src="docs/images/8th-st-bomb-bricks.png" width="280" alt="8th St: numbered red, orange and amber bricks, dark gray bomb bricks and white rings, with a volley just launched.">
</p>

**Status:** the 10 stops of version 1 are playable and frozen; stops 11 and beyond are not built. 244 package tests pass. It is not on the App Store.

## Look and feel

I designed the game around the look and attitude of 1990s New York: the subway and the hip hop of that era. The board is a dark tiled station wall. The header is a black sign with a thin white line along its top, a colored dot for the subway line, and the stop name in bold, like "10th St". The Release build uses the Warm palette: ambers, oranges and deep reds, with a yellow warning row at the bottom like a platform edge. Bricks change color as their numbers count down, rings are white and bombs are dark gray. It is inspired by the era and not copied from anything.

## How it plays

You aim, release, and a volley of balls (100 at the start of a stop) flies at a board of numbered bricks. Each hit takes one point of health off a brick. White rings are picked up by the first ball that touches them and add one ball to the next volley. After each turn the bricks drop one row and a new line arrives. You lose if a brick reaches the yellow warning row at the bottom. You win when the stop has no more lines to come and no bricks left.

- **Stops and lines.** There are 10 stops, named "1st St" to "10th St", on 3 subway lines of 3, 3 and 4 stops. Stops 1 to 3 have square bricks and rings, stops 4 to 6 add triangles, and stops 7 to 10 add bomb bricks.
- **Aiming.** Drag on the board or use the slider along the bottom. The aim preview stops at the first brick. Lifting your finger launches.
- **End turn.** The button next to the ball count plays out the rest of the volley instantly, then the normal end of turn happens: the ring bonus, the win check, the drop and new line, then the lose check. It does not stop balls that are in the air.
- **Sound** is built but off by default.

### Debug builds

Debug builds have extra screens that Release builds do not contain.

- **Debug panel.** Long-press the black header sign on the game screen. It holds a palette choice (Green, Warm, Cool night), the mode of the fast-forward button (End turn, or a 4x speed toggle), the Feel switches and strength sliders (visual feedback, haptics, a volley speed ramp, and sound, which stays off by default), the playback speed from 30 to 90 ticks per second, and the drawn ball size from 1.0x to 1.5x.
- **Stop list.** A "Test stages (debug)" section lists the small hand-built stages used by the tests. Debug builds also contain review screens for generated candidate stages, which stay empty unless generated stages are added to the build.

## Architecture

- **`BrickCore`** is a pure, deterministic Swift simulation. It uses fixed-point integer math (4096 units per cell), a precomputed table of aim directions, swept collision, documented tie-breaking and a seeded random generator (SplitMix64). It imports no Foundation and no UI frameworks and uses no floating-point types, and a test enforces that.
- **Other package targets** in the same package: `StageFiles` (reading and writing stage files, which needs Foundation), `GameSession` (a play as the screen drives it: real-time ticks, aiming, launching, the bomb blast plan), `StageBot` (a bot player that playtests stages) and `StageGenerator` (recipes, building lines, rule checks and ranking). Three command-line tools use them: `golden-replays`, `bench` and `stage-generator`.
- **The app** in `App/` is SwiftUI for screens and SpriteKit for the board. SpriteKit only draws the state that `BrickCore` produces.
- **Golden replays** in `stages/test/replays` are recorded plays of the test stages. The tests replay each file and compare the result with the recorded one, so a change in behavior shows up as a failing test. `cd BrickCore && swift run golden-replays check` verifies them from the command line.

## Requirements

- Xcode with the iOS 26 SDK. The package uses swift-tools-version 6.2, and the app targets iOS 26.0, iPhone only, portrait. I built and tested it with Xcode 27.3 (Swift 6.4.4).
- No third-party dependencies. The package has none, and the Xcode project references only the local `BrickCore` package.
- The package and app build on macOS with Xcode only (the package uses Apple's Core Foundation, so it does not build on Linux).

## Build and run

- **Tests:** `cd BrickCore && swift test`
- **Simulator:** open `App/BreaksNBricks.xcodeproj`, choose an iPhone simulator and run. No additional project configuration is needed; the project builds with an example bundle ID and no signing team.
- **A real device:** copy `App/Local.xcconfig.example` to `App/Local.xcconfig` and fill in your development team and your own bundle ID. That file is ignored by git.

## Tests

`swift test` in `BrickCore` runs 244 tests: 143 in BrickCoreTests, 43 in StageFilesTests, 26 in StageGeneratorTests, 25 in GameSessionTests and 7 in StageBotTests; some of them run several input cases. There is also one UI smoke test in `App/BreaksNBricksUITests` that plays a stage through the real app. The count may never drop without an explanation.

## How this was built

I set the goals and the rules and made every decision. Claude Code wrote the code, one step at a time, and I reviewed each result before the next step began. A separate Claude chat acted as design lead and wrote the design docs and the numbered change requests. ChatGPT and Perplexity reviewed the design, and ChatGPT (through Codex) reviewed the code. The files `CLAUDE.md` and `AGENTS.md` describe the roles.

Tests and reviews caught real problems:

- **A ball inside a triangle.** An earlier stress run found a ball 548 units inside a triangle. A ball bouncing between a slanted face and the brick below sat 1 unit past the face, which counted as "behind" it. The fix is a contact tolerance, and the exact path is now a regression test.
- **A weak test.** Codex noted that the stress test only checked points, so a ball that clipped a brick and left within one tick could pass unseen. The test now checks every segment of each ball's path.
- **A rounding bug.** The frame-rate test found that 60 frames of a 60th of a second gave 59 ticks. Time is now kept exactly, in attoseconds, and a test demands the same ticks at 24, 60, 90 and 120 Hz.
- **A silent drop.** An edit script emptied a test file and the suite fell from 100 to 80 tests while still passing. The test count gave it away. Lesson: watch the test count, not just the pass mark.

## License

MIT. See `LICENSE`. Copyright (c) 2026 Tim Strickland.
