# Stage file format

**Owner:** the builder (Claude Code). **Schema version:** 1. **Last updated:** 2026-10-22 (bomb codes changed to `*`).

A stage file holds one stage's layout: the data a stage ships as. The game loads these files and never generates stages while playing. The fields come from the game design doc ("Stage layouts and shipping"). The reader and writer are in `BrickCore/Sources/StageFiles/`.

## The file

A stage file is a JSON object with exactly these fields, written in this order:

| Field | Type | Meaning |
|---|---|---|
| `name` | string | A label for people and replays, such as `"test-squares"`. Not used by the rules. |
| `schemaVersion` | whole number | The version of this file format. Currently 1. |
| `simulationVersion` | whole number | The simulation version the stage was made and tested with. Must match the build's `SimulationVersion.current`, so a physics change can't silently alter a stage. |
| `layoutVersion` | whole number | This stage's own version. Bump it whenever the stage changes, so every change is deliberate. |
| `startingVolley` | whole number | Balls in the first volley. 100 for every v1 stage. |
| `rows` | whole number | Board rows, including the buffer row at the top and the warning row at the bottom. 11 in v1. |
| `columns` | whole number | Board columns. 9 in v1. |
| `startingLines` | list of strings | The lines on the board when the stage opens. |
| `lineSequence` | list of strings | The lines still to come. |

Each string in `startingLines` and `lineSequence` is one line of the board: one code per column, left to right, separated by spaces. Extra spaces are allowed, so the columns can line up.

## Ordering

- **Starting lines** are listed **top to bottom, as they appear on the board.** The first one goes in the top playable row (row 2, just under the empty buffer row), the next in row 3, and so on down. Rows not filled stay empty near the bottom, giving the room in front of the launcher. A v1 stage opens with 6 starting lines, leaving 3 empty rows.
- **The line sequence** is in **spawn order: the first entry arrives first.** Each turn that doesn't win, the board moves down one row and the next entry comes in at the top playable row.
- The **initial line counter** is the number of entries in `lineSequence`. There is no separate count field to fall out of step with it. Total lines in the stage = starting lines + line sequence.

## Cell codes

Codes are case-sensitive. Health is a whole number from 1 up, with no sign and no leading zeros.

| Code | Cell |
|---|---|
| `.` | Empty |
| `o` | Ring (a lowercase letter o) |
| `P40` | Plain square brick, health 40 |
| `TL25` `TR25` `BL25` `BR25` | Triangle brick, health 25 (see below) |
| `*r30` | Bomb, health 30: blasts its whole **r**ow |
| `*c30` | Bomb, health 30: blasts its whole **c**olumn |
| `*x30` | Bomb, health 30: blasts a cross (its row and its column) |
| `*s30` | Bomb, health 30: blasts the 3 x 3 **s**quare around it (its 8 neighbors) |

Every bomb code starts with `*` (read it as "explosive"), so no bomb code can be mistaken for a triangle code. An earlier draft wrote bombs as `Br30` and so on, which differed from the triangle `BR30` only by case; those codes are rejected with a message giving the `*` code to use instead.

### Triangles

A triangle fills half its cell, cut along a diagonal. **The two letters name the corner where the right angle sits**: the corner the triangle fills. The opposite corner is the one cut away, and the slanted face looks toward it.

```
   TL           TR           BL           BR
 #######      #######      #......      ......#
 ######.      .######      ##.....      .....##
 #####..      ..#####      ###....      ....###
 ####...      ...####      ####...      ...####
 ###....      ....###      #####..      ..#####
 ##.....      .....##      ######.      .######
 #......      ......#      #######      #######

 right angle  right angle  right angle  right angle
 top left     top right    bottom left  bottom right
 cut away:    cut away:    cut away:    cut away:
 bottom right bottom left  top right    top left
```

So `TL` has full top and left edges, and its slanted face looks down and to the right. In the code these are `TriangleOrientation.topLeft` and so on.

## Checks when loading

Loading reports every problem it finds at once, not just the first:

- the text isn't JSON, or isn't a JSON object
- a field is missing, has the wrong type, or isn't one of the fields above (catches typos)
- a cell code isn't valid (reported with the list, line and cell number)
- `simulationVersion` doesn't match the build
- the layout itself is invalid: unsupported `schemaVersion`, a board smaller than 3 rows, `startingVolley` other than 100, more starting lines than playable rows, or a line with the wrong number of cells

A grid can't put two objects in one cell, and every coordinate is in range by construction, which covers those checks from the design doc.

## Writing

The writer always produces one canonical form: fields in the order above, two-space indentation, one board line per text line, and every code padded to the width of the longest code in the file so the columns line up. Reading and then writing a canonical file gives back the same text, so diffs show only real changes.

## Example

A small stage: two starting lines, then two lines to come. The first starting line is the top playable row (row 2).

```json
{
  "name": "example",
  "schemaVersion": 1,
  "simulationVersion": 1,
  "layoutVersion": 1,
  "startingVolley": 100,
  "rows": 11,
  "columns": 9,
  "startingLines": [
    "P40  .    TL25 .    o    .    TR25 .    P40",
    ".    *x30 .    P12  P12  P12  .    *s30 ."
  ],
  "lineSequence": [
    "BL20 .    .    o    *r60 o    .    .    BR20",
    ".    P8   .    .    *c15 .    .    P8   ."
  ]
}
```

When this stage opens, row 2 holds `P40 . TL25 . o . TR25 . P40`, row 3 holds the bombs and the three `P12`s, and rows 4 to 10 are empty. The line counter starts at 2. After the first turn that doesn't win, everything moves down one row and `BL20 . . o *r60 o . . BR20` arrives in row 2.

## Replay files

A replay file holds one replay of a stage and, once recorded, the result it is expected to give. Golden replays live in `stages/test/replays/`. The reader and writer are in `BrickCore/Sources/StageFiles/ReplayFile.swift`.

| Field | Type | Meaning |
|---|---|---|
| `stage` | string | The stage file's `name` (and file name, without `.json`). |
| `layoutVersion` | whole number | Must match the stage file's `layoutVersion`. |
| `simulationVersion` | whole number | The simulation version the result was recorded with. |
| `seed` | whole number from 0 | The replay's random seed. v1 has no gameplay randomness, so it doesn't affect a v1 play. |
| `aims` | list of whole numbers | One aim index per turn, from 0 (straight right) to 720 (straight left). The replay stops when the stage ends or the aims run out. |
| `expected` | object, optional | The recorded result, below. Absent in a new file until it is recorded. |

`expected` holds: `outcome` (`"won"`, `"lost"`, or `"aiming"` if the aims ran out), `turns`, `logEntries` (the number of entries in the event log), `fingerprint` (the event log's 64-bit FNV-1a fingerprint as 16 lowercase hex digits), `lineCounter` and `volleySize` at the end, and `board`: the final board, one line of cell codes per row, top row first, all rows including the buffer and warning rows.

The fingerprint covers every event in the log (every launch, contact, hit, blast, ring and turn ending), each written as one line of text by fixed rules, so any change to how a stage plays changes it. The board and counts are there so a change can be read in a diff, not just detected.

### Checking and recording

- `swift run golden-replays` (from `BrickCore/`) checks every replay file and prints what differs. The tests do the same.
- `swift run golden-replays record` fills in `expected` for replay files that don't have it.
- **Recording never replaces an existing result while the simulation version is unchanged.** A changed result is either a regression to fix, or a deliberate physics change. For a deliberate change: bump `SimulationVersion.current`, bump `simulationVersion` in the stage files, re-record, and describe the change in the commit message: what changed and why.
