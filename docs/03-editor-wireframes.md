# 03 – Editor wireframes (text sketches)

Principles: the author never sees an id, a file name or JSON. Everything is picked from a list or drawn.
Every panel change is one undoable command. The word "rule" is shown as **"When ... Then ..."**.

## W1. Overall layout (main-screen tab "Adventure")

```
+--------------------------------------------------------------------------------------------------+
| 2D | 3D | Script | Adventure |                                   [Play] [Play from here v] [Check] |
+---------------+--------------------------------------------------------+-------------------------+
| PROJECT       |  ROOM: Front Hall            [ Hotspots|Exits|Walk|Behind|Regions|Props|Marks ]    | INSPECTOR               |
|  Rooms        |  +--------------------------------------------------+  | (context form for the  |
|   > Front Hall|  |                                                  |  |  selected thing; W3)   |
|     Library   |  |   room art (or placeholder) at 3x zoom           |  |                         |
|     Kitchen   |  |      [hotspot polygon]   [exit] [walk area]      |  |                         |
|  Characters   |  |                                                  |  |                         |
|  Items        |  +--------------------------------------------------+  |                         |
|  Dialogues    |  tools: [Select][Polygon][Rect][Point][Delete]  Zoom - 3x +  Grid [ ] Snap always |
|  Variables    +--------------------------------------------------------+-------------------------+
|  Score        |  WHEN / THEN  (rules for this room)  [ + New rule ]  Sort: most specific first      |
|  Endings      |  - WHEN you [Look] at [the brass lamp]                          -> 2 actions       |
|  Text         |  - WHEN you [Use] [the sausage] on [the guard dog] IF [dog hungry] -> 5 actions     |
|  Assets       |                                                                                    |
+---------------+--------------------------------------------------------------------------------+
| Problems (3)  | Undo history | Output                                                              |
+---------------+--------------------------------------------------------------------------------+
```
Left tree is a dock; Inspector is a dock; bottom area is a dock. All three are rearrangeable Godot docks.

## W2. Room canvas tools

```
 Tool palette (vertical, left of canvas)       Canvas feedback
   [Select]   move/resize/vertices             - hotspots: translucent yellow, name label
   [Hotspot]  click points, double-click end   - exits: green with arrow to destination room name
   [Exit]     "                                - walkable: blue fill; holes: striped
   [Walkable] "   (+ [Hole] to cut)            - walk-behinds: magenta; baseline = draggable horizontal line
   [Behind]   "   then drag the baseline       - regions: orange outline
   [Region]                                    - markers: pin icons, arrow shows facing
   [Marker]   click                            - scaling: two draggable horizontal guides showing % labels
   [Prop]     pick art, click                  - "walk to" point: small green foot icon on each hotspot
   [Scaling]  drag guides                      Right-click on empty = "Test walk here": a ghost
                                                  character walks the real pathfinder path and shows it.
 Status line: x,y in native pixels - cursor hover shows what's under it.
```
Walk-behind preview toggle: "Show character at cursor depth" renders the placeholder character at the
pointer so the author sees what is hidden.

## W3. Inspector forms

```
HOTSPOT                                     EXIT
 Name        [ Brass lamp          ]         Name        [ Cellar door       ]
 Enabled     [x]  at start                   Leads to    [ Cellar        v ]  arrives at [ stairs_bottom v ] (pick marker)
 Walk to     (x) set on canvas  [Clear]      Transition  [ Fade v ]
 Reach       ( ) walk there  ( ) from afar   Locked when [ + condition ]   Locked message [ "It's bolted." ]
 Look says   [ "A lamp. It disagrees." ]     Enabled     [x]
 Other verb responses  [ + Add ]
   Take      [ "Too hot." ]
 Fallbacks    [Use fallback list...]
 [Make a When/Then for this] [Delete]
```
Text fields write the string table; no key is visible. A small globe icon opens translations.

## W4. When / Then rule editor

```
 WHEN  [ you do v ] [ Use v ] [ the sausage  (item) v ] on [ the guard dog (hotspot) v ]
       (other starting events: you enter the room / enter first time / leave / walk into a region /
        a timer ends / a conversation ends / the game starts)
 ONLY IF  [ the dog is hungry (is true)  v ] [+ AND] [+ OR] [+ NOT]
          conditions: have item / are in room / visited room / variable is... / chose option /
                      score awarded / character is in room / rule has run
 THEN  (drag to reorder)
   1  [ Dolly says v ]   "Here, boy."
   2  [ Walk v ] [ the dog ] to [ marker: bowl ]  [x] wait until arrives
   3  [ Remove item v ] [ sausage ]
   4  [ Award points v ] [ Dog distracted (+5) ]
   5  [ Set variable v ] [ dog_hungry ] to [ false ]
   [ + Add action v ]   grouped menu: Talk | Move | Items | Score | Variables | Room | Sound | Flow (If/else) | Ending | Advanced > Custom...
 [x] Only the first time   [ ] Also run the next matching rule        Notes [................]
 Specificity badge: "matches: verb+target+item (most specific)"        [Test this rule] [Delete]
```
Pickers filter to what is valid (e.g. only items in `Remove item`). `If/else` nests with indentation. "Test this rule" opens
Play-from-here at this room with an inventory sufficient to satisfy the condition (derived from `has` atoms).

## W5. Dialogue editor

```
 +- node list ----------+  +- Node: "Lady B. gossips" -------------------------------------------+
 | > start              |  | She says:  1 [Lady B.] "Darling, you look positively furtive."       |
 |   gossip             |  |            [+ add line / action]                                     |
 |   trousers           |  | Options                                                              |
 |   key_trade          |  |  1 "Where are his lordship's trousers?"  IF [not asked before] [once] |
 |  [ + node ]          |  |       Then: [Say Dolly...]  -> go to [ trousers v ]                  |
 |                      |  |  2 "Nice weather."                                    -> [ end ]     |
 +----------------------+  | [ Graph view ]                                                       |
                           +----------------------------------------------------------------------+
 Graph view: nodes as boxes, option arrows labelled with a shortened text; unreachable nodes in grey;
 options not yet "chosen" flagged by the play-through overlay.
```

## W6. Puzzle dependency graph

```
 Filters [Items x] [Flags x] [Rooms x] [Awards x]          [Re-generate]  click a node = jump to its rule
   (Duster) ---> [dust portrait] ---> (Note) --+
                                               +--> [read note, learn about trousers] --> (var: knows_dog)
   (Brandy) ---> [give cook brandy] --> (Sausage)--+--> [feed dog] ---> (Trousers) ---> [return] --> WIN
 Red outline = NOT-FOUND/unreachable;  grey = unused;  dashed = unknown (custom action involved).
```

## W7. Checker panel

```
 Check results - ran 14:02 - scope: whole game - state cap 200,000 (reached: no)
  Header: "Incomplete where: 1 custom action, 2 timers (modelled as 'may fire any time'), walking not modelled."
  [x] Errors (2)   [x] Warnings (4)   [ ] Info
  ERROR  PROVEN   Unwinnable: if you give the brandy to the dog the cook never leaves the kitchen.   [Show path]
  ERROR  PROVEN   Broken reference: rule 'feed_dog' uses item that was deleted.                      [Go to rule]
  WARN   PROVEN   Item never used: Wax pear.                                                          [Go to item]
  WARN   NOT-FOUND-WITHIN-BOUND  Score cannot reach maximum (reachable 45 of 50).   Reason: award 'library_bonus' unreachable [...]
  INFO   Placeholder art in use: 6 images, 3 sounds.
 [Show path] replays the shortest interaction sequence in the Play pane.
```

## W8. Play from here

```
 Play from here
   Room        [ Kitchen v ]    Arrive at [ door v ]
   Inventory   [x] Brandy   [ ] Sausage   [x] Duster ...      [Apply "what I'd have by now"]
   Variables   dog_hungry [x]   cook_drunk [ ]   ...
   Score       (auto from awards)   Awards already earned [ ... ]
   [ Save as scenario... ]  [ Play ]
```
"What I'd have by now" fills the form from the checker's shortest path to that room.

## W9. Assets and placeholders

```
 Assets                                     [ Import files... ]  [ Make placeholders for all missing ]
  Kind v | Name            | Used by         | File                     | Status
  image  | Hall background | Front Hall      | (none)                   | PLACEHOLDER  [ #8aa6c1  "Hall" ]  [ Choose file... ]
  sprite | Dolly walk_e    | Dolly           | assets/dolly_walk_e.png  | OK 8 frames 24x40   [ Frames... ]
  audio  | Door creak      | Hall door       | (none)                   | PLACEHOLDER 0.5 s silence + caption
```
Importing copies into `assets/`, never edits the original, and keeps the asset id when a file is replaced.

## W10. Player screen (runtime)

```
 +-----------------------------------------------------------+
 | [Walk][Look][Use][Talk][Take][Inv]            Score: 25 of 50 |   <- icon bar (top; position is data)
 +-----------------------------------------------------------+
 |                                                           |
 |                 room 320x200 (3x integer)                 |
 |                       "Hmm."                              |
 |                        Dolly                              |
 +-----------------------------------------------------------+
  status line: "Use brass key on cellar door"      cursor = current verb icon (an item icon if selected)
 Inventory panel (Inv): 4-column grid of item icons; click = select; look at it via verb Look.
 Death screen: full-screen art, title, one line, buttons [Try again] [Restore] [Quit]
```
