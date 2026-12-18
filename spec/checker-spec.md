# Checker (tooling contract, v1)

The checker plays the game the way a person could and reports what it learned. It is *tooling*: a second engine may implement it differently, but must keep these
meanings. The reference implementation is `addons/quipquest/core/qq_search.gd`, driving the real core, so it cannot disagree with the runtime about what a rule does.

## Moves
In a state where the game waits for the player, a move is an `interact` (verb, target, optional second object) that some rule matches, an implicit exit walk, or a dialogue choice.
Interactions nothing matches only produce fallback text and change no state, so they are not explored. Waiting through speech is skipped. The search does **not** walk, so rules
that fire from walking into or out of a region are not reached.

## State identity
Two states are the same when everything a rule or condition can observe is equal: room, variables, inventory (as a set), awards, visited rooms, chosen dialogue options,
which rules have fired at least once, hotspot/exit/prop switches, character rooms and visibility, timers, and the ending. Not part of identity: positions, facing,
scroll, music, the random seed, fallback rotation counters, and how many times a rule has fired beyond once.

## Verdicts
Every finding carries one of:
- **PROVEN** — the search finished and the game uses nothing the search cannot model; or the finding is positive and a **witness** (a list of moves) reaches it. A witness can be replayed.
- **NOT-FOUND-WITHIN-BOUND** — the search stopped at its state or time bound before finishing. Nothing was found; that is not a proof.
- **UNKNOWN** — the game uses something the search does not model: the `random` action (one fixed seed is explored), `custom` actions and conditions, or region rules. The unmodelled features are listed.

Findings: no win reachable; room never entered; item never obtained; award never earned; ending never reached; best score below the declared maximum; and **soft-lock**
(a reachable non-ending state from which no winning ending can be reached; deaths do not count as soft-locks because retry exists). Soft-lock detection needs the search to finish.

## Cost
The sample (about 14,000 distinct states) finishes in about 15 seconds on the development machine. State counts grow with independent puzzle branches; when the bound is hit the answer is NOT-FOUND-WITHIN-BOUND, never a guess.
