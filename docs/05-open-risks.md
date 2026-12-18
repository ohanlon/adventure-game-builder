# 05 – Open risks, uncertainties, unfinished

Plain list. Nothing here is hidden elsewhere.

## Unfinished in Phase 1 (by design: no implementation code)
- No code exists. There are no tests to run yet; the only "run" artefact is schema validation (below).
- Schemas validate as JSON Schema 2020-12 and one example validates; **no complete sample project exists yet**
  (Phase 2). The schemas have therefore never been exercised against a real game.
- The runtime spec has not been implemented once. Expect corrections when it is (flagged areas below).

## Highest-risk spec areas (likely to need revision in Phase 2)
1. **Cross-engine pathfinding determinism (spec 11).** Visibility-graph construction with the 1-pixel
   outward push and exact rational segment tests is specified but unproven. If it proves too fiddly, the
   fallback is: traces record only `walk` start/end and arrive tick, with path equality dropped, and a
   simpler grid-based path is used.
2. **Text layout.** Conformance uses a fixed-metric font. Real bitmap fonts with kerning/CJK/RTL are
   not specified; translations may need per-language `textMaxWidth`.
3. **Blocking semantics around `skip`, nested dialogues and `checkpoint`.** Written carefully but only
   an implementation will reveal contradictions.
4. **Save compatibility across game updates.** Only an id-existence check (spec 16). Not a real migration story.
5. **One foreground sequence (D-14).** Some comedic timing (two characters talking while one walks)
   needs `walk{wait:false}`; a fully parallel "cutscene" language is not in v1.
6. **Checker soundness claims (architecture 5)** depend on an abstraction I have only described.
   The "PROVEN" label must be tested against deliberately broken sample games before it is trusted.

## Facts I could not verify
- Popochiu's internal storage and scripting approach (doc pages unreachable; see doc 01 table).
- Godot 4.7/4.8 main-screen plugin behaviour and `EditorDock` details: the docs say nothing relevant that I could confirm; Phase 3 starts with a spike.
- Godot 4.7/4.8 web-export constraints (the 4.7 upgrade page lists none; that is not evidence of none).
- **The Godot installed on this machine is 4.6.3.** Nothing has been run on 4.7 or 4.8. The brief's
  "test on 4.8 and report what breaks" cannot start until both are installed.

## Choices that are expensive to reverse (decisions I made; please veto now)
- JSON as the file format (D-02) and the closed action vocabulary (D-03).
- 30 ticks/s, integer-only (D-04).
- Three independent cores rather than one shared native core (D-05).
- Working add-on name `quipquest` (D-20 notes why it matters).
- Licence: not chosen. I would default to MIT for the add-on and spec, CC0 for the sample game, but have not written a licence file.

## Update after phase 2
Pathfinding was implemented and specified more tightly (spec Appendix A4); it carries a 0..720 coordinate limit. See docs/06-phase2-status.md for the current list.
