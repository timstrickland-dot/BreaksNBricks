# BreaksNBricks UI Design (Document version 3, Oct 21, 2026)

**Historical snapshot.** This document was written before and during the build and is kept as a record of the design. The README has the current status. Known differences in the app today:
- **First line color:** the app ships a warm palette, so the first subway line is amber, not green.
- **Brick colors:** bricks step through the palette's colors as health changes. Darker does not mean tougher.
- **Palettes:** there are three (Green, Warm, Cool night). Debug builds can switch between them; Release builds always use Warm.
- **Fast-forward:** the button is "End turn", which plays out the rest of the volley at once. The 4x toggle is a Debug option, and there it stays on across volleys.
- **Skip:** a skip that discards balls in flight is still post-v1 and not built. End turn discards nothing.
- **Playback speed:** a volley speed ramp, on by default, raises playback from the normal 50 ticks per second to as much as 2.5 times that during a volley.

The UI and visual design brief for BreaksNBricks, an iPhone brick-breaker game. It is meant to be worked on separately from the game implementation. The game rules and simulation live in the companion file `breaksnbricks-design-summary_v10_2026-10-17.md` (the game design doc). This document owns everything visual; the game design doc owns the rules.

**Status:** core gameplay visual direction is established and ready for implementation to begin. Exact palette values, final font selection, motion details, and secondary screens remain open.

**Owner:** Claude (Opus 5.5), in the same design chat that owns the game design doc. Other agents, including ChatGPT, review and suggest changes; only the owner edits. Ownership stays with the design lead during the build; Claude Code treats this doc as read-only and raises gaps as questions for the design lead (see `CLAUDE.md`).

**Provenance:**
- Unmarked items are the owner's decisions.
- **Proposal** marks a suggestion from the design sessions that the UI designer may change.
- **Open** marks something not yet designed.

**Working with the owner:** concise and conversational, no em dashes, one question at a time. Give options with a clear recommendation and reasoning.

---

## 1. The game in one paragraph

Each stage is a wall of numbered bricks that slowly descends. The player aims once per turn, and a stream of 100 balls fires along that path, bouncing off walls and bricks. Each hit takes 1 off a brick's number, and a brick breaks at 0. After the volley, the wall moves down one row and a new line of bricks appears at the top. Clear every brick after the last line arrives to win; let a brick reach the bottom row and the stage is lost. White rings on the board add a ball to the next volley. Bombs clear rows or columns when broken.

## 2. Design principles

1. **Relaxed play.** The player aims, launches, can look away, and comes back. Nothing on screen should demand continuous attention, create time pressure, or nag. The board must show the outcome clearly at a glance after a volley.
2. **Tiles are bricks, symbols are pickups.** Anything breakable is a square or triangle tile. Anything a ball collects or passes through is a transit-style symbol. A player should never mistake one for the other.
3. **Calm and legible over flashy.** Restraint is part of the theme: real subway signage uses white on black with color only for the line. No neon, glow or busy textures.
4. **Inspired, not copied.** Evoke the NYC subway without reproducing it: no real line letters or numbers in symbols, no real route or station names, no transit authority logo. No graffiti for now.
5. **Clearly different from other brick-breakers,** whose look is often neon tiles on black.

## 3. Theme

**NYC subway with a 90s hip hop and chill breaks feel.**

The 90s is the era of classic subway signage: Helvetica became the official sign typeface in 1989, signs are white type on black with a thin white line along the top, and colored route circles are the only color. Older stations have color-coded tile bands along their walls and white-on-black tile name tablets. Subway cars of the period showed routes on scrolling rollsigns. The game borrows this visual language.

The hip hop and breaks feel should come through in rhythm, attitude and later the soundtrack, not through graffiti or loud decoration. (Note for later: 90s trains were graffiti-free after the 1989 cleanup, so if graffiti ever appears, station walls are truer to the decade than trains.)

**Reference material:** the NYCTA Graphics Standards Manual (1970, reissued as a book), photos of classic station tile bands and name tablets, R62 rollsigns, and current in-car strip map displays (for map layout only, not their glowing screen style).

## 4. Platform and layout constraints

- **iPhone first, portrait.** iPad later.
- **Rendering (decided):** the game board in SpriteKit, menus and other screens in SwiftUI. Designs should not depend on effects that are hard in either.
- **Minimum iOS version:** iOS 26.
- **Board grid:** 9 columns by 11 rows of square cells.
  - Row 1: empty buffer row at the top.
  - Rows 2 to 10: the 9 playable rows.
  - Row 11: the warning row at the bottom, where a brick arriving means the stage is lost.
  - Rows and columns may vary by stage later, so layouts should scale to other grid sizes.
- Balls travel through all 11 rows; the floor below the warning row is where they land.
- The board should fill the screen width with comfortable side margins, leaving room above for the header and below for the launcher and controls.
- **Spare height (the owner's decision, Oct 22):** the board's shape is fixed, so tall phones have height left over. Fill it by extending the dark tiled station wall upward from the board to the header, with the colored tile band at the top of the wall, directly under the header. The board stays anchored just above the controls; new lines still enter at the top of the playing area, below the extended wall. If this doesn't look right in practice, the fallback is to center the board vertically, splitting the spare height above and below.
- **Update (the owner, Oct 23):** after playing, the owner chose the fallback. Center the board vertically between the header and the bottom bar; the station wall fills the space above and below it, and the tile band stays directly under the header.

## 5. Screens and flow

```
Title -> Progress map -> Stage start (rollsign) -> Gameplay
Gameplay -> Stage clear -> Progress map ("Next stop") -> Stage start
Gameplay -> last stop of a subway line cleared -> Transfer -> Progress map
Gameplay -> Stage lost -> retry or Progress map
Gameplay <-> Pause
```

### 5.1 Title screen (Open)
Not yet designed. Should set the theme quickly and get the player into play with one tap.

### 5.2 Progress map
The game's map of stages, shown after each stage clear and usable as the stage select.

- **Stops are streets:** stage N is "N St" with an ordinal number, in signage style ("1st St", "2nd St", "3rd St", "4th St", "12th St", never "12th Street"; the owner's decision, Oct 25). Street numbers run continuously through the whole game.
- **Subway lines group the streets:** v1 has 3 subway lines of 3, 3 and 4 stops (stops 1 to 10; the owner's decision, Oct 24). Counts are configurable and lines can differ in length, so the map must handle any number of lines and stops.
- Each subway line has its own color. Lines can be named for avenues ("1 Av Line"). Proposal: names like these, not real route names.
- **Layout reference:** a horizontal strip map. A thick line in the subway line's color, stop names set on a diagonal, a "Further stops" ellipsis to compress the middle, and "Last stop" at the end. Render it flat in the classic signage style, not as a glowing screen.
- **"You are here"** marks the current stop.
- **After a stage clear:** the marker slides to the next stop, and the map shows "Next stop: 13th St" before the next stage starts.
- Keep the metaphor light: the map is the one place the subway journey is shown in full.
- **Open:** how replaying an earlier stage works from the map, and how locked future stops look.

### 5.3 Stage start (rollsign)
- The stage name ("13th St") with its subway line's color circle rolls into place like a scrolling subway car rollsign.
- "Stand clear of the closing doors, please" shows briefly at the same time.
- It must never block play or require a tap. Keep it short, since players see it every stage.
- Later: a two-tone door chime will pair with it once there's sound.

### 5.4 Gameplay
The main screen. Top to bottom:

1. **Header sign:** a black station-style sign with white type: the stop's name alone, "12th St" (the owner, Oct 23, for now; "This is 12th St" read wrong), the subway line's color circle, and the number of lines to go. Pause button nearby. "This is…" belongs to announcements, such as the rollsign intro.
2. **Tile band:** a colored tile band along the top of the board in the subway line's color. The last stop of each subway line (the transfer stop) gets a wider band, like express stations on real station walls.
3. **The board:** the 9 by 11 grid (see Components).
4. **Warning row:** the yellow platform-edge strip along the bottom of the board.
5. **Launcher area:** the launcher ball only, with no text on the board. The launcher moves after each volley to where the first ball landed, anywhere along the floor.
6. **Controls:** the aim slider, the ball count and a fast-forward button.

**Ball count (the owner's decision, Oct 22):** shown in the bottom bar, on a small black station-style sign panel in the same white signage type as the header: "100 balls". Never a floating "x100" next to the launcher; that is a common brick-breaker look. The count updates live as rings are collected.

**Bottom bar layout (the owner's decision, Oct 22):** by default the aim slider is on the left; the "100 balls" sign and fast-forward are on the right. A setting, "Slider on the right," mirrors the whole bar. The settings screen comes with build step 5; until then, build the bar so mirroring it is a single switch.

**Aiming and launching (the owner's decision, Oct 22):** both ways of aiming launch when the finger lifts. On the board, drag to aim and lift to launch; dragging back below the launcher before lifting cancels. On the slider, slide to aim and lift to launch; sliding the finger off the slider while it is still on the screen cancels (the aim preview disappears so the player can see it's cancelled). There is no Launch button. Normal speed and fast-forward speed are set in the game design doc.

**Gameplay states:**
- **Aiming:** a dotted preview shows the ball's path, including wall bounces. The preview is exact: it always matches the real shot.
- **Volley in progress:** aiming is disabled. Fast-forward is a toggle, clearly lit while on; it lasts one volley only: when the volley ends it turns off and the button shows off (the owner's decision, Oct 25). The volley count updates live as rings are collected.
- **Danger:** when any brick is one row from the warning row, "Watch the gap" appears on the yellow strip. (NYC phrasing on purpose; "Mind the gap" is London.) It must read as a calm heads-up, not an alarm.
- **Resolution:** after the volley, the wall descends one row and a new line enters at the top. Untouched rings that reach the warning row quietly disappear.

### 5.5 Stage clear (Open)
The design should feel like arriving at a station, then lead into the progress map with "You are here" and "Next stop." Open: what the arrival moment looks like.

### 5.6 Transfer
Clearing the last stop of a subway line is a transfer.
- Show "Transfer here for the 2 Av Line."
- The color changes to the next subway line (map line, tile band, bricks).
- The next stage is where a new kind of brick first appears (triangles at stop 4, bombs at stop 7), so the transfer is a natural moment to introduce it. Open: how to introduce the new brick, ideally without a tutorial screen.

### 5.7 Stage lost (Open)
Not yet designed. It must stay calm and free of shaming, with a quick retry. Proposal: a subway-flavored message rather than "Game over."

### 5.8 Pause (Open)
Not yet designed. Expected: resume, retry, back to map, and settings.

### 5.9 Settings (Open)
Not yet designed. Likely minimal for v1. Includes "Slider on the right" (mirrors the bottom bar; off by default), plus for example sound and haptics once they exist, and reduced motion.

## 6. Components

### Brick tiles
- Flat square tiles on a dark station wall, edge to edge with thin grout lines, so the board reads as one tiled wall rather than a grid of separate cells (avoid anything that reads as a periodic table).
- Health number centered on the tile. Numbers can reach the low hundreds now and may go higher later.
- Color: each stage uses its subway line's color in a few shades. Deeper shades mean tougher bricks. Color is decoration only, so the number must always be readable on every shade.
- Health changes constantly during a volley, so the number and shade update live.
- Test legibility with realistic values: most bricks start around 100 to 200, so three-digit numbers must read clearly on every shade, including the darkest.

### Triangle bricks
Half-cell right triangles in four orientations, cut along the diagonal. They behave exactly like square bricks. Use the current subway line palette and the same border weight on all three edges. The diagonal is not specially outlined and has no glow. The number sits near the right-angle corner while remaining legible.

### Bomb bricks
- Dark charcoal-gray tiles with health numbers and white directional markings. They are bricks you wear down, then they blast.
- No bomb icon. These must read as bricks, not pickups.
- White edge stripes indicate blast shape: top and bottom edges for a row blast, left and right edges for a column blast. Cross and 3x3 variants need similarly clear, simple markings. Exact markings can be refined during implementation if needed. Avoid four-way arrow icons: they read as a control or a pickup rather than a brick.

### Rings
Hollow white circles (a thick white outline with the board showing through), like local route symbols drawn in outline. No glow or extra decoration. They must never be solid: balls are solid white circles, and up to 100 or more of them stream across the board, so a solid ring would read as a ball. Collected by the first ball to touch them, then gone. Draw the ring's outer edge at the size the game uses for pickup (currently a radius of 1/4 of a cell, centered in the cell), so what the player sees matches what counts.

### Ball and launcher
Use a white ball with subtle shading and a neutral charcoal-gray launcher. **Drawn size (the owner, Oct 23):** balls are drawn about 1.15 times their physics size (1.3 looked too large), tunable in Debug builds, so they read better on the phone. This is visual only and doesn't change the simulation; keep it modest so balls don't visibly sink into bricks before bouncing. Tunable. Keep both understated so the board remains the focus. The ball count is on the sign panel in the bottom bar, not next to the launcher. Up to 100 or more balls stream out in a line, so balls must read clearly when overlapping and in quantity.

### Aim preview
Small white dots from the launcher show the path with wall bounces, stopping at the first brick the ball would hit (the owner, Oct 24; easy to revisit). Dots fade with distance. The preview path comes from the game simulation so it always matches the actual shot.

### Warning strip
Yellow platform-edge strip with the textured look of a real platform edge, plus the "Watch the gap" message.

### Header sign, line circle, tile band, rollsign, strip map
Described in Screens. The line circle is a solid circle in the subway line's color, with no letter or number inside.

### Reserved symbols (not in v1)
- **Diamond:** future damage pickups (the "express" symbol).
- **Stairs:** a future diagonal bomb, drawn as a square bomb tile with a subway-style stairs icon whose slope shows which diagonal it blasts; mirrored stairs give the two diagonals.

## 7. Visual system

### Color (direction decided; exact values remain open)
- **Station wall / board background:** charcoal, not pure black.
- **Signage:** white type on a black or near-black panel.
- **Subway line colors:** each line has its own palette, used for bricks (in shades), the map line, the solid route-color circle and the tile band. The palette changes at transfers, not at every stage.
- **Starting palette direction:** classic subway colors. Working examples only: green `#27865A`, blue `#347BB5`, muted rose `#B65D7A`, and ochre `#C29A32`. These values are exploratory, not locked. Green is the first line.
- **Brick health shading:** darker shades indicate tougher bricks. Color is decorative and never changes rules. Numbers must remain high-contrast and readable. No separate destructive-brick color category is needed.
- **Bombs:** consistent charcoal gray with white directional markings across all subway lines.
- **Warning strip:** consistent platform-edge yellow across all lines.
- **Rings:** hollow white circles (outline only), no glow. Never solid, so they can't be mistaken for balls.

### Typography (direction decided; exact font open)
- Use a Helvetica-inspired sans serif in white, echoing classic NYC wayfinding. The exact font and sizes are not locked; the iOS system font or Helvetica Neue are reasonable implementation candidates.
- Signage style rules: "12th St", "1 Av", short phrases, no exclamation marks.

### Motion (Open)
Calm, mechanical motion like trains and signs. Moments to design:
- rollsign stage intro
- wall descent and new line arrival after each volley
- brick break, bomb blast and chain reactions. **Bomb blast (the owner's decision, Oct 24):** when a bomb fires, a soft white band slides outward from it along each blasted row or column and fades in about a quarter second. Bricks it removes stay up until the band reaches them, then flash white briefly and go. In a chain, each bomb's band starts when the previous band reaches it, so a chain reads as one sweep triggering the next. Calm: no glow, no particles (principle 3). Timing scales with playback speed (shorter at fast-forward, with a floor so it stays visible). With Reduce Motion on, only the brief flash remains. Duration and band width are tunable constants (`BombBlastLook`). Visual only, driven by the bomb-fired events. Haptics come later.
- ring collect
- progress map marker sliding to the next stop
- transfer color change

Fast-forward speeds everything up, so motion must stay readable at high speed. Respect Reduced Motion.

## 8. Copy

Signage phrases used in the game:
- "This is 12th St"
- "Stand clear of the closing doors, please"
- "Watch the gap"
- "You are here"
- "Next stop: 13th St"
- "Further stops", "Last stop"
- "Transfer here for the 2 Av Line"

Tone: short, calm, signage-like. No score anywhere in the game (it was deliberately removed). Players never see the word "stage". The player-facing word is **stop** (the owner, Oct 23), and each stop is named for its street ("12th St cleared", "Next stop: 13th St", a "Stops" button and list). "Stage" is internal only.

## 9. Accessibility
- Color never carries meaning alone: bricks always show numbers, and bombs have stripes as well as their gray color.
- High contrast for numbers on every brick shade.
- Dynamic Type on menu screens where practical.
- Reduced Motion support for the rollsign, map slide and effects.

## 10. Interface with the game (for implementers)

The UI draws the game's state and sends player input. It never decides game rules.

**The game provides each frame:** board cells (brick type, health, triangle orientation, bomb shape; ring positions), ball positions, launcher position, volley counts (current and next), lines to go, stage number and subway line, and events (brick hit, brick broken, bomb fired, ring collected, volley ended, row descended, win, loss).

**The UI sends:** an aim direction (as an index into the game's aim table), launch, fast-forward on or off, pause, retry.

**The aim preview path** comes from the game, so it always matches the real shot.

The exact data shapes are defined by the game implementation. UI work can proceed with mock data.

## 11. Out of scope for this document
Game rules, physics, stage content and difficulty (see the game design doc). Soundtrack (post-v1). Post-v1 features: stats screens, damage pickups, gem, board-clear bonus, skip button, alphabet street districts.

## 12. Open questions (can be resolved during implementation)
1. Final numeric palette values and shade steps.
2. Exact font and type sizes.
3. Exact markings for cross and 3x3 bomb variants.
4. Title, stage clear, stage lost, pause and settings screens.
5. How to introduce a new brick type at a transfer without a tutorial screen.
6. Motion for the rollsign, wall descent, brick break, ring collection, map movement and transfer. (Bomb blast decided Oct 24: see Motion.) Keep motion calm, mechanical, readable at fast-forward speed, and respectful of Reduced Motion.
7. Progress map behavior for replaying earlier stages and showing locked stops.
8. App icon. **Placeholder in place (the owner, Oct 23):** orange bricks over a charcoal row bomb with stripes, a white ball and the yellow platform edge, bricks running to the top edge. Reviewed by the design lead: it reads as its own game, not the neon style common in the genre, and orange is a real subway line color. One fix: the image has its own rounded bottom corners; iOS rounds icons itself, so the image should be full-bleed square. Done Oct 24: the corners are filled with the platform's yellow.
9. **Parked (the owner, Oct 22): an aiming mode** for careful shots, for example a mode where the slider aims without launching and a separate action fires. Lift-to-launch stays the default, since it works best one-handed. The owner's idea (Oct 22): a toggle button. Tap it to enter aim mode, where lifting off the slider or board no longer launches, so the player can fine-tune in several touches; tap it again to fire. Keep it near the slider so it works one-handed. The owner's preferred look (Oct 22): a **track signal light** with no words, like the signals in subway tunnels. Tap it and it turns red: aim freely. Tap again and it turns green: the volley goes. (Considered: "Hold", "Doors open / Doors closing", "Hold / Dispatch". Not "pause," which is the game's menu.) Revisit after more play.

These are not blockers for starting the gameplay screen. Use simple, consistent defaults and revise only when implementation or playtesting reveals a problem.

## Revision history
- v1 (Oct 17, 2026): split out from the game design doc v10 so UI work could proceed separately.
- v3 update (Oct 25, 2026, the owner's decision): stop names are ordinals wherever a stop's name shows (header, win panel, stop list, map, rollsign): "1st St", "2nd St", "3rd St", "4th St" up to "10th St". Earlier entries below keep the old wording. This replaces the plain-number names like "12 St".
- v3 update (Oct 25, 2026, the owner's decision): fast-forward lasts one volley. It can be on for a single volley; when the volley ends it turns off and the button shows off. This replaces "stays on across volleys within a stop" (Oct 24).
- v3 update (Oct 25, 2026, the owner's decision): default playback speed 50 ticks per second (supersedes 45); fast-forward stays 4x; ball drawn size stays 1.15x.
- v3 update (Oct 24, 2026, the owner's decision): bomb blast effect: a soft white band sweeps outward along each blasted row or column, blasted bricks flash white as it reaches them, chains trigger one sweep after another, timing scales with playback speed, Reduce Motion keeps only the flash. Open item 6 now covers the other motion moments.
- v3 update (Oct 24, 2026, the owner's decision): normal playback speed is 45 ticks per second (was 35); fast-forward stays 4x; ball drawn size stays 1.15x. Both stay tunable in Debug builds.
- v3 update (Oct 24, 2026, the owner's decision): v1 is 10 stops on 3 subway lines (3, 3 and 4 stops); triangles arrive at stop 4 and bombs at stop 7.
- v3 update (Oct 24, 2026, the owner's decision): the first subway line stays green and the app icon stays orange; the orange line color question closed. Icon made full-bleed (item 8).
- v3 update (Oct 22, 2026): lifting off the slider launches (sliding off the slider cancels); Launch button removed.
- v3 update (Oct 22, 2026): spare height filled by extending the station wall upward, with the tile band under the header (fallback: center the board).
- v3 update (Oct 22, 2026): ball count moved off the board to a sign panel in the bottom bar ("100 balls"), replacing the "x100" label by the launcher.
- v3 update (Oct 22, 2026): launch controls defined (drag to aim, lift to launch, slider plus launch button); rendering confirmed; minimum iOS 26.
- v3 (Oct 21, 2026): ownership moved to Claude (Opus 5.5). Rings changed back to hollow circles so they can't be mistaken for balls. Added legibility testing with three-digit health values and guidance against four-way arrows on bombs.
- v2 (Oct 21, 2026): recorded approved gameplay visual direction: classic subway palette direction, Helvetica-inspired type, simple triangle edges, charcoal bomb bricks without bomb icons, solid white rings, white fading aim dots, and understated white ball/charcoal launcher. Marked remaining design items as non-blocking.
