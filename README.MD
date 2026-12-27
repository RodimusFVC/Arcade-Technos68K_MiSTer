<p align="center">
  <img src="Useful Information/Agress.png" width="260">
  <img src="Useful Information/BlockOut.png" width="260">
  <img src="Useful Information/DoubleDragon3.png" width="260">
  <img src="Useful Information/ShadowForce.png" width="260">
  <img src="Useful Information/TheCombatTribes.png" width="260">
  <img src="Useful Information/WWFSuperstars.png" width="260">
  <img src="Useful Information/WWFWrestleFest.png" width="260">
</p>

<h1 align="center">Technos68K FPGA Core</h1>

<p align="center">
  Arcade hardware implementation for MiSTer FPGA
</p>

---

## Overview

FPGA implementation of **WWF Superstars (1989)** and six more Technos 68000 games: Block Out, Double Dragon 3, The Combatribes, WWF WrestleFest, Agress and Shadow Force. One core runs them all; the `.mra` you launch selects the game and its board.

This core targets MiSTer FPGA and aims for accurate gameplay behavior, video timing, and sound reproduction.

---

## Core Information

| Field        | Value |
|--------------|--------|
| Core Name    | Technos68K |
| Developer    | Technos Japan (Agress: Palco) |
| Players      | 1–4 simultaneous |

## Games

7 games, plus 27 other versions in `_alternatives`:

| Game | Year | Genre | MAME set | Other versions (`_alternatives`) |
|------|------|-------|----------|----------------------------------|
| Agress - Missile Daisenryaku | 1991 | Puzzle | `agress` | Agress - Missile Daisenryaku (English Bootleg) |
| Block Out | 1989 | Puzzle | `blockout` | Block Out (Europe And Oceania), Block Out (Japan), Block Out (Set 2) |
| Double Dragon 3: The Rosetta Stone | 1990 | Beat 'em Up | `ddragon3` | Double Dragon 3: The Rosetta Stone (Bootleg), Double Dragon 3: The Rosetta Stone (Japan), Double Dragon 3: The Rosetta Stone (Prototype) |
| Shadow Force | 1993 | Fighter | `shadfrce` | Shadow Force (US, Version 2), Shadow Force - Henshin Ninja (Japan, Version 2) |
| The Combatribes | 1990 | Beat 'em Up | `ctribe` | The Combatribes (Bootleg Set 1), The Combatribes (Bootleg Set 2), The Combatribes (Japan, Rev 2), The Combatribes (US, Rev 1), The Combatribes (US, Rev 2, Set 2) |
| WWF Superstars | 1989 | Wrestling | `wwfsstar` | WWF Superstars (Bootleg With 2xYM2203), WWF Superstars (Bootleg), WWF Superstars (Canada), WWF Superstars (Japan), WWF Superstars (US Revision 4), WWF Superstars (US Revision 6), WWF Superstars (US Revision 7) |
| WWF WrestleFest | 1991 | Wrestling | `wwfwfest` | WWF WrestleFest (Japan), WWF WrestleFest (Korea), WWF WrestleFest (US Bootleg), WWF WrestleFest (US), WWF WrestleFest (US, Rev 2), WWF WrestleFest Plus |

### WWF WrestleFest Plus

**WWF WrestleFest Plus** is HeyBotcha's fan-made expansion of WrestleFest, and it is an astonishing piece of work: a much
bigger roster, Royal Rumble, Singles, WWF and Intercontinental title runs, The Circuit, Manager Mode with ringside
managers, new announcer calls and music, and a complete beat 'em up, Main Event Heroes, with seven street levels. All of
the credit for the game belongs to HeyBotcha. This core only gives it hardware to run on: it runs here as its own set,
`wwfwfestp`, next to the original game.

The patch is free, and it is not included here. Get **WWF WrestleFest Plus, patch v2.1** from HeyBotcha, and have your own
`wwfwfest.zip` (the World set) ready.

**1. Run HeyBotcha's installer** (Windows 10 or 11), exactly as the patch's own `README.txt` says:

1. Extract the whole patch zip into a new folder.
2. Put your own `wwfwfest.zip` in that folder, next to `INSTALL.bat`.
3. Double-click `INSTALL.bat` and wait for "DONE!". Your `wwfwfest.zip` is only read, never changed.

**2. Make `wwfwfestp.zip` from what it built.** The installer leaves a folder `roms\wwfwfestp` with nine files in it:

| File | What it is |
|------|------------|
| `31j10.ic73` | the patched sound sample ROM |
| `plusprg.bin`, `plusdat.bin` | the new program and its data |
| `plusspr.bin`, `plusbg.bin`, `plusfg.bin` | the new sprites, street backgrounds and text tiles |
| `plussnd.bin`, `plusoki.bin`, `plusvox.bin` | the new music, samples and announcer voices |

Zip those nine files, the files themselves and not the folder, into **`wwfwfestp.zip`**. (The other folder the installer
makes, `roms\wwfwfest`, is only a copy of your original set and is not needed.)

**3. Put it on the MiSTer.** Copy `wwfwfestp.zip` to `/games/mame`, next to `wwfwfest.zip`. Both must be there: the Plus
set takes everything else from the original. Then launch **WWF WrestleFest Plus** from `_Arcade/_alternatives/_WWF WrestleFest`.

Good to know:

- It is a large set (about 300 MB), so it takes longer to load than the other games.
- Main Event Heroes uses a wider picture, 384x288. The OSD option **Game Options > Heroes Camera** picks it (*Wide 384x288*,
  the default) or the middle of the same picture at the board's own 320x240 (*Original 320x240*). The wide picture has a
  17.9 kHz line rate: on a 15 kHz CRT use *Original 320x240*.
- The core is made for patch v2.1. A later release of the patch may need an updated `.mra`.

---

## Controls

Default MiSTer gamepad mapping:

| Games | D-Pad / Joystick | A | B | X | Y | Select | Start | Right Shoulder | Left Shoulder |
|-------|------------------|---|---|---|---|--------|-------|----------------|---------------|
| WWF Superstars | Move (8-way) | Left | Right | Co-op Start (player 2's pad) | – | Insert Coin | Start | 2 Player Start | Pause |
| WWF WrestleFest | Move (8-way) | A | B | – | – | Insert Coin | Start | 2 Player Start | Pause |
| Double Dragon 3 | Move (8-way) | Punch | Jump | Kick | – | Insert Coin | Start | 2 Player Start | Pause |
| The Combatribes | Move (8-way) | Punch | Jump | – | – | Insert Coin | Start | 2 Player Start | Pause |
| Block Out | Move (8-way) | Rotate A | Rotate B | Rotate C | Drop | Insert Coin | Start | 2 Player Start | Pause |
| Agress | Move (8-way) | Stop | Stop 2 | Bomb | – | Insert Coin | Start | 2 Player Start | Pause |
| Shadow Force | Move (8-way) | Fire | Button 2 | Button 3 | – | Insert Coin | Start | 2 Player Start | Pause |

Players 3 and 4 (WrestleFest, Double Dragon 3, The Combatribes) use Start on their own pads.

---

## Features

- Arcade-accurate CPU timing
- High score saving support
- Flip Screen option: the whole picture turned 180° in the core (HDMI and analog)
- WWF WrestleFest Plus (fan expansion) supported, with its wide camera
- MiSTer-compatible .mra provided
- Verified ROM definitions with checksums

---

## ROM Requirements

ROM files are **not included**.

To use this arcade core, you must provide legally obtained ROM files.

To simplify setup:

- `.mra` files are provided in the **Releases** section.
- The `.mra` specifies all required ROM files along with checksums.
- The ROM `.zip` filename corresponds to the naming convention used by the MAME project.

For setup instructions and environment configuration, refer to:

MiSTer Arcade ROM guide:  
https://github.com/MiSTer-devel/Main_MiSTer/wiki/Arcade-Roms

---

## Installation

1. Copy the core `.rbf` file to your MiSTer `/_Arcade/cores` folder.
2. Copy the `.mra` files to your MiSTer `/_Arcade` folder, including the `_alternatives` folder (other versions of
   the games).
3. Place the appropriate ROM `.zip` files in your `/games/mame` directory.
4. Launch the core from the MiSTer Arcade menu.

---

## Legal Notice

This project contains **no copyrighted game data**.

Users are responsible for obtaining and using ROM files in accordance with applicable laws.

Do not request ROM files in issues or discussions.

---

## Credits

FPGA core development: RodimusFVC  
Original arcade games © Technos Japan (Agress © Palco)  
WWF WrestleFest Plus © HeyBotcha, a free fan-made expansion. Not affiliated with or endorsed by Technos, WWE or the wrestlers.
