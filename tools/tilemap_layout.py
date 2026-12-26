"""Plan/validate one scene's separate tile atlases. Never rewrites project maps."""
import argparse
import csv
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

TILE = 32
# Columns of stamps, stamp side in tiles, row-major labels. None = transparent.
LAYOUTS = {
    "terrain": (8, 1, [f"草角 {n}" for n in range(16)] +
                ["草 A", "草 B", "草 C", "草 D", "砖 A", "砖 B", "砖 C", None]),
    "water": (3, 4, ["循环水面", "水面 A", "水面 B"]),
    "shore": (4, 1, [kind + side for kind, sides in [
        ("直岸 · 水在", "北 东 南 西"), ("凸岸 · 陆在", "东北 东南 西南 西北"),
        ("凹岸 · 水在", "东北 东南 西南 西北"), ("斜岸 · 水在", "东北 东南 西南 西北")
    ] for side in sides.split()]),
    "roads": (4, 4, [None] + [
        "".join(d for i, d in enumerate("北东南西") if n & (1 << i))
        for n in range(1, 16)
    ] + ["横路 A", "横路 B", "纵路 A", "纵路 B"]),
    "bridges": (3, 4, ["左桥头", "横中跨", "右桥头", "上桥头", "纵中跨", "下桥头"]),
}


def tileset(name, kind):
    across, side, labels = LAYOUTS[kind]
    cols, rows = across * side, len(labels) // across * side
    ts = ET.Element("tileset", version="1.10", name=name, tilewidth=str(TILE),
                    tileheight=str(TILE), columns=str(cols), tilecount=str(cols * rows))
    ET.SubElement(ts, "image", source=name+".png", width=str(cols*TILE), height=str(rows*TILE))
    if kind == "water":
        for tile in range(cols * rows):
            ET.SubElement(ts, "tile", id=str(tile), type="Water")
    if kind == "terrain":
        ET.SubElement(ts, "tile", id="15", probability="6")
        wang = ET.SubElement(ET.SubElement(ts, "wangsets"), "wangset",
                             name="Paving / Lawn", type="corner", tile="15")
        ET.SubElement(wang, "wangcolor", name="Paving", color="#919387", tile="0", probability="1")
        ET.SubElement(wang, "wangcolor", name="Lawn", color="#545f42", tile="15", probability="1")
        for tile, mask in enumerate([*range(16), 15, 15, 15, 15, 0, 0, 0]):
            corners = ",".join("0,2" if mask & bit else "0,1" for bit in (2, 4, 8, 1))
            ET.SubElement(wang, "wangtile", tileid=str(tile), wangid=corners)
    ET.indent(ts)
    return ts


def plan(scene, folder):
    jobs, index = {}, []
    for kind, (cols, side, labels) in LAYOUTS.items():
        name = scene + "_" + kind
        rows = len(labels) // cols
        print(f"{name}.png  {cols*side*TILE} x {rows*side*TILE} px  {cols} x {rows} stamps")
        for i, label in enumerate(labels):
            index.append([name+".png", i, label or "留空", i%cols*side, i//cols*side, side, side])
        jobs[name+".tsx"] = tileset(name, kind)
    if not folder:
        return
    filename = scene+"_layout.tsv"
    for f in [*jobs, filename]:
        if (folder/f).exists():
            raise ValueError(f"won't overwrite {folder/f}")
    folder.mkdir(parents=True, exist_ok=True)
    for filename_ts, ts in jobs.items():
        with (folder/filename_ts).open("xb") as file:
            ET.ElementTree(ts).write(file, encoding="utf-8", xml_declaration=True)
    with (folder/filename).open("x", encoding="utf-8-sig", newline="") as file:
        writer = csv.writer(file, delimiter="\t")
        writer.writerow(["图集", "印章", "内容", "左上列", "左上行", "格宽", "格高"])
        writer.writerows(index)


def verify(scene, folder):
    from PIL import Image
    for kind, (cols, side, labels) in LAYOUTS.items():
        name = scene + "_" + kind
        path = folder/(name+".png")
        n = side*TILE
        expected = cols*n, (len(labels)//cols)*n
        with Image.open(path) as source:
            if source.format != "PNG" or source.size != expected:
                raise ValueError(f"{path}: expected PNG {expected}, got {source.format} {source.size}")
            img = source.convert("RGBA")
        for i, label in enumerate(labels):
            x, y = i%cols*n, i//cols*n
            alpha = img.crop((x, y, x+n, y+n)).getchannel("A")
            lo, hi = alpha.getextrema()
            if (label and hi == 0) or (not label and hi > 0):
                raise ValueError(f"{name} slot {i}: wrong occupancy")
            if kind in ("terrain", "water") and label and lo != 255:
                raise ValueError(f"{name} slot {i}: holes in opaque surface")
            if kind in ("shore", "bridges") and lo != 0:
                raise ValueError(f"{name} slot {i}: expected transparent overlay")
            if kind == "bridges":
                # Keep at least the central traffic lane visible below the rail stamp.
                center = (0, 48, 128, 80) if i < 3 else (48, 0, 80, 128)
                if alpha.crop(center).getbbox():
                    raise ValueError(f"{name} slot {i}: bridge covers traffic lane")
        print(path.name, "OK")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scene")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--write", type=Path, help="output TSV and TSX only, no images or map edits")
    mode.add_argument("--check", type=Path, help="check five PNGs in one folder (requires Pillow)")
    args = parser.parse_args()
    if not re.fullmatch("[A-Z][A-Z0-9_]{1,47}", args.scene):
        parser.error("use an uppercase scene ID of 2..48 characters")
    try:
        if args.check:
            verify(args.scene, args.check)
        else:
            plan(args.scene, args.write)
    except (ValueError, OSError, ImportError) as exc:
        print("FAIL", exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

