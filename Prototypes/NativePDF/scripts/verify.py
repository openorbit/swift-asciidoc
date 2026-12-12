#!/usr/bin/env python3
"""Check embedding, geometry, exact extraction, and independently shaped glyph positions."""
import json
from collections import defaultdict
from pathlib import Path
import re
import subprocess
import sys
import unicodedata
import xml.etree.ElementTree as ET


def command(*args):
    return subprocess.check_output(args, text=True)


def verify_flow(pdf, layout):
    info = command("pdfinfo", str(pdf))
    pages = int(re.search(r"^Pages:\s+(\d+)", info, re.M).group(1))
    assert pages == max(line["page"] for line in layout["lines"]) + 1 == 2, f"Expected a two-page specimen: {pdf}"
    fonts = command("pdffonts", str(pdf))
    embedded = [line for line in fonts.splitlines() if re.search(r"\byes\s+yes\s+yes\s+\d+\s+\d+\s*$", line)]
    assert len(embedded) == 4, f"Expected four embedded, subset, Unicode-mapped fonts:\n{fonts}"
    width = (layout["width"] - layout["left"] - layout["right"] - (layout["columns"] - 1) * layout["columnGap"]) / layout["columns"]
    def column_x(column):
        return layout["left"] + column * (width + layout["columnGap"])
    extracted = [" ".join(page.split()) for page in command("pdftotext", "-raw", str(pdf), "-").split("\f")]
    cursors = [0] * pages
    for line in layout["lines"]:
        assert 0 <= line["column"] < layout["columns"]
        assert abs(line["x"] - column_x(line["column"]) - line["indent"]) < 0.00001
        assert abs(line["availableWidth"] + line["indent"] + line["rightInset"] - width) < 0.00001
        assert line["width"] <= line["availableWidth"] + 0.001
        assert layout["top"] <= line["baseline"] < layout["height"] - layout["bottom"]
        expected = " ".join("".join(run["text"] for run in line["runs"]).split())
        if marker := line.get("marker"):
            assert abs(marker["x"] + marker["width"] + 8 - line["x"]) < 0.00001
            assert marker["x"] >= column_x(line["column"]) - 0.00001
            expected = marker["text"] + " " + expected
        found = extracted[line["page"]].find(expected, cursors[line["page"]])
        assert found >= 0, f"Source line missing or out of order in {pdf}: {expected!r}"
        cursors[line["page"]] = found + len(expected)
    ns = {"h": "http://www.w3.org/1999/xhtml"}
    bbox = ET.fromstring(command("pdftotext", "-bbox-layout", str(pdf), "-"))
    pdf_pages = bbox.findall(".//h:page", ns)
    for page in pdf_pages:
        assert abs(float(page.attrib["width"]) - layout["width"]) < 0.001
        assert abs(float(page.attrib["height"]) - layout["height"]) < 0.001
        for word in page.findall(".//h:word", ns):
            x_min, x_max = float(word.attrib["xMin"]), float(word.attrib["xMax"])
            y_min, y_max = float(word.attrib["yMin"]), float(word.attrib["yMax"])
            assert 0 <= x_min <= x_max <= layout["width"]
            assert 0 <= y_min <= y_max <= layout["height"]
            if layout["top"] - 2 <= y_min and y_max <= layout["height"] - layout["bottom"] + 2:
                assert any(column_x(column) - 0.25 <= x_min and x_max <= column_x(column) + width + 0.25
                           for column in range(layout["columns"])), f"Body text crosses a column boundary: {word.attrib}"
    items = defaultdict(list)
    blocks = defaultdict(list)
    list_indents = defaultdict(set)
    for line in layout["lines"]:
        words = pdf_pages[line["page"]].findall(".//h:word", ns)
        text = "".join(run["text"] for run in line["runs"])
        blocks[line["blockID"]].append(line)
        if line.get("listItemID") is not None:
            items[line["listItemID"]].append(line)
            if line["kind"] not in ("listing", "literal"):
                list_indents[line["listID"]].add(line["indent"])
        if not text.strip():
            continue  # Empty verbatim rows still participate in fragment checks.
        first_word = text.split()[0]
        marker = line.get("marker")
        first_x = marker["x"] if marker else line["x"]
        if marker:
            first_word = marker["text"]
        starts = [word for word in words if ("".join(word.itertext()).split() or [None])[0] == first_word
                  and abs(float(word.attrib["xMin"]) - first_x) < 0.05
                  and float(word.attrib["yMin"]) <= line["baseline"] <= float(word.attrib["yMax"])]
        assert len(starts) == 1, f"Painted text edge differs from the hanging indent in {pdf}: {first_word!r}"
        if line["kind"] in ("listing", "literal"):
            exact = [word for word in starts if "".join(word.itertext()) == text
                     and abs(float(word.attrib["xMax"]) - line["x"] - line["width"]) < 0.05]
            assert len(exact) == 1, f"Verbatim whitespace or width differs in the PDF: {text!r}"
        if marker := line.get("marker"):
            # A marker and its first text line share one ActualText span. Its
            # left and right bounds confirm the painted marker and text edge.
            expected = marker["text"] + " " + text
            matches = [word for word in words if "".join(word.itertext()) == expected
                       and abs(float(word.attrib["xMin"]) - marker["x"]) < 0.05
                       and abs(float(word.attrib["xMax"]) - line["x"] - line["width"]) < 0.05
                       and float(word.attrib["yMin"]) <= line["baseline"] <= float(word.attrib["yMax"])]
            assert len(matches) == 1, f"Marker missing or misplaced in {pdf}: {marker}"
    assert all(len(indents) == 1 for indents in list_indents.values()), "Sibling hanging indents differ"
    for lines in items.values():
        assert lines[0].get("marker") is not None, "Marker detached from the start of its item"
        assert sum(line.get("marker") is not None for line in lines) == 1, "Repeated or missing item marker"
    for lines in blocks.values():
        fragments = defaultdict(list)
        for line in lines:
            fragments[(line["page"], line["column"])].append(line)
        if len(fragments) > 1:
            assert all(len(fragment) >= 2 for fragment in fragments.values()), "Single-line paragraph fragment at a region boundary"
    return {"pages": pages, "embedded_fonts": len(embedded), "positioned_lines": len(layout["lines"]),
            "used_regions": len({(line["page"], line["column"]) for line in layout["lines"]}),
            "list_items": len(items), "max_list_depth": max(line["listDepth"] for line in layout["lines"]),
            "items_crossing_regions": sum(len({(line["page"], line["column"]) for line in lines}) > 1 for lines in items.values()),
            "text_edges_match_pdf": True,
            "source_lines_preserved_in_order": True}


def verify_verbatim(layout):
    wrapped = 0
    blank = 0
    split = 0
    for source in layout["verbatimSources"]:
        rows = [line for line in layout["lines"] if line["blockID"] == source["blockID"]]
        expanded = [line.expandtabs(source["tabWidth"]) for line in source["source"].replace("\r\n", "\n").replace("\r", "\n").split("\n")]
        assert source["expandedLines"] == expanded
        for number, expected in enumerate(expanded, 1):
            fragments = [row for row in rows if row["sourceLine"] == number]
            assert [row["sourceFragment"] for row in fragments] == list(range(len(fragments)))
            assert "".join("".join(run["text"] for run in row["runs"]) for row in fragments) == expected
            wrapped += len(fragments) > 1
            blank += not expected.strip()
        boxes = [box for box in layout["verbatimFragments"] if box["blockID"] == source["blockID"]]
        assert boxes and not boxes[0]["continuesFromPrevious"] and not boxes[-1]["continuesOnNext"]
        assert all(box["continuesFromPrevious"] for box in boxes[1:])
        assert all(box["continuesOnNext"] for box in boxes[:-1])
        split += len(boxes) > 1
        for box in boxes:
            assert layout["top"] <= box["top"]
            assert box["top"] + box["height"] <= layout["height"] - layout["bottom"] + 0.00001
            fragment = [row for row in rows if row["page"] == box["page"] and row["column"] == box["column"]]
            assert abs(box["height"] - 16 - sum(row["leading"] for row in fragment)) < 0.00001
            for index, row in enumerate(fragment):
                text = "".join(run["text"] for run in row["runs"])
                assert all(run["style"] == "code" for run in row["runs"])
                assert row["kind"] == source["kind"]
                assert abs(row["baseline"] - box["top"] - 8 - row["size"] - index * row["leading"]) < 0.00001
                assert abs(row["x"] - box["x"] - 8 - (8 if row["sourceFragment"] else 0)) < 0.00001
                assert row["x"] + row["width"] <= box["x"] + box["width"] - 8 + 0.00001
    return {"blocks": len(layout["verbatimSources"]), "fragments": len(layout["verbatimFragments"]),
            "blocks_crossing_regions": split, "soft_wrapped_source_lines": wrapped,
            "blank_source_lines": blank, "source_whitespace_preserved": True}


def verify(directory):
    metrics = json.loads((directory / "metrics.json").read_text())
    specimen = verify_flow(directory / "native-specimen.pdf", metrics["layout"])
    columns = verify_flow(directory / "native-columns.pdf", metrics["columnLayout"])
    lists = verify_flow(directory / "native-lists.pdf", metrics["listLayout"])
    code = verify_flow(directory / "native-verbatim.pdf", metrics["verbatimLayout"])
    code.update(verify_verbatim(metrics["verbatimLayout"]))
    assert code["blocks"] == 3 and code["blocks_crossing_regions"] >= 1 and code["soft_wrapped_source_lines"] > 0
    assert columns["used_regions"] == 4, "Column specimen must use both columns on both pages"
    assert lists["used_regions"] == 4 and lists["max_list_depth"] == 3 and lists["items_crossing_regions"] >= 2
    probes = directory / "typography-probes.pdf"
    ns = {"h": "http://www.w3.org/1999/xhtml"}
    text = command("pdftotext", "-raw", str(probes), "-")
    (directory / "probe-extraction.txt").write_text(text)
    bbox = command("pdftotext", "-bbox-layout", str(probes), "-")
    root = ET.fromstring(bbox)
    first = metrics["probes"][0]
    matching = []
    for line in root.findall(".//h:line", ns):
        words = " ".join("".join(word.itertext()) for word in line.findall("h:word", ns))
        if words == first["text"]:
            matching.append(float(line.attrib["xMax"]) - float(line.attrib["xMin"]))
    assert len(matching) == 1, "Could not locate the kerning probe in Poppler's text geometry"
    assert abs(matching[0] - first["emittedAdvance"]) < 0.05, "PDF geometry differs from the recorded emitted advance"
    extracted = unicodedata.normalize("NFC", text)
    results = []
    for probe in metrics["probes"]:
        assert probe["text"] in text, f"Exact source text missing from PDF extraction: {probe['text']!r}"
        assert abs(probe["upstreamMeasuredWidth"] - probe["emittedAdvance"]) < 0.00001
        assert abs(probe["upstreamMeasuredWidth"] - probe["referenceShapedWidth"]) < 0.00001
        # The probe content is intentionally uncompressed. Compare every Tm
        # with independent HarfBuzz evidence, including zero-advance marks.
        actual_text = "FEFF" + probe["text"].encode("utf-16-be").hex().upper()
        spans = re.findall(rb"/ActualText <" + actual_text.encode() + rb"> >> BDC\n(.*?)\nEMC", probes.read_bytes(), re.S)
        assert len(spans) == 1, "Expected one source-text span per typography probe"
        positions = [(float(x), float(y)) for x, y in re.findall(rb"1 0 0 1 ([-\d.]+) ([-\d.]+) Tm", spans[0])]
        assert len(positions) == len(probe["glyphs"])
        scale = probe["size"] / probe["unitsPerEm"]
        origin_x = 58
        origin_y = 635 - metrics["probes"].index(probe) * 145
        pen_x = 0
        for position, glyph in zip(positions, probe["glyphs"]):
            expected = (origin_x + (pen_x + glyph["offsetX"]) * scale, origin_y + glyph["offsetY"] * scale)
            assert max(abs(a - b) for a, b in zip(position, expected)) < 0.00002, "Shaped glyph position lost in PDF emission"
            pen_x += glyph["advance"]
        results.append({
            "source": probe["text"],
            "extraction_preserves_source": unicodedata.normalize("NFC", probe["text"]) in extracted,
            "extraction_preserves_exact_source": probe["text"] in text,
            "glyph_positions_match_shaping": True,
            "measurement_minus_emitted_points": probe["upstreamMeasuredWidth"] - probe["emittedAdvance"],
            "shaping_matches_measurement": abs(probe["upstreamMeasuredWidth"] - probe["referenceShapedWidth"]) < 0.00001,
            "glyphs_with_offsets": sum(g["offsetX"] != 0 or g["offsetY"] != 0 for g in probe["glyphs"]),
            "multi_scalar_clusters": [g["clusterText"] for g in probe["glyphs"] if len(g["clusterText"]) > 1],
        })
    report = {"specimen": specimen, "columns": columns, "lists": lists, "verbatim": code,
              "poppler_kerning_probe_advance": matching[0], "probes": results}
    (directory / "verification.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
