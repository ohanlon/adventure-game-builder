# Runtime Specification 1.0 (draft for approval)

Status: DRAFT. Normative keywords: MUST, SHOULD, MAY. A runtime that follows sections 1-12 and
passes the conformance suite is a conforming runtime. Sections marked *(adapter)* are not
checked by conformance.

## 1. Scope and layers

```
game project (JSON)  --->  CORE (this spec; one implementation per engine)  --->  ADAPTER (render, audio, input, files)
```

The **core** MUST be able to run with no window, audio device or clock: it consumes inputs and a
tick count, and emits *outputs* (section 13). The **adapter** draws what the core says and feeds
it raw input. The adapter MUST NOT decide what an interaction does, where a character walks,
how text wraps, or when anything happens.

## 2. Numbers, coordinates, time

- All numbers in data and state are **integers**. Runtimes MUST NOT use floating point in anything
  that influences state or output. (Rendering may use floats.)
- Division is integer division truncating toward zero. Square root is `isqrt(n)` = floor of the
  real square root of non-negative integer `n`.
- **Room space**: origin top-left, +x right, +y down, units are native pixels. The visible
  *screen* is `resolution.width x resolution.height` from `game.json`. Rooms may be wider than the
  screen; the *scroll* x offset is an integer in `[0, roomWidth - screenWidth]`.
- **Sub-pixel** positions inside the core use *units of 1/256 pixel* (`fx`). Data positions are
  whole pixels; `px = fx >> 8` (arithmetic shift, floor).
- **Tick** = 1/30 s. The core advances only by whole ticks. Durations in data are milliseconds;
  `ticks(ms) = (ms * 30 + 999) / 1000` (ceiling), and `ticks(0) = 0`.
- Percentages are integers (100 = 1:1). Scaled size `scaled(n, pct) = (n * pct + 50) / 100`
  (round half up for non-negative n).

## 3. Project loading

1. Read `game.json`. Reject if major of `formatVersion` is not 1. Warn if minor is higher.
2. Read every file listed in section 3.1 and validate against the schema. Unknown fields: ignore
   with a warning, except fields beginning `x-`, which MUST be preserved by editors and ignored by runtimes.
3. Resolve references: every id used anywhere MUST exist. A broken reference is a load error
   (runtime) and a checker error (editor).
4. Build initial state (section 4).

### 3.1 Project layout

```
game.json                      manifest (schema: game)
variables.json                 (variables)         score.json (score)       endings.json (endings)
assets.json                    (assets)
rooms/<id>.room.json           characters/<id>.character.json     items/<id>.item.json
dialogues/<id>.dialogue.json   rules/*.rules.json (global rules)
text/<lang>.json               (strings)
assets/...                     binary art/audio, optional (placeholders cover absence)
scenarios/*.scenario.json      optional "play from here" starting states
```

File names MUST equal the entity id plus suffix. Files are loaded in ascending code-point order of
filename; this order is the *file order* used where the spec says so.

## 4. State

The complete game state (and nothing else) is what a save file holds:

| Field | Meaning |
|---|---|
| `room`, `player` | current room id; player character id |
| `vars` | map var id -> value (declared type) |
| `inventory` | ordered list of item ids the player holds |
| `awarded`, `visited` | sets of award ids / room ids (stored as sorted lists) |
| `firedRules` | rule id -> run count (only for rules that have run) |
| `chosen` | set of `dialogue/node/option` for options picked |
| `chars` | per character: room, position (px), facing, visible |
| `hotspots`, `exits`, `props` | overrides vs. data: enabled flags, prop state/visibility |
| `timers` | timer id -> ticks remaining |
| `fallbackCounters` | key -> int, for rotating fallback text |
| `music`, `rng`, `scroll`, `inputLocked` | misc |
| `tick` | total ticks elapsed |

Not in state, by design: running sequences (saves are only allowed when idle, D-10), cursor
position, UI selection (selected verb/item are *input-layer* state, reset on restore), animation
frames, audio positions.

**Canonical state JSON** (for hashing): object keys sorted by code point, arrays in the order
defined above, no insignificant whitespace, UTF-8, integers only, sets as sorted arrays.
`state hash = lowercase hex SHA-256` of that text. Overrides equal to data defaults MUST be omitted.

## 5. The tick

`advance(1)` performs, in order:

1. **Input phase.** Dequeue all pending input events in arrival order and handle each (section 6).
   Handling may *enqueue interactions*; it never runs actions directly.
2. **Sequence phase.** If a foreground sequence is running, step it (section 8). If it is idle
   (none running, or it just finished) and the **event queue** is non-empty, dequeue the oldest
   event, resolve it to a rule or fallback (section 9), and start that as the foreground
   sequence; then step it in the same tick. Repeat while the new sequence completes without
   blocking and the queue is non-empty (so an instant rule chain finishes in one tick).
3. **Actor phase.** Move walking characters (section 11), advance animation counters.
4. **Region phase.** For each character that moved, compare region membership before and after;
   enqueue `region.leave` then `region.enter` events (characters in ascending id order, regions
   in file order).
5. **Timer phase.** Decrement each running timer by 1, in ascending timer id order; a timer
   reaching 0 is removed and `timer` enqueued.
6. `tick += 1`.

The event queue is FIFO. Events produced by a running sequence (e.g. `gotoRoom` produces
`room.exit`, then `room.enter`) are enqueued *at the front, in order*, and run before older queued
events. (This is the only front-insertion rule.)

**Idle** means: no foreground sequence, empty event queue, no walking character that was ordered
by a blocking action. Player input (pointer, verb, item, interact) is accepted only when idle and
`inputLocked` is false; other input is discarded and traced as `input.ignored`. `skip` is always
accepted (section 10.3).

## 6. Input

Raw input to the core is one of: `pointer(x, y, button)`, `selectVerb(id)`, `selectItem(id|null)`,
`interact(verb, target, with?)`, `chooseOption(index)`, `skip`, `save(slot)`, `restore(slot)`,
`retry`. Pointer coordinates are *screen* space; add `scroll` to get room space.

**Selection model (input layer, part of core).** The core holds `selectedVerb` (initially
`walk`) and `selectedItem`. `selectVerb` sets `selectedVerb` and clears `selectedItem`.
`selectItem(i)` sets `selectedItem = i`. A right-click cycles `selectedVerb` through the verb list
in `game.json` order (wrapping) and clears `selectedItem`.

**Pointer resolution** (left button, in room space, only over the room viewport; the icon bar and
inventory panel are hit-tested first using the layout in `game.json.ui`):

1. Candidates, tested in this order, topmost first:
   a. **Characters** (not the player), whose box is `x +/- scaled(halfWidth)`, `y - scaled(height) .. y`; last in ascending-id order wins.
   b. **Props** with `visible`: bounding box of the current state's image; later in file order wins.
   c. **Hotspots** with `enabled`: polygon contains point; later in file order wins.
   d. **Exits** with `enabled`: polygon contains point; later in file order wins.
2. If a candidate is found `T`: let `verb = selectedVerb`, `with = selectedItem`. If `with` is set the
   verb is forced to `use`. Produce `interact(verb, T, with)`.
3. Else if `selectedVerb` is `walk` (or an item is selected) -> `walkClick(point)`: the player walks
   to `snap(point)` (section 11.4), with no interaction event.
4. Else (look/take/etc. on empty floor) -> `interact(selectedVerb, floor)` where `floor` is the
   pseudo-target `room:<current>`; this normally falls through to a fallback.

Clicking an inventory item: with no item selected and verb `look` -> `interact(look, item)`; verb
`use` or other with item panel click -> sets `selectedItem` (verb `use`); with an item already
selected -> `interact(use, clicked, with=selected)` and, if no rule matches, the swapped pair
(section 9.3).

`interact` as direct input skips resolution and walking; it still enters through section 9.
This is the parser entry point (phase 4): all gameplay is `verb + target + optional second`.

## 7. Actions

A **sequence** is a list of actions with a program counter and a call stack (for `if` branches).
Each action either completes immediately or **blocks** (the sequence stays on that action until
its release condition holds, re-checked each tick during the sequence phase).

All actions emit trace records (section 13). Naming `who` = character id.

| Action | Effect | Blocks until |
|---|---|---|
| `say{who,text}` | Show speech (section 10). `who:"narrator"` -> narrate style. | text time elapsed or `skip` |
| `narrate{text}` | Narrator box. | same |
| `wait{ms}` | Pause. | `ticks(ms)` ticks passed; `wait 0` completes immediately |
| `if{when,then,else}` | Evaluate condition now; push chosen branch. | n/a |
| `set{var,value}` | Assign. Value type MUST match var type (checker enforced; runtime coerces nothing, fails). | - |
| `add{var,amount}` | `var += amount` (ints only). Saturates at +/-2^31-1. | - |
| `random{var,min,max}` | `var = min + rng(max-min+1)`; RNG in section 12. | - |
| `giveItem{item}` | Append to inventory if absent (no-op if present). | - |
| `removeItem{item}` | Remove if present. | - |
| `award{award}` | If not in `awarded`: add it, `score += points`. Emits `score`. Otherwise no-op (silent). | - |
| `gotoRoom{room,marker?,transition?}` | Section 14. | transition complete |
| `walk{who,to,wait?}` | Section 11. Default `wait:true`. | arrival (or path impossible: arrives where it can) |
| `face{who,dir}` | Set facing. | - |
| `place{who,room,at?/marker?}` | Teleport character, possibly into another room. | - |
| `animate{who,anim,wait?}` | Play named animation once. | animation ticks elapsed if wait |
| `setVisible{target,visible}` | target: `char:`, `prop:`. | - |
| `enableHotspot/disableHotspot/enableExit/disableExit{target}` | Set override. | - |
| `setProp{target,state}` | Select a prop state. | - |
| `startDialogue{dialogue,node?}` | Section 15. | dialogue ends |
| `playSound{asset}` / `playMusic{asset,loop?}` / `stopMusic` | Audio request (output only). `playSound` never blocks. | - |
| `startTimer{timer,ms}` / `cancelTimer{timer}` | Restarting a running timer resets it. | - |
| `lockInput` / `unlockInput` | Sets `inputLocked`. | - |
| `fade{to,ms}` | Screen fade. | `ticks(ms)` |
| `checkpoint` | Writes the autosave (state with *this sequence's remainder not saved*). Allowed only at the top level of a rule's `do` as its last action; otherwise checker error. | - |
| `die{ending}` / `endGame{ending}` | Section 16. Terminates the sequence and clears the event queue. | never (control leaves) |
| `custom{name,args}` | Section 17. | per declaration |

`if` branches nest to any depth. Sequences are finite; there are no loops. A rule that fires itself
indirectly is bounded by the **event cap**: at most 1000 events dequeued per tick; exceeding it is
a runtime error `E_EVENT_STORM`.

**Conditions** are evaluated against current state, are pure, and short-circuit left to right.
Variable compares require matching types; `==`/`!=` allowed on all types, ordering ops on ints
only. String comparison is code-point equality. `has` tests inventory membership; `inRoom` tests
`state.room`; `visited` tests the set; `awarded` the set; `fired` tests `firedRules[id] > 0`;
`chosen` the set; `charIn` the character's room.

## 8. Sequence stepping

`step()` runs actions from the program counter until one blocks or the list ends. Blocking
actions record a release condition; the release is evaluated at the start of the sequence phase
of each later tick, so a `wait{ms: 100}` (3 ticks) started in tick `t` releases in tick `t + 3` and the
*next* action runs in that same tick.

## 9. Interaction resolution

### 9.1 Candidate rules

For an `interact(verb, target, with?)` event, gather rules whose `on.type == "interact"` and:

- `on.verb` equals `verb` or is `*`;
- `on.target` equals `target` (as full ref `kind:room/id`, with current room filled in when omitted)
  or is `*`;
- `on.with` is absent and `with` is absent, **or** equals `with`, or is `*` and `with` is present.

and whose `when` (if any) is true and, if `once`, `firedRules[id] == 0`.

Scope order: **(1) current room's rules, (2) global rules (by file order of `rules/*.rules.json`)**.
Within a scope, order by *specificity* descending - the count of non-wildcard fields among
(verb, target, with); a present non-wildcard `with` counts 1, a rule without `with` counts 0 -
then by file order. Run the first matching rule. If it has `fallthrough`, enqueue its actions and
continue to the next matching rule; otherwise stop.

### 9.2 If no rule matched

Evaluated in this order, first hit wins:

1. `responses[verb]` of the target (hotspot/item/character) - narrator says that text.
2. `fallbacks[verb or "use_with"]` list of the target hotspot, then the current room, then
   `game.json.fallbacks`. Pick index `fallbackCounters[key] mod len`, then increment, where
   `key = "<scope>:<verb>"` (`scope` is `hotspot room/id`, `room id`, or `game`).
3. Built-in last resort (text keys `builtin.nothing_happens`, shipped in the runtime's default
   string table; authors can translate/override it by defining the key).

`use` with a `with` item and no rule uses `use_with` instead of `use`.

### 9.3 Item-with-item and swapping

For `interact(use, A, with=B)` where both are items (or a char/hotspot target and an item held),
if no rule matches *and* both are items, retry once with (A,B) swapped. Only if that also finds
nothing, run fallback resolution for the original order.

### 9.4 Walking before interacting

When the interaction came from a pointer and `verb.walkFirst` is true and the target has `reach`
!= `none` and the target is not an inventory item: the player first walks to the hotspot's
`walkTo` (or the nearest walkable point to the polygon's centroid if absent), faces `faceDir` if
given, then the event is enqueued. If the walk is interrupted (`inputLocked` set, room change)
the event is dropped. Exits are walked to likewise and fire an *implicit* `gotoRoom` after the
walk (section 14.1) unless a rule matching `interact(walk, exit:...)` overrides it.

## 10. Text

### 10.1 Resolution

A text key is looked up in the active language table, then the default language, then the key
itself. `{varid}` inserts the variable's value (ints as base-10 with no padding, bools as
`true`/`false`); `{{` and `}}` are literal braces; `\n` forces a line break. Unknown `{x}` is
left as literal text and is a checker warning.

### 10.2 Layout (normative, so traces match)

Conformance uses the built-in **metric font**: every glyph advances 6 px, line height 9 px.
(Real fonts are adapter business; `layout` always uses the metrics declared by the font asset, and
tests use the built-in.) With `maxWidth = ui.textMaxWidth`:

1. Split into paragraphs on `\n`.
2. Greedy wrap on spaces: a line holds as many whole words as fit in `maxWidth`; a single word
   longer than `maxWidth` is hard-broken at the last fitting glyph.
3. Line width = sum of advances. Box = `(max line width, lines * lineHeight)`.
4. **Speech** anchor: `cx = clamp(speaker.x, margin + w/2, screenW - margin - w/2)`;
   `bottom = speaker.y - scaled(character.height, scalePct) - 4`, then `top = max(margin, bottom - h)`.
   Text is centred on `cx`, each line centred. `margin = ui.textMargin`.
5. **Narrator**: box centred horizontally; `top = margin`.

### 10.3 Duration and skipping

`ticks = max(ui.textMinTicks, charCount * ui.textTicksPerChar)` where `charCount` counts code
points of the resolved text. `skip` input ends the current `say`/`narrate` immediately (the
*next* queued input is not consumed). If the `say` is the last action, the sequence completes.

## 11. Movement

### 11.1 Walk mesh

A room's **walkable space** is the union of its `walkable` polygons minus their `holes`;
boundaries are inside. Walk-behinds do not affect walking.

### 11.2 Paths

`findPath(from, to)` (integer points) produces a polyline:

1. If `from` or `to` is outside walkable space, snap to the nearest walkable point (11.4).
2. If the segment `from->to` lies entirely in walkable space (11.3), the path is `[from, to]`.
3. Else build a **visibility graph** whose nodes are all *reflex* vertices (vertices of walkable
   polygons that point into walkable space, plus vertices of holes), pushed outward by 1 pixel
   toward free space (computed with the integer bisector rounded away from the obstacle), plus
   `from` and `to`. Nodes are numbered in this order: `from`=0, `to`=1, then polygon vertices
   in file order (polygon index, vertex index). Edges join nodes whose segment is valid (11.3).
4. Run A* with edge cost `cost(a,b) = isqrt(dx*dx*65536 + dy*dy*65536)` (fixed-point 1/256 px)
   and heuristic = same cost to `to`. Expand ties by lowest node number. First path found with
   minimal cost wins; among equal-cost paths, lowest node number sequence lexicographically.
5. No path -> the character walks as far as the snapped `to` allows: `[from]` and the `walk`
   completes immediately (`path_blocked` trace field true).

### 11.3 Segment validity

A segment is valid iff every point on it is in walkable space. Compute all intersection
parameters of the segment with all polygon and hole edges as exact rationals (integer cross
products), sort them, and test the midpoint of each sub-piece (rational) for membership; also test
both endpoints. Membership of a rational point uses integer even-odd with boundary inclusion.

### 11.4 Snap

`snap(p)` = `p` if walkable, else the walkable point nearest by squared distance on the
boundary edges (closest point on a segment rounded to nearest integer point); ties -> lowest x,
then lowest y. If the rounded point is outside due to rounding, step toward the segment's other
endpoint until inside.

### 11.5 Moving

Speed in fx/tick: `v = walkSpeed * 256 / 30` (integer division), then scaled by the room's scale
at the character's current y: `v' = v * pct / 100`. Each tick the character advances `v'` fx along the
path in a straight line toward the next waypoint by integer vector projection: `step = v'`;
position update is `pos += dir * step / len` where `len = isqrt(dx*dx+dy*dy)` in fx and the
division truncates toward zero; on reaching or passing a waypoint it snaps to it (no carry-over of
leftover distance). Facing: the compass direction of the segment using 8-way quantisation with
dividing lines at `tan(22.5°)` approximated by integer test `2*|dy| < |dx|` -> horizontal only,
`2*|dx| < |dy|` -> vertical only, otherwise diagonal. Walking trace records the *path* and the
*arrival tick*, not per-tick positions (but per-room state hash includes position).

### 11.6 Scaling and depth

`scalePct(y)`: with bands `[y0,p0],[y1,p1],...` (sorted), clamp below `y0` -> `p0`, above last -> last;
otherwise `p = p0 + (p1-p0)*(y-y0)/(y1-y0)` (truncating). No bands -> 100.
**Draw order** (adapter, but ordering is specified): all drawables sorted by *baseline* ascending
(characters: feet `y`; props: `baseline` or bottom edge; walk-behind overlay: `baseline`), ties by
(characters, props, walkbehinds) then id. A walk-behind is an overlay of the background region
inside its polygon; it covers a drawable whose baseline `<` the walk-behind's baseline.

## 12. Random numbers

`xorshift32` on the 32-bit state `s`: `s ^= s << 13; s ^= s >> 17; s ^= s << 5` (all masked to 32 bits). `rng(n)` for `n >= 1`
advances once and returns `(s mod n)` computed on the unsigned value. Seed from `game.json.seed` (default 1).
State is saved. A seed of 0 is replaced by 1.

## 13. Output (what the core emits)

The core emits an ordered stream of output records; the adapter consumes them, the conformance
suite records them. Kinds: `say`, `narrate`, `room.enter`, `room.exit`, `walk`, `face`, `place`,
`anim`, `fade`, `sound`, `music`, `dialogue.options`, `ending`, `ui` (verb/item changes),
`custom`. The full list with fields is in [conformance/README.md](conformance/README.md).

## 14. Rooms

### 14.1 Changing rooms

`gotoRoom{room, marker?}` (also exits):

1. Enqueue-at-front, in order: `room.exit` (old room rules, with `who` = player), then perform the move,
   then `room.firstEnter` (only if room not in `visited`), then `room.enter`.
2. The move: the destination is added to `visited` on arrival (after the `firstEnter` test); the player is placed at
   `marker` if present, else the exit's `toMarker`, else the room's `firstEnterMarker`, else the
   centre of the first walkable polygon's bounding box snapped; facing = marker `dir` or `s`.
3. Autosave is written after `room.enter` rules complete (D-19), unless a `checkpoint` rule did.
4. Transition ticks: `cut` 0; others 15 ticks out + 15 in; blocks the sequence.
5. Non-player characters whose `chars` state room equals the destination are placed from state;
   initial placement from `room.characters` applies only on a character's first appearance (state is
   created at load for all room.characters entries; a char with no entry is "nowhere").

Order guarantee: the destination's `room.enter` rules run after the move and before the first
player input. Rules on `room.exit` run in the *old* room's scope.

### 14.2 Scrolling

`scroll` follows the player: target `= clamp(player.x - screenW/2, 0, roomW - screenW)` (integer),
moved toward the target by `min(|delta|, max(1, |delta|/8))` per tick. On entry, `scroll` = target.

## 15. Dialogue

`startDialogue{dialogue,node?}` starts a nested sequence: run node `do` actions, then show the
options whose `when` is true and (if `once`) not yet in `chosen`. A node with *no visible options*
ends the dialogue. `dialogue.options` is emitted with the visible option text keys in order,
and the sequence blocks on `chooseOption(i)` (0-based among *visible* options; out-of-range input
is ignored with `input.ignored`). On choice: add `dialogue/node/option` to `chosen`; run the
option's `do`; follow `goto`: node id, `$end` (finish), or `$return` (finish, same as `$end`
in v1; reserved for nested dialogues). Omitted `goto` = stay on the same node. When the
dialogue ends, `dialogue.end` is enqueued (at front).
`die`/`endGame` inside a dialogue abandons it.

## 16. Endings, death, retry, saving

- `die{ending}` / `endGame{ending}`: emit `ending`, clear all queues and sequences, set
  `inputLocked`, and enter **ending state**. The adapter shows the ending screen.
- In ending state the only legal inputs are `retry` (if the ending allows it), `restore(slot)`,
  and `restart`. `retry` restores the **autosave** (D-19) then idles. If no autosave exists
  `retry` restarts the game.
- `save(slot)` is legal only when idle and not in ending state; otherwise `input.ignored`. A save
  stores the section 4 state plus header (schema: `save`). `restore(slot)` replaces state
  entirely and resets `selectedVerb=walk`, `selectedItem=null`.
- Slots are integers `1..99`; slot `0` is the autosave.
- On restore, if `contentHash` differs: restore proceeds only if every id referenced by the save
  still exists; otherwise fail with `E_SAVE_INCOMPATIBLE`.

## 17. Custom actions (escape hatch)

`custom{name,args}` as an action and `{"custom":{...}}` as a condition are legal only for names
declared in `game.json.customActions`. The core calls the engine's registered handler by
name. Conformance harnesses MUST NOT register handlers: a declared custom *action* is recorded
in the trace (`custom` record) and treated as non-blocking (or as blocking-for-one-tick if declared
`blocking`); a declared custom *condition* evaluates to its declared `stubResult`. A game with
any use of `custom` is **not portable**: tools mark it `requiresEngineWork: true` and the
checker lists each use. Unknown names are load errors.

## 18. Placeholders

An asset whose `file` is absent or missing is replaced by a placeholder: an image becomes a flat
rectangle of `placeholder.color` with `label` centred (size from `width/height` else defaults
`16x16`; room backgrounds default to the screen size); audio becomes silence of `durationMs`
(default 500) with an on-screen caption in a debug overlay *(adapter)*. Placeholders MUST NOT change
state or traces.

## 19. Error handling

Errors are `E_*` codes with a message and the offending id; the runtime MUST NOT continue to run
a sequence after an error in it. Load errors abort loading. In a trace, an error appears as
`{"ev":"error","code":...}` and ends the test.

## 20. Versioning and stability

`formatVersion` semver. 1.x runtimes MUST accept any 1.y file with `y <= x` and SHOULD accept
newer minors with warnings. New actions/conditions/events are minor-version additions only if old
runtimes can fail cleanly (unknown name -> load error naming the minimum version).

## 21. Known gaps in this draft (see docs/open-risks.md)

Camera shake, cutscene skipping beyond `skip`, translatable fonts (CJK), voice, parallax, and
parallel scripts are not specified in v1.0.

---

## Appendix A. Errata from the Phase 2 implementation (NORMATIVE; supersedes earlier text where they differ)

These were found by implementing the spec in GDScript and by writing the conformance cases.

**A1. State (replaces the table in section 4).** `tick` is a session clock, *not* state: it is not
saved, restored or hashed. State keys, always all present in canonical form (empty collections as `{}`/`[]`):
`room, player, vars, inventory, awarded, visited, fired, chosen, chars, hs, ex, props, timers, fbc, music, rng, scroll, locked, ending`.
`awarded, visited, chosen` are sets stored as sorted arrays; `chars[id] = {room, at:[x,y], dir, visible}` for every
character; `hs`/`ex` hold only overrides that differ from data (`"room/id" -> bool`); `props["room/id"] = {state?, visible?}`;
`fbc` is the fallback rotation counters keyed `"<scope>|<verb>"` where scope is `hotspot:room/id`, `room:id` or `game`;
`ending` is the active ending id or `""`. `music` is `""` when none.

**A2. Non-interact events (section 9).** For events other than `interact`, *all* matching rules run, current room's rules first
then global rules, each scope in file order; their action lists are concatenated into one sequence. All `when` conditions
are evaluated once, at dispatch time, before any of the actions run. The same holds for `fallthrough` chains.

**A3. `gotoRoom` (section 7/14).** `gotoRoom` ends the running sequence: later actions in it are discarded (checker: error if not last).
It enqueues at the front `room.exit`, then an internal move, then (after the move) `room.firstEnter` if first visit, `room.enter`, and
the autosave. Transition `cut` = 0 ticks; any other = 15 ticks before the move and 15 after. The autosave is written after the
second wait and after `room.enter` rules complete. `room.exit` emits a `room.exit` trace record and runs the *old* room's rules.

**A4. Walk geometry (sections 11.1-11.4).**
- A point is walkable iff it is inside (boundary inclusive) some walkable polygon and not strictly inside any of **that polygon's** holes.
  Hole boundaries are walkable.
- Visibility-graph nodes are `from`, `to`, then every vertex of every walkable polygon and hole in file order
  (polygon vertices, then that polygon's holes' vertices), de-duplicated, keeping only walkable ones. There is **no outward push**,
  because boundaries are walkable and paths may graze corners.
- A*: edge cost `isqrt((dx*dx+dy*dy)*65536)`; heuristic = cost to `to`. Each iteration selects the open node with minimal `f`, ties to the
  lowest node number; neighbours are relaxed in ascending node number; a node's parent changes only on a strictly lower `g`.
- Coordinates of walkable polygons and holes MUST lie in `[0, 720]` (loader error `E_REF`); this bounds exact rational arithmetic to 64 bits.
- Segment validity uses reduced fractions; sub-piece midpoints are tested with scaled integer coordinates.
- Snap: when the rounded closest point on an edge is not walkable, the nearer endpoint of that edge is used.

**A5. Pointer resolution (section 6).**
- Props are decoration only and are never click targets. Hit candidates are characters, hotspots, exits.
- With verb `walk` and no item selected, only exits are targets; clicking anything else is a walk-click.
- Exits are always walked to before `interact(walk, exit)` fires, regardless of the verb's `walkFirst`.
- Pointer-resolved sequences (walk then interact) start during the input phase, not the next sequence phase.
- Icon bar (when `iconBar` is `top`): a click with `y < iconBarHeight` selects verb index `x / iconCellWidth` (default 32), if it exists.
  Clicking `inventory` toggles the inventory panel (`inv_open`). Panel cells are `inventoryCell` (default 32) squares, `inventoryColumns` per row,
  starting at `y = iconBarHeight`. Clicking an item: with an item selected -> `interact(use, clicked, with=selected)`; verb `look` -> `interact(look, item)`;
  otherwise select it (verb becomes `use`, panel closes). Selecting verb `walk` closes the panel.
- Right-click cycles through verbs in `game.json` order, skipping `inventory`.
- `interact` input requires the target to be present (hotspot/exit enabled in the current room, character visible in the room, item in inventory,
  or `room:<current>`) and any `with` item to be held; otherwise `input.ignored` with reason `absent`.

**A6. Text placement (section 10.2).** `inset = iconBarHeight` if `iconBar` is `top`, else 0. Narrator box `top = inset + margin`. Speech `top = max(inset + margin, bottom - h)`.
Speech `cx` uses `speaker.x - scroll`.

**A7. Timers (section 5).** `startTimer` stores `ticks(ms)`. Each tick's timer phase decrements every timer; at `<= 0` it is removed, `timer.fire` is emitted and
the `timer` event is appended to the queue, so its rules run in the *next* tick's sequence phase.

**A8. Props.** A prop's `at` is its bottom-centre; its box is `[x - w/2, y - h, w, h]` from the current state's asset size.

**A9. Retry.** `retry` is only accepted in an ending state whose ending has `retry: true`; it restores the autosave (slot 0) and emits `restore`.
Otherwise `input.ignored` with reason `ending`. Direct `restore` input is accepted when idle or in an ending state, and requires the slot to exist.

**A10. Rule matching scope (section 9.1).** `on.target` of the form `kind:id` for room-scoped kinds is completed with the rule's own room for room
rules; global rules MUST write `kind:room/id`.

**A11. Content hash.** `contentHash` = SHA-256 of the concatenation `relpath + "\n" + file text + "\n"` over every file read, in load order.

**A12. Typed input (phase 4).** Input `{"kind":"type","text":S}` is accepted exactly when a pointer input would be (idle, not locked, no ending). The core runs the
parser of `spec/parser-spec.md` on S. On success it emits `parse {text, verb, target, with}` and then behaves as if the equivalent `interact`
(or, for the inventory word, `selectVerb`) had been given; on failure it emits `parse.error {text, key}` and, unless `key` is empty, runs a narrate of
that key with the failure's arguments interpolated (`{word}`, `{verb}`, `{noun}`, `{options}`). A parse failure changes no game state.

**A13. Narrate arguments.** A `narrate` action produced by the core itself may carry `args`, a map of names to strings that is merged over the game variables for
interpolation of that one line. Authored games do not use it.
