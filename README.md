# DarkDelve C65

A real-time, first-person dungeon crawler for the Commodore 65, in 4510 assembly.

> Far below the ruined keep of Varghul, the Heartstone burns in the Deep Forge.
> Lead four heroes down through twelve levels of darkness and claim it.

It has 12 levels, 19 kinds of monster and a dragon, rune magic, chests, levers and gates, an
auto-map and saved games. Win it, and it makes new random dungeons. It is the Commodore 65
version of DarkDelve X16, which came from DarkDelve 64, a Commodore 64 cartridge game. The code
was written by Claude, an AI, working with the game's designer.

The original motivation was to make a C64 Dungeon Master like game I tried to keep
it within 1 disk or 1 cartridge so that's the original limits.  Then I decided to 
have Claude port it to X16 so to make things go quicker I used a bunch of AI
services to make sprites and had to edit them some 
to get what I was wanting to see.  I stumbled on the Raycaster demo and had 
Claude change out the character based rendering walls to graphics.  This is the port from
the X16 Commander version to the Commodore 65.  It has been
an interesting venture into my AI learning experience.

## Playing

The finished game is `game\darkdelve65.d81`, a disk image that starts by itself; nothing needs
to be built. **It needs the C65's RAM expansion, 512K or more** (from $80000). A C65 with only its own 128K shows a
message instead.

**In [SixtyFive](https://xenobiotical.itch.io/sixtyfive)**, the C65 emulator by Carlo Pastore (CPRetrosoft): switch on the RAM expansion in the menu
Machine > Memory, 512K or more, and start the disk:

```powershell
.\SixtyFive.exe --autorun "C:\DarkDelve\game\darkdelve65.d81"
```

SixtyFive writes your saved game into the disk image when the disk is taken out or its window is closed.

**In xc65**, from [Xemu](https://github.com/lgblgblgb/xemu), set up with a C65 ROM:

```powershell
.\xc65.exe -besure -8 "C:\DarkDelve\game\darkdelve65.d81" -autoload
```

**On a real C65** the game has not been tried yet, so please say how it goes. At a real drive's speed,
loading takes about 4 minutes.

Your saved game is on the disk image too, and so is the note that the random dungeons are open. There is
one saved game. Do not write other files to this disk, and keep a copy of the original.

### Controls

| Key | Action |
| --- | --- |
| `W` / `S`, cursor up/down | step forward / back |
| `A` / `D` | step left / right |
| `Q` / `E`, cursor left/right | turn left / right |
| `SPACE` | open or close a door, pull a lever, drink, pray at a shrine, read |
| `1`-`4` | a hero attacks the square ahead (3 and 4 need a sling, bow or wand, or the hero in front of them to be dead) |
| `F1` `F3` `F5` `F7` | choose the caster (hero 1-4) |
| `Z X C V B N` | runes: Ember, Tide, Stone, Gale, Dawn, Mend |
| `RETURN` / `DEL` | cast the spell / clear the runes |
| `G` | pick up an item; open a chest you stand on |
| `I` | inventory: `W/S` select, `U` use, `E` equip, `D` drop, `T` take, `I` leave |
| `R` | rest (any key wakes) |
| `K` / `L` | save / load |
| `P` | gliding on or off |
| `H` | help and the list of spells |

Steps and turns glide from square to square. `P` turns that off and on again; it is on whenever the
game starts. Walk into stairs to use them.

Watch your step: some plates in the floor set off arrows or poison gas, and a few traps
cannot be seen. Poisoned heroes have green HP, which does not heal by itself: use a red
vial, a healing spell or a shrine.

A joystick in port 2 steps and turns; fire opens and uses.

### Spells

| Spell | Runes | Mana | Effect |
| --- | --- | --- | --- |
| Firebolt | Z V | 6 | fire damage to the first monster in line |
| Firestorm | Z V C | 15 | heavy fire damage |
| Frost Shard | X V | 5 | cold damage, slows the target |
| Glow | B | 4 | full magical light |
| Mend | N | 5 | heals the most wounded hero |
| Great Mend | N B | 12 | heals the whole party |
| Stoneward | C N | 8 | halves damage taken for 60 seconds |
| Nourish | N X | 10 | +60 food for the party |

## Building

On Windows, with Python 3 and numpy (`pip install numpy`),
[64tass](https://sourceforge.net/projects/tass64/) and one of the two emulators:

```powershell
.\build.ps1 -Run -Tass C:\path\64tass.exe -Emulator C:\path\SixtyFive.exe
```

The last two can be left out if `64tass.exe` and `SixtyFive.exe` are in the `PATH`; `-Emulator C:\path\xc65.exe`
works too. The build makes
`build\darkdelve65.d81`, a new disk every time, without the old one's saved game; `game` stays as
it is. If PowerShell will not run the script, use
`powershell -ExecutionPolicy Bypass -File .\build.ps1`.

How to edit levels is in `src\MAPS.md`, the monsters' stats and sounds in
`monsters\README.md`, pictures below.

To try a level without playing up to it:

```powershell
.\build.ps1 -Level 12 -Run
```

A new game then starts beside that level's stairs up, with a party about as strong as one that
walked there. It is on a disk of its own, `build\darkdelve65_level.d81`.

## Random dungeons

Once the Heartstone has been taken, the title page offers `R: RANDOM DUNGEON`:
as many levels as the built-in dungeon has, new every time, with the Heartstone
on the last one. The game makes them itself (`src\random.asm`) from a 16-bit
number that is kept in the save. That they are
open is noted on the disk, so a new disk closes them again; a `build.ps1 -Level n` build always offers them. They start on level 1 with a new
party.

- Monsters come from the files in `monsters\`, sorted by `xp`: each level picks
  from 5 types, stronger ones further down. New monsters join in by themselves.
- Each level has food, water, a torch, a red vial, one more item and a chest
  (`RD_GEAR` in `tools\build_data.py` has what it may hold), 9 to 12 monsters (2
  more guard the Heartstone), up to 8 doors, perhaps a fountain, a shrine and
  false walls. There are no locked doors, gates, levers, pits, traps or teleporters.
- After a change to the generator, the monsters' order or xp, `RD_GEAR` or the
  number of levels, a dungeon comes out differently: raise `RD_VER` in
  `src\random.asm`, and saves of older random dungeons are refused.

## How it works

`src\c65.inc` has the memory map. The game code (`game.asm`, `ui.asm`, `level.asm`,
`random.asm`) is nearly the X16's. It writes text into a character screen and sounds into
copies of the SID registers, in ordinary RAM; `c65.asm` shows and plays them.

- **Picture**: 320x200 in six bitplanes. Colours 0-15 are the view's, 16-31 the text's,
  32-63 the monsters' and items'. The border can only have colours 0-15.
- **3D view** (`cast.asm`): the X16's picture, in strips 8 pixels wide. The party always stands
  in the middle of a square, so plain walls can only make 238 different strips; those are
  made by the build and only copied (`strips` in `tools\build65.py`). So are all walls and doors one
  step ahead (`faces`), and pits, plates and teleporters. The few other strips, such as
  a door further away or beside the party, are ray cast. The view is drawn in the RAM
  expansion and copied to the screen by DMA, so it appears all at once.
- **Gliding** (`glide.asm`): after a step or a turn, two pictures from places on the way come before
  the new view, with walls, open doors, pits, monsters and items in their places. There are only 6
  such places (a step back is a step forward in reverse), so their rays, floors and where things
  stand are worked out by the build (`tools\glide65.py`). They are coarser than the still view:
  rays 2 pixels wide, lines in twos, pits and teleporters in plain colours, light 3 squares at most.
- **Monsters and items** (`things.asm`): drawn with masks into the same hidden picture, at
  multiples of 8 pixels.
- **Speed**: mostly 40 to 150 ms for a new view in the emulator, at 3.5 MHz; up to about 270 ms with
  doors or levers close beside the party. A picture
  on the way takes about 50 to 100 ms, a whole step or turn 250 to 330 ms (240 ms without gliding).
- **Copying to the screen** (`copy_view` in `c65.asm`) starts below the picture and must stay ahead of the
  screen's beam, so its 192 DMA jobs are made by the build. `settle` works round a timing error of xc65.
- **Disk** (`f011.asm`): the game drives the floppy controller itself. After loading, the
  disk is only needed for saving, loading and the note that random dungeons are open. xc65 lets
  mistakes with the controller pass; SixtyFive does not, so try disk changes there.
- **Music and sounds**: the C64 cartridge version's, the same on both SIDs. There are no recorded sounds. `MUS_VOL` in
  `music.asm` is the music's volume.

On an NTSC machine every sixth frame is left out of the game's clock, so it runs at 50 ticks
a second everywhere.

The view uses the raycasting method from JeffreyH's X16 raycaster demo, posted on
the [Commander X16 forum](https://cx16forum.com/forum/viewtopic.php?p=8443); the code and the
textures are DarkDelve's own.

| | |
| --- | --- |
| `tools\build65.py` | walls, art, tables, colours and music for the C65 |
| `tools\glide65.py` | the tables for gliding |
| `tools\build_splash65.py` | the splash picture, from `splash.jpg` |
| `tools\make_d81.py` | the disk |

## Walls and floors

Their pictures are 64x64 PNG files in `art\walls`. Paint over one in any program
and build. The view has only 16 colours, so expect
them to look coarser in the game.

| How it is painted | What the game shows |
| --- | --- |
| Greys | stone, in the level's wall colour |
| Greens (as in `stairs_down.png`) | stone in the level's floor colour |
| Other colours | the nearest of 6: 2 browns, steel, gold, red, light blue; greyish ones can also become stone |
| Pure black | black |
| Transparent | what is behind: `wall.png`, or `floor.png` for the plate and teleporter. In `open_door.png`: the opening, which you see through |

So a change to `wall.png` also shows round the fountain, the levers and so on.
`floor.png` and `ceiling.png` only have shades: colours count as greys. Those two,
`plate.png` and `teleporter.png` are seen from above, the far side at the top.

`open_door.png` is an opened door and a raised gate alike. It is drawn over what
is behind it, leaving out the transparent part.

The fountain, shrine and teleporter move: while one is in view, the game changes
between `fountain.png` and `fountain2.png` and so on every half second
(`ANIM_TIME` in `src\main.asm`). Without its second file a picture stands still.

The pit is drawn by `tools\castlib.py`, and while gliding by `tools\glide65.py`, where teleporters and pits
have plain colours.

`tools\draw_walls.py` drew the originals. It makes only the missing files, or
the ones you name (`draw_walls.py door gate`), which **writes over** what you
painted there. The colours are in `tools\walls.py`.
`art\walls\DarkDelve X16 walls.txt` has them as a paint.net palette; run
`tools\walls.py` to make it again after changing them.

## Monsters and items

Their pictures are PNG files with a transparent background, one for each
monster (`art\monsters`, 192x64) and item (`art\items`, 128x32). To change one,
paint over it in any program and build.

| | Boxes, left to right | Width of each |
| --- | --- | --- |
| Monster | 1 square away, attacking, 2 away, 3 away | 64, 64, 32, 32 |
| Item | on your own square, 1 away, 2 away, 3 away | 64, 32, 16, 16 |

Each picture stands on the last line, in the middle of its box. Use any
colours: `tools\build65.py` picks the 32 of the C65's 4096 that suit all the pictures best,
and darkens the ones further away.
`gen\art65_preview.png` shows the monsters as the game does.

The originals are little sculptures, made of shaded balls, tubes and flat
pieces in `tools\figures.py`. `tools\draw_art.py` turns those into the PNG
files: only the missing ones, or the ones you name (`draw_art.py RAT SWORD`),
which **writes over** what you painted there.

A new monster (`monsters\NN_name.txt`) without a PNG file gets the C64 picture
from its text file. The pictures of the others in `monsters\*.txt` have no
effect here. **There is little room left**: the pictures
fill all but about 2K of their 136K of the RAM expansion, so a new one mostly means making others smaller. The build
stops if they do not fit.

**The boss** is a monster whose PNG file is 384x96: four boxes of 96x96, standing
and three pictures of its attack. The build makes the smaller ones for 2 and 3
squares away. `src\boss.asm` places it. There can be one boss, on one level, and it is never in the
random dungeons. `'boss_drops'` in its level (`tools\build_data.py`) is what it
leaves behind when it dies.

`src\things.asm` draws them. It shows the nearest monster and items ahead, to
the left and to the right, up to 3 squares away, and leaves out the columns
where a wall is nearer. A monster that is hit flashes white.

A chest keeps its full size, with up to three of the items on its square in a
heap in front of it (`heap_dx`, `heap_dy`). Without a chest, two are shown.

## Testing

```powershell
.\build.ps1 -Test -Tass C:\path\64tass.exe
$env:TASS64 = 'C:\path\64tass.exe'
.\tools\test.ps1 -Emulator C:\path\xc65.exe -Keys 'SPACE wait:50 SPACE wait:50 SPACE wait:60 W W snap go:2,20,2,E snap'
```

plays keys in xc65 (not SixtyFive) and saves screenshots in `build\test`. The three SPACEs
leave the splash picture, the credits and the title page. `go:LEVEL,X,Y,N|E|S|W` jumps
to a square, `die` and `win` show the endings. `tools\sheet.py FOLDER` puts the pictures on
one sheet. Test builds show how long the last view took, in milliseconds (hexadecimal), at the right of
the status lines: squares, walls, auto-map, monsters and items, all; each counted from the start.

`hold:1` or `hold:2` stops at that picture of every move from then on, for a look at it (`hold:0`: as
always); `tools\glidepics.sh NAME` takes some of these.

`tools\bench.sh NAME` takes pictures of 24 typical views (first `tools/asm.sh 12 lev12`), and
`tools\cmpview.py OLD NEW` compares two such runs pixel by pixel: run both after changing `cast.asm`.

The shell scripts run in Git Bash; `TASS64`, `XC65` and `PYTHON` can say where those programs are.

## Licence

Copyright (c) 2026 Shane Bumpurs. The [MIT License](LICENSE) covers this project,
**except** the music and the public domain parts:

| Part | Terms |
| --- | --- |
| Code, tools, levels and pictures | MIT |
| Music (`music`, and the arrangements in the built game) | [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/); the funeral march is public domain |
| Font, and the two pictures the skull key was made from | public domain / CC0 |

## Credits

Raycasting method: JeffreyH's
[raycaster demo for the X16](https://cx16forum.com/forum/viewtopic.php?p=8443) (2021).

Music: title music *Opening 03* and victory music *Opening 02* from
**Fantasy Musica** by [Beau Buckley](https://opengameart.org/users/fantasy-musica),
[CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/), arranged from the MIDI
files for the SID; the arrangements are under the same licence. Funeral
march by Chopin (public domain).

Font: [Intrepid Monochrome 8-bit Font](https://opengameart.org/content/intrepid-monochrome-8-bit-font)
from OpenGameArt ([CC0](https://creativecommons.org/publicdomain/zero/1.0/)).

Pictures: nearly all were made with AI tools, then most were edited by hand.

- [Sprite AI](https://www.sprite-ai.art/): rat, spider, imp, golem, bat, beetle, zombie,
  fungoid, serpent, gargoyle, demon, troll, shade, the dragon
  and the dragon key.
- Google's generative AI (Nano Banana in Gemini): slime, skeleton, wraith, ice goblin, ice lice and ice
  mosquito; the walls, floor, ceiling, doors, gate, stairs, switches, fountain,
  shrine and teleporter; and the splash picture.
- Skull key: put together by the game's designer from two pictures on rawpixel.com, a
  [skull](https://www.rawpixel.com/image/2301019) drawn by D.K. Winter (public
  domain) and a [key](https://www.rawpixel.com/image/7739759) from the Cooper Hewitt museum (CC0).
- Claude: the wall inscription and most of the items.
