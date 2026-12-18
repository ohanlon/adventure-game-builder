# Packaging

## The add-on
```powershell
.\tools\package_addon.ps1               # dist/quipquest-<version>.zip      (editor + runtime)
.\tools\package_addon.ps1 -RuntimeOnly  # dist/quipquest-runtime-<version>.zip (play games only)
```
Unzip into any Godot 4 project; the folder `addons/quipquest/` is all that is needed. Both packages were tested by unzipping into an empty project: the runtime one plays the sample; the full one loads as an editor plugin with no errors (headless editor start).

## A game build (Windows, macOS, Linux, web)
1. Put your game folder in the project (e.g. `res://games/mygame`).
2. Install Godot's export templates (Editor → Manage Export Templates).
3. ```powershell
   .\tools\export_game.ps1 -Game res://games/mygame -Preset "Windows Desktop" -Out dist/mygame.exe -Godot C:\Godot\Engine\godot.exe
   ```
   Presets in `export_presets.cfg`: *Windows Desktop*, *Linux*, *macOS*, *Web*. The script sets `quipquest/game_path`, so the exported player plays that folder. The editor scripts are left out of builds.
- The web preset turns threads off so any static host works. Saves go to `user://`.

**Not verified:** no export templates are installed here, so none of the four exports has been run. The presets follow Godot 4's documented format; expect to open Project → Export once and accept the defaults.

## What a build contains
The runtime, your game folder and its placeholder-or-real art. No network access is used anywhere. All player-visible text is in `text/<language>.json`.
