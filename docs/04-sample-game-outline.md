# 04 – Sample game outline: "Trouserless at Thistlewick Hall"

Original comedy. The player is **Dolly Fenwick**, a freelance butler of flexible morals, hired for the weekend at
Thistlewick Hall. At 5 pm the guests arrive and Lord Thistlewick's *trousers* (the ones with the
safe key in the pocket) have vanished. Tone: cheeky innuendo, never explicit.

**Scale (as briefed):** 5 rooms, 3 characters, 6 items, 1 branching conversation, 2 deaths, 50 points.

| | |
|---|---|
| Rooms | Front Hall, Library, Kitchen, Cellar, Garden |
| Characters | Dolly (player), **Lady Thistlewick** (the conversation), **Mrs Gristle** (cook). The guard dog **Duchess** is a prop/hotspot with state, not a character. |
| Items | feather duster, blackmail note, cellar key, brandy, sausage, trousers |
| Variables | `knows_dog`, `cook_distracted`, `dog_fed`, `trousers_found`, `lady_charmed` (bool) |

## Puzzle chain and score (sums to 50)

| # | Beat | Points |
|---|---|---|
| 1 | Hall: take the duster. Dust the portrait; a hidden note falls out (*"Meet me in the cellar. Bring the good brandy. - H."*). Gives **note**. | 5 |
| 2 | Hall: talk to Lady Thistlewick. Branching conversation. The right question reveals the dog hid the trousers (`knows_dog`). | 5 |
| 3 | Same conversation, flatter her (`lady_charmed`) and she gives the **cellar key**. Insulting her is allowed, but she then drops the key "accidentally" in the Library with 0 points, so the game stays winnable. | 5 |
| 4 | Cellar: unlock with key; take **brandy** (only one bottle in the rack is brandy). | 5 |
| 5 | Kitchen: give the note to Mrs Gristle (she reads her own handwriting, blushes, leaves for "a lie-down"). Take **sausage**. | 5 |
| 6 | **Item combine:** use brandy on sausage (or sausage on brandy) -> `sausage_soaked`. | 5 |
| 7 | Garden: feed the soaked sausage to Duchess; she dozes off. Take the **trousers**. | 10 |
| 8 | Hall: give the trousers to Lady Thistlewick before the guests arrive (final scene, `endGame`, win). | 10 |

Total 50. (A plain sausage fed to the dog only earns a growl.)

## Deaths (2)

1. **Garden**: take the trousers from Duchess while she is awake -> comic maul, "Lost your trousers, too."
2. **Cellar**: drink from the unlabelled bottle (lamp oil) -> cheeky epitaph.

Both use instant retry from the autosave (room entry).

## What it must exercise (acceptance)

Every action type except `custom` (covered by a separate tiny conformance fixture), verb fallbacks and
rotation, rule specificity, `once`, item combine with swap, remembered dialogue choices, fire-once
score, both death screens, save/restore, a scrolling room (Garden is 480 px wide), walk-behinds and depth scaling.
