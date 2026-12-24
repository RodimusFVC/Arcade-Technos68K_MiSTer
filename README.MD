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

7 games, plus 26 other versions in `_alternatives`:

| Game | Year | Genre | MAME set | Other versions (`_alternatives`) |
|------|------|-------|----------|----------------------------------|
| Agress - Missile Daisenryaku | 1991 | Puzzle | `agress` | Agress - Missile Daisenryaku (English Bootleg) |
| Block Out | 1989 | Puzzle | `blockout` | Block Out (Europe And Oceania), Block Out (Japan), Block Out (Set 2) |
| Double Dragon 3: The Rosetta Stone | 1990 | Beat 'em Up | `ddragon3` | Double Dragon 3: The Rosetta Stone (Bootleg), Double Dragon 3: The Rosetta Stone (Japan), Double Dragon 3: The Rosetta Stone (Prototype) |
| Shadow Force | 1993 | Fighter | `shadfrce` | Shadow Force (US, Version 2), Shadow Force - Henshin Ninja (Japan, Version 2) |
| The Combatribes | 1990 | Beat 'em Up | `ctribe` | The Combatribes (Bootleg Set 1), The Combatribes (Bootleg Set 2), The Combatribes (Japan, Rev 2), The Combatribes (US, Rev 1), The Combatribes (US, Rev 2, Set 2) |
| WWF Superstars | 1989 | Wrestling | `wwfsstar` | WWF Superstars (Bootleg With 2xYM2203), WWF Superstars (Bootleg), WWF Superstars (Canada), WWF Superstars (Japan), WWF Superstars (US Revision 4), WWF Superstars (US Revision 6), WWF Superstars (US Revision 7) |
| WWF WrestleFest | 1991 | Wrestling | `wwfwfest` | WWF WrestleFest (Japan), WWF WrestleFest (Korea), WWF WrestleFest (US Bootleg), WWF WrestleFest (US), WWF WrestleFest (US, Rev 2) |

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
