"""Verify comparable work across isolated renders, then write an offline report."""
from argparse import ArgumentParser
import json
from pathlib import Path
import os
from urllib.parse import quote


def build(folders, output, compare=False, capture=False):
    sets = []
    fixed = {}
    matched = 0
    for folder in folders:
        src = folder / "batch.json"
        data = json.loads(src.read_text(encoding="utf-8"))
        if not data["rows"]:
            raise ValueError(f"No samples in {src}")
        data["title"] = folder.name
        data["folder"] = quote(Path(os.path.relpath(folder, output.parent)).as_posix())
        for row in data["rows"]:
            n, steps = row["units"], row["ticks"]
            stats = row["details"]
            if not (row["valid"] and steps > 0 and row["frames"] > 0
                    and row["visible_before"] == row["visible_after"] == n
                    and row["compiled"] == row["rigs"] and stats["dropped"] == 0
                    and stats["emitted"] > 0 and stats["hits"] > 0
                    and stats["submitted"] == stats["frames"] * (n - 1 - row["rigs"])):
                raise ValueError(f"Invalid sample {src}, units={n}")
            shot = folder / f"{n:04d}_batch.png"
            if capture and not shot.is_file():
                raise FileNotFoundError(shot)
            row["image"] = f"{data['folder']}/{shot.name}" if shot.is_file() else None
            if not data["fixed"]:
                continue
            if row["frames"] != steps:
                raise ValueError(f"Expected one physics step per frame in {src}")
            if not compare:
                continue
            # Omit rendering and worker settings. They must not alter these counts.
            key = (n, steps, data["warm"], data["cover"])
            events = {k: stats[k] for k in ("emitted", "hits", "current", "contacts",
                                           "decisions", "reloads", "boost")}
            events["pilot"] = row["player_shots"]
            if key not in fixed:
                fixed[key] = (src, events)
                continue
            previous, expected = fixed[key]
            mismatch = {k: (expected[k], v) for k, v in events.items() if expected[k] != v}
            if mismatch:
                raise ValueError(f"Different events {previous} vs {src}, {key}: {mismatch}")
            matched += 1
        sets.append(data)
    if compare and not matched:
        raise ValueError("No matching fixed runs. Match population, ticks, warmup and cover.")
    if compare:
        print(f"Matched event totals in {matched} fixed comparisons.")
    page = Path(__file__).with_name("report.html").read_text(encoding="utf-8")
    payload = json.dumps(sets, ensure_ascii=False, allow_nan=False).replace("<", r"\u003c")
    output.write_text(page.replace("/*DATA*/[]", payload), encoding="utf-8")
    print(output)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("runs", type=Path, nargs="+", help="Directories containing batch.json")
    parser.add_argument("-o", "--output", type=Path, required=True)
    parser.add_argument("--compare", action="store_true", help="Check like-for-like fixed-step runs")
    parser.add_argument("--capture", action="store_true", help="Require a PNG for each sample")
    args = parser.parse_args()
    build(args.runs, args.output, args.compare, args.capture)
