#!/usr/bin/env python3
"""Check embedding, geometry, exact extraction, and independently shaped glyph positions."""
import json
from collections import defaultdict
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unicodedata
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pypdf import PdfReader
from pypdf.generic import NullObject, ContentStream


def command(*args):
    return subprocess.check_output(args, text=True)


def verify_flow(pdf, layout, expected_pages=2, expected_fonts=4):
    info = command("pdfinfo", str(pdf))
    pages = int(re.search(r"^Pages:\s+(\d+)", info, re.M).group(1))
    assert pages == max(line["page"] for line in layout["lines"]) + 1
    assert expected_pages is None or pages == expected_pages, f"Unexpected page count in {pdf}: {pages}"
    reader = PdfReader(str(pdf), strict=True)
    assert reader.page_labels == layout["pageLabels"], f"Viewer labels differ from printed labels in {pdf}"
    assert "/PageLabels" in reader.trailer["/Root"]
    fonts = command("pdffonts", str(pdf))
    embedded = [line for line in fonts.splitlines() if re.search(r"\byes\s+yes\s+yes\s+\d+\s+\d+\s*$", line)]
    assert len(embedded) == expected_fonts, f"Expected {expected_fonts} embedded, subset, Unicode-mapped fonts:\n{fonts}"
    width = (layout["width"] - layout["left"] - layout["right"] - (layout["columns"] - 1) * layout["columnGap"]) / layout["columns"]
    frames = {frame["page"]: frame for frame in layout.get("pageFrames", [])}
    def page_left(page):
        return frames.get(page, {}).get("left", layout["left"])
    def page_right(page):
        return frames.get(page, {}).get("right", layout["right"])
    def column_x(column, page):
        return page_left(page) + column * (width + layout["columnGap"])
    extracted = [" ".join(page.split()) for page in command("pdftotext", "-raw", str(pdf), "-").split("\f")]
    cursors = [0] * pages
    for line in layout["lines"]:
        assert 0 <= line["column"] < layout["columns"]
        span = line.get("spansColumns", False)
        origin = page_left(line["page"]) if span else column_x(line["column"], line["page"])
        measure = layout["width"] - layout["left"] - layout["right"] if span else width
        assert abs(line["x"] - origin - line["indent"]) < 0.00001
        assert abs(line["availableWidth"] + line["indent"] + line["rightInset"] - measure) < 0.00001
        assert line["width"] <= line["availableWidth"] + 0.001
        assert layout["top"] <= line["baseline"] < layout["height"] - layout["bottom"]
        expected = " ".join("".join(run.get("sourceText", run["text"]) for run in line["runs"]).split())
        if marker := line.get("marker"):
            assert abs(marker["x"] + marker["width"] + 8 - line["x"]) < 0.00001
            assert marker["x"] >= column_x(line["column"], line["page"]) - 0.00001
            expected = marker["text"] + " " + expected
        found = extracted[line["page"]].find(expected, cursors[line["page"]])
        assert found >= 0, f"Source line missing or out of order in {pdf}: {expected!r}"
        cursors[line["page"]] = found + len(expected)
    ns = {"h": "http://www.w3.org/1999/xhtml"}
    bbox = ET.fromstring(command("pdftotext", "-bbox-layout", str(pdf), "-"))
    pdf_pages = bbox.findall(".//h:page", ns)
    for page_index, page in enumerate(pdf_pages):
        assert abs(float(page.attrib["width"]) - layout["width"]) < 0.001
        assert abs(float(page.attrib["height"]) - layout["height"]) < 0.001
        for word in page.findall(".//h:word", ns):
            x_min, x_max = float(word.attrib["xMin"]), float(word.attrib["xMax"])
            y_min, y_max = float(word.attrib["yMin"]), float(word.attrib["yMax"])
            assert 0 <= x_min <= x_max <= layout["width"]
            assert 0 <= y_min <= y_max <= layout["height"]
            if layout["top"] - 2 <= y_min and y_max <= layout["height"] - layout["bottom"] + 2:
                page_area = next((area for area in layout["pageFootnoteAreas"] if area["page"] == page_index and area["top"] - 2 <= y_min), None)
                if page_area:
                    assert page_left(page_index) - 0.25 <= x_min <= x_max <= layout["width"] - page_right(page_index) + 0.25
                else:
                    assert any(column_x(column, page_index) - 0.25 <= x_min and x_max <= column_x(column, page_index) + width + 0.25
                               for column in range(layout["columns"])), f"Body text crosses a column boundary: {word.attrib}"
    items = defaultdict(list)
    blocks = defaultdict(list)
    list_indents = defaultdict(set)
    for line in layout["lines"]:
        words = pdf_pages[line["page"]].findall(".//h:word", ns)
        text = "".join(run.get("sourceText", run["text"]) for run in line["runs"])
        blocks[line["blockID"]].append(line)
        if line.get("listItemID") is not None:
            items[line["listItemID"]].append(line)
            if line["kind"] not in ("listing", "literal", "image", "table"):
                list_indents[line["listID"]].add(line["indent"])
        if not text.strip():
            continue  # Empty verbatim rows still participate in fragment checks.
        first_word = text.split()[0]
        marker = line.get("marker")
        first_x = marker["x"] if marker else line["x"]
        if marker:
            first_word = marker["text"].split()[0]
        first_words = {first_word}
        first_baseline = line["baseline"]
        last_baseline = line["baseline"]
        if any(run.get("footnote") for run in line["runs"]):
            # Poppler can separate a raised numeral from the adjoining word.
            # Check its emitted size/position separately in verify_footnotes.
            if not marker:
                first_words.add(line["runs"][0]["text"].split()[0])
                if line["runs"][0].get("footnote"):
                    first_baseline -= line["size"] * 0.3
            if line["runs"][-1].get("footnote"):
                last_baseline -= line["size"] * 0.3
        starts = [word for word in words if ("".join(word.itertext()).split() or [None])[0] in first_words
                  and abs(float(word.attrib["xMin"]) - first_x) < 0.05
                  and float(word.attrib["yMin"]) <= first_baseline <= float(word.attrib["yMax"])]
        assert len(starts) == 1, f"Painted text edge differs from the hanging indent in {pdf}: {first_word!r}"
        if not marker:
            ends = [word for word in words if abs(float(word.attrib["xMax"]) - line["x"] - line["width"]) < 0.05
                    and float(word.attrib["yMin"]) <= last_baseline <= float(word.attrib["yMax"])]
            assert ends, f"Painted text width differs from measurement in {pdf}: {text!r}"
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
        if lines[0]["kind"] not in ("table", "footnote") and len(fragments) > 1:
            assert all(len(fragment) >= 2 for fragment in fragments.values()), "Single-line paragraph fragment at a region boundary"
    return {"pages": pages, "embedded_fonts": len(embedded), "positioned_lines": len(layout["lines"]),
            "used_regions": len({(line["page"], line["column"]) for line in layout["lines"]}),
            "list_items": len(items), "max_list_depth": max(line["listDepth"] for line in layout["lines"]),
            "items_crossing_regions": sum(len({(line["page"], line["column"]) for line in lines}) > 1 for lines in items.values()),
            "viewer_labels_match_printed_labels": True,
            "text_edges_match_pdf": True,
            "source_lines_preserved_in_order": True}


def verify_bibliography(pdf, layout):
    result = verify_flow(pdf, layout, expected_pages=None)
    result.update(verify_navigation(pdf, layout))
    result.update(verify_footnotes(pdf, layout, standard=False))
    entries = layout["bibliographyEntries"]
    assert [entry.get("key") for entry in entries] == ["knuth:1984", "lamport", "bringhurst", "unicode", None, "iso", "w3c", "docbook", "asciidoc"]
    assert [entry.get("label") for entry in entries[:5]] == ["[Knuth 1984]", "[2]", "[Bringhurst]", "[Unicode]", None]
    destinations = {item["id"]: item for item in layout["destinations"]}
    frames = {item["page"]: item for item in layout["pageFrames"]}
    width = (layout["width"]-layout["left"]-layout["right"]-(layout["columns"]-1)*layout["columnGap"])/layout["columns"]
    groups = defaultdict(list)
    painted = defaultdict(list)
    for number, page in enumerate(PdfReader(str(pdf), strict=True).pages):
        def visit(text, cm, tm, font, size):
            painted[number].append((text.strip(), tm[4], tm[5], size))
        page.extract_text(visitor_text=visit)
    for entry in entries:
        lines = [layout["lines"][index] for index in entry["lineIndices"]]
        assert lines and all(line["kind"] == "bibliography" for line in lines)
        assert lines[0].get("marker",{}).get("text") == entry.get("label")
        assert all(not line.get("marker") for line in lines[1:]), "A bibliography label was repeated"
        for paragraph in entry["paragraphs"]:
            normalized = lambda text: " ".join(text.replace("\u00ad", "").split())
            logical = lambda runs: "".join(run.get("sourceText", run["text"]) for run in runs)
            actual = " ".join(logical(line["runs"]) for line in lines if line["blockID"] == paragraph["blockID"])
            assert normalized(actual) == normalized(logical(paragraph["runs"])), "Bibliography text was lost or reordered"
        for line in lines:
            origin = frames.get(line["page"],{}).get("left",layout["left"])+line["column"]*(width+layout["columnGap"])
            groups[entry["groupID"]].append(line["x"]-origin)
        first = lines[0]
        if key := entry.get("key"):
            target = destinations[key]
            assert target["label"] == entry["label"] and target["page"] == first["page"] and target["column"] == first["column"]
            marker = first["marker"]
            assert abs(target["x"]-marker["x"]) < 0.0001
            assert any(text == marker["text"] and abs(x-marker["x"]) < 0.0001
                       and abs(y-layout["height"]+first["baseline"]) < 0.0001 and abs(size-first["size"]) < 0.0001
                       for text,x,y,size in painted[first["page"]]), "The emitted bibliography label differs in text, size, or position"
    assert all(max(indents)-min(indents) < 0.0001 for indents in groups.values()), "Bibliography hanging indents differ"
    assert len({entry["groupID"] for entry in entries}) == 2
    assert sum(len(entry["paragraphs"]) > 1 for entry in entries) == 2
    assert any(link["target"] == {"kind":"internalID","value":"knuth:1984"} for link in layout["links"])
    result.update({"entries":len(entries),"bibliography_lists":len(groups),"authored_labels_and_source_order_preserved":True,
                   "paragraph_continuations_share_hanging_indent":True,"painted_labels_checked":True})
    return result


def verify_csl(directory):
    metrics = json.loads((directory / "csl-metrics.json").read_text())
    report = {}
    class Entries(HTMLParser):
        def __init__(self, note_definitions=False):
            super().__init__(); self.depth = 0; self.current = []; self.entries = []; self.ids = []
            self.note_definitions = note_definitions
        def handle_starttag(self, tag, attrs):
            attrs = dict(attrs)
            if self.depth: self.depth += 1
            elif (tag == "div" and attrs.get("id", "").startswith("_footnotedef_") if self.note_definitions
                  else "csl-entry" in attrs.get("class", "").split()):
                self.depth = 1; self.current = []; self.ids.append(attrs.get("id"))
        def handle_endtag(self, tag):
            if self.depth:
                self.depth -= 1
                if not self.depth: self.entries.append("".join(self.current))
        def handle_data(self, data):
            if self.depth: self.current.append(data)
    normalize = lambda text: " ".join(text.split())
    for name,layout in metrics.items():
        pdf = directory / (name+".pdf")
        result = verify_flow(pdf,layout,expected_pages=None,expected_fonts=4)
        result.update(verify_navigation(pdf,layout))
        result.update(verify_footnotes(pdf,layout,standard=False))
        semantic = []
        for entry in layout["bibliographyEntries"]:
            body = " ".join("".join(run.get("sourceText",run["text"]) for run in paragraph["runs"]) for paragraph in entry["paragraphs"])
            semantic.append(normalize((entry.get("label","")+" "+body).strip()))
        html = Entries(); html.feed((directory/(name+".html")).read_text())
        xml = ET.parse(directory/(name+".xml"))
        db = {"d":"http://docbook.org/ns/docbook"}
        docbook = [normalize("".join(entry.itertext())) for entry in xml.findall(".//d:bibliomixed",db)]
        assert [normalize(text) for text in html.entries] == semantic, "HTML CSL content differs from PDF semantics"
        assert docbook == semantic, "DocBook CSL content differs from PDF semantics"
        all_ids = [node.attrib["{http://www.w3.org/XML/1998/namespace}id"] for node in xml.iter() if "{http://www.w3.org/XML/1998/namespace}id" in node.attrib]
        ids = set(all_ids)
        assert len(ids) == len(all_ids), "Duplicate DocBook XML IDs"
        for link in xml.findall(".//d:link",db):
            if "linkend" in link.attrib: assert link.attrib["linkend"] in ids
        assert not any(list(node) or (node.text or "").strip() for node in xml.findall(".//d:xref",db)), "DocBook xref must have no content"
        notes = Entries(note_definitions=True); notes.feed((directory/(name+".html")).read_text())
        expected_notes = [normalize(" ".join("".join(run["text"] for run in line) for line in source["lines"])) for source in layout["footnoteSources"]]
        assert notes.ids == ["_footnotedef_"+str(source["number"]) for source in layout["footnoteSources"]]
        html_notes = [normalize(text).split(". ", 1)[1] for text in notes.entries]  # Omit the numbered backlink.
        docbook_notes = [normalize("".join(note.itertext())) for note in xml.findall(".//d:footnote",db)]
        assert html_notes == expected_notes, "HTML note content differs from PDF semantics"
        assert docbook_notes == expected_notes, "DocBook note content differs from PDF semantics"
        result.update({"entries":len(semantic),"html_docbook_pdf_entry_text_matches":True,
                       "html_docbook_pdf_note_text_matches":True,"docbook_links_resolve":True})
        report[name] = result
    return report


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


def fingerprint(data):
    value = 0xcbf29ce484222325
    for byte in data:
        value = ((value ^ byte) * 0x100000001b3) & 0xffffffffffffffff
    return format(value, "x")


def read_pnm(path):
    data = path.read_bytes()
    position = 0
    def token():
        nonlocal position
        while data[position] in b" \t\r\n" or data[position] == 35:
            if data[position] == 35:
                position = data.index(b"\n", position)
            else:
                position += 1
        start = position
        while data[position] not in b" \t\r\n":
            position += 1
        return data[start:position]
    magic, width, height, maximum = token(), int(token()), int(token()), int(token())
    assert magic in (b"P5", b"P6") and maximum == 255
    position += 2 if data[position:position + 2] == b"\r\n" else 1
    samples = data[position:]
    channels = 3 if magic == b"P6" else 1
    assert len(samples) == width * height * channels
    return width, height, channels, samples


def verify_images(directory, layout):
    pdf = directory / "native-images.pdf"
    assets = {asset["key"]: asset for asset in layout["imageAssets"]}
    placements = layout["images"]
    assert len(assets) == 5 and len(placements) == 7
    for image in placements:
        asset = assets[image["assetKey"]]
        assert abs(image["width"] / image["height"] - asset["pixelWidth"] / asset["pixelHeight"]) < 0.000001
        assert image["regionX"] - 0.00001 <= image["x"]
        assert image["x"] + image["width"] <= image["regionX"] + image["regionWidth"] + 0.00001
        offset = {"left": 0, "center": (image["regionWidth"] - image["width"]) / 2,
                  "right": image["regionWidth"] - image["width"]}[image["alignment"]]
        assert abs(image["x"] - image["regionX"] - offset) < 0.00001
        assert layout["top"] <= image["top"]
        assert image["top"] + image["height"] + (6 + image["captionHeight"] if image["captionHeight"] else 0) <= layout["height"] - layout["bottom"] + 0.00001
        captions = [line for line in layout["lines"] if line["blockID"] == image["blockID"]]
        assert all(line["page"] == image["page"] and line["column"] == image["column"] for line in captions)
        for index, line in enumerate(captions):
            assert abs(line["baseline"] - image["captionTop"] - index * line["leading"] - line["size"]) < 0.00001
        expected = json.loads((Path(asset["sourcePath"]).parent / "expected-pixels.json").read_text())[Path(asset["sourcePath"]).name]
        assert asset["dataFingerprint"] == expected["dataFingerprint"], "Decoded image colors differ from the independent source fixture"
        assert asset.get("maskFingerprint") == expected.get("maskFingerprint")
    rows = [line.split() for line in command("pdfimages", "-list", str(pdf)).splitlines()[2:] if line.strip()]
    objects = {}
    cursor = 0
    with tempfile.TemporaryDirectory(prefix="native-image-check-") as temporary:
        prefix = Path(temporary) / "samples"
        command("pdfimages", "-j", str(pdf), str(prefix))
        def extracted(row):
            files = list(prefix.parent.glob(f"samples-{int(row[1]):03d}.*"))
            assert len(files) == 1
            return files[0]
        for image in placements:
            row = rows[cursor]
            asset = assets[image["assetKey"]]
            assert row[2] == "image" and int(row[0]) == image["page"] + 1
            assert (int(row[3]), int(row[4])) == (asset["pixelWidth"], asset["pixelHeight"])
            assert abs(float(row[12]) - asset["pixelWidth"] * 72 / image["width"]) <= 1
            assert abs(float(row[13]) - asset["pixelHeight"] * 72 / image["height"]) <= 1
            object_id = (int(row[10]), int(row[11]))
            assert objects.setdefault(asset["key"], object_id) == object_id, "Repeated images were not reused"
            file = extracted(row)
            if asset["format"] == "jpeg":
                assert file.suffix == ".jpg" and fingerprint(file.read_bytes()) == asset["dataFingerprint"]
            else:
                width, height, channels, samples = read_pnm(file)
                assert channels == 3 and fingerprint(samples) == asset["dataFingerprint"], "Embedded PNG pixels changed"
            cursor += 1
            if asset.get("maskFingerprint"):
                mask = rows[cursor]
                assert mask[2] == "smask"
                width, height, channels, samples = read_pnm(extracted(mask))
                assert (width, height) == (asset["pixelWidth"], asset["pixelHeight"])
                if channels == 3:
                    assert samples[::3] == samples[1::3] == samples[2::3]
                    samples = samples[::3]
                assert fingerprint(samples) == asset["maskFingerprint"], "Embedded alpha mask changed"
                cursor += 1
        assert cursor == len(rows)
        assert len(set(objects.values())) == len(assets), "Distinct images reused one PDF object"
        xml = Path(temporary) / "geometry"
        command("pdftohtml", "-xml", "-hidden", "-zoom", "1", "-q", str(pdf), str(xml))
        painted = [(int(page.attrib["number"]) - 1, image)
                   for page in ET.parse(xml.with_suffix(".xml")).getroot().findall("page") for image in page.findall("image")]
        assert len(painted) == len(placements)
        for expected, (page, actual) in zip(placements, painted):
            assert page == expected["page"]
            for name, attribute in [("x", "left"), ("top", "top"), ("width", "width"), ("height", "height")]:
                assert abs(float(actual.attrib[attribute]) - expected[name]) <= 1.1, "Image placement differs in the PDF"
    return {"placements": len(placements), "unique_images": len(assets),
            "alpha_placements": sum(assets[image["assetKey"]].get("maskFingerprint") is not None for image in placements),
            "pixels_masks_and_jpeg_bytes_preserved": True, "image_positions_match_pdf": True}


def verify_tables(layout):
    sources = layout["tableSources"]
    assert len(sources) == 3
    repeated = 0
    wrapped = 0
    def normalized(text):
        return " ".join(text.split())
    for source in sources:
        rows = [row for row in layout["tableRows"] if row["blockID"] == source["blockID"]]
        primary = [row for row in rows if not row["repeatedHeader"]]
        assert [row["sourceRow"] for row in primary] == list(range(len(source["rows"])))
        regions = defaultdict(list)
        for row in rows:
            regions[(row["page"], row["column"])].append(row)
            assert layout["top"] <= row["top"]
            assert row["top"] + row["height"] <= layout["height"] - layout["bottom"] + 0.00001
            assert row["isHeader"] == (row["sourceRow"] < source["headerRowCount"])
            assert not row["repeatedHeader"] or row["isHeader"]
            repeated += row["repeatedHeader"]
            assert len(row["cells"]) == len(source["weights"])
            x = row["x"]
            for index, cell in enumerate(row["cells"]):
                assert abs(cell["x"] - x) < 0.00001
                assert abs(cell["width"] / row["width"] - source["weights"][index] / sum(source["weights"])) < 0.00001
                lines = [layout["lines"][number] for number in cell["lineIndices"]]
                assert lines
                wrapped += len(lines) > 1 and not row["repeatedHeader"]
                # A line breaker may split an oversized word at a grapheme.
                actual = "".join("".join(run["text"] for run in line["runs"]) for line in lines)
                expected = source["rows"][row["sourceRow"]][index]
                assert "".join(actual.split()) == "".join(expected.split()), "Table cell source text changed"
                spare_height = row["height"] - 12 - len(lines) * 15
                shift_y = {"top": 0, "middle": spare_height / 2, "bottom": spare_height}[cell["verticalAlignment"]]
                for offset, line in enumerate(lines):
                    assert line["kind"] == "table" and line["blockID"] == source["blockID"]
                    assert line["page"] == row["page"] and line["column"] == row["column"]
                    assert abs(line["baseline"] - row["top"] - 6 - shift_y - offset * 15 - 10) < 0.00001
                    spare = cell["width"] - 12 - line["width"]
                    shift = {"left": 0, "center": spare / 2, "right": spare}[cell["alignment"]]
                    assert abs(line["x"] - cell["x"] - 6 - shift) < 0.00001
                    assert line["x"] >= cell["x"] + 6 - 0.00001
                    assert line["x"] + line["width"] <= cell["x"] + cell["width"] - 6 + 0.00001
                x += cell["width"]
            assert abs(x - row["x"] - row["width"]) < 0.00001
        for number, group in enumerate(regions.values()):
            headers = source["headerRowCount"]
            assert [row["sourceRow"] for row in group[:headers]] == list(range(headers))
            assert all(row["repeatedHeader"] == (number > 0) for row in group[:headers])
            assert len(group) > headers or headers == len(source["rows"]), "Orphan table header"
            for previous, following in zip(group, group[1:]):
                assert abs(previous["top"] + previous["height"] - following["top"]) < 0.00001
        captions = [line for line in layout["lines"] if line["blockID"] == source["blockID"] - 1 and line["kind"] == "caption"]
        if captions:
            assert all(line["page"] == rows[0]["page"] and line["column"] == rows[0]["column"] for line in captions)
    assert repeated >= 2 and wrapped > 0
    return {"tables": len(sources), "data_rows": sum(len(source["rows"]) - source["headerRowCount"] for source in sources),
            "repeated_header_rows": repeated, "wrapped_cells": wrapped,
            "atomic_rows_and_header_groups": True, "source_cells_preserved": True,
            "cell_padding_and_alignment_checked": True}


def verify_styling(directory, layout):
    pdf = directory / "native-styled.pdf"
    roles = {"paragraph": 10, "title": 22, "heading": 13}
    for line in layout["lines"]:
        if line["kind"] in roles:
            assert line["size"] == roles[line["kind"]]
        assert abs(line["leading"] / line["size"] - 1.45) < 0.00001
    with tempfile.TemporaryDirectory(prefix="native-style-check-") as temporary:
        xml = Path(temporary) / "colors"
        command("pdftohtml", "-xml", "-hidden", "-zoom", "1", "-q", str(pdf), str(xml))
        root = ET.parse(xml.with_suffix(".xml")).getroot()
        colors = {font.attrib["color"].lower() for font in root.findall(".//fontspec")}
        assert {"#243447", "#94552d", "#586579"}.issubset(colors), f"XAD colors missing from painted PDF: {colors}"
    document = directory / "native-document.pdf"
    raw = command("pdftotext", "-raw", str(document), "-")
    assert "ASCIIDOC / NATIVE PDF PROTOTYPE" not in raw
    assert "SEMANTIC FLOW / EMBEDDED NOTO FONTS" not in raw
    assert "Tables in the flow" not in raw and "A document, styled" in " ".join(raw.split())
    verify_flow(document, layout, expected_pages=None)
    return {"xad_sizes_and_leading_measured": True, "xad_colors_painted": True,
            "document_cli_emits_only_requested_content": True}


def verify_navigation(pdf, layout):
    reader = PdfReader(str(pdf), strict=True)
    destinations = {item["id"]: item for item in layout["destinations"]}
    objects = {item["object"]["id"]: item for item in layout["registeredObjects"]}
    notes = {item["id"]: item for item in layout["noteDestinations"]}
    def reference(value):
        return value.idnum if hasattr(value, "idnum") else value.indirect_reference.idnum
    def destination(actual, expected):
        assert reference(actual[0]) == reference(reader.pages[expected["page"]])
        assert actual[1] == "/XYZ"
        assert abs(float(actual[2]) - expected["x"]) < 0.0001
        assert abs(float(actual[3]) - layout["height"] + expected["top"]) < 0.0001
        assert isinstance(actual[4], NullObject)
    annotations = 0
    for number, page in enumerate(reader.pages):
        expected = [link for link in layout["links"] if link["page"] == number]
        actual = page.get("/Annots", [])
        assert len(actual) == len(expected), "Missing or unexpected link annotation"
        for value, link in zip(actual, expected):
            value = value.get_object()
            assert value["/Subtype"] == "/Link" and list(value["/Border"]) == [0, 0, 0]
            rect = [link["x"], layout["height"] - link["top"] - link["height"],
                    link["x"] + link["width"], layout["height"] - link["top"]]
            assert max(abs(float(a) - b) for a, b in zip(value["/Rect"], rect)) < 0.0001
            assert 0 <= rect[0] < rect[2] <= layout["width"] + 0.0001
            assert 0 <= rect[1] < rect[3] <= layout["height"] + 0.0001
            if link["target"]["kind"] == "uri":
                assert value["/A"]["/S"] == "/URI" and value["/A"]["/URI"] == link["target"]["value"]
                assert "/Dest" not in value
            else:
                assert "/A" not in value
                kind = link["target"]["kind"]
                target = {"registryID": objects, "internalID": destinations, "footnote": notes, "footnoteBacklink": notes}[kind]
                key = ("back-" if kind == "footnoteBacklink" else "") + link["target"]["value"]
                destination(value["/Dest"], target[key])
            annotations += 1
    flattened = []
    def flatten(items, parent=None):
        last = None
        for item in items:
            if isinstance(item, list):
                assert last is not None
                flatten(item, last)
            else:
                last = len(flattened)
                flattened.append({"title": item.title, "parent": parent,
                                  "page": reader.get_destination_page_number(item),
                                  "x": float(item.left), "top": layout["height"] - float(item.top)})
    flatten(reader.outline)
    assert len(flattened) == len(layout["bookmarks"])
    for actual, expected in zip(flattened, layout["bookmarks"]):
        for key in ("title", "parent", "page"):
            assert actual[key] == expected.get(key), f"Bookmark hierarchy/title/destination changed: {key}"
        for key in ("x", "top"):
            assert abs(actual[key] - expected[key]) < 0.0001
    root = reader.trailer["/Root"].get("/Outlines")
    if flattened:
        assert root is not None and root.get_object()["/Count"] == len(flattened)
        seen = set()
        def siblings(first, parent):
            previous = None
            current = first
            total = 0
            last = None
            while current is not None:
                assert reference(current) not in seen, "Outline cycle or shared node"
                seen.add(reference(current))
                node = current.get_object()
                assert reference(node.raw_get("/Parent")) == reference(parent)
                assert (node.get("/Prev") is None) == (previous is None)
                if previous is not None:
                    assert reference(node.raw_get("/Prev")) == reference(previous)
                children = 0
                if node.get("/First") is not None:
                    children, child_last = siblings(node.raw_get("/First"), current)
                    assert reference(node.raw_get("/Last")) == reference(child_last)
                    assert node["/Count"] == children
                total += 1 + children
                last = current
                previous, current = current, node.get("/Next")
            return total, last
        count, last = siblings(root.get_object().raw_get("/First"), root)
        assert count == len(flattened) and reference(root.get_object().raw_get("/Last")) == reference(last)
    else:
        assert root is None
    return {"link_annotations": annotations, "bookmarks": len(flattened),
            "annotation_rectangles_and_targets_match": True, "unicode_outline_hierarchy_verified": True}


def verify_generated(layout):
    report = layout["generation"]
    assert report["stabilized"] and report["passes"] >= 2 and not report["warnings"]
    positioned = {item["object"]["id"]: item for item in layout["registeredObjects"]}
    objects = [item["object"] for item in layout["registeredObjects"]]
    expected = {"heading": ("section", [1, 2, 3, 4], "Section {}"),
                "figure": ("figure", [1, 2], "Figure {}"),
                "listing": ("sample", [1, 1], "Listing {}"),
                "table": ("table", [1, 2], "Table {}"),
                "paragraph": ("requirement", [100, 101, 102], "R{}")}
    for kind, (counter, numbers, label) in expected.items():
        selected = [item for item in objects if item["kind"] == kind]
        assert [item["number"] for item in selected] == numbers
        assert all(item["counter"] == counter for item in selected)
        assert [item["label"] for item in selected] == [label.format(n) for n in numbers]
    groups = defaultdict(list)
    for entry in layout["generatedEntries"]:
        groups[entry["listID"]].append(entry["objectID"])
        target = positioned[entry["objectID"]]
        assert entry["displayedPage"] == target["page"] + 1, "Stale generated page number"
        lines = [layout["lines"][index] for index in entry["labelLineIndices"]]
        number = layout["lines"][entry["numberLineIndex"]]
        assert lines and all(line["page"] == number["page"] and line["column"] == number["column"] for line in lines)
        assert all(line["kind"] == "generatedEntry" for line in lines)
        assert number["kind"] == "generatedPageNumber" and lines[-1]["baseline"] == number["baseline"]
        text = " ".join("".join(run["text"] for run in line["runs"]) for line in lines)
        item = target["object"]
        expected_title = item["label"] + (" " if item["kind"] == "heading" else ": ") + item["title"]
        assert "".join(text.split()) == "".join(expected_title.split())
        assert "".join(run["text"] for run in number["runs"]) == str(target["page"] + 1)
        assert number["width"] <= entry["numberColumnWidth"] + 0.0001
        for line in lines + [number]:
            assert all(run["link"] == {"kind": "registryID", "value": entry["objectID"]} for run in line["runs"])
    assert len(groups) == 5 and len(layout["generatedEntries"]) == len(objects) == 13
    for entries, kind in zip(groups.values(), ("heading", "figure", "listing", "table", "paragraph")):
        selected = [item for item in objects if item["kind"] == kind]
        if kind != "heading":
            selected.sort(key=lambda item: (item["order"], item["blockID"]))
        assert entries == [item["id"] for item in selected]
    # Hidden listing labels remain in the registry/list but not source captions.
    captions = ["".join(run["text"] for run in line["runs"]) for line in layout["lines"] if line["kind"] == "caption"]
    assert not any(text.startswith("Listing ") for text in captions)
    return {"registries": len(groups), "registered_objects": len(objects), "generated_entries": len(layout["generatedEntries"]),
            "layout_passes": report["passes"], "final_page_numbers_verified": True,
            "counter_scopes_formats_and_collection_order_verified": True}


def note_body_label(value):
    number = str(value["number"])
    label = value.get("numberLabel", number)
    return label + (". " if label == number else " ")


def verify_footnotes(pdf, layout, continued=False, standard=True):
    reader = PdfReader(str(pdf), strict=True)
    regions = defaultdict(list)
    refs = {}
    for number, page in enumerate(reader.pages):
        emitted = []
        def visit(text, cm, tm, font, size):
            emitted.append((text.strip(), tm[4], tm[5], size))
        page.extract_text(visitor_text=visit)
        for line in layout["lines"]:
            if line["page"] != number:
                continue
            for run in line["runs"]:
                if ref := run.get("footnote"):
                    assert ref["occurrenceID"] not in refs, "A footnote marker was split across lines"
                    refs[ref["occurrenceID"]] = (line, ref)
                    link = next(item for item in layout["links"] if item["target"] == run["link"])
                    expected_y = layout["height"] - line["baseline"] + line["size"] * 0.3
                    matches = [item for item in emitted if item[0] == run["text"] and abs(item[1] - link["x"]) < 0.0001
                               and abs(item[2] - expected_y) < 0.0001 and abs(item[3] - line["size"] * 0.7) < 0.0001]
                    assert len(matches) == 1, "Superscript size or baseline differs in the emitted PDF"
    sources = {source["id"]: source for source in layout["footnoteSources"]}
    sequences = defaultdict(list)
    accounted = set()
    for note in layout["footnotes"]:
        sequences[note["sequenceID"]].append(note)
        physical_region = (note["page"], note["column"])
        region = (note["page"], -1 if note.get("spansColumns") else note["column"])
        regions[region].append(note)
        rows = [layout["lines"][index] for index in note["lineIndices"]]
        assert rows and all(row["kind"] == "footnote" and (row["page"], row["column"]) == physical_region for row in rows)
        continuation = note["continuesFromPrevious"]
        assert continuation == (note["sourceStart"] > 0)
        assert len(rows) == note["sourceEnd"] - note["sourceStart"]
        assert all(row["indent"] > 0 for row in (rows if continuation else rows[1:])), "Missing hanging indent in a wrapped note"
        if continuation:
            header = layout["lines"][note["continuationLineIndex"]]
            assert header["kind"] == "footnote" and (header["page"], header["column"]) == physical_region and header["indent"] == 0
            label = header["runs"][0]
            assert any(word in label["text"] for word in ("continued", "cont.", "+"))
        else:
            assert note.get("continuationLineIndex") is None and rows[0]["indent"] == 0
            label = rows[0]["runs"][0]
            assert label["text"] == note_body_label(note)
        assert label["link"] == {"kind": "footnoteBacklink", "value": note["backlinkReferenceID"]}
        actual = []
        for index, row in enumerate(rows):
            runs = row["runs"]
            if note["sourceStart"] == 0 and index == 0:
                runs = runs[1:]
            actual.append(runs)
        assert actual == sources[note["id"]]["lines"][note["sourceStart"]:note["sourceEnd"]], "A fragment changed its measured source lines or link/style metadata"
        for occurrence in note["referenceIDs"]:
            line, ref = refs[occurrence]
            assert line["page"] == note["page"] and (note.get("spansColumns") or line["column"] == note["column"])
            assert ref["noteID"] == note["id"] and ref["number"] == note["number"]
            assert occurrence not in accounted
            accounted.add(occurrence)
    assert accounted == set(refs), "Missing note body for a reference"
    for (page, column), group in regions.items():
        assert len({note["id"] for note in group}) == len(group), "A named note body was repeated in one region"
        top = min(note["separatorTop"] for note in group) - 3
        body_lines = [line for line in layout["lines"] if line["page"] == page and (column == -1 or line["column"] == column) and line["kind"] != "footnote"]
        assert all(line["baseline"] + line["leading"] - line["size"] <= top + 0.00001 for line in body_lines), "Body text overlaps the note sink"
        if body_lines or any(box["page"] == page and (column == -1 or box["column"] == column) for box in layout["images"]):
            assert layout["height"] - layout["bottom"] - top <= layout["footnoteMaximumFraction"] * (layout["height"] - layout["top"] - layout["bottom"]) + 0.00001
        for box in layout["images"] + layout["tableRows"] + layout["verbatimFragments"]:
            if box["page"] == page and (column == -1 or box["column"] == column):
                assert box["top"] + box["height"] <= top + 0.00001, "A block overlaps the note sink"
        assert abs(group[-1]["top"] + group[-1]["height"] - layout["height"] + layout["bottom"]) < 0.00001
        local = [int(note["referenceIDs"][0].split("-")[-1]) for note in group if note["referenceIDs"]]
        assert local == sorted(local)
    splits = 0
    for sequence, fragments in sequences.items():
        assert fragments[0]["sourceStart"] == 0 and not fragments[0]["continuesFromPrevious"]
        assert fragments[-1]["sourceEnd"] == len(sources[fragments[0]["id"]]["lines"]) and not fragments[-1]["continuesOnNext"]
        assert fragments[0]["backlinkReferenceID"] == sequence
        for index, fragment in enumerate(fragments):
            assert fragment["sequenceID"] == sequence and fragment["backlinkReferenceID"] == sequence
            assert fragment["continuesFromPrevious"] == (index > 0)
            assert fragment["continuesOnNext"] == (index + 1 < len(fragments))
            if len(fragments) > 1:
                assert fragment["sourceEnd"] - fragment["sourceStart"] >= 2, "A split left a single-line note fragment"
            if index > 0:
                assert fragments[index - 1]["sourceEnd"] == fragment["sourceStart"], "Lost or repeated note source lines"
                assert (fragments[index - 1]["page"], fragments[index - 1]["column"]) < (fragment["page"], fragment["column"])
        splits += len(fragments) > 1
    wide = any(note.get("spansColumns") for note in layout["footnotes"])
    body_regions = {(line["page"], -1 if wide else line["column"]) for line in layout["lines"] if line["kind"] != "footnote"}
    note_only = set(regions) - body_regions
    if continued:
        assert splits > 0 and note_only and any(note["column"] == 1 and note["continuesFromPrevious"] for note in layout["footnotes"])
        assert any(note["continuesFromPrevious"] and note["referenceIDs"] for note in layout["footnotes"]), "Named reuse restarted an active continuation"
        assert any(note["page"] > 0 for note in layout["footnotes"])
    elif standard:
        assert len(sources) == 7 and len([note for note in layout["footnotes"] if note["id"] == "1"]) == 3
    return {"footnote_fragments": len(layout["footnotes"]), "references": len(refs), "note_regions": len(regions),
            "split_sequences": splits, "note_only_regions": len(note_only), "complete_source_coverage_in_order": True,
            "no_body_note_overlap": True, "superscript_positions_verified_in_pdf": True,
            "same_region_reuse_and_cross_region_repetition_verified": True}


def verify_endnotes(pdf, layout, standard=True):
    assert layout["notePlacement"] in ("document-endnotes", "section-endnotes")
    assert not layout["footnotes"] and not layout["footnoteSources"], "Endnotes reserved a bottom note area"
    sources = {source["blockID"]: source for source in layout["endnoteSources"]}
    references = {}
    for index, line in enumerate(layout["lines"]):
        for run in line["runs"]:
            if ref := run.get("footnote"):
                assert ref["occurrenceID"] not in references
                references[ref["occurrenceID"]] = (index, line, ref)
    destinations = {target["id"]: target for target in layout["noteDestinations"]}
    groups = defaultdict(list)
    accounted = set()
    spanning = 0
    for note in layout["endnotes"]:
        entry = note["entry"]
        groups[entry["scopeID"]].append(note)
        rows = [layout["lines"][index] for index in note["lineIndices"]]
        assert rows and all(row["kind"] == "endnote" and row["blockID"] == note["blockID"] for row in rows)
        first = rows[0]
        label = first["runs"][0]
        assert label["text"] == note_body_label(entry)
        assert label["link"] == {"kind": "footnoteBacklink", "value": entry["backlinkReferenceID"]}
        assert entry["backlinkReferenceID"] == entry["referenceIDs"][0]
        actual = []
        for index, row in enumerate(rows):
            runs = row["runs"][1:] if index == 0 else row["runs"]
            actual.extend(run["text"] for run in runs)
        expected = "".join(run["text"] for run in sources[note["blockID"]]["runs"])
        assert "".join("".join(actual).split()) == "".join(expected.split()), "Lost or reordered endnote source"
        assert len([run for row in rows for run in row["runs"] if run.get("link", {}).get("kind") == "footnoteBacklink"]) == 1
        for occurrence in entry["referenceIDs"]:
            index, line, reference = references[occurrence]
            assert occurrence not in accounted and index < note["lineIndices"][0]
            accounted.add(occurrence)
            assert reference["noteID"] == entry["noteID"] and reference["number"] == entry["number"]
            target = destinations[occurrence]
            assert target["blockID"] == note["blockID"] and (target["page"], target["column"], target["x"]) == (first["page"], first["column"], first["x"])
        regions = {(row["page"], row["column"]) for row in rows}
        spanning += len(regions) > 1
    assert accounted == set(references), "An endnote reference has no collected entry"
    for scope, notes in groups.items():
        entries = [note["entry"] for note in notes]
        assert len({entry["noteID"] for entry in entries}) == len(entries), "A named note appeared twice in one scope"
        assert [entry["number"] for entry in entries] == sorted(entry["number"] for entry in entries)
        heading = entries[0]["headingBlockID"]
        heading_indices = [index for index, line in enumerate(layout["lines"]) if line["blockID"] == heading]
        assert heading_indices and all(layout["lines"][index]["kind"] == "heading" for index in heading_indices)
        assert "".join("".join(run["text"] for run in layout["lines"][index]["runs"]) for index in heading_indices) == "Notes"
        assert max(heading_indices) < notes[0]["lineIndices"][0]
        if layout["notePlacement"] == "document-endnotes":
            assert scope == "document" and all(entry.get("scopeBlockID") is None for entry in entries)
            last_body = max(index for index, line in enumerate(layout["lines"]) if line["kind"] != "endnote" and line["blockID"] != heading)
            assert last_body < min(heading_indices), "Document endnotes preceded body content"
        else:
            owner = entries[0].get("scopeBlockID")
            source_scopes = [obj for obj in layout["registeredObjects"] if obj["object"]["kind"] == "heading" and obj["object"]["level"] == 1]
            if owner is None:
                boundary = min(index for index, line in enumerate(layout["lines"]) if line["blockID"] in {obj["object"]["blockID"] for obj in source_scopes})
            else:
                owner_index = next(index for index, obj in enumerate(source_scopes) if obj["object"]["blockID"] == owner)
                later = source_scopes[owner_index + 1:]
                boundary = next((index for index, line in enumerate(layout["lines"]) if later and line["blockID"] == later[0]["object"]["blockID"]), len(layout["lines"]))
            assert max(index for note in notes for index in note["lineIndices"]) < boundary, "Section notes crossed their scope boundary"
        # Every wrapped body uses the same hanging text edge within the group.
        text_edges = [layout["lines"][index]["indent"] for note in notes for index in note["lineIndices"][1:]]
        assert text_edges and max(text_edges) - min(text_edges) < 0.00001
    objects = {obj["object"]["id"]: obj for obj in layout["registeredObjects"]}
    for entry in layout["generatedEntries"]:
        assert entry["displayedPage"] == objects[entry["objectID"]]["page"] + 1
    assert all(item["title"] != "Notes" for item in layout["bookmarks"])
    if standard:
        assert spanning > 0 and len(sources) == (5 if layout["notePlacement"] == "document-endnotes" else 6)
        assert len(groups) == (1 if layout["notePlacement"] == "document-endnotes" else 3)
    return {"endnote_entries": len(layout["endnotes"]), "collections": len(groups), "references": len(references),
            "entries_crossing_regions": spanning, "complete_source_coverage_in_order": True,
            "scope_boundaries_and_named_reuse_verified": True, "final_contents_pages_verified": True}


def verify_note_policies(directory, metrics):
    foot = metrics["noteCounterLayout"]
    chapter = metrics["noteSinkLayout"]
    results = {}
    for name, layout in [("native-note-counters", foot), ("native-note-sinks", chapter)]:
        pdf = directory / (name + ".pdf")
        result = verify_flow(pdf, layout, expected_pages=None)
        result.update(verify_navigation(pdf, layout))
        result.update(verify_footnotes(pdf, layout, standard=False) if layout["notePlacement"] == "footnotes" else verify_endnotes(pdf, layout, standard=False))
        results[name] = result
    assert foot["noteSink"] == {"kind": "footnote", "scope": "page"} and foot["columns"] == 1
    assert chapter["noteSink"] == {"kind": "endnote", "scope": "chapter"} and chapter["notePlacement"] == "section-endnotes"
    objects = [item["object"] for item in foot["registeredObjects"] if item["object"].get("counter") == "items"]
    assert [item["number"] for item in objects] == [0, 3]
    assert [note["number"] for note in foot["footnoteSources"]] == [1, 2, 4, 5]
    assert [note["numberLabel"] for note in foot["footnoteSources"]] == ["Item 1", "Item 2", "Item 4", "Item 5"]
    assert all(note["counter"] == "items" for note in foot["footnoteSources"])
    entries = [note["entry"] for note in chapter["endnotes"]]
    assert [note["number"] for note in entries] == [0, 0, 1, 0, 1]
    assert [note["numberLabel"] for note in entries] == ["(0)", "(0)", "(1)", "(0)", "(1)"]
    assert len({note["noteID"] for note in entries}) == 5
    assert all(note["counter"] == "notes" for note in entries)
    assert entries[1]["referenceIDs"] == ["reference-1", "reference-2"]
    for layout in (foot, chapter):
        occurrences = {}
        reader = PdfReader(str(directory / ("native-note-counters.pdf" if layout is foot else "native-note-sinks.pdf")), strict=True)
        for number, page in enumerate(reader.pages):
            emitted = []
            def visit(text, cm, tm, font, size):
                emitted.append((text.strip(), tm[4], tm[5], size))
            page.extract_text(visitor_text=visit)
            for line in layout["lines"]:
                if line["page"] != number:
                    continue
                for run in line["runs"]:
                    if ref := run.get("footnote"):
                        assert ref["occurrenceID"] not in occurrences, "A formatted marker was split"
                        occurrences[ref["occurrenceID"]] = ref
                        assert run["text"] == ref["numberLabel"]
                        link = next(item for item in layout["links"] if item["target"] == run["link"])
                        y = layout["height"] - line["baseline"] + line["size"] * 0.3
                        assert any(text == run["text"] and abs(x - link["x"]) < 0.0001 and abs(baseline - y) < 0.0001 and abs(size - line["size"] * 0.7) < 0.0001
                                   for text, x, baseline, size in emitted), "A formatted superscript changed in the PDF"
    results["shared_source_sequence_and_section_resets_verified"] = True
    return results


def verify_page_footnotes(directory, layout):
    pdf = directory / "native-page-footnotes.pdf"
    result = verify_flow(pdf, layout, expected_pages=None)
    result.update(verify_navigation(pdf, layout))
    result.update(verify_footnotes(pdf, layout, standard=False))
    assert layout["columns"] == 2 and layout["noteSink"] == {"kind": "footnote", "scope": "page"}
    assert layout["pageNotePasses"] >= 2 and layout["generation"]["stabilized"]
    assert len({area["page"] for area in layout["pageFootnoteAreas"]}) == len(layout["pageFootnoteAreas"])
    body_refs = {run["footnote"]["occurrenceID"]: line for line in layout["lines"] for run in line["runs"] if run.get("footnote")}
    assert any(len({body_refs[ref]["column"] for ref in note["referenceIDs"]}) > 1 for note in layout["footnotes"]), "Named reuse must cross body columns"
    assert all(note["spansColumns"] for note in layout["footnotes"])
    assert any(line["width"] > (layout["width"] - layout["left"] - layout["right"] - layout["columnGap"]) / 2 for line in layout["lines"] if line["kind"] == "footnote")
    assert any(note["continuesFromPrevious"] for note in layout["footnotes"])
    reader = PdfReader(str(pdf), strict=True)
    for number, page in enumerate(reader.pages):
        area = next((area for area in layout["pageFootnoteAreas"] if area["page"] == number), None)
        if area:
            assert area["x"] == layout["left"] and abs(area["width"] - layout["width"] + layout["left"] + layout["right"]) < 0.00001
            assert abs(area["top"] + area["height"] - layout["height"] + layout["bottom"]) < 0.00001
            assert set(area["referenceIDs"]) == {ref for ref, line in body_refs.items() if line["page"] == number}
        # Inspect actual vector paths: the vertical column rule must stop at
        # the page sink's top, and must be absent on note-only pages.
        column_width = (layout["width"] - layout["left"] - layout["right"] - layout["columnGap"]) / 2
        rule_x = layout["left"] + column_width + layout["columnGap"] / 2
        segments = []
        start = None
        for operands, operator in ContentStream(page.get_contents(), reader).operations:
            if operator == b"m":
                start = tuple(map(float, operands))
            elif operator == b"l" and start:
                end = tuple(map(float, operands))
                if abs(start[0] - rule_x) < 0.0001 and abs(end[0] - rule_x) < 0.0001:
                    segments.append((start, end))
                start = end
        if area and area["noteOnly"]:
            assert not segments
        else:
            assert len(segments) == 1
            expected_bottom = layout["height"] - area["top"] if area else layout["bottom"]
            assert abs(segments[0][0][1] - layout["height"] + layout["top"]) < 0.0001
            assert abs(segments[0][1][1] - expected_bottom) < 0.0001
    assert set(line["page"] for line in layout["lines"]) == set(range(len(reader.pages))), "Artificial blank pages remain"
    objects = {obj["object"]["id"]: obj for obj in layout["registeredObjects"]}
    for entry in layout["generatedEntries"]:
        assert entry["displayedPage"] == objects[entry["objectID"]]["page"] + 1
    result.update({"page_reflow_passes": layout["pageNotePasses"], "full_width_areas": len(layout["pageFootnoteAreas"]),
                   "both_columns_share_notes": True, "column_rules_stop_above_sink": True, "no_artificial_blank_pages": True})
    return result



def verify_running(pdf, layout):
    frames = layout["pageFrames"]
    assert len(frames) == 4
    assert [frame["side"] for frame in frames] == ["recto", "verso", "recto", "verso"]
    assert [frame["left"] for frame in frames] == [64, 32, 64, 32]
    assert layout["pageLabels"] == ["v", "vi", "vii", "viii"]
    assert [frame["section"] for frame in frames[1:]] == ["1 Foundations", "3 Running context", "4 A second chapter"]
    assert len(layout["runningText"]) == 6
    ns = {"h": "http://www.w3.org/1999/xhtml"}
    pages = ET.fromstring(command("pdftotext", "-bbox-layout", str(pdf), "-")).findall(".//h:page", ns)
    for item in layout["runningText"]:
        frame = frames[item["page"]]
        assert item["page"] != 0
        assert frame["left"] - 0.001 <= item["x"]
        assert item["x"] + item["width"] <= layout["width"] - frame["right"] + 0.001
        words = [word for word in pages[item["page"]].findall(".//h:word", ns)
                 if float(word.attrib["yMin"]) <= item["baseline"] <= float(word.attrib["yMax"])]
        assert " ".join("".join(word.itertext()) for word in words) == item["text"]
        assert abs(float(words[0].attrib["xMin"]) - item["x"]) < 0.05
        assert abs(float(words[-1].attrib["xMax"]) - item["x"] - item["width"]) < 0.05
        if item["band"] == "header":
            assert item["baseline"] < layout["top"] - 10
        else:
            assert item["baseline"] > layout["height"] - layout["bottom"] + 10
    objects = {obj["object"]["id"]: obj for obj in layout["registeredObjects"]}
    for entry in layout["generatedEntries"]:
        target_page = objects[entry["objectID"]]["page"]
        assert entry["displayedPage"] == target_page + 1
        assert entry["displayedLabel"] == layout["pageLabels"][target_page]
        assert "".join(run["text"] for run in layout["lines"][entry["numberLineIndex"]]["runs"]) == entry["displayedLabel"]
    return {"running_bands": 6, "physical_parity_independent_of_labels": True,
            "painted_running_text_matches_geometry": True, "contents_use_printed_labels": True}

def verify_book(pdf, layout, *, decorated):
    reader = PdfReader(str(pdf), strict=True)
    assert len(reader.pages) == 7
    assert layout["blankPages"] == [3, 5]
    assert layout["pageLabels"] == ["i", "ii", "1", "2", "3", "4", "5"]
    assert [(seq["name"], seq["startPage"], seq["pageCount"]) for seq in layout["pageSequences"]] == [
        ("frontMatter", 0, 2), ("body", 2, 5)]
    blank = set(layout["blankPages"])
    painting = {b"Tj", b"TJ", b"'", b'"', b"Do", b"S", b"s", b"f", b"F", b"f*", b"B", b"B*", b"b", b"b*", b"sh"}
    for number in blank:
        page = reader.pages[number]
        assert not (page.extract_text() or "").strip()
        assert not page.get("/Annots")
        stream = page.get_contents()
        assert stream is None or not any(operator in painting for _, operator in stream.operations)
    assert [frame["page"] for frame in layout["pageFrames"] if frame["isBlank"]] == sorted(blank)
    for items in [layout["lines"], layout["images"], layout["tableRows"], layout["verbatimFragments"],
                  layout["links"], layout["destinations"], layout["bookmarks"], layout["footnotes"],
                  layout["pageFootnoteAreas"], layout["noteDestinations"]]:
        assert all(item["page"] not in blank for item in items)
    destinations = {item["id"]: item for item in layout["destinations"]}
    for anchor, physical in [("preface", 1), ("body", 2), ("layout", 4), ("destinations", 6)]:
        assert destinations[anchor]["page"] == physical
        assert destinations[anchor]["column"] == 0
    tree = reader.trailer["/Root"]["/PageLabels"]
    nums = tree["/Nums"]
    assert list(nums[::2]) == [0, 2]
    assert nums[1]["/S"] == "/r" and nums[1]["/St"] == 1
    assert nums[3]["/S"] == "/D" and nums[3]["/St"] == 1
    objects = {obj["object"]["id"]: obj for obj in layout["registeredObjects"]}
    printed = []
    for entry in layout["generatedEntries"]:
        target = objects[entry["objectID"]]
        assert entry["displayedPage"] == target["page"] + 1
        assert entry["displayedLabel"] == layout["pageLabels"][target["page"]]
        assert "".join(run["text"] for run in layout["lines"][entry["numberLineIndex"]]["runs"]) == entry["displayedLabel"]
        printed.append(entry["displayedLabel"])
    assert set(printed) == {"ii", "1", "3", "5"}
    if decorated:
        assert layout["runningText"] and all(item["page"] not in blank for item in layout["runningText"])
        raw = command("pdftotext", "-raw", str(pdf), "-").split("\f")
        for item in layout["runningText"]:
            assert item["text"] in " ".join(raw[item["page"]].split())
    # Match the remapped panel and cell rectangles against actual path operators.
    for number, page in enumerate(reader.pages):
        content = page.get_contents()
        rectangles = [tuple(map(float, operands)) for operands, operator in (content.operations if content is not None else []) if operator == b"re"]
        boxes = [cell | {"top": row["top"], "height": row["height"]}
                 for row in layout["tableRows"] if row["page"] == number for cell in row["cells"]]
        boxes += [box for box in layout["verbatimFragments"] if box["page"] == number]
        for box in boxes:
            expected = (box["x"], layout["height"] - box["top"] - box["height"], box["width"], box["height"])
            assert any(max(abs(a-b) for a,b in zip(rect, expected)) < 0.0001 for rect in rectangles), "A panel or cell did not follow its remapped text"
    with tempfile.TemporaryDirectory(prefix="native-book-image-check-") as temporary:
        xml = Path(temporary) / "images"
        command("pdftohtml", "-xml", "-hidden", "-zoom", "1", "-q", str(pdf), str(xml))
        root = ET.parse(xml.with_suffix(".xml")).getroot()
        for number, page in enumerate(root.findall("page")):
            painted = page.findall("image")
            images = [image for image in layout["images"] if image["page"] == number]
            assert len(painted) == len(images)
            for actual, expected in zip(painted, images):
                assert all(abs(float(actual.attrib[key]) - expected[field]) <= 1
                           for key, field in [("left","x"),("top","top"),("width","width"),("height","height")])
    return {"pages": 7, "blank_alignment_pages": 2, "front_matter_and_body_sequences": True,
            "printed_contents_labels_match_final_targets": True, "blank_pages_have_no_painted_content_or_annotations": True,
            "remapped_images_panels_and_table_cells_verified": True}


def verify_paragraphs(pdf, layout):
    body = [line for line in layout["lines"] if line["kind"] == "paragraph"]
    assert sum(line["hyphenated"] for line in body) >= 10
    assert sum(line["wordSpacing"] > 0 for line in body) >= 30
    assert any(line["justificationLimited"] for line in body)
    sources = {source["blockID"]: source for source in layout["paragraphSources"]}
    for block, source in sources.items():
        rows = [line for line in body if line["blockID"] == block]
        expected = "".join(run["text"] for run in source["runs"]).replace("\u00ad", "")
        actual = " ".join("".join(run.get("sourceText", run["text"]) for run in line["runs"]) for line in rows)
        assert " ".join(expected.split()) == " ".join(actual.split()), "Hyphenation lost or duplicated logical paragraph text"
        assert rows[-1]["wordSpacing"] == 0
    assert all(line["wordSpacing"] == 0 and not line["hyphenated"] for line in layout["lines"] if line["kind"] != "paragraph")
    raw = command("pdftotext", "-raw", str(pdf), "-")
    for word in ["internationalization", "representation", "communication", "hyphenation", "cafe\u0301"]:
        assert word in raw, f"Whole-word source missing from PDF extraction: {word}"

    reader = PdfReader(str(pdf), strict=True)
    def cid_width(page, name, cid):
        font = page["/Resources"]["/Font"][name]["/DescendantFonts"][0].get_object()
        values = font.get("/W", [])
        index = 0
        while index < len(values):
            first = int(values[index]); second = values[index+1]; index += 2
            if isinstance(second, list):
                if first <= cid < first + len(second): return float(second[cid-first])
            else:
                width = float(values[index]); index += 1
                if first <= cid <= int(second): return width
        return float(font.get("/DW", 1000))
    checked_lines = checked_gaps = 0
    for number, page in enumerate(reader.pages):
        # An outer ActualText span contains one BT/ET group per painted run.
        spans, active, block = [], None, None
        for operands, operator in page.get_contents().operations:
            if operator == b"BDC" and "/ActualText" in operands[1]: active = {"text": str(operands[1]["/ActualText"]), "blocks": []}
            elif operator == b"BT" and active is not None: block = {"positions": []}
            elif operator == b"Tf" and block is not None: block.update(font=operands[0], size=float(operands[1]))
            elif operator == b"Tm" and block is not None: block["positions"].append(tuple(map(float, operands[4:6])))
            elif operator == b"Tj" and block is not None:
                value = operands[0]
                encoded = value.original_bytes if hasattr(value, "original_bytes") else bytes(value)
                block["lastCID"] = int.from_bytes(encoded[-2:], "big")
            elif operator == b"ET" and block is not None:
                active["blocks"].append(block); block = None
            elif operator == b"EMC" and active is not None: spans.append(active); active = None
        for line in body:
            if line["page"] != number or (line["wordSpacing"] == 0 and not any("sourceText" in run for run in line["runs"])): continue
            logical = "".join(run.get("sourceText", run["text"]) for run in line["runs"])
            if line.get("marker"): logical = line["marker"]["text"] + " " + logical
            expected_x = line.get("marker", {}).get("x", line["x"])
            expected_y = layout["height"] - line["baseline"]
            matches = [span for span in spans if span["text"] == logical and span["blocks"]
                       and abs(span["blocks"][0]["positions"][0][0] - expected_x) < 0.0001
                       and abs(span["blocks"][0]["positions"][0][1] - expected_y) < 0.0001]
            assert len(matches) == 1, "Missing logical source span for a typographic line"
            blocks = matches[0]["blocks"][1:] if line.get("marker") else matches[0]["blocks"]
            assert len(blocks) == len(line["runs"])
            x = line["x"]
            natural = 0
            for index, (painted, run) in enumerate(zip(blocks, line["runs"])):
                first, last = painted["positions"][0], painted["positions"][-1]
                assert abs(first[0] - x) < 0.0001
                width = last[0] - first[0] + cid_width(page, painted["font"], painted["lastCID"]) * painted["size"] / 1000
                natural += width
                spaces = run["text"].count(" ") if run["style"] != "code" and not run.get("footnote") else 0
                extra = spaces * line["wordSpacing"]
                if spaces and line["wordSpacing"] > 0:
                    space_width = width / spaces
                    assert line["wordSpacing"] <= 1.5 * space_width + 0.0001
                    checked_gaps += spaces
                x += width + extra
                if index + 1 < len(blocks): assert abs(blocks[index+1]["positions"][0][0] - x) < 0.02
            assert abs(x - line["x"] - line["width"]) < 0.02
            assert abs(natural - line["naturalWidth"]) < 0.02
            checked_lines += 1
    assert checked_lines >= 40 and checked_gaps >= 100
    return {"hyphenated_lines": sum(line["hyphenated"] for line in body),
            "justified_lines": sum(line["wordSpacing"] > 0 for line in body),
            "independently_checked_painted_lines": checked_lines, "independently_checked_stretched_spaces": checked_gaps,
            "logical_paragraph_source_preserved": True, "whole_words_survive_pdf_extraction": True,
            "last_lines_are_ragged": True, "word_spacing_and_link_geometry_verified": True}


def verify_captions(pdf, layout):
    frames = {frame["page"]: frame for frame in layout["pageFrames"]}
    column_width = (layout["width"] - layout["left"] - layout["right"] - (layout["columns"] - 1) * layout["columnGap"]) / layout["columns"]
    visible = hidden = 0
    for caption in layout["captions"]:
        lines = [layout["lines"][i] for i in caption["lineIndices"]]
        if caption["position"] == "none":
            assert not lines
            hidden += 1
            continue
        if not lines: continue  # An untitled object has no invented caption.
        visible += 1
        boxes = [row for row in layout["tableRows"] + layout["verbatimFragments"] + layout["images"] if row["blockID"] == caption["bodyBlockID"]]
        boxes.sort(key=lambda box: (box["page"], box["column"], box["top"]))
        assert boxes
        top = caption["position"] == "top"
        terminal = boxes[0] if top else boxes[-1]
        assert all((line["page"], line["column"]) == (terminal["page"], terminal["column"]) for line in lines), "Orphan caption"
        if top:
            assert lines[-1]["baseline"] + lines[-1]["leading"] - lines[-1]["size"] <= terminal["top"] + 0.0001
        else:
            assert lines[0]["baseline"] - lines[0]["size"] >= terminal["top"] + terminal["height"] - 0.0001
        for line in lines:
            origin = frames[line["page"]]["left"] + line["column"] * (column_width + layout["columnGap"])
            if caption["kind"] == "figure":
                left, width = terminal["regionX"], terminal["regionWidth"]
            else:
                left, width = terminal["x"], terminal["width"]
            shift = {"left": 0, "center": (width - line["width"]) / 2, "right": width - line["width"]}[caption["alignment"]]
            assert abs(line["x"] - left - shift) < 0.00001
            assert abs(line["indent"] - line["x"] + origin) < 0.00001
        # When a caption moves below its body, object navigation must remain at
        # the body start rather than moving to the last row/fragment's page.
        objects = [item for item in layout["registeredObjects"] if item["object"]["blockID"] == caption["bodyBlockID"]]
        if not top:
            assert len(objects) == 1
            assert (objects[0]["page"], objects[0]["column"]) == (boxes[0]["page"], boxes[0]["column"])
    assert visible == 5 and hidden == 2
    objects = {item["object"]["id"]: item for item in layout["registeredObjects"]}
    for entry in layout["generatedEntries"]:
        assert entry["displayedPage"] == objects[entry["objectID"]]["page"] + 1
    table = next(cap for cap in layout["captions"] if cap["kind"] == "table" and cap["position"] == "bottom")
    listing = next(cap for cap in layout["captions"] if cap["kind"] == "listing")
    assert len({(row["page"], row["column"]) for row in layout["tableRows"] if row["blockID"] == table["bodyBlockID"]}) > 1
    assert len([row for row in layout["verbatimFragments"] if row["blockID"] == listing["bodyBlockID"]]) > 1
    assert not "".join(run["text"] for i in listing["lineIndices"] for run in layout["lines"][i]["runs"]).startswith("Listing")
    assert [item["object"]["number"] for item in objects.values() if item["object"]["kind"] == "figure"] == [1, 2, 3]
    assert [item["object"]["number"] for item in objects.values() if item["object"]["kind"] == "table"] == [1, 2]
    assert len(layout["footnoteSources"]) == 2
    reader = PdfReader(str(pdf), strict=True)
    # Text edges are independently checked by verify_flow; also compare actual
    # raster placement on each page so top captions cannot move only in JSON.
    with tempfile.TemporaryDirectory(prefix="native-caption-image-") as temporary:
        xml = Path(temporary) / "images"
        command("pdftohtml", "-xml", "-hidden", "-zoom", "1", "-q", str(pdf), str(xml))
        pages = ET.parse(xml.with_suffix(".xml")).getroot().findall("page")
        for page_index, page in enumerate(pages):
            actual = page.findall("image")
            expected = [image for image in layout["images"] if image["page"] == page_index]
            assert len(actual) == len(expected)
            for image, record in zip(actual, expected):
                assert all(abs(float(image.attrib[key]) - record[field]) <= 1
                           for key, field in [("left","x"),("top","top"),("width","width"),("height","height")])
    return {"visible_captions": visible, "suppressed_captions": hidden,
            "top_bottom_and_independent_alignment_verified": True, "last_fragment_and_caption_keeps_verified": True,
            "hidden_titles_remain_in_object_lists": True, "object_links_target_body_starts": True,
            "caption_notes_and_image_positions_verified": True}


def verify_equations(pdf, layout, *, decorated=True):
    reader = PdfReader(str(pdf), strict=True)
    assert len(reader.pages) == len(layout["pageLabels"]) == 2
    assert reader.page_labels == layout["pageLabels"]
    fonts = command("pdffonts", str(pdf))
    embedded = [line for line in fonts.splitlines() if re.search(r"\byes\s+yes\s+yes\s+\d+\s+\d+\s*$", line)]
    assert len(embedded) == (5 if decorated else 4) and "STIXTwoMath" in fonts
    extracted = [" ".join(page.split()) for page in command("pdftotext", "-raw", str(pdf), "-").split("\f")]
    cursors = defaultdict(int)
    for line in layout["lines"]:
        logical = "".join(run.get("sourceText", run["text"]) for run in line["runs"])
        expected = " ".join(logical.split())
        found = extracted[line["page"]].find(expected, cursors[line["page"]])
        assert found >= 0, f"Equation/prose source missing from extraction: {expected!r}"
        cursors[line["page"]] = found+len(expected)
        top = line["baseline"]-line.get("baselineOffset", line["size"])
        assert top >= layout["top"]-0.0001
        assert top+line["leading"] <= layout["height"]-layout["bottom"]+0.0001
    glyphs = defaultdict(list)
    segments = defaultdict(list)
    for number,page in enumerate(reader.pages):
        def visit(text,cm,tm,font,size):
            if font and "STIXTwoMath" in str(font.get("/BaseFont", "")) and text.strip():
                x = tm[4]*cm[0]+tm[5]*cm[2]+cm[4]
                y = tm[4]*cm[1]+tm[5]*cm[3]+cm[5]
                glyphs[number].append((text.strip(),x,y,size,cm[3]))
        page.extract_text(visitor_text=visit)
        start = None
        thickness = 1
        for operands,operator in ContentStream(page.get_contents(),reader).operations:
            if operator == b"w": thickness = float(operands[0])
            elif operator == b"m": start = tuple(map(float,operands))
            elif operator == b"l" and start:
                end = tuple(map(float,operands))
                segments[number].append((*start,*end,thickness)); start = end
    assert len(layout["equations"]) >= 10
    checked_glyphs = checked_rules = 0
    for equation in layout["equations"]:
        box = equation["box"]
        line = next(line for line in layout["lines"] if line["blockID"] == equation["blockID"] and line["page"] == equation["page"] and abs(line["baseline"]-equation["baseline"]) < 0.0001)
        assert equation["baseline"]-box["ascent"] >= line["baseline"]-line.get("baselineOffset",line["size"])-0.0001
        assert equation["baseline"]+box["descent"] <= line["baseline"]-line.get("baselineOffset",line["size"])+line["leading"]+0.0001
        if equation["display"]:
            column_width = (layout["width"]-layout["left"]-layout["right"]-(layout["columns"]-1)*layout["columnGap"])/layout["columns"]
            left = layout["left"]+equation["column"]*(column_width+layout["columnGap"])
            assert abs(equation["x"]+box["width"]/2-left-column_width/2) < 0.0001
        for glyph in box["glyphs"]:
            # This specimen uses individual math symbols, so every painted
            # glyph can be checked independently through pypdf's text visitor.
            assert len(glyph["text"]) == 1
            expected = (glyph["text"],equation["x"]+glyph["x"],layout["height"]-equation["baseline"]+glyph["y"],glyph["size"],glyph.get("scaleY",1))
            matches = [index for index,item in enumerate(glyphs[equation["page"]]) if item[0] == expected[0] and all(abs(a-b)<0.0001 for a,b in zip(item[1:],expected[1:]))]
            assert len(matches) == 1, f"Missing or misplaced math glyph: {expected}"
            glyphs[equation["page"]].pop(matches[0]); checked_glyphs += 1
        for rule in box["rules"]:
            expected = (equation["x"]+rule["x1"],layout["height"]-equation["baseline"]+rule["y1"],equation["x"]+rule["x2"],layout["height"]-equation["baseline"]+rule["y2"],rule["thickness"])
            assert any(all(abs(a-b)<0.0001 for a,b in zip(item,expected)) for item in segments[equation["page"]]), f"Missing fraction/radical vector rule: {expected}"
            checked_rules += 1
    assert not any(glyphs.values()), "Unexpected extra math glyphs in the PDF"
    for row in layout["tableRows"]:
        for cell in row["cells"]:
            for index in cell["lineIndices"]:
                line = layout["lines"][index]
                top = line["baseline"]-line.get("baselineOffset",line["size"])
                assert top >= row["top"]-0.0001 and top+line["leading"] <= row["top"]+row["height"]+0.0001
    for caption in layout["captions"]:
        if caption["kind"] != "equation": continue
        equation = next(item for item in layout["equations"] if item["blockID"] == caption["bodyBlockID"])
        for index in caption["lineIndices"]:
            line = layout["lines"][index]
            assert line["page"] == equation["page"] and line["column"] == equation["column"]
            assert line["baseline"]-line["size"] >= equation["baseline"]+equation["box"]["descent"]
    checked_grids = 0
    environments = set()
    for equation in layout["equations"]:
        for grid in equation["box"].get("grids",[]):
            environments.add(grid["environment"])
            assert grid["x"] >= -0.0001 and grid["x"]+grid["width"] <= equation["box"]["width"]+0.0001
            assert grid["y"]+grid["ascent"] <= equation["box"]["ascent"]+0.0001
            assert grid["descent"]-grid["y"] <= equation["box"]["descent"]+0.0001
            rows = len(grid["rowBaselines"])
            columns = len(grid["columnWidths"])
            assert len(grid["cells"]) == rows*columns
            for cell in grid["cells"]:
                left = grid["columnOrigins"][cell["column"]]
                width = grid["columnWidths"][cell["column"]]
                alignment = grid["alignments"][cell["column"]]
                shift = 0 if alignment == "l" else (width-cell["width"])/2 if alignment == "c" else width-cell["width"]
                assert abs(cell["x"]-left-shift)<0.0001
                assert abs(cell["y"]-grid["rowBaselines"][cell["row"]])<0.0001
                assert cell["ascent"] <= grid["rowAscents"][cell["row"]]+0.0001
                assert cell["descent"] <= grid["rowDescents"][cell["row"]]+0.0001
            for row in range(rows-1):
                bottom = grid["rowBaselines"][row]-grid["rowDescents"][row]
                top = grid["rowBaselines"][row+1]+grid["rowAscents"][row+1]
                assert abs(bottom-top-grid["rowGaps"][row])<0.0001
            checked_grids += 1
    result = verify_navigation(pdf,layout)
    result.update({"pages":len(reader.pages),"equations":len(layout["equations"]),"painted_math_glyphs_checked":checked_glyphs,"fraction_and_radical_rules_checked":checked_rules,"source_extraction_preserved":True,"inline_rows_and_table_cells_enclose_math":True,"display_captions_remain_attached":True,"measured_grids_checked":checked_grids,"environments":sorted(environments),"scaled_delimiters_checked":sum(g.get("scaleY",1)!=1 for e in layout["equations"] for g in e["box"]["glyphs"])})
    return result


def verify(directory):
    metrics = json.loads((directory / "metrics.json").read_text())
    specimen = verify_flow(directory / "native-specimen.pdf", metrics["layout"])
    columns = verify_flow(directory / "native-columns.pdf", metrics["columnLayout"])
    lists = verify_flow(directory / "native-lists.pdf", metrics["listLayout"])
    code = verify_flow(directory / "native-verbatim.pdf", metrics["verbatimLayout"])
    code.update(verify_verbatim(metrics["verbatimLayout"]))
    images = verify_flow(directory / "native-images.pdf", metrics["imageLayout"])
    images.update(verify_images(directory, metrics["imageLayout"]))
    tables = verify_flow(directory / "native-tables.pdf", metrics["tableLayout"])
    tables.update(verify_tables(metrics["tableLayout"]))
    styled = verify_flow(directory / "native-styled.pdf", metrics["styledLayout"], expected_pages=None)
    styled.update(verify_styling(directory, metrics["styledLayout"]))
    navigation = verify_flow(directory / "native-navigation.pdf", metrics["navigationLayout"], expected_pages=None)
    navigation.update(verify_navigation(directory / "native-navigation.pdf", metrics["navigationLayout"]))
    assert navigation["bookmarks"] == 5 and navigation["link_annotations"] > 10
    for name, key in [("native-specimen", "layout"), ("native-columns", "columnLayout"), ("native-lists", "listLayout"),
                      ("native-verbatim", "verbatimLayout"), ("native-images", "imageLayout"),
                      ("native-tables", "tableLayout"), ("native-styled", "styledLayout"), ("native-document", "styledLayout")]:
        verify_navigation(directory / (name + ".pdf"), metrics[key])
    generated = verify_flow(directory / "native-generated.pdf", metrics["generatedLayout"], expected_pages=None)
    generated.update(verify_navigation(directory / "native-generated.pdf", metrics["generatedLayout"]))
    generated.update(verify_generated(metrics["generatedLayout"]))
    footnotes = {}
    for name, key in [("native-footnotes", "footnoteLayout"), ("native-footnotes-single", "singleFootnoteLayout")]:
        pdf = directory / (name + ".pdf")
        result = verify_flow(pdf, metrics[key], expected_pages=None)
        result.update(verify_navigation(pdf, metrics[key]))
        result.update(verify_footnotes(pdf, metrics[key]))
        footnotes[name] = result
    continuation_pdf = directory / "native-note-continuation.pdf"
    continuation_layout = metrics["noteContinuationLayout"]
    continuation = verify_flow(continuation_pdf, continuation_layout, expected_pages=None)
    continuation.update(verify_navigation(continuation_pdf, continuation_layout))
    continuation.update(verify_footnotes(continuation_pdf, continuation_layout, continued=True))
    endnotes = {}
    for name, key in [("native-document-endnotes", "documentEndnoteLayout"), ("native-section-endnotes", "sectionEndnoteLayout")]:
        pdf = directory / (name + ".pdf")
        result = verify_flow(pdf, metrics[key], expected_pages=None)
        result.update(verify_navigation(pdf, metrics[key]))
        result.update(verify_endnotes(pdf, metrics[key]))
        endnotes[name] = result
    note_policies = verify_note_policies(directory, metrics)
    page_footnotes = verify_page_footnotes(directory, metrics["pageFootnoteLayout"])
    running_pdf = directory / "native-running.pdf"
    running = verify_flow(running_pdf, metrics["runningLayout"], expected_pages=4)
    running.update(verify_navigation(running_pdf, metrics["runningLayout"]))
    running.update(verify_running(running_pdf, metrics["runningLayout"]))
    book_pdf = directory / "native-book.pdf"
    book_layout = metrics["bookLayout"]
    book = verify_flow(book_pdf, book_layout, expected_pages=7)
    book.update(verify_navigation(book_pdf, book_layout))
    book.update(verify_footnotes(book_pdf, book_layout, standard=False))
    book.update(verify_verbatim(book_layout))
    book.update(verify_book(book_pdf, book_layout, decorated=True))
    book_cli = directory / "native-book-cli.pdf"
    verify_flow(book_cli, book_layout, expected_pages=7)
    verify_navigation(book_cli, book_layout)
    verify_book(book_cli, book_layout, decorated=False)
    book["document_cli_book_options_verified"] = True
    labels = {}
    for name, key, expected, compact in [
        ("native-page-labels", "pageLabelLayout", ["Å-4 (4)", "Å-5 (5)"], False),
        ("native-page-label-prefix", "pageLabelPrefixLayout", ["Å-4", "Å-5"], True)
    ]:
        pdf = directory / (name + ".pdf")
        layout = metrics[key]
        result = verify_flow(pdf, layout, expected_pages=2)
        result.update(verify_navigation(pdf, layout))
        reader = PdfReader(str(pdf), strict=True)
        assert reader.page_labels == expected
        nums = reader.trailer["/Root"]["/PageLabels"]["/Nums"]
        assert list(nums[::2]) == ([0] if compact else [0, 1])
        if compact:
            assert nums[1]["/S"] == "/D" and nums[1]["/St"] == 4 and nums[1]["/P"] == "Å-"
        else:
            assert all("/S" not in item and "/St" not in item for item in nums[1::2])
            assert [item["/P"] for item in nums[1::2]] == expected
        result["exact_unicode_viewer_labels"] = True
        result["compact_range"] = compact
        labels[name] = result
    paragraph_pdf = directory / "native-paragraphs.pdf"
    paragraph_layout = metrics["paragraphLayout"]
    paragraphs = verify_flow(paragraph_pdf, paragraph_layout, expected_pages=2)
    paragraphs.update(verify_navigation(paragraph_pdf, paragraph_layout))
    paragraphs.update(verify_footnotes(paragraph_pdf, paragraph_layout, standard=False))
    paragraphs.update(verify_paragraphs(paragraph_pdf, paragraph_layout))
    caption_pdf = directory / "native-captions.pdf"
    caption_layout = metrics["captionLayout"]
    captions = verify_flow(caption_pdf, caption_layout, expected_pages=3)
    captions.update(verify_navigation(caption_pdf, caption_layout))
    captions.update(verify_verbatim(caption_layout))
    captions.update(verify_footnotes(caption_pdf, caption_layout, standard=False))
    captions.update(verify_captions(caption_pdf, caption_layout))
    equations = verify_equations(directory / "native-equations.pdf", metrics["equationLayout"])
    equations["main_cli"] = verify_equations(directory / "native-equations-cli.pdf", metrics["equationLayout"], decorated=False)
    matrices = verify_equations(directory / "native-matrices.pdf", metrics["matrixLayout"])
    matrices["main_cli"] = verify_equations(directory / "native-matrices-cli.pdf", metrics["matrixLayout"], decorated=False)
    assert matrices["measured_grids_checked"] >= 12
    assert {"aligned", "alignedat", "gathered", "cases", "bmatrix", "pmatrix", "vmatrix", "smallmatrix"}.issubset(matrices["environments"])
    assert matrices["scaled_delimiters_checked"] >= 12
    bibliography = verify_bibliography(directory / "native-bibliography.pdf", metrics["bibliographyLayout"])
    bibliography["main_cli"] = verify_bibliography(directory / "native-bibliography-cli.pdf", metrics["bibliographyLayout"])
    bibliography["columns"] = verify_bibliography(directory / "native-bibliography-columns.pdf", metrics["bibliographyColumnLayout"])
    csl = verify_csl(directory)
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
    report = {"specimen": specimen, "columns": columns, "lists": lists, "verbatim": code, "images": images, "tables": tables, "styled": styled, "navigation": navigation, "generated": generated, "footnotes": footnotes, "note_continuation": continuation, "endnotes": endnotes, "note_policies": note_policies, "page_footnotes": page_footnotes, "running": running, "book": book, "page_labels": labels, "paragraphs": paragraphs, "captions": captions, "equations": equations, "matrices": matrices, "bibliography": bibliography,
              "csl":csl, "poppler_kerning_probe_advance": matching[0], "probes": results}
    (directory / "verification.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n")
    print(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
