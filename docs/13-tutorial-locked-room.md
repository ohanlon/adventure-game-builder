# Tutorial: The Locked Study (a one-room mystery, built from rectangles)

You will build a complete little game: you wake in a locked room, find a key hidden under a bar of soap, and use it to open the door. When the door opens the narrator says **Open**.

Everything is drawn with plain coloured rectangles, so you need no art. Time: about 45 minutes the first time.

![The finished game at the start](img/lr_play_start.png)

**The finished project is in `samples/locked_room/`.** Open it in the Adventure tab at any point to compare with yours.

## What you will learn

| Idea | Where it appears |
|---|---|
| A **room** with a floor and a **hole** in it (the table) | Part 2 |
| **Hotspots**: invisible areas the player can look at, take or use | Part 3 |
| **Items** and **variables** (a yes/no flag) | Part 4 |
| **Props**: the coloured rectangles you actually see, drawn with the Prop tool | Part 5 |
| **Rules**: WHEN something happens, IF a condition holds, THEN things happen | Part 6 |
| **Check**, **Play** and **Deep check** | Part 7 |

## The one idea to hold on to

The picture and the clickable area are **separate things**.

- A **prop** is what the player *sees* (a rectangle). Props cannot be clicked.
- A **hotspot** is what the player *clicks* (an invisible area). Hotspots have names, answers and rules.

So every object in this game has two parts: a prop drawn on the room, and a hotspot laid over it. Soap = soap prop + Soap hotspot.

## The plan

The screen is 320 × 200. The top 24 pixels are the verb bar. All numbers below are in those pixels, with (0,0) at the top left.

| Thing | Prop (what you see) | Hotspot (what you click) |
|---|---|---|
| Left window | square 32×32 at (70, 70) | Left window |
| Right window | square 32×32 at (250, 70) | Right window |
| Door | rectangle 40×80 at (160, 118) | Door |
| Table | top 100×10 at (160, 150), two legs 8×30 | Table (top and legs) |
| Soap | rectangle 20×8 on the table at (150, 140) | Soap |
| Key | rectangle 14×4 under the soap, hidden at first | Key (off at first) |

The numbers in a prop are its **bottom-centre**. So the door "at (160, 118)" has its feet on the floor line y=118 and is drawn upward.

---

## Part 0. Set up

1. Copy `addons/quipquest/` into a Godot 4 project (or use this repository, which already has it).
2. **Project → Project Settings → Plugins →** enable **QuipQuest**. An **Adventure** tab appears next to 2D / 3D / Script.

## Part 1. New game

3. In the Adventure tab press **New game…**, type `The Locked Study` and press OK.
   The editor makes a player called *Hero* and a room called *First room*, and opens the room. Your game will be saved in `res://games/the_locked_study/` when you press **Save**.
4. Press **Save** now, and again every few steps. **Undo** (Ctrl+Z) takes back any step.

## Part 2. The room

5. In the left tree, **Rooms → First room** is selected. In the right panel set **Name** to `Study`.
6. Click the swatch next to **Placeholder colour** and pick a dark blue-grey, for example `#4a4a5e`. This is the wall colour.
7. **Make the table a hole in the floor.** The room already has a floor (the blue strip). Characters must not walk through the table, so cut a hole:
   1. Choose the **Hole** tool above the picture.
   2. Click four corners: (110, 148), (210, 148), (210, 182), (110, 182). Press **Enter** (or click the first corner again) to close it.
   3. The hole shows in red. Characters now walk around it.
   > The pointer position shows as `x,y` at the right of the tool bar. Being 2–3 pixels off does not matter. Use **+** next to *zoom* if the shapes are small.
8. **Where the player starts.** Choose **Marker**, click (50, 165). In the right panel name it `Start` and set **Facing** to `e` (east). Click an empty part of the picture, then set **Arrive at** to `start`.

## Part 3. Hotspots

For each row of this table: choose the **Hotspot** tool, click the four corners, press Enter. Then fill in the right panel.

| Name | Corners | Walk-to point | Look says | Use says |
|---|---|---|---|---|
| Left window | (54,54) (86,54) (86,86) (54,86) | (70,125) | The window is painted shut. | It will not budge. |
| Right window | (234,54) (266,54) (266,86) (234,86) | (250,125) | The window is painted shut. | It will not budge. |
| Door | (140,38) (180,38) (180,118) (140,118) | (160,125) | A heavy door. It is locked. | Locked. You need a key. |
| Table | (110,140) (210,140) (210,182) (110,182) | (160,188) | A sturdy wooden table. | You cannot carry a table. |
| Soap | (140,132) (160,132) (160,140) (140,140) | (160,188) | A bar of soap. It sits oddly, as if something is under it. | *(none)* |
| Key | (143,136) (157,136) (157,140) (143,140) | (160,188) | A small brass key. | *(none)* |

How to fill in the right panel for one hotspot:

9. **Name**: type the name from the table.
10. **Walk-to point**: press **Set on picture**, then click the point on the floor. This is where the player stands to do things with it.
11. **Look says**: type the text.
12. **Use says**: open the **Add a response…** menu at the bottom of the panel and choose **+ response to Use**, then replace the `…` with the text. Skip this for Soap and Key.

> Draw **Soap after Table**, and **Key last**. When two hotspots overlap, the one drawn later wins the click. That is how clicking the soap gives you the soap, not the table.

13. Select the **Key** hotspot and **untick Enabled at start**. The key cannot be found until the soap is moved.

Check yourself: the hotspots look like this once Part 5 is done (the yellow outlines are hotspots, the coloured rectangles are props).

![The room in the editor, with hotspots drawn](img/lr_editor_room.png)

## Part 4. The key item, a flag, and the ending

14. **Items → + New item…**, type `Key`. In **Look says** replace the text with `A small brass key.`
15. **Variables**: type `door open`, leave the type as `bool`, press **Add**. This yes/no flag starts as *no*.
16. **Endings & deaths**: type `Free!`, set the kind to `win`, press **Add**. Set its text to `The door swings wide. You step out of the locked study.` and **untick Offer instant retry**.

Press **Save**.

## Part 5. The pictures (props)

Props are the coloured rectangles the player sees. You draw each one with the **Prop** tool.

For each row of the table:

- Choose the **Prop** tool above the picture.
- **Drag** from the rectangle's top-left corner to its bottom-right corner, then let go.
- Type the name in the box that appears and press OK. The new prop is selected.
- In the right panel set the **colour** (click the swatch, type the hex code) and the **label** (the text printed on the rectangle; clear it where the table says *none*).

| Name | Drag from → to | Colour | Label |
|---|---|---|---|
| Left window | (54,38) → (86,70) | `#9ad0f0` | window |
| Right window | (234,38) → (266,70) | `#9ad0f0` | window |
| Door | (140,38) → (180,118) | `#6b3f1d` | door |
| Left leg | (114,150) → (122,180) | `#7a5229` | *none* |
| Right leg | (198,150) → (206,180) | `#7a5229` | *none* |
| Table | (110,140) → (210,150) | `#a0713b` | *none* |
| Soap | (140,132) → (160,140) | `#f4f0d0` | soap |
| Key | (143,136) → (157,140) | `#ffd700` | key |

Hints:
- Use **+** next to *zoom* for the small shapes (soap, key, legs). You can also type the position and size in the right panel afterwards.
- The soap and key sit exactly on top of their hotspots. To select a **prop** that has a hotspot over it, click the same spot again: each click steps down through what lies there (hotspot, then prop). Drag a selected prop to move it.
- A prop's position is its **bottom-centre**, shown as *x, y* in the panel.

Two more things to set:

**17.** Select the **Key** prop and **untick Visible at start**. It now shows faded in the editor but is hidden in the game until a rule shows it.

**18.** Select the **Door** prop and press **+ Add a look…**, name it `Open`. In its row set the colour to `#101010` and the label to `open`. A prop can have several *looks*; a rule will switch the door from `default` (closed) to `open`.

> How the picture is stored: each look is a coloured placeholder rectangle with a size, a colour and a label. When you have real art you give that look a file (Art & sound page) and the rectangle is replaced; nothing else changes.

Press **Save**.

## Part 6. The rules

Select **Study** in the tree. The **Rules** list sits under the picture. Press **+ New rule** to add one, click its header to open it, and fill in WHEN / IF / THEN. There are four rules.

Pick actions with **+ Add action ▾**, which has groups (Talk, Items, Room things, Variables, Ending…).

### Rule 1: the opening line
- **WHEN**: *you enter the room the first time*
- **THEN**: **Talk → Narrator says**: `You wake in a small study. The door is locked and the windows are painted shut.`

### Rule 2: move the soap
- **WHEN**: *you do something*. **Verb**: Take. **Thing**: Hotspot: Soap.
- **THEN**, in this order:
  1. **Room things → Disable hotspot** → Soap
  2. **Room things → Show / hide** → Prop: soap, **visible unticked**
  3. **Room things → Show / hide** → Prop: key, **visible ticked**
  4. **Room things → Enable hotspot** → Key
  5. **Talk → Narrator says**: `You slide the soap aside. A key was hiding under it!`

### Rule 3: take the key
- **WHEN**: *you do something*. **Verb**: Take. **Thing**: Hotspot: Key.
- **THEN**:
  1. **Items → Give item** → Key
  2. **Room things → Disable hotspot** → Key
  3. **Room things → Show / hide** → Prop: key, **visible unticked**
  4. **Talk → Narrator says**: `You take the key.`

### Rule 4: open the door
- **WHEN**: *you do something*. **Verb**: Use. **Thing**: Hotspot: Door. **…with item**: Key.
- **IF**: press **+ condition**, choose *variable is*: `door open` `==` false (unticked).
- **THEN**:
  1. **Variables → Set variable** → `door open` = true (ticked)
  2. **Room things → Change prop state** → Prop: door, state `open` (the look you added in Part 5)
  3. **Talk → Narrator says**: `Open`
  4. **Ending → End the game** → Free!

**Why does using the door with no key still work?** The Door hotspot has a *Use says* answer ("Locked. You need a key."). When no rule matches, the game falls back to that answer. Rule 4 only matches when the player holds the key, and the more specific rule wins.

Press **Save**.

## Part 7. Check and play

19. Press **Check**. The Problems list at the bottom should show no red errors, only an information line that some assets still use placeholders. That is expected and fine.
20. Press **▶ Play**. Do this exactly:
    1. Read the opening text.
    2. Click **Use** in the bar, then click the **Door**. The narrator says "Locked. You need a key."
    3. Click **Take**, then click the **Soap**. The soap vanishes and a gold rectangle appears where it was.
    4. Still on **Take**, click the **Key**. Open **Items**: the key is there.
    5. Click the key in the Items panel, then click the **Door**. The door turns black and the narrator says **Open**. The game ends on "Free!".

Controls: click to act, **right-click** cycles the verb, **F1** shows hotspot outlines, **Esc** quits.

21. Press **Deep check**. The checker plays your game by search. It should report that the game can be won, with a replayable recipe of three moves (take soap, take key, use door with key), and that there is no soft-lock. Both answers should say **PROVEN**.

---

## How it fits together

- **Props** are decoration with states. A rule changes them (`Show / hide`, `Change prop state`).
- **Hotspots** are the interactive layer. A rule can turn them on and off (`Enable / Disable hotspot`).
- **Items** go in the player's pocket with `Give item` and are used on things through the *…with item* box of a rule.
- **Variables** remember facts across rules. Here, `door open` is only read by rule 4's IF.
- **Rules are data.** Nothing here is code. The same project folder plays unchanged in the Godot, Unity and Unreal players.

## Try these changes

- Add a second item the player must find first, such as a candle, and make the door need both.
- Give the table a *Take* response of its own: "It is bolted to the floor."
- Swap a rectangle for real art: put `soap.png` in `games/the_locked_study/assets/` and add `"file": "soap.png"` to the `soap` entry.
- Turn on **Game settings → Let players type commands**, and play by typing `take soap`, `take key`, `use key on door`.

## Known gaps

- **Real art.** The Prop tool makes coloured rectangles. To use a picture instead, give that look a file on the *Art & sound* page (a file name inside the game's `assets/` folder).
- **Verbs.** A new game comes with Walk, Look, Use, Talk, Take and Items. This game does not use Talk.
- **Score shows "0 of 0".** The verb bar always shows a score; this game has none.

## What was actually tested

- `tools/build_locked_room.gd` rebuilds `samples/locked_room/` from an empty project using the same editor operations that Parts 1 to 5 use (including the Prop tool's `add_prop`). Only the Part 6 rules are pasted in as JSON, which is what the rule editor writes. It is how the sample was made, so the sample and this tutorial match.
- `tests/run_locked_room.gd` plays the result with real pointer clicks and checks each step above (14 checks), then runs the deep checker (win PROVEN, no soft-lock PROVEN).
- `tests/run_ui_tests.gd` drives the Prop tool with synthetic mouse events: drag out a rectangle, select, move, undo, add a look, resize, delete, and stepping down through overlapping hotspot and prop.
- **Not tested:** a person following the steps with the mouse in a live Godot editor. Button names were taken from the editor source and screenshots. If a step does not match your screen, that is a bug in this page: please report it.
