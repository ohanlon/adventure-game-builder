# Conformance suite format

A **case** is a directory `cases/<name>/` containing:

- `project/` *(or a reference to a sample project path)* - the game data under test;
- `inputs.json` - schema `input` (list of steps);
- `expected.trace.jsonl` - one JSON object per line, schema `trace-event`.

## How a runner works

1. Load the project; create the core with seed from `game.json`.
2. Optionally load the named scenario over initial state.
3. Execute each step:
   - `pointer/selectVerb/selectItem/interact/chooseOption/skip/save/restore/retry` -> call `core.input(...)` and
     then `advance(0)` bookkeeping (no tick elapses by input alone; the input is *queued* and handled
     in the next tick's input phase, so a lone input step is followed by an implicit `advance(1)`);
   - `advance{n}` -> `n` calls to `advance(1)`;
   - `untilIdle{max}` -> advance until idle (spec section 5), failing the case if `max` is exceeded.
4. After each step append the core's emitted output records to the trace, then a `state.hash` record
   (`{"tick":T,"ev":"state.hash","hash":"..."}`).
5. Compare to `expected.trace.jsonl` **byte for byte** after canonical serialisation
   (keys sorted, no spaces, `\n` line endings). First differing line is the failure.

Trace lines are produced by the core (not by test code). Positions, tick numbers and hashes make a
trace sensitive to timing and pathfinding: this is intentional.

## Trace event kinds (v1.0)

Every record has `tick` (the tick in which it was produced) and `ev`.

| `ev` | Fields |
|---|---|
| `input` | `kind`, fields of the step |
| `input.ignored` | `kind`, `reason` (`busy`,`locked`,`ending`,`range`) |
| `interaction` | `verb`, `target`, `with?`, `via` = `rule:<id>` / `response` / `fallback:<key>` / `builtin` |
| `rule.fired` | `rule`, `scope` (`room`/`global`) |
| `var.set` | `var`, `old`, `new` |
| `inv.add` / `inv.remove` | `item` |
| `score` | `award`, `points`, `total` |
| `room.exit` / `room.enter` | `room`, `marker?`, `firstEnter?` |
| `say` / `narrate` | `who`, `key`, `lines` (array of strings), `rect` `[x,y,w,h]`, `ticks` |
| `walk` | `who`, `path` (array of `[x,y]`), `arriveTick`, `blocked` |
| `face` / `place` | `who`, `dir` / `room`,`at` |
| `anim` | `who`, `anim`, `ticks` |
| `hotspot.enabled` / `exit.enabled` | `target`, `value` |
| `prop.state` | `target`, `state` |
| `dialogue.start` / `dialogue.end` | `dialogue`, `node?` |
| `dialogue.node` | `dialogue`, `node` |
| `dialogue.options` | `options`: array of `{id,key}` |
| `dialogue.chosen` | `dialogue`,`node`,`option`,`index` |
| `timer.start` / `timer.fire` / `timer.cancel` | `timer`, `ticks?` |
| `sound` / `music` | `asset`, `loop?` / `stop` |
| `fade` | `to`, `ticks` |
| `checkpoint` / `save` / `restore` | `slot`, `hash` |
| `ending` | `ending`, `kind` |
| `custom` | `name`, `args` |
| `error` | `code`, `message` |
| `state.hash` | `hash` |

Fields marked `?` are omitted when not applicable. No field ever contains a float.

## Required case coverage (phase 2 deliverable)

Walk + pathfinding around a hole; walk-behind ordering; scaling; verb fallbacks and rotation;
rule specificity and `fallthrough`; `once`; item combine with swap; dialogue with `once`,
remembered choices and conditions; score fire-once and max; two deaths with retry;
save/restore round trip (hash equal); room transitions and `firstEnter`; timers; text wrapping and
placement; a `custom` action stub; the **full sample game win** and **both deaths**.

## For Unity and Unreal

A core is conformant when every case passes. Failures are reported with the first differing line
and the two states' hashes. Fixtures are the contract; do not edit them to fit an engine without a spec change.

## Phase 4 additions

- Case `sample_typed`: typed commands (spec A12) including a failure, an ambiguous noun, a missing second object, an item used on a thing, an exit.
- `parser/*.parser.json`: parser-only cases. Each starts a project in a given room carrying given items, feeds one line and expects an exact event or an exact failure
  (`key` + `args`). A core is parser-conformant when all pass.
- The checker (`addons/quipquest/core/qq_search.gd`) is tooling, not part of conformance; its contract is `spec/checker-spec.md`.

## Phase 5 additions

- Cases `fuzz_01` to `fuzz_24`: randomised inputs from `tools/gen_fuzz_cases.py`, expected traces from the reference (GDScript) core. A case is committed only when the C# and C++ cores reproduce it byte for byte. `fuzz_15`..`fuzz_24` start from a random prefix of the `sample_win` playthrough, so they reach dialogue, timers, score, props, custom stubs and an ending.
- Hosts that run the suite:
  - GDScript: `godot --headless --path . --script tests/run_conformance.gd` and `tests/run_parser.gd`
  - C# (Unity runtime): `dotnet run --project runtimes/dotnet/Conformance -- --root .` (also runs the parser suites); inside Unity: `-executeMethod QuipQuest.Unity.Editor.Commands.RunConformance -quipquestRoot <repo>`
  - C++ (Unreal runtime): `runtimes\unreal\conformance\build.bat` then `runtimes\unreal\conformance\out\conformance.exe --root .`
- `tests/run_all.ps1` runs all of them.
