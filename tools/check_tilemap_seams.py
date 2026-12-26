"""Pixel checks for the 32 px, 64 px carriageway template. Read-only, requires Pillow."""
import argparse
from pathlib import Path
from PIL import Image
from tilemap_layout import verify


def require(test, msg):
    if not test:
        raise ValueError(msg)


def check(scene, folder, solid=False):
    verify(scene, folder)

    def sheet(name):
        with Image.open(folder / f"{scene}_{name}.png") as im:
            return im.convert("RGBA")

    def stamp(img, index, size):
        col = img.width // size
        x, y = (index % col) * size, (index // col) * size
        return img.crop((x, y, x + size, y + size))

    def edges(img):
        n = img.width
        return [[img.getpixel((x, y)) for y in range(box[1], box[3]) for x in range(box[0], box[2])] for box in (
            (0, 0, n, 1), (n-1, 0, n, n), (0, n-1, n, n), (0, 0, 1, n))]

    water = sheet("water")
    top, right, _, _ = edges(stamp(water, 0, 128))
    for i in range(3):
        require(edges(stamp(water, i, 128)) == [top, right, top, right],
                f"water {i}: incompatible repeat")

    roads = sheet("roads")
    reference = {}
    for i, mask in enumerate([*range(16), 10, 10, 5, 5]):
        for j, side in enumerate(edges(stamp(roads, i, 128))):
            actual = [x for x, pixel in enumerate(side) if pixel[3]]
            if not mask & (1 << j):
                require(not actual, f"roads {i}: unexpected edge {j}")
                continue
            require(actual == list(range(32, 96)), f"roads {i}: port {j} width/position")
            require(side == reference.setdefault(j % 2, side),
                    f"roads {i}: incompatible port {j}")
    rails = sheet("bridges")
    for vertical in (0, 1):
        def oriented(img):
            return img.transpose(Image.Transpose.TRANSPOSE) if vertical else img

        deck = oriented(stamp(roads, 5 if vertical else 10, 128))
        require(deck.crop((0, 32, 128, 96)).getchannel("A").getextrema()[0] == 255,
                f"deck {vertical}: holes in 64 px lane")
        parts = [oriented(stamp(rails, 3*vertical+i, 128)) for i in range(3)]
        for i, part in enumerate(parts):
            alpha = part.getchannel("A")
            require(not alpha.crop((0, 32, 128, 96)).getbbox(),
                    f"bridges {vertical}/{i}: covered lane")
            if solid:
                for row in (31, 96):
                    missing = [x for x in range(2, 126) if alpha.getpixel((x, row)) < 80]
                    require(not missing, f"bridges {vertical}/{i}: gap next to deck at row {row}, x={missing[:5]}")
        for count in (1, 2, 6):
            chain = [parts[0]] + [parts[1]]*count + [parts[2]]
            for j, (a, b) in enumerate(zip(chain, chain[1:])):
                require(edges(a)[1] == edges(b)[3],
                        f"bridges {vertical}: span {count}, seam {j}")
    print("PASS water repeats, 19 road ports, decks, rail seams 1/2/6" +
          (", solid rail contact" if solid else ""))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("scene")
    cli.add_argument("folder", type=Path)
    cli.add_argument("--solid", action="store_true", help="expect a continuous foundation against both deck edges")
    args = cli.parse_args()
    try:
        check(args.scene, args.folder, args.solid)
    except (OSError, ValueError) as exc:
        cli.exit(1, f"FAIL {exc}\n")

