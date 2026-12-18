# Phase 3 status: the editor

## Run it
- Plugin: copy `addons/quipquest/` into a Godot project, enable it, open the **Adventure** tab.
- Standalone (no editor needed): `godot --path . --script tests/editor_shot.gd -- --page=room:hall --out=shot.png`
- Tests: `.\tests\run_all.ps1 -Godot C:\Godot\Engine\godot.exe`

## Results (Godot 4.8.stable, Windows)
| Suite | Result |
|---|---|
| `run_unit.gd` (core, hand-computed) | 54 checks, 0 failed |
| `run_conformance.gd` | 9 cases, 0 failed |
| `run_editor_tests.gd` (round trip, undo, ops, checker) | 32 checks, 0 failed |
| `run_ui_tests.gd` (every page builds; canvas driven by synthetic mouse/key events) | 32 checks, 0 failed |
| `run_kitchen_rebuild.gd` (delete + rebuild Kitchen, replay winning game) | 13 checks, 0 failed; mutation (rules left empty) fails 3 as expected |

Screenshots: `docs/editor_room.png`, `docs/editor_dialogue.png`, `docs/play_from_here.png`.

## What the editor does
Rooms with hotspots, exits, walkable areas and holes, walk-behinds, regions and markers drawn on the picture (vertex drag, edge insert, move, delete, test-walk); forms for rooms, characters, items, conversations, variables, score, endings, art and sound; a When / If / Then rule editor with nested if/else and reorder; undo/redo for every edit; Save writes canonical files (unchanged files are byte-identical); Problems list that jumps to the object; Play and Play from here (room, arrival marker, items carried, flags already true).

## Unfinished or uncertain
- **Not run in the Godot editor itself.** Everything ran standalone on 4.8. The main-screen plugin (`plugin.gd`) compiles but I have not seen the tab inside the editor. **Godot 4.7 is not installed, so nothing is tested on it.**
- **The hand-run Kitchen rebuild has not been done by a person.** The test uses the same operations, not mouse clicks in the rule editor.
- **Checker is structural only** (broken references, unused items/awards, walk-to outside the walkable area, rooms with no inbound exit, missing names). No reachability, winnability, or "score can reach max". The puzzle dependency graph is not built. Phase 4.
- **Checker finding in the sample:** three Cellar hotspots (rack, brandy bottle, odd bottle) have walk-to y=124, one pixel above the floor (y≥125). The runtime snaps it, so play is fine; I left the sample unchanged because fixing it changes the approved traces.
- Complex any-of conditions are shown read-only. Props, animations and audio authoring are limited to the asset list. No rename-with-reference-rewrite yet (names and ids are fixed at creation).
- Cosmetic: action dropdown labels are truncated in narrow panes; the inspector scrolls sideways at small widths.
- Play from here launches a second process using the same Godot binary; web export is not exercised.
