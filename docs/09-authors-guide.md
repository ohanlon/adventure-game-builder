# Author's guide

For one person making a comic graphic adventure with little or no code. Everything is done in the **Adventure** tab; you never type an internal name.

## Install
1. Copy the `addons/quipquest/` folder into your Godot project (`quipquest-<version>.zip` from `tools/package_addon.ps1` has it ready).
2. Project Settings → Plugins → enable **QuipQuest**. An **Adventure** tab appears.
3. Your game lives in one folder (default `res://game`, set by project setting `quipquest/game_path`). **New game…** in the tab starts one; **Open** loads any folder.

## The pieces
- **Rooms** — pick one, then draw on the picture: *Hotspot* (something you can look at or use), *Exit*, *Walkable* (where people can stand; *Hole* cuts a gap), *Walk-behind* (things people pass behind), *Region*, *Marker* (a named spot people arrive at).
- **Characters, Items, Conversations, Variables (yes/no flags and counters), Score, Endings & deaths, Art & sound.**
- **Rules** (under each room, and under *Global rules*): **WHEN** something happens, **IF** conditions hold, **THEN** do things. "WHEN you use the feather duster on the portrait, THEN show the note, give 5 points." Rules are checked most specific first.
- Anything with no rule gets the narrator's fallback lines, which you can override per hotspot, per room or for the whole game.

## Check your game
- **Check** (automatic as you edit) finds broken references, a walk-to point outside the floor, items that are never given or used, awards never earned, a room nothing leads to.
- **Deep check** plays your game by search and tells you, with a recipe you can replay (hover a line): whether it can be won, whether the full score is possible, rooms you can never enter, items you can never get, and **soft-locks** — places where the player can get stuck without dying. Each answer says **PROVEN**, **NOT-FOUND-WITHIN-BOUND** (the search gave up early) or **UNKNOWN** (your game uses randomness or region triggers, which the search cannot judge). It takes up to 20 seconds.

## Try it
**Play** runs the game. **Play from here…** starts in any room, at any marker, carrying chosen items with chosen flags already set, so you can test the end of the game without playing the beginning.

## Typing instead of clicking
Turn the text parser on with *Game settings → Text parser*… (or `"ui": {"parser": true}` in `game.json`). In the game press **Enter**, type `take the duster`, `use duster on portrait`, `give note to cook`, `look`, `go to the kitchen`, `i`, press Enter again. Teach it other words:
- Verbs: *Game settings → verbs → synonyms* (`take`: get, grab, pick…).
- Things: a hotspot, item or character's **Typed as** field (comma separated).
Rules are exactly the same for clicking and typing.

## Saving and sharing
Save writes plain text files in the same layout every time, so version control shows only what you changed. **Save as…** copies the whole game to a new folder. To hand someone a build, see `docs/10-packaging.md`.

## Where to draw the line
The game is data. If a puzzle needs something the rule vocabulary cannot say, use a *custom action*: you name it, and each engine's adapter must provide it, so the checker flags such a game as "needs engine work".
