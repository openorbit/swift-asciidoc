#!/usr/bin/env python3
"""Original deterministic fixtures. Rebuilding requires ImageMagick, not rendering."""
from pathlib import Path
import json
import subprocess

root = Path(__file__).resolve().parents[2]
resources = root / "Tests/AsciiDocNativePDFTests/Resources"
directory = resources / "Images"
directory.mkdir(exist_ok=True)
font = root / "Sources/AsciiDocNativePDF/Resources/Fonts/NotoSansMono-Regular.ttf"


def make(name, size, background, drawing):
    subprocess.run(["magick", "-size", size, "xc:" + background, "-font", str(font),
                    *drawing, "-depth", "8", "-strip", str(directory / name)], check=True)


for name, color, bars in [("pipeline-a.png", "#196c72", [100, 160, 230]),
                           ("pipeline-b.png", "#b76836", [230, 120, 185]),
                           ("pipeline.jpg", "#196c72", [100, 160, 230])]:
    drawing = ["-fill", "#23313a", "-pointsize", "28", "-annotate", "+35+55", "MEASURE / LAYOUT / PAINT"]
    for index, height in enumerate(bars):
        x = 70 + index * 160
        drawing += ["-fill", color, "-draw", f"rectangle {x},{290-height} {x+100},290"]
    drawing += ["-stroke", "#abb5ba", "-strokewidth", "2", "-draw", "line 35,290 605,290"]
    make(name, "640x320", "white", drawing)

make("badge.png", "160x160", "none", ["-fill", "#196c7290", "-draw", "circle 80,80 80,10",
    "-fill", "#196c72", "-draw", "polygon 80,35 120,105 40,105"])

drawing = ["-fill", "#23313a", "-pointsize", "23", "-annotate", "+28+50", "PAGE FLOW"]
for index, label in enumerate(["LOAD", "CHECK", "LAYOUT", "PAINT", "SAVE"]):
    y = 110 + index * 170
    drawing += ["-stroke", "none", "-fill", "#d8edef", "-draw", f"roundrectangle 20,{y} 180,{y+100} 10,10",
                "-fill", "#196c72", "-pointsize", "22", "-annotate", f"+40+{y+58}", label]
    if index < 4:
        drawing += ["-stroke", "#196c72", "-strokewidth", "3", "-draw", f"line 100,{y+105} 100,{y+160}"]
make("portrait.png", "200x1000", "white", drawing)
subprocess.run(["magick", "-size", "8x8", "gradient:#196c72-white", "-depth", "16", "-strip",
                "PNG48:" + str(directory / "unsupported-16bit.png")], check=True)


def fingerprint(data):
    value = 0xcbf29ce484222325
    for byte in data:
        value = ((value ^ byte) * 0x100000001b3) & 0xffffffffffffffff
    return format(value, "x")


expected = {}
for path in sorted(directory.glob("*.png")):
    rgb = subprocess.check_output(["magick", str(path), "-depth", "8", "rgb:-"])
    entry = {"dataFingerprint": fingerprint(rgb)}
    if path.name == "badge.png":
        alpha = subprocess.check_output(["magick", str(path), "-alpha", "extract", "-depth", "8", "gray:-"])
        entry["maskFingerprint"] = fingerprint(alpha)
    expected[path.name] = entry
expected["pipeline.jpg"] = {"dataFingerprint": fingerprint((directory / "pipeline.jpg").read_bytes())}
(directory / "expected-pixels.json").write_text(json.dumps(expected, indent=2) + "\n")
