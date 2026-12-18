# 02 – Architecture

## 1. Repository layout (decision D-06)

```
/project.godot               Godot project root = repo root (dev/test only)
/spec/                       engine-neutral; MUST NOT reference Godot
    runtime-spec.md  schema/*.schema.json  conformance/README.md
    conformance/cases/<case>/{inputs.json, expected.trace.jsonl}     (fixtures; phase 2)
/samples/<game>/             sample game, in the data format (phase 2)
/tests/                      Godot-side test runners (phase 2)
/addons/quipquest/           the only folder users copy
    plugin.cfg
    core/        pure GDScript, RefCounted only, no Node/scene/Input/Time/OS
    runtime/     adapter: scenes, rendering, audio, input, file access, UI
    editor/      EditorPlugin, main screen, docks, canvas tools, checker UI
    checker/     static analysis (pure GDScript; runs headless, shared with CI)
/docs/
```

Rule: `core/` and `checker/` import nothing from `runtime/` or `editor/`. A lint script in CI
greps for `Node`, `Input`, `Time`, `OS`, `randf`, `float` literal use in `core/`.

## 2. Layers

```
                 +---------------------------- editor (Godot-only, authoring) --------------------------+
                 | main screen "Adventure" | docks | room canvas | rule/dialogue forms | puzzle graph    |
                 |                    ProjectModel (JSON <-> typed objects) + CommandStack                |
                 +---------------------------------------+------------------------------------------------+
                                                          | reads/writes files
  game project (JSON) <------------------------------------+
        |                       checker (static, headless)
        v
  core: Loader -> State -> Interpreter (events, sequences, rules, dialogue) -> Outputs
        ^ inputs (pointer, verb, interact...)                    | outputs (say, walk, room.enter, ...)
        |                                                        v
  runtime adapter (Godot): InputMapper, RoomView(2D), TextRenderer, Audio, SaveStore(user://), UI skin
```

- **Loader**: reads files through an injected `Files` interface (`read_text(path)`, `list(dir)`),
  so tests inject an in-memory or disk implementation and Godot uses `FileAccess`.
- **Interpreter**: `GameCore.new(project, files)`, `core.input(event)`, `core.advance(n)`,
  `core.take_outputs() -> Array[Dictionary]`, `core.state_hash()`, `core.snapshot()/restore()`.
  All coordination is through these six calls; a Unity or Unreal core exposes the same surface.
- **Adapter** owns time: a Godot `_physics_process` accumulator calls `core.advance(1)` at 30 Hz and
  interpolates drawing between ticks (not required for correctness).

## 3. Why three cores, not one (D-05)

The cost of this design: the interpreter (about 1.5-2.5k lines) is reimplemented in GDScript, C#
and C++. The conformance suite is what makes that tolerable: a new core is "done" when it
reproduces every expected trace byte-for-byte. Alternatives (a shared Rust/C core, WASM) were
rejected for v1 because Godot's GDExtension needs per-platform binaries, contradicting
"install by copying a folder" and GDScript-only. If Unity/Unreal work shows the duplicated
cost is too high, the spec is already a clean porting contract for a shared core.

## 4. Editor architecture

- **Main-screen plugin** (`_has_main_screen()` true, tab "Adventure") plus docks. *Verify in a
  Phase 3 spike that main-screen + `EditorDock` APIs behave identically on 4.7 and 4.8; the 4.7
  upgrade page lists no breakage here, but nothing in the docs I read describes main screens.*
- **ProjectModel**: loads all JSON into typed GDScript classes (`RoomDoc`, `RuleDoc`, ...) with a
  stable id index, resolves references for pickers, and writes back through the **canonical
  serializer** (key order fixed per schema; polygons/points on one line; 2-space indent; LF; trailing newline; arrays of
  rules/options in author order). Canonical output means unchanged content produces zero diff.
- **CommandStack**: every edit is a `Command {do, undo, merge_key}` object applied to
  ProjectModel; mirrored into Godot's `EditorUndoRedoManager` so Ctrl+Z works. Canvas drags merge
  into one command. Saves are explicit; a dirty marker per file. Undo covers adding/removing files
  (a deleted room is tombstoned until save).
- **Reference refactoring**: rename/delete go through `ReferenceIndex`, which knows every place an
  id can appear (it is generated from the schema's `$ref` fields, not hand-listed). Delete
  warns with a list of usages.
- **No typing of internal IDs**: ids are generated from the display name on creation
  (`"Brass Key"` -> `brass_key`, de-duplicated with `_2`); the UI only shows names.
  Text keys are generated `room.<id>.hotspot.<id>.look`; the author edits the string only.
  The `strings/<lang>.json` is rewritten on edit; orphaned keys are reported by the checker.
- **Room canvas**: a `Control` drawing the background at integer zoom, overlays for polygons,
  vertex handles, tool palette. Tools: select/move, polygon (hotspot, exit, walkable, hole,
  walk-behind, region), marker, prop place, scaling-band (drag two horizontal guides), baseline
  guide. Snap to pixels is always on (all data is integer).
- **Play from here**: spawns the real runtime (a `SubViewport` in a dock, or a separate window
  `OS.create_instance`/`EditorInterface.play_custom_scene`) with a *scenario* (section 11 of the
  spec: `scenarios/*.scenario.json`). The scenario is just a partial state loaded over initial state.
  Editor never links against runtime internals except through `GameCore`.

## 5. The checker (static analysis)

Input: the loaded project. Output: findings `{severity, code, where, message, certainty}`.
Findings are always one of three certainties: **PROVEN**, **NOT-FOUND-WITHIN-BOUND**, **UNKNOWN**
(D-17).

**Pass A - structural (exact).** Broken references; duplicate ids; missing text keys in any
language; assets missing (placeholder in use: info); rooms with no walkable area; exits to
nowhere; hotspots whose `walkTo` is outside walkable space; polygons that are non-simple;
rule ids duplicated; `checkpoint` not last; actions with wrong variable types; awards with no
referencing action; sum of award points vs `score.max`.

**Pass B - reachability over an abstract world (sound for "cannot happen").** Abstract state =
(room, inventory set, bool/small-enum vars, once-fired rules, awarded set, chosen set). Int
variables with a bounded set of compared constants are tracked as the finite set of values the
rules can produce; strings likewise. Explore with BFS from the start state applying every
*player-triggerable* rule (an `interact` rule is triggerable if its target is *reachable*: hotspot
enabled in an explored room, item in inventory...). This is a model of interaction, not of
walking or timing.

Reports:
- *unreachable room* (PROVEN if the closure is exact; UNKNOWN if a `custom` condition gates it),
- *item never obtainable* / *item never used* (obtained but appears in no `has`, rule `with`, or rule target),
- *award never reachable* / *score cannot reach max* (sum of reachable awards vs `max`),
- *unwinnable*: a win ending reachable from start but not from some reachable state => **dead state** found
  by backward reachability over the explored graph. Verdict is NOT-FOUND-WITHIN-BOUND when the
  exploration hit the state cap (default 200,000 states) and PROVEN only when the graph was
  exhausted.
- *softlock candidates*: states where no interaction changes anything but win is unreachable.

**Where it is incomplete (stated in the report header every time):**
1. `custom` actions/conditions are opaque; states depending on them are marked UNKNOWN.
2. Timers and region events are modelled as "may fire at any time after started".
3. Unbounded integer arithmetic (`add` with open-ended counters) is abstracted to
   {lo,mid,hi} buckets - sound for "cannot reach", unsound for "exact count".
4. Walking geometry is not modelled; a hotspot positioned where the player physically cannot
   reach is caught only by pass A's `walkTo` check.
5. Order-dependent traps inside a single long cutscene are checked as one atomic rule.
6. Dialogue is explored for choice branches, but `once` options interplay with the state cap.

**Puzzle graph** is a by-product: nodes = obtainable things (items, flags, rooms, awards);
edges "requires" from each rule's `when` and its `with`/target; "produces" from its actions.
Cycles and orphan nodes are highlighted. It uses the same abstract reading as pass B.

## 6. Godot compatibility plan

- Target 4.7, test 4.8 (decision D-18). **Installed here: 4.6.3 only.** Phase 2 step 0: install
  4.7 and 4.8 side by side; run the full conformance suite on both in CI-equivalent scripts;
  record each difference in `docs/compat-4.8.md`.
- Likely pressure points to test first (not yet verified): GDScript typed-override return rule
  (4.7 behaviour change: overrides of typed methods must `return`), packed-array element
  assignment no longer invoking setters (4.7), default stretch settings for new projects (4.7
  `canvas_items`/`expand`: the runtime sets its own stretch settings explicitly), `EditorPlugin`
  dock API (`add_dock`/`EditorDock` per stable docs; older `add_control_to_dock` may be
  deprecated).
- Export: runtime loads `res://game/**` (JSON, strings). Export presets MUST include
  `*.json,*.txt` in non-resource export filter; the add-on's installer step writes that
  filter into `export_presets.cfg` if absent. Web export has no threads and no file system:
  all loads go through `Files` backed by `res://`/`FileAccess`; saves go to `user://` (IndexedDB on
  web). Nothing in `core/` may use threads.
- Display: base size = game resolution, stretch mode `viewport`, aspect `keep`, scale mode
  `integer`, 2D snap to pixel on, default texture filter nearest. Non-square pixel aspect
  (optional) applied by the adapter as a window stretch, not in core.

## 7. Licence and naming

The repo will carry an MIT licence unless you prefer otherwise (not yet decided: **your call**,
see approval questions). Name `quipquest` is a placeholder and cannot contain any Sierra
trademark; the word "adventure" is generic and fine.
