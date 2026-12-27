#!/usr/bin/env python3
"""Generate MRAs for the Technos68K core straight from MAME source. Engine: RodimusCoresMaster_MiSTer/tools/mra_lib.py
(its docstring has the release layout, the ioctl index map and the game-ID block).

Usage:
    gen_mra.py <releases_dir> [set ...]      (no sets: every supported set)
    gen_mra.py --check                       every GAME() in DRIVERS accounted for, every ROM_START parsed

Index 0 = every ROM byte as dumped, no address or data permutation. Only byte lanes are merged:
  sprites  one 8-bit plane ROM group per lane (wwfsstar 2 lanes, ddragon3 / ctribe / wwfwfest 4, shadfrce 4 + plane 4 apart)
  tiles    wwfsstar 2 lanes; ddragon3 / ctribe gfx1 and wwfwfestub gfx3 even / odd ROMs = MAME's 16-bit words
  68000    even bytes at 0x000000, odd bytes at 0x080000 (two plain byte planes, not interleaved)
Everything is read back from DDR3 except the Z80 program (the one block-RAM store).
"""
import re
import sys
sys.path.insert(0, "/Work/Projects/RodimusCoresMaster_MiSTer/tools")
import mra_lib

WWFS, DD3, BLK, SHAD = "wwfsstar.cpp", "ddragon3.cpp", "blockout.cpp", "shadfrce.cpp"
MAIN, AUDIO, TEXT, OKI, TILES, SPR = 0x0000000, 0x0100000, 0x0120000, 0x0140000, 0x0200000, 0x0800000

# (driver, MAME region) -> (lane region prefix, bytes per lane, lanes): MAME's RGN_FRAC planes as byte lanes
LANES = {(WWFS, "sprites"): ("ws_spr", 0x100000, 2), (WWFS, "bgtiles"): ("ws_bg", 0x40000, 2),
         (DD3, "gfx2"): ("dd_spr", 0x100000, 4), (SHAD, "sprites"): ("sf_spr", 0x200000, 4)}
WF_LANE = 0x200000                                  # wwfwfest: 8 MB of sprites, 4 x 2 MB

OKI_A17 = {"ctribeb"}                               # ADPCM ROM read with A17 inverted (game-ID flags2 bit 0)

# end of the index-0 image per machine: zero-filled up to here, so no board mask reaches stale DDR3
IMAGE_END = {"wwfsstar": SPR + 0x200000, "wwfsstarb2": SPR + 0x200000,
             "ddragon3": SPR + 0x400000, "ddragon3b": SPR + 0x400000, "ctribe": SPR + 0x400000,
             "wwfwfest": SPR + 0x800000, "wwfwfstb": SPR + 0x800000,
             "blockout": OKI + 0x40000, "shadfrce": SPR + 0xA00000}


def byte_of(f, hi):
    """the low / high byte of a 16-bit port field, or None when it has no bit there"""
    sh = 8 if hi else 0
    m = f["mask"] >> sh & 0xFF
    if not m:
        return None
    return dict(f, mask=m, default=f["default"] >> sh & 0xFF,
                settings=[(v >> sh & 0xFF, n) for v, n in f.get("settings", [])])


def half(ports, tag, hi=False):
    return [b for b in (byte_of(f, hi) for f in ports.get(tag, [])) if b]


def bits(fields, move):
    """fields of a byte moved to other bits: {source bit: destination bit}, a field's bits staying in order"""
    out = []
    for f in fields:
        src = [b for b in range(8) if f["mask"] >> b & 1]
        if any(b not in move for b in src):
            continue
        conv = lambda v: sum((v >> b & 1) << move[b] for b in src)
        out.append(dict(f, mask=conv(f["mask"]), default=conv(f["default"]),
                        settings=[(conv(v), n) for v, n in f.get("settings", [])]))
    return out


class Core(mra_lib.Core):
    RBF = "Technos68K"
    ARTWORK = False                 # the artwork module is out of this core (room for WrestleFest Plus)
    PER_DRIVER = True
    DRIVERS = [WWFS, DD3, BLK, SHAD]
    MACRO_HEADERS = []
    CLK_HZ, FRAME_HZ = 49_000_000, 28_000_000 / 4 / (448 * 272)
    ART_NATIVE = (320, 240)
    ART_NATIVE_BY = {"wwfsstar": (256, 240)}
    REGIONS = {
        "maincpu_hi": (MAIN, 0x80000), "maincpu_lo": (MAIN + 0x80000, 0x80000),
        "audiocpu": (AUDIO, 0x10000),
        "fgtiles": (TEXT, 0x20000), "gfx1": (TEXT, 0x20000), "chars": (TEXT, 0x20000),
        "oki": (OKI, 0x80000),
        "gfx1_hi": (TILES, 0x80000), "gfx1_lo": (TILES + 0x80000, 0x80000),
        "gfx3": (TILES, 0x80000), "gfx3_hi": (TILES, 0x40000), "gfx3_lo": (TILES + 0x40000, 0x40000),
        "tiles": (TILES, 0x300000),
        **{f"ws_bg{n}": (TILES + n * 0x40000, 0x40000) for n in range(2)},
        **{f"ws_spr{n}": (SPR + n * 0x100000, 0x100000) for n in range(2)},
        **{f"dd_spr{n}": (SPR + n * 0x100000, 0x100000) for n in range(4)},
        **{f"wf_spr{n}": (SPR + n * WF_LANE, WF_LANE) for n in range(4)},
        **{f"sf_spr{n}": (SPR + n * 0x200000, 0x200000) for n in range(5)},
    }
    INTERLEAVE = {
        (WWFS, ("ws_bg0", "ws_bg1")): 2, (WWFS, ("ws_spr0", "ws_spr1")): 2,
        (DD3, ("gfx1_hi", "gfx1_lo")): 2, (DD3, ("gfx3_hi", "gfx3_lo")): 2,
        (DD3, tuple(f"dd_spr{n}" for n in range(4))): 4, (DD3, tuple(f"wf_spr{n}" for n in range(4))): 4,
        (SHAD, tuple(f"sf_spr{n}" for n in range(4))): 4,
    }
    IGNORED_REGIONS = {"proms"}     # video timing PROM: MAME never reads it, ctribeb / ctribeb2 / wwfwfest have no dump
    ROM_OFFCHIP = {r: "DDR3 (ddr_rom)" for r in (
        "maincpu", "fgtiles", "gfx1", "chars", "oki", "gfx3", "tiles", "ws_bg0", "ws_bg1", "ws_spr0", "ws_spr1",
        *(f"{p}_spr{n}" for p in ("dd", "wf", "sf") for n in range(5)), "fill")}
    SUPPORTED = {
        (WWFS, "wwfsstar", "empty_init"): 1, (WWFS, "wwfsstarb2", "empty_init"): 2,
        (DD3, "ddragon3", "empty_init"): 3, (DD3, "ddragon3b", "empty_init"): 4, (DD3, "ctribe", "empty_init"): 5,
        (DD3, "wwfwfest", "empty_init"): 6, (DD3, "wwfwfstb", "empty_init"): 7,
        (BLK, "blockout", "empty_init"): 8, (BLK, "blockout", "init_agress"): 9,
        (SHAD, "shadfrce", "empty_init"): 10,
    }
    # WrestleFest Plus (HeyBotcha): the user's own wwfwfestp.zip (patched ADPCM ROM + the plus*.bin images) over wwfwfest
    PATCHED = {"wwfwfestp": dict(parent="wwfwfest", name="WWF WrestleFest Plus", manuf="Technos Japan / HeyBotcha", year="2026",
                                 zip="wwfwfestp.zip", parts={"31j10.ic73": ("31j10.ic73", "f0062a33")})}
    PATCHED_VARIANT = {"wwfwfestp": 11}
    # hs_measure.py: 3, 12, 32, 984, plus a margin for the core's boot; wwfsstar, ddragon3, ctribe have no score table
    HISCORE_INIT_FRAME = {"wwfwfest": 10, **{s: 25 for s in ("blockout", "blockout2", "blockout3", "blockoutj")}, "agress": 45, "shadfrce": 1000}
    HISCORE_FROM = {"wwfwfestk": "wwfwfest", "shadfrceu": "shadfrce"}
    FOUR_PLAYERS = True
    PLAYERS = "2 (simultaneous)"
    PORT_SLOTS = 8
    # one slot order for every board: 0 P1, 1 P2, 2 P3, 3 P4 / Shadow Force extra buttons, 4 system, 5 SW1, 6 SW2
    PORTS = [("P1",), ("P2",), ("P3",), ("P4", "EXTRA"), ("SYSTEM",), ("DSW1",), ("DSW2",)]
    CATEGORY_BY_PARENT = {"wwfsstar": "Wrestling", "wwfwfest": "Wrestling", "ddragon3": "Beat 'em Up",
                          "ctribe": "Beat 'em Up", "blockout": "Puzzle", "agress": "Puzzle", "shadfrce": "Fighter"}

    # wwfsstar START3 = "2 players against the CPU": player 2's third button, not a third player
    CTL_BY_MACHINE = {m: {("START3", 0): mra_lib.Core.CTL[("BUTTON3", 2)]} for m in ("wwfsstar", "wwfsstarb2")}
    BUTTONS_BY_MACHINE = {
        **{m: {1: "Left", 2: "Right", 3: "Co-op Start (P2)"} for m in ("wwfsstar", "wwfsstarb2")},
        **{m: {1: "Punch", 2: "Jump", 3: "Kick"} for m in ("ddragon3", "ddragon3b")},
        "ctribe": {1: "Punch", 2: "Jump"},
        **{m: {1: "A", 2: "B"} for m in ("wwfwfest", "wwfwfstb")},
        "blockout": {1: "A", 2: "B", 3: "C", 4: "Drop"}}

    BUTTONS_BY_SET = {"agress": {1: "Stop", 2: "Stop 2", 3: "Bomb"}, "blockoutj": {1: "A (Drop)", 2: "B", 3: "C"}}

    def mra(self, g, games, with_art=False):
        b = self.BUTTONS_BY_SET.get(g["name"]) or self.BUTTONS_BY_SET.get(g["parent"])
        self.BUTTONS_BY_MACHINE = {**type(self).BUTTONS_BY_MACHINE, **({"blockout": b} if b else {})}
        return super().mra(g, games, with_art)

    def patched_mra(self, key, games):
        """WrestleFest Plus: its own variant byte, and the plus*.bin images as index-2 parts that Main writes straight
        to DDR3 (<rom address>; tk_pkg offsets above 0x28000000). No CRC on the patch's files: a new patch release loads as it is."""
        text = super().patched_mra(key, games)
        v = self.PATCHED_VARIANT.get(key)
        if v is None:
            return text
        text, n = re.subn(r'(<rom index="1">\s*<part>\s*)[0-9A-F]{2}', lambda m: m.group(1) + "%02X" % v, text)
        assert n == 1, n
        for f, (nf, crc) in self.PATCHED[key]["parts"].items():
            old = f'<part crc="{crc}" name="{nf}"'
            assert text.count(old) == 1, old
            text = text.replace(old, f'<part name="{nf}"')
        z = self.PATCHED[key]["zip"]
        rom = lambda at, parts: (f'    <rom index="2" md5="none" zip="{z}" address="{at:#010x}">\n'
                                 + "".join(f"        {p}\n" for p in parts) + "    </rom>\n")
        plus = "    <!-- Index 2: WrestleFest Plus images, written straight to DDR3 -->\n"
        for n in range(4):                          # 256 MB of sprites in four 64 MB loads
            plus += rom(0x28000000 + n * 0x4000000, [f'<part name="plusspr.bin" offset="{n * 0x4000000:#x}" length="0x4000000"/>'])
        plus += rom(0x38000000, ['<part name="plusbg.bin"/>', '<part name="plusdat.bin"/>', '<part name="plusprg.bin"/>',
                                 '<part name="plusfg.bin"/>', '<part name="plusvox.bin"/>', '<part name="plusoki.bin"/>',
                                 '<part repeat="0x80000">00</part>', '<part name="plussnd.bin"/>'])
        mark = "    <!-- Index 3:"
        assert text.count(mark) == 1
        return text.replace(mark, plus + mark)

    def pre_place(self, segs, g, variant):
        out = []
        if g["name"] in OKI_A17:                    # one file, halves swapped on the board: loaded as dumped
            one = [s for s in segs if s["region"] == "oki"]
            segs = [s for s in segs if s["region"] != "oki"] + [dict(one[0], src=0, dst=0, len=one[0]["rsize"], flen=one[0]["rsize"])]
        for s in segs:
            lane = LANES.get((g["drv"], s["region"]))
            if lane is None:
                out.append(s)
                continue
            name, size, _ = lane
            if s["rsize"] == 4 * WF_LANE:
                name, size = "wf_spr", WF_LANE
            n, dst = divmod(s["dst"], size)
            if dst + s["len"] > size:
                raise SystemExit(f'{g["name"]}: {s["name"]} crosses a plane of {s["region"]}')
            out.append(dict(s, region=f"{name}{n}", dst=dst, rsize=size))
        return out

    def index0(self, segs, g, variant):
        end, last = IMAGE_END[g["machine"]], max(s["addr"] + s["len"] for s in segs)
        spr = [s for s in segs if "_spr" in s["region"] and s["region"][-1] in "0123"]
        if spr:                                     # interleaved: the image ends after the lanes, not at the last lane's base
            n = len({s["region"] for s in spr})
            last = SPR + n * max(s["dst"] + s["len"] for s in spr)
            last = max([last] + [s["addr"] + s["len"] for s in segs if s["region"] == "sf_spr4"])
        if last < end:
            segs = segs + [dict(name="", crc="", fill=0, src=0, dst=0, addr=last, len=end - last, flen=end - last,
                                region="fill", rsize=end - last)]
        return segs, []

    def flags2(self, g):
        """bit 0: the board inverts A17 of the ADPCM ROM (read path)"""
        return 1 if g["name"] in OKI_A17 else 0

    def port_fixup(self, g, ports):
        """MAME's 16-bit ports -> one byte per slot; the DIP switches in SW1 / SW2 order (the boards spread them again)"""
        r = self.port_bytes(g, ports)
        if g["machine"] in ("ddragon3", "ddragon3b"):       # factory setting: 3 players (manual p. 6; MAME: 2)
            for f in r["DSW2"]:
                if f.get("name") == "Players":
                    f["default"] = 0
        return r

    def port_bytes(self, g, ports):
        m = g["machine"]
        if m == "ddragon3":
            return {"P1": half(ports, "P1_P2"), "P2": half(ports, "P1_P2", True), "P3": half(ports, "P3"),
                    "SYSTEM": half(ports, "SYSTEM"), "DSW1": half(ports, "DSW"), "DSW2": half(ports, "DSW", True)}
        if m in ("ddragon3b", "ctribe"):
            i = [half(ports, f"IN{n}", True) for n in range(4)]
            dips = {n: [f for f in i[n] if f["kind"] == "dip" or f["mask"].bit_count() == 1 and f["kind"] == "unused"]
                    for n in range(4)}
            low6 = {b: b for b in range(6)}
            return {"P1": half(ports, "IN0"), "P2": half(ports, "IN1"), "P3": half(ports, "IN2"),
                    "SYSTEM": [f for f in i[0] if f["mask"] & 0x0F],
                    "DSW1": self.conditional(bits(dips[1], low6) + bits(dips[0], {4: 6, 5: 7})),
                    "DSW2": self.conditional(bits(dips[2], low6) + bits(dips[3], {0: 6, 1: 7}))}
        if m in ("wwfwfest", "wwfwfstb"):
            return {**{f"P{n}": half(ports, f"P{n}") for n in (1, 2, 3, 4)},
                    "SYSTEM": [f for f in half(ports, "P1", True) if f["mask"] & 0x03],
                    "DSW1": ports["DSW1"], "DSW2": ports["DSW2"]}
        return ports

    @staticmethod
    def conditional(fields):
        """a DIP whose texts depend on another switch (PORT_CONDITION) lists a value twice: one entry per value, both texts"""
        for f in fields:
            seen = {}
            for v, n in f.get("settings", []):
                seen.setdefault(v, []).append(n)
            if any(len(n) > 1 for n in seen.values()):
                f["settings"] = [(v, " or ".join(n)) for v, n in seen.items()]
        return fields

    def hiscore_addr(self, g, a):
        """68000 address -> byte offset in the work RAM (pool blocks 0 / 1)"""
        return a - 0x1D4000 if g["machine"] == "blockout" else a & 0xFFFF


if __name__ == "__main__":
    Core().main(sys.argv)
