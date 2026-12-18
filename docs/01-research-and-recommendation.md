# 01 – Research and recommendation: build from scratch or extend Popochiu?

**Recommendation: build from scratch, as an engine-neutral data format plus a Godot adapter.
Do not extend Popochiu. Borrow editor-UX ideas from all three tools, and no code.**

## What I could and could not verify

| Source | Verified from | Confidence |
|---|---|---|
| Popochiu: MIT licence, active, Godot 4.7 -> release 2.2.1, plugin + runtime, "100% pure Godot code and resources", dialogue trees, GDScript API, save/load, command-based GUI | [GitHub README](https://github.com/carenalgas/popochiu) | High |
| Popochiu internals (rooms as scenes, per-room GDScript, per-object `*_data` resources, dialogs as scripts) | Doc site pages returned 404 or only navigation (class names `PopochiuRoomData`, `PopochiuCharacterData`, `PopochiuInventoryItemData`, `PopochiuDialog`, `PopochiuSaveLoad`, `PopochiuDialogOption` are visible in the API index) | **Medium. The "scenes + scripts" description is from prior knowledge. Re-check before quoting.** |
| AGS: Artistic Licence 2.0; room editor with objects, hotspots, walkable areas, walk-behinds (each with its own baseline), regions; masks may be lower resolution than the room except walk-behinds | [AGS manual: Room Editor](https://adventuregamestudio.github.io/ags-manual/EditorRoom.html), source headers | High |
| AGS scripting (C-like script, per-room script file, interaction events bound to functions, blocking calls) | Prior knowledge only | Medium |
| PowerQuest: Unity, MIT, AGS-inspired, Sierra-parser / 9-verb / modern templates, scripts saved as C#, dialogue trees, patch-friendly save, localisation CSV export | [PowerQuest on itch.io](https://powerhoof.itch.io/powerquest), [site](https://powerquest.powerhoof.com/) | High (summary), Medium (internals) |
| Godot plugin API (`plugin.cfg`, `@tool`, `EditorPlugin`, docks, autoload registration, sub-plugins) | [Godot stable docs](https://docs.godotengine.org/en/stable/tutorials/plugins/editor/making_plugins.html) (stable docs currently describe 4.8) | High |
| Godot 4.7 upgrade notes: nothing breaking for `EditorPlugin`, docks, undo/redo, JSON, FileAccess. New projects default to `canvas_items` stretch + `expand` aspect. | [Upgrading to 4.7](https://docs.godotengine.org/en/4.7/tutorials/migrating/upgrading_to_godot_4.7.html) | High for what the page lists. It does not discuss web export. |
| Godot installed on this machine | `godot --version` | **4.6.3. Neither 4.7 nor 4.8 is installed.** |

## What each tool teaches us

**Adventure Game Studio (AGS)** is the reference for the room model. Its masks (hotspot,
walkable, walk-behind with per-area baseline, region) are the right vocabulary and map directly to
what the brief asks for. Its weakness for us: game logic is a procedural script bound by name to
events. That is exactly what rule 1 forbids.

**PowerQuest** shows that a Sierra-style tool can be friendly. Its editor creates rooms,
characters and inventory and generates script stubs; its dialogue trees, localisation export and
patch-friendly saves are good models. But logic is C# coroutines (`E.Wait`, `C.Player.Say`), and
the tool is Unity-bound. Same problem.

**Popochiu** is the closest in platform and spirit, and is healthy. Its model is *Godot objects
with GDScript behaviour*: "no lock-in" in its own words means no lock-in to Popochiu, while the
project is wholly Godot. A Popochiu game cannot be played by Unity.

## Judged against the one rule ("the game is data; the engine only plays it")

| Criterion | Extend Popochiu | Build from scratch |
|---|---|---|
| Game content contains no GDScript | **Fails.** Interactions and dialogue are GDScript in the game folder. Retrofitting means replacing the object model, i.e. a rewrite hidden inside a fork. | Passes by construction. |
| Published schema + runtime spec | Would have to be invented *and* reverse-fitted to existing code. | Spec first, code second. |
| Same project plays on Unity/Unreal | No. Behaviour lives in GDScript. | Yes, via adapters + conformance traces. |
| Determinism for conformance traces | Godot frame-time driven, floats, engine pathfinding. | Designed in (integer maths, fixed tick). |
| Time to first playable | Faster. | Slower. Phase 2 is bigger. |
| Maintenance burden | Track upstream releases, fight its conventions. | All ours. |
| Gets a mature editor for free | Partly. Its editor edits Godot scenes, the opposite of what we need. | No, but we want a different editor anyway. |

Extending would save perhaps weeks in Phase 2 and cost the whole premise. A possible middle road
("use Popochiu only as the Godot presentation layer, driven by our data") was rejected: its
rooms/characters are Godot scene nodes with their own logic hooks, so we would carry its
object model and abstractions while using little of it. See [decision log D-01](decision-log.md).

## What we borrow (ideas only)

- AGS: mask vocabulary; baseline per walk-behind; regions that tint/fire events; "walk to this point
  before interacting" per hotspot; fallback responses.
- PowerQuest: dialogue-tree editor; localisation export; "patch-friendly" save design (state
  keyed by stable ids, not by object order) -> adopted.
- Popochiu: dock-based project explorer; placing gizmos on the room view.
- Licences: all three allow studying. We copy no code, art, text or names.
