# Phase 5 status: Unity and Unreal runtimes

## Run it
```powershell
.\tests\run_all.ps1 -Godot C:\Godot\Engine\godot.exe       # Godot suites, then the C# core, then the C++ core
dotnet run --project runtimes/dotnet/Conformance -- --root .   # C# core only
runtimes\unreal\conformance\build.bat; runtimes\unreal\conformance\out\conformance.exe --root .   # C++ core only (needs VS 2022 C++ tools)
```
Inside Unity (project that references the package): `Unity -batchmode -nographics -quit -projectPath <p> -executeMethod QuipQuest.Unity.Editor.Commands.RunConformance -quipquestRoot <repo>`.
Use the runtimes: [runtimes/README.md](../runtimes/README.md).

## Results
| Suite | Godot (reference) | C# core (.NET 8) | C# core (inside Unity 6000.6.9f1, Mono) | C++ core (MSVC 2022, /W4 /WX) |
|---|---|---|---|---|
| Conformance cases (byte-identical traces, including state hashes) | 34 pass | 34 pass | 34 pass | 34 pass |
| Parser cases | 21 pass | 21 pass | 21 pass | 21 pass |

Checks that the runner is not vacuous: a one-word edit to an expected trace makes both the C# and the C++ runner fail on that exact line.

## What was added
- **C# core** (`runtimes/unity/com.quipquest.runtime/Runtime/Core`): JSON, geometry, text, project loader, core, parser; no engine reference (`noEngineReferences`). Same files build with plain .NET (`runtimes/dotnet`), so the suite runs without Unity.
- **Unity adapter** (`Runtime/Player/QuipQuestPlayer.cs`): IMGUI player, 320x200 integer-scaled, placeholder art or real PNGs from `assets/`, icon bar, inventory, speech, dialogue options, typed commands, endings, quick save/load, debug outlines. Editor entry points for batch runs.
- **C++ core** (`runtimes/unreal/QuipQuest/Source/QuipQuestCore`): standard C++17, no Unreal types, no exceptions; stand-alone conformance runner and `build.bat`.
- **Unreal adapter** (`Source/QuipQuestRuntime`): GameMode (steps the core at 30 Hz, loads the project), HUD (same drawing as the Unity and Godot players), PlayerController (mouse and keys), `SubmitText` for typed commands.
- **Randomised differential cases** `fuzz_01..24` (decision D-40): 9,700 trace records covering dialogue, timers, score, props, custom stubs and an ending, reproduced identically by all three cores. This caught nothing: both ports passed on first run after they compiled.
- Decisions D-36 to D-40; `runtimes/README.md`.

## What the results do and do not show
- They show the C# and C++ cores behave exactly like the GDScript core on 34 scripted and randomised playthroughs, including pathfinding, walk timing, text layout, rule resolution, saves, and the SHA-256 of the canonical state at every step. Integer-only simulation really is portable.
- They do **not** show the spec is right or complete: the expected traces come from the GDScript core (D-25), and both ports were written by translating it, with the spec beside me. A port written from the spec alone, by someone else, would be the independent check. Differences in corners the 34 cases never touch (for example a region rule firing on `place`, or `animate` timing) are possible.

## Unfinished or uncertain, in plain words
1. **The Unreal adapter has never been compiled.** There is no Unreal Engine on the build machine. The core is proven; the plugin descriptor, `Build.cs` files, GameMode, HUD and PlayerController are written from memory of the Unreal 5 API and need a first-build fix-up. Whether the core's sources build cleanly under Unreal's compiler flags (warnings as errors, unity builds) is also untested.
2. **The Unity adapter has never been run visually.** It compiles (checked in Unity 6000.6.9f1 with the package in a test project), and the core under it passes conformance in Unity's Mono runtime. I could not get a play-mode screenshot in batch mode. Click handling, IMGUI scaling and text placement are untested.
3. **Only Unity 6000.6.9f1 was tried.** The package declares 2021.3+; the other editors listed on this machine (2021.3, 2022.3, 2023.2) are not installed. IL2CPP and WebGL builds were not made.
4. **Unity on Android and WebGL cannot read the game from disk** with the current loader; the loader accepts a map of files, but no `UnityWebRequest` loading is written.
5. **Unreal packaging:** game files must be packaged as non-asset directories; not tried.
6. **Unreal typed commands** need a UMG text box from the author (`SubmitText` exists); Unity types on Enter like Godot.
7. **Audio, animation frames and sprite sheets** are not played by either new adapter (the core emits `sound`, `music`, `anim`; the adapters ignore them). The Godot player doesn't play them either.
8. **`custom` actions:** the three cores record them and use the declared stub result; neither new adapter lets an author register a handler yet.
9. **Search checker** (Phase 4 `qq_search.gd`) is GDScript only; it was not ported. It is tooling, not part of conformance (`spec/checker-spec.md`).
10. **Three codebases:** every spec change now means three edits. `tests/run_all.ps1` is the guard; there is no CI because there is no repository host yet.
11. Godot 4.7 is still untested (see docs/11).
