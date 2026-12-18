# Runtimes: Unity and Unreal

The game is data (`game.json` and friends). Each engine has a **core** that plays it and a thin **adapter** that draws and listens.
Every core must reproduce `spec/conformance` byte for byte; that is what "plays the same game" means here.

| | Core | Adapter | Core conformance | Adapter verified |
|---|---|---|---|---|
| Godot | `addons/quipquest/core` (GDScript) | `addons/quipquest/runtime/player.gd` | reference | yes (screenshots, `docs/`) |
| Unity | `runtimes/unity/com.quipquest.runtime/Runtime/Core` (C#, netstandard2.1) | `Runtime/Player/QuipQuestPlayer.cs` (IMGUI) | **34 cases + 21 parser cases pass**, in plain .NET 8 and inside Unity 6000.6 (Mono) | compiles in Unity 6000.6; **not run visually** |
| Unreal | `runtimes/unreal/QuipQuest/Source/QuipQuestCore` (C++17, no Unreal types) | `Source/QuipQuestRuntime` (GameMode, HUD, PlayerController) | **34 cases + 21 parser cases pass**, built stand-alone with MSVC | **not compiled** (no Unreal on the build machine) |

## Unity

1. Copy `runtimes/unity/com.quipquest.runtime` into your project's `Packages/` folder (or add it from disk in Package Manager).
2. Copy a game project folder (the one holding `game.json`) into `Assets/StreamingAssets/<name>/`.
3. Add the **QuipQuest/Player** component to an empty GameObject, set *Game Folder* to `<name>`, press Play.

Keys: click to play, right-click cycles verbs, **Enter** types a command (games with the parser on), **Space** skips text, **R** retries, **F5/F9** quick save/load, **F1** debug outlines.
Limits: desktop platforms read the game from disk. Android and WebGL cannot read StreamingAssets with `System.IO`; load the files with `UnityWebRequest` and call `Project.Load(map)` (the loader takes a path-to-text map for this reason). Not done.

Run the suites without Unity: `dotnet run --project runtimes/dotnet/Conformance -- --root <repo>`.

## Unreal

1. Copy `runtimes/unreal/QuipQuest` into your project's `Plugins/` folder and regenerate project files.
2. Put a game project folder in `Content/QuipQuest/<name>/` and add `QuipQuest` to *Project Settings > Packaging > Additional Non-Asset Directories To Package*.
3. Set the level's GameMode Override to **QuipQuestGameMode** and its *Game Folder* to `<name>`.

Run the core's suites without Unreal (Visual Studio 2022 C++ tools): `runtimes\unreal\conformance\build.bat`, then `runtimes\unreal\conformance\out\conformance.exe --root <repo>`.
The adapter source has never been compiled. Expect small API fixes on first build.

## Keeping the three cores equal

Change `spec/runtime-spec.md` first, change all three cores, add or regenerate a conformance case, run `tests/run_all.ps1`. `tools/gen_fuzz_cases.py` makes new randomised cases.
