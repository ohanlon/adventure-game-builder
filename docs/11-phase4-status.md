# Phase 4 status: checker depth, text parser, polish, packaging, docs

## Run it
```powershell
.\tests\run_all.ps1 -Godot C:\Godot\Engine\godot.exe      # every suite below
godot --headless --path . --script tests/run_search.gd -- res://samples/thistlewick   # print the checker's findings
.\tools\package_addon.ps1                                  # dist/quipquest-0.4.0.zip (and -RuntimeOnly)
```
In the game: **Enter** starts typing (sample game has the parser on). In the editor: **Deep check**.

## Results (Godot 4.8.stable, Windows)
| Suite | Result |
|---|---|
| `run_unit.gd` (core, includes a purity scan of `core/`) | 54 checks, 0 failed |
| `run_conformance.gd` | 10 cases (new: `sample_typed`), 0 failed; the 9 earlier traces are byte-identical |
| `run_parser.gd` | 21 cases, 0 failed |
| `run_search_tests.gd` | 21 checks, 0 failed |
| `run_editor_tests.gd` / `run_ui_tests.gd` / `run_kitchen_rebuild.gd` | 32 / 32 / 13 checks, 0 failed |

## What was added
- **Checker (`core/qq_search.gd`, `spec/checker-spec.md`).** Plays the real core by search. On the sample it completes (about 14,000 states, 15 s) and reports a proven win in 17 moves, proven full score 50/50, and its recipes replay in a fresh core to the win ending with 50 points (tested). On a small hand-built game every verdict is PROVEN: unreachable room, never-obtainable item, unearnable award, score short of the declared maximum, and a **soft-lock** (a one-way lever that makes the win impossible), with the one-move recipe.
- **Editor:** Deep check button; findings carry their verdict, hover shows the recipe; errors first.
- **Text parser (`core/qq_parser.gd`, `spec/parser-spec.md`, input `type`).** Verb synonyms, article stripping, `use X on Y` / `give X to Y` / `use Y with X`, exits by name, ambiguity questions, six builtin failure lines. Editor: per-verb words, per-thing "Typed as", a switch for the player. The runtime types on Enter.
- **Polish:** the three checker warnings in the sample (walk-to one pixel off the floor) and the cut-off action labels are fixed; sample now checks clean (0 errors, 0 warnings).
- **Packaging:** `tools/package_addon.ps1` (full and runtime-only zips), `tools/export_game.ps1`, `export_presets.cfg` (Windows, Linux, macOS, Web), project setting `quipquest/game_path`.
- **Docs:** author's guide, packaging guide, parser and checker specs, runtime-spec errata A12 and A13, decisions D-31 to D-35.

## How I checked the packaging
Unzipped the runtime-only package into an empty Godot project and ran the sample (it rendered); unzipped the full package into another empty project, enabled the plugin and started the editor headless (no errors).

## Unfinished or uncertain (plainly)
- **Exports are untested.** No export templates are installed, so none of the Windows/macOS/Linux/web builds has been produced. The presets and script are written to Godot's documented format and may need one visit to Project → Export.
- **Still never opened in the visible Godot editor.** The plugin loads without errors in a headless editor start, but I have not looked at the Adventure tab docked in the real editor. **Godot 4.7 is still not installed or tested.**
- **The sample's checker answers are mostly UNKNOWN for "never" claims** because the sample uses the `random` action and a region rule (the dog), which the search does not model. Positive answers (win, 50 points) are PROVEN by witness. A game without those features gets PROVEN negatives (shown on the hand-built game).
- **Checker cost.** About 15 s for 14k states; a larger game with many independent puzzles will hit the bound and then says NOT-FOUND-WITHIN-BOUND. No smarter reduction (partial-order, per-puzzle slicing) yet. The editor blocks while it runs.
- **Parser limits** (see `spec/parser-spec.md`): English-style ASCII words, no pronouns/"all"/multi-commands, no spelling correction, vocabulary not localised per language. The parser's trace and fixtures were produced by the GDScript implementation and reviewed by hand, the same caveat as D-25.
- **Not done:** Unity and Unreal runtimes (Phase 5), rename-with-reference-rewrite, props/animation/audio authoring beyond the asset list, a puzzle dependency graph view, any-of conditions are read-only in the editor, no real art/audio pipeline beyond placeholders and import.
- Some files edited in this phase were saved with Windows line endings (GDScript and a few JSON files; the sample projects and canonical writer are unaffected). Harmless to Godot; a `.gitattributes` would normalise them.
