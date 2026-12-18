# Text parser (normative, v1)

The parser turns a typed line into the same *verb + object + optional second object* the icon bar produces, so typing and clicking reach the same rules.
It is deterministic, uses no numbers except counts, and sees only the current game state. Fixtures: `spec/conformance/parser/`.

## 1. Words
1. **Normalise**: lowercase; apostrophes (`'`, `’`) are deleted; every run of other characters that are not `a-z` or `0-9` separates words. (v1 is ASCII; accented
   letters separate words. Localised vocabularies are a known gap, see section 7.)
2. **Stop words** are dropped: `the a an my some please`.
3. **Prepositions**: `with on onto to at in into from using against under up off about`.

## 2. Verb
Each verb in `game.json` offers phrases: its `id`, each entry of `synonyms`, and its display name (all normalised). The **longest phrase that starts the line** wins;
on a tie the verb listed first wins. No match: the single words `i`, `inv`, `inventory` mean the `inventory` verb; anything else fails with `unknown_verb`.
The `inventory` verb selects the inventory (input `selectVerb`) and ignores the rest of the line.

## 3. Nouns
After the verb, leading prepositions are skipped. The first preposition that is not leading splits the line into *noun 1* and *noun 2* (further leading prepositions
of noun 2 are skipped). Only the first split counts.

## 4. Naming things
Everything the player can name *right now*:

| Thing | Present when | Phrases |
|---|---|---|
| inventory item | carried | its name text, each `aliases` entry |
| hotspot, exit | enabled, in the current room | same |
| character | in the current room, visible, not the player | same |
| the room | always | `room`, `here`, `around`, `surroundings` |

A typed noun **matches** a thing when it equals one of its phrases (score 3) or every typed word appears in one of its phrases (score 2). The highest score wins;
if several things share it the line fails with `which`, listing their names joined by ` or ` in the order: carried items, hotspots, exits, characters, the room.
No match fails with `none`.

## 5. Building the event
- No noun: verb `look` means the current room; anything else fails with `what`.
- One noun: `interact(verb, target = thing, with = "")`. If the verb has `needsSecond` and the thing is a carried item, fail with `second` ("use the note on what?").
- Two nouns: the verb must have `needsSecond`, otherwise fail with `cant`. The **carried item** among the two becomes `with` and the other the target; when both are items the first is `with`.
  If neither is a carried item, fail with `cant`.

## 6. Failures
A failure is a text key plus arguments; the core narrates it and changes no state. Authors may override any key in their text files.

| key | default text | args |
|---|---|---|
| `builtin.parse.unknown_verb` | I don't know how to "{word}". | word |
| `builtin.parse.what` | {verb} what? | verb (first letter capitalised) |
| `builtin.parse.none` | You don't see any "{noun}" here. | noun |
| `builtin.parse.which` | Which do you mean: {options}? | options |
| `builtin.parse.second` | {verb} the {noun} on what? | verb, noun |
| `builtin.parse.cant` | That doesn't make sense. | |

An empty line fails with an empty key (nothing is said).

## 7. Known gaps
Verb synonyms and `aliases` are plain words, not per-language text keys, so a second language needs its own words (a localisation story is not designed yet). No
adjectives, pronouns ("it"), "all", multiple verbs in a line, or direction words. Spelling mistakes are not corrected.
