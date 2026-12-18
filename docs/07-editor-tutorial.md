# Tutorial: rebuild the Kitchen without touching a file

Goal: delete the Kitchen from the sample game and build it again using only the editor. Nothing here needs a text editor or a typed ID.

## Set up
1. Enable the plugin (Project Settings → Plugins → QuipQuest). An **Adventure** tab appears next to 2D / 3D / Script.
2. The tab opens the folder in the project setting `quipquest/game_path` (default `res://game`). Type `res://samples/thistlewick` in the path box and press **Open**. To keep the sample untouched, press **Save as…** and give a new folder, e.g. `res://games/practice`.

## Delete the Kitchen
3. Click **Kitchen** in the left tree. In the right-hand panel press **Delete this room…**. The dialog lists everything that still points at it (Hall and Garden exits). Confirm.
4. The Problems list at the bottom now shows red errors: the exits that lead nowhere. This is your to-do list. Undo (Ctrl+Z) brings the room back at any time.

## Rebuild
5. **+ New room…** → type `Kitchen`. The room gets a floor and a placeholder background. (Naming it "Kitchen" matters only in that the other rooms' exits find it again; the editor makes the internal name for you.)
6. Right panel: set *Arrive at* to a marker later; first add markers. Choose **Marker**, click near the left door (36,150) and near the right door (284,150). Rename them *from hall* and *from garden* in the right panel. Set the facing to east / west.
7. Choose **Hotspot** and click four corners around the sausages (200,60 → 240,90); press Enter or click the first point to close. In the panel name it *Sausages*, set the walk-to point with **Set walk-to** and click the floor beneath it, and type the *Look* response.
8. Repeat for the *Stove*.
9. Choose **Exit**, draw the left door, name it *Hall door*, set *Leads to* = Front Hall and *Arrives at* = *from kitchen*. Do the same on the right: *Garden door* → Garden.
10. Rules: under the canvas press **+ New rule**. Pick the *When* (you use an item on a character), choose the cook and the scented note, then add the *Then* actions from the menu (say, remove item, set variable, award points, start timer). Repeat for the other rules (talk to cook, take the sausages, with and without the cook away).
11. Watch the Problems list. When it shows no red items the project loads.

## Try it
12. **▶ Play from here…**, pick Kitchen, tick the scented note, **Play**. The game opens in the Kitchen with the note already in your pocket.

## What is automatically tested
`tests/run_kitchen_rebuild.gd` performs steps 3–11 through the same operations the UI calls, then replays the winning playthrough of the sample and checks the score, the awards and endings in order, and the rooms visited are identical. It pastes the rules in as JSON rather than clicking the rule editor, so the rule editor's output is covered by `tests/run_ui_tests.gd` only as far as "every form and rule list builds".

**Not yet proven:** a person doing this by hand in a real editor session. That is the acceptance check this phase asks you to run.
