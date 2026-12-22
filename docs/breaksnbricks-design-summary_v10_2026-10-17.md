# BreaksNBricks v1 Design (Document version 10, Oct 17, 2026)

**Historical snapshot.** This document was written before and during the build and is kept as a record of the design. The README has the current status. Known differences in the app today:
- **First line color:** the app ships a warm palette, so the first subway line is amber, not green.
- **Brick colors:** bricks step through the palette's colors as health changes. Darker does not mean tougher.
- **Palettes:** there are three (Green, Warm, Cool night). Debug builds can switch between them; Release builds always use Warm.
- **Fast-forward:** the button is "End turn", which plays out the rest of the volley at once. The 4x toggle is a Debug option, and there it stays on across volleys.
- **Skip:** a skip that discards balls in flight is still post-v1 and not built. End turn discards nothing.
- **Playback speed:** a volley speed ramp, on by default, raises playback from the normal 50 ticks per second to as much as 2.5 times that during a volley.

This was the handoff design document for the build and superseded every earlier design version.

No rules changed from v9.

**About this version:** v10 reorganizes v9 for the builder, adds the tile band and rollsign intro, merges the two header descriptions, and fixes one wording conflict about color and health.

## For the builder (Claude Code)

**What this is:** an iOS brick-breaker game, iPhone first. When this was written, the design was complete and no code existed yet. The build started with BrickCore, a pure Swift simulation package.

**Ownership:**
- This file lives in the repo's `docs/` folder under its versioned name. Claude (Opus 5.5) in the design chat is the design lead and owns it, including during the build. Claude Code treats it as read-only and raises gaps as questions for the design lead (see `CLAUDE.md`). When a decision changes the design, update the doc, bump the version number and date, and add a line to the revision history at the end.

**First session (historical, no longer instructions):** the plan for the first build session was to:
1. Create the project repo, with this doc and the UI design doc in `docs/`.
2. Confirm rendering with the owner before writing UI code (since decided, see Open items).
3. Start build step 1: the BrickCore simulation core with unit tests.

**Visuals live in a separate document.** The UI design doc (`breaksnbricks-ui-design_v3_2026-10-21.md` or later) is the UI design brief, worked on separately from the game implementation. It is the source of truth for anything visual; this document is the source of truth for rules. The Visual identity section below is a summary for context; if the two differ, the UI doc wins on visuals.

**Working with the owner:** concise and conversational, no em dashes, one question at a time. Give options with a clear recommendation and reasoning. Push back directly when something seems off. Don't reopen decided items. Keep provenance clear.

**Provenance markers:**
- Unmarked rules are the owner's decisions or carried over from earlier versions.
- **(R)** marks a recommendation from the Claude and ChatGPT design reviews, adopted with the owner's approval. The owner can still veto any of them.
- **Guess** marks a starting value to tune by playing.

**Scope principle (the owner):** minimize v1 complexity.

## Overview

**Working title:** BreaksNBricks. The internal simulation package is BrickCore.

**Reference genre:** the classic brick-breaker genre. Mechanics started from it, but BreaksNBricks deliberately differs in many places (marked where relevant). Other games' stages are style references only. Our content (health, patterns, ring placement, stage length) is our own design and lives in generator config.

**Design principle: relaxed play.** The player makes the interesting decision (aim), launches a volley, and can look away while it plays out. There is no time pressure and no penalty for not watching. When the player returns, the board shows the outcome clearly. Loop: assess, aim, launch, disengage, return, assess, aim again. Avoid anything that demands continuous attention.

## Terminology
- **Stage:** one numbered level, unique and fixed, with its own line sequence, rings and bombs.
- **Layout:** the saved data for a stage. Layouts ship with the app.
- **Board:** the play area at a given moment. Lines not yet spawned are not on the board.
- **Row:** a fixed horizontal position on the board grid.
- **Line:** a row of content in a stage's sequence. It enters the board and moves down through the rows. The line counter shows lines not yet spawned.
- **Volley:** the balls in motion.
- **Turn:** the full cycle from aiming through resolution. Don't use "shot".
- **Warning row:** the single name for the lose row at the bottom of the board.
- **Brick:** plain, triangle or bomb.
- **Pickup:** anything a ball touches without damaging it. Rings are the only pickup in v1.
- **Subway line:** a group of consecutive stages sharing one color (see Progression). Context makes clear whether "line" means a board line or a subway line; prefer "subway line" in code and docs where it could be ambiguous.
- **Transfer:** the move from one subway line to the next. Only that.

## Board and grid
- **Size:** 11 rows by 9 columns.
  - Row 1 is an empty buffer row at the top.
  - Rows 2 to 10 are the 9 playable rows.
  - Row 11 is the non-playable warning row at the bottom.
- **Ball travel:** balls move freely through the buffer and warning rows. Only the floor below the warning row absorbs balls. (R)
- **Opening state:** a stage opens with 6 rows filled and 3 empty rows of room.
- Rows, columns and starting depth are config values in the layout data and may vary by stage.
- **Spawning:** new lines spawn into the top playable row. (R)
- **Stage length:** total lines = starting rows + the initial line counter. Each turn spawns one line and decrements the counter by 1. After the counter reaches 0, no lines spawn. Clamp at 0.
- **Lose:** a brick descends into the warning row.
- **Win:** the line counter is 0 and no bricks remain.

## Object families
- **Bricks** (plain, triangle, bomb):
  - Each has a numeric health (hits remaining).
  - Triangles and plain bricks behave the same except for shape.
  - Color never affects rules. Visually, deeper shades show tougher bricks (see Visual identity).
- **Pickups** (rings only in v1):
  - No health, and they don't deflect balls.
  - They don't count toward "no bricks remain" and never cause a loss.
  - Blasts don't affect them.

## Simulation constants
Define all of these in one block. Values are tuned later. (R)
- Cell size and ball radius.
- Speed per tick.
- Launch spacing, in ball diameters, converted to ticks. Guess: 1.5 diameters between ball centers.
- Damage per hit = 1.
- Minimum angle off horizontal for the anti-stall rule. Guess: about 2 degrees. Must be above 0.
- Walls: left, right and top reflect. The floor absorbs.
- A ball is out of play when it touches the floor.

## Aim (R)
- Directions come from a fixed table of precomputed integer direction vectors, all at the fixed speed. The slider and drag pick an entry.
- The table covers the full circle at one resolution and is symmetric across both axes. The player aims from the upward half; the rest exists for the anti-stall rule.
- Choose the resolution so aiming feels continuous on the slider. A replay stores the table index.
- Rounding gives tiny speed differences between table entries. That is acceptable and fully deterministic.
- There is no separate minimum launch angle. Only the anti-stall rule limits near-horizontal directions.

## Turn flow
1. **Aim** by drag or the bottom slider. The dotted preview shows the path, including wall bounces and any anti-stall adjustment. The preview runs the same BrickCore path code as the real shot, so they never disagree. (R)
2. **Launch:** balls launch one after another as a constant stream, from the same origin along the same direction, at the launch spacing. Fixed speed. No ball-to-ball collision.
3. **Volley:** the board doesn't advance while any ball is in motion. The player may fast-forward.
4. **Resolution,** once all balls are out of play. All contacts during the volley (damage, bombs, rings) are already resolved, so a ring touched in the final volley before it would reach the warning row still counts. (R) In order:
   1. Apply the ring bonus to the next volley size.
   2. Check win: the line counter is 0 and no bricks remain. If so, win.
   3. Otherwise descend all bricks and rings one row. Remove any ring now in the warning row (no effect). If the line counter is above 0, spawn the next line into the top playable row and decrement the counter.
   4. Check lose: any brick is in the warning row.
   5. Move the launch point.

Win is checked before descent, and bricks only move during resolution, so a win and a loss can never happen on the same turn. (R)

## Anti-stall rule (R)
- A ball's direction is never closer to horizontal than the minimum angle. If it would be, snap the ball to the nearest aim-table direction that meets the minimum angle, keeping its up or down direction and its left or right direction. If exactly horizontal at launch, use upward (the ball starts on the floor, so downward would end its turn at once); if exactly horizontal in flight, use downward. Table entries share the fixed speed, so speed doesn't change.
- Applies at launch and after every bounce. Triangles can turn a steep ball nearly horizontal, so this matters in v1.
- A snap can change direction slightly after a triangle bounce. At about 2 degrees that is accepted.
- The aim slider has no minimum, but a near-flat aim is adjusted by this rule, and the preview shows the adjusted path.
- Why: every turn is guaranteed to end, which keeps relaxed play intact with no skip button in v1.

## Physics and collision (R)
- Triangles reflect balls off their slanted edge as a true 45-degree surface. All four orientations exist.
- Swept (continuous) collision: find the earliest impact per tick and resolve multiple impacts within one tick.
- Reflect off the surface normal. At corners, reflect along the corner-to-center vector.
- A flush seam between adjacent bricks acts as one flat wall and damages only the brick hit first.
- Process balls in launch order and apply damage immediately.
- **Ties:**
  - Same-moment impacts for one ball: surfaces facing the same direction (such as the two faces of a flat seam) count as one surface, and the ball reflects off it normally. If the ball touches surfaces facing different directions at the same moment (a pocket, such as a wall and a brick at right angles), it reverses direction, coming straight back out the way it came. This replaces the earlier "sum the normals" rule: it matches the original intent ("a wall and a brick at once reverse both directions"), is exact for square pockets, doesn't depend on the order surfaces are found, and always sends the ball back out of the pocket.
  - One contact moment damages at most one brick, whether the bricks share a flat seam or the ball hits two different faces at once (a pocket). If several bricks qualify, the brick in the physically lower row (larger row number, nearer the launcher) takes the damage, then the lower column number (further left).
  - A ball can't hit the same surface twice in zero time: after a bounce, ignore that surface until the ball is no longer touching it.
- **Math:** no floating-point math library calls (trig, square root and similar) in the simulation. A deterministic integer square root is allowed where collision needs it, such as corner hits. Results are deterministic, not geometrically exact. Document the integer method in BrickCore (rounding rule, earliest-root choice, contact-time comparison, how contact points and normals are stored) and cover it with tests.

## Determinism and testing (R)
- Fixed-point integer math for positions and velocity.
- A small seedable random number generator of our own (Swift's built-in one can't be seeded). v1 has no gameplay randomness, but the generator tool and post-v1 features need it. Don't depend on Set or Dictionary iteration order.
- A replay is: layout + simulation version + seed + list of aim indices.
- Simulation ticks are independent of rendered frames. Fast-forward runs more fixed ticks per second of real time, never a larger time step.
- **Tests:**
  - Unit tests from day one.
  - Fast-forward equivalence: normal speed and several multipliers produce identical event logs and final states.
  - Physics regression suite: each triangle orientation, a seam hit, a simultaneous wall and brick contact, a bomb chain, a ring touched in the last volley before it would reach the warning row, and a near-horizontal ball.
  - Golden replays, once the core rules are stable (build step 2).

## Balls and volley
- **Starting volley:** a flat 100 on every stage. A deliberate choice that gives health tuning a fixed anchor. The layout file has a `startingVolley` field.
- Keep three values distinct: starting size, current size and next-turn size. The visible counter updates live as rings are collected.
- **Rings:**
  - Consumed by the first ball that touches it: +1 to the next volley, then gone.
  - Size: a circle centered in its cell, radius 1/4 of a cell (guess, in the constants block). A ball takes it when the two circles touch. Taking a ring never changes the ball's path.
  - Descend with the bricks and stay until touched.
  - An untouched ring that reaches the warning row is removed with no effect.
  - **Ring cap (the owner's decision, Oct 24):** never more than 6 rings on the board at any time, at the start of a stop and as new lines come in. The stage generator enforces and rule-checks it.
- One ball type at a fixed speed.

## Bombs
- In v1. A bomb fires when its health reaches 0. A single hit doesn't trigger it.
- **Blast shapes are data** (lists of affected cells): row, column, cross, and 3x3 including diagonals.
- A blast removes the affected bricks outright. A bomb caught in a blast fires regardless of its remaining health. (R)
- Chains resolve fully at that contact, before the next ball moves, using a stable breadth-first queue. Each bomb is queued and fires at most once. (R)
- Blasts don't affect pickups.

## Fast-forward and skip
- **Fast-forward** is in v1. It only shortens the wait; physics and results are identical. It's a toggle (tap again to return to normal speed), lasts one volley only (it turns off when the volley ends, the owner's decision Oct 25), and resets to normal speed at the start of each new stop (the owner, Oct 23).
- **Playback speed:** the simulation runs at 50 ticks per second of real time (tuned by hand on a device, Oct 23 to 25), and fast-forward runs 4x as fast. Playback speed is presentation only: it never changes the simulation, so stages and golden replays are unaffected. Both are tunable app constants. Ticks are tied to elapsed time, never to the display's frame rate, so the game runs at the same speed on 60 Hz and 120 Hz screens.
- **Skip** (end the turn now, discarding in-flight balls) is post-v1, along with its accident protection. When added, decide whether rings already hit still count.

## Launch point
- On a stage's first turn, the launcher starts at the center of the floor.
- After each volley the launcher moves to where the first ball landed. Our own rule, chosen over a fixed center because a moving launcher gives each turn a fresh starting point.
- If several balls land in the same tick, the earliest-launched ball counts as first. (R)
- Implement as a swappable policy in BrickCore, with first-ball-to-land as the default and a fixed-center policy for testing.
- Clamp to the walls minus the ball radius. (R)

## Stage layouts and shipping
- A stage's layout is fixed: replaying stage N gives the same layout every time, for every player.
- Stages ship as data. The app loads bundled layout files and never generates stages while playing. (Runtime generation was rejected: any generator change in an update would silently alter old stages.)
- Shipped stages can be fixed in later updates. Each layout carries a version number so every change is deliberate.
- **Layout file fields** (R):
  - schema version, simulation version, layout version
  - `startingVolley`
  - rows and columns
  - starting rows (the lines on the board at the start)
  - the remaining line sequence, whose length is the initial line counter
- Claude Code designs the exact file format in build step 2, against these fields. The loader validates: coordinates in range, no two objects in one cell, consistent line count, and `startingVolley` equal to 100 for every v1 layout. (R)
- Rerun the bot on all shipped stages whenever physics changes, and flag drift. (R)

## Progression: streets, subway lines and transfers
- **Stops are streets:** stage N is "N St" with an ordinal number, in signage style ("1st St", "2nd St", "3rd St", "4th St", "12th St", not "12th Street"; the owner's decision, Oct 25). Street numbers count continuously across the whole game, like a real city, so the stop name always matches the stage number.
- **Subway lines group the streets:** v1 is 10 stops (the owner's decision, Oct 24): three subway lines of 3, 3 and 4 stops, matching the three difficulty bands. Stops 11 to 20 are post-v1. The number of subway lines and stops per line are config values; lines can differ in length (for example, a short first line gets new players to their first transfer sooner).
- Each subway line has its own color, used for that line's bricks, map line and tile band. Lines can be named for avenues ("1 Av Line"), generic and not copying real routes.
- **Transfers:** clearing a subway line's last stop shows "Transfer here for the 2 Av Line". The line color changes, and the next stage is where a new mechanic first appears (triangles at stop 4, bombs at stop 7). Presentation only, no rule changes.
- Considered and not chosen: transfer stages mixing two lines, choosing between lines (possible much later), and theming portals as transfers.

## Visual identity
Theme (decided): **NYC subway with a 90s hip hop and chill breaks feel**, clearly different from the neon-on-black look common in the genre. Details below are the current direction, to be finessed once things move on screen.

**Core rule: tiles are bricks, symbols are pickups.** Anything breakable is a square or triangle tile. Anything a ball collects or passes through is a transit-style symbol.

**Board:**
- **Bricks:** flat tiles on a dark station wall, health number on the tile. Each stage uses its subway line's color in a few shades, with deeper shades for tougher bricks. Tiles sit edge to edge with thin grout lines so the board reads as one wall, not a periodic table.
- **Bombs:** dark gray tiles with health numbers. White edge stripes (and a small arrow) show the blast direction. They look like bricks, not power-ups.
- **Rings:** plain white circles, like local route symbols.
- **Tile band:** a colored tile band along the top of the board in the subway line's color, inspired by the color-coded tile bands in older stations. It changes color at each transfer, and the last stop of each subway line (the transfer stop) gets a wider band, like express stations on the real walls.
- **Warning row:** the yellow platform-edge strip. When a brick is one row from the warning row, "Watch the gap" appears on the strip. (NYC phrasing on purpose; "Mind the gap" is London.)

**Signs and screens:**
- **Style:** classic 90s signage. White Helvetica-style type on black, a thin white line along the top, and the subway line's color circle as the only color. Flat, not a glowing screen.
- **Stage header:** "This is 12th St", with the line's color circle and a station dot on a thick line, plus lines to go.
- **Stage start (rollsign):** the stage name ("13th St") with its line circle rolls into place like the scrolling rollsigns on 80s and 90s subway cars, while "Stand clear of the closing doors, please" shows briefly. It never blocks play or needs a tap.
- **Progress map after each clear:** a strip map in the classic signage style. A thick line in the subway line's color, stop names on a diagonal, a "Further stops" ellipsis to compress the middle and "Last stop" at the end. "You are here" marks the current stop; after a clear the marker slides along and the map shows "Next stop: 13th St". Keep the metaphor light and don't force stations into every screen.

**Reserved symbols for later:**
- **Diamond:** post-v1 damage pickups (the "express" symbol).
- **Stairs:** the parked diagonal bomb. A square bomb tile with a subway-style stairs icon whose slope shows which diagonal it blasts; mirrored stairs give the two diagonals. Stays square, so no new collision shape.

**Rules for the theme:**
- Inspired, not copied: no real line letters or numbers in symbols, no real route names, and no transit authority logo.
- No graffiti for now. (If it ever returns: 90s trains were graffiti-free after the 1989 cleanup, so station walls or stage-clear moments are truer to the decade.)

**Still open:** final palette values, triangle look, typography details, motion, and the stage-clear moment.

## Stage generation pipeline (Mac development tool)
A small program in the same project, run on the Mac. It reuses BrickCore and isn't part of the shipped game.
1. **Recipe:** each stage gets a config from its stage number: line count, brick density, health range, ring count, allowed brick and feature types, difficulty tier.
2. **Build lines:** fill each line's columns with a pattern (blocks, gaps, mirrored shapes), plain and triangle bricks, health from line position and difficulty, and rings in empty cells.
3. **Rule checks:** reject lines with no gaps, badly placed bombs, or health out of range.
4. **Bot playtest** in the full BrickCore simulation, so ring collection and volley growth are modeled automatically.
   - Strategies (R): random angle; greedy (the aim dealing the most total damage in a full simulated volley, ties to the lower aim index); ring-seeking.
   - Metrics (R): won or lost; closest approach in rows from the warning row (lower means more danger, labeled that way in reports); turns with a brick within 2 rows; cleanup turns after the line counter reaches 0; best and worst results per strategy; total lines and initial line counter shown separately.
   - The metrics are a starting set and must stay easy to change. The bot's report is a first screening only.
5. **Human review:** several candidates per stage, from different seeds, load into a debug-only candidates set so the owner plays them on a device and marks keep or reject.
6. **Freeze:** kept layouts are saved as data and bundled with the app. Only kept stages ship.

A stage can't be cleared early, since a win needs the line counter at 0. Difficulty is about how close bricks get to the warning row and how long cleanup takes.

## Difficulty ramp (stops 1 to 10)
- **Knobs:** line count, bricks per line, health range, ring count, allowed brick types.
- A new mechanic first appears on an easy stage, at the start of a new subway line.
- **First sketch (guesses, tune by playing):**
  - Stops 1 to 3 (first line): gentle. Squares only, few bricks per line, health well under the volley, plenty of rings.
  - Stops 4 to 6 (second line): triangles arrive. More bricks, health climbing toward the volley size.
  - Stops 7 to 10 (third line): bombs arrive. Denser lines, rings scarcer, health toward the volley size by stop 10.
- **Line count (guess):** about 15 total lines for stops 1 to 3, rising to about 25 by stop 10.
- Health versus volley size isn't linear, so let bot results drive tuning. Watch whether bombs flatten the difficulty in stops 7 to 10. (R)
- A rising difficulty curve is a target, not a pass/fail gate. (R)

## BrickCore scope (M1)
A pure Swift package with tests. No UI, UIKit or SpriteKit imports.
- **Owns:** the grid, brick and pickup types, the aim table; ball movement, collision and the anti-stall rule; brick health and damage, bomb depletion and chains; ring collection and volley growth; turn flow, the line counter, win and lose; deterministic simulation and state transitions.
- **Layout data supplies:** brick positions and health, ring and bomb placement, starting rows, the line sequence, rows and columns, stage-specific tuning.
- **Outside the core:** rendering, animation, touch input, presentation.
- General algorithms live in BrickCore. Where a rule varies by stage, layout data supplies the parameters.

## Build order
1. BrickCore simulation core with unit tests. Fixed-point math, the aim table and the layout version fields go in from day one: cheap now, painful later. (R)
2. A few hand-written test stages in the shipping data format. Design the layout file format here. Add golden replays and the physics regression suite once the rules are stable. (R)
3. Stage loading in the game, plus a debug-only candidates set.
4. The bot player and the Mac stage-generation tool, then v1's 10 stops.
5. Progression and presentation: title screen, progress map ("You are here", "Next stop"), rollsign stage intro, stage clear and stage lost, transfers, pause and settings, built from whatever the UI doc has settled by then.
6. ML later, if ever.

## Open items
- **Rendering (decided Oct 22, the owner):** SpriteKit for the board (embedded via SpriteView) and SwiftUI for everything else. SpriteKit only draws BrickCore's state.
- **Minimum iOS version (decided Oct 22):** iOS 26. iPhone first.
- **Name check:** App Store, web and trademark search for BreaksNBricks.
- **Power-ups after stage 20:** timing not set; with v1 now 10 stops, both stops 11 to 20 and power-ups are post-v1. The owner may revisit whether power-ups belong in v1. If so, the recommended option is one power-up only: the damage pickup (diamond), introduced at a subway line transfer (originally the fourth line, stage 16, which is now post-v1). It reuses the bomb's blast-shape data and needs no randomness. The gem would stay post-v1.
- **Ball power-ups:** a category seen in the genre, never discussed.

## Out of v1 (post-v1 spec, keep for later)
- **Damage pickups** (row, column, cross): power-ups first appear after stage 20.
  - Fire for every ball that touches them during a volley.
  - Each activation deals 1 damage (configurable) to every brick in its row, column or cross. Depleting a bomb this way fires it.
  - If touched, removed at the end of the turn, before the next line spawns.
- **Gem:** each ball that touches it goes in a random direction over the full 360 degrees, with the anti-stall rule applied. Deals no damage. If touched, removed at the end of the turn. The only gameplay randomness, so it uses the seeded generator.
- Making damage pickups and the gem differ from what is common in the genre is a post-v1 design task.
- **Board-clear bonus:** doubles the ball count on the next volley, configurable.
- **Skip button** and its accident protection.
- **Stats instead of score:** per-stage stats (turns used, balls fired, bricks cleared) and cumulative totals.
- **Soundtrack:** breaks, a looping track first, layered stems later, beat-synced events last. A two-tone door chime pairs with "Stand clear of the closing doors, please."
- **Stops 11 to 20** (the owner's decision, Oct 24: v1 is 10 stops). The old four-line, 20-stop sketch is a starting point for them.
- **Alphabet streets** (Avenue A, B, C...) as a future subway line or district.
- **Beyond v1 (plan only):** fixed-direction portals around stage 100 and random-exit portals around stage 200, switched on through each stage's allowed-feature list. Portals are a challenge, not a reward.

## Parked
Diagonal bomb (stairs tile), lightning and multi-ball consumables (if they ever return, as a different mechanic, not a copy), ball-to-ball collision toggle, special triangles, risky pickups with miss penalties, ball power-ups category, cosmetic skins (if ever), and a player-facing auto-play mode (not the bot playtester).

## Rejected ideas (don't re-propose)
- Paddle-based Breakout.
- Per-player layouts, runtime generation of shipped stages, a fresh board every play.
- A minimum launch angle (replaced by the anti-stall rule plus fast-forward).
- Stars, shop, gem currency, ads, undo for currency, ball skins, ball-to-ball collision.
- Score (replaced by post-v1 stats).
- Screwed bricks.
- Copying the genre's lightning and multi-ball.

## Revision history
- v1 to v5 (Oct 14 to 15): initial design with a Sonnet 5.5 design agent.
- v6 to v7 (Oct 15): combined Claude and ChatGPT reviews of v5; the owner's review-session decisions.
- v8 (Oct 16): consolidated into one agent (Opus 5.5); anti-stall correction, aim table, handoff note absorbed, visual identity added.
- v9 (Oct 16): ChatGPT's review of v8 and a focused physics cross-check; streets, subway lines, transfers and signage phrases added.
- v10 (Oct 17): reorganized as the build handoff; tile band and rollsign intro added.
- v10 update (Oct 21): launcher starts at the center on a stage's first turn; the design lead keeps ownership of this doc during the build; brick tie-break defined as physically lower row, one brick per contact moment; exactly horizontal resolves upward at launch.
- v10 update (Oct 23): normal playback speed 35 ticks per second (tuned by hand); fast-forward toggles and resets at each new stop.
- v10 update (Oct 22): build order gains step 5, progression and presentation, after the first 20 stages exist.
- v10 update (Oct 22): playback speed (60 ticks per second of real time, fast-forward 4x); rendering confirmed (SpriteKit board, SwiftUI elsewhere); minimum iOS 26.
- v10 update (Oct 22): ring size defined (radius 1/4 cell, centered, collected on touch).
- v10 update (Oct 22): pocket hits (surfaces facing different directions at the same moment) reverse the ball, replacing "sum the normals".
- v10 update (Oct 25, the owner's decision): default playback speed 50 ticks per second (supersedes 45); fast-forward lasts one volley (it turns off when the volley ends); stop names are ordinals ("1st St" to "10th St"). Rings at most 6 on the board at any time, reaffirmed: the generator's check and a board-walk test cover the start of a stop and every arriving line.
- v10 update (Oct 24, the owner's decision): v1 is 10 stops, not 20: three subway lines of 3, 3 and 4 stops; squares only in stops 1 to 3, triangles from stop 4, bombs from stop 7; stops 11 to 20 are post-v1. Difficulty ramp, transfers, build order and power-up note updated.
- v10 update (Oct 24, the owner's decision): normal playback speed 45 ticks per second (was 35); fast-forward stays 4x normal; ball drawn size stays 1.15x.
- v10 update (Oct 24, the owner's decision): never more than 6 rings on the board at any time, at the start of a stop and as new lines come in. The generator trims rings to this cap and rule-checks it; the per-line ring ranges in the recipes apply under it.
