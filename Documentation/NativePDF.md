# Native PDF renderer (experimental)

`AsciiDocNativePDF` is a library in the main package for `AdocDocument` -> styled
runs -> measured lines -> paginated pages -> PDF. The main CLI exposes it through
`asciidoc-swift pdf --engine native`. Platform and feature coverage are still
experimental; unsupported content fails explicitly.

The library target owns semantic lowering, resolved styles, fonts, assets,
measurement, pagination, and PDF painting. Regression documents, image fixtures,
and independent HarfBuzz shaping checks live in `Tests/AsciiDocNativePDFTests`.
Their C module, `CHarfBuzzTestSupport`, is only a test dependency. The renderer's
resource bundle contains fonts and hyphenation data, with their original licenses.
There is no standalone specimen executable or nested package.

All paths and shell examples below are relative to the repository root.

The supported subset is document titles, section headings, paragraphs, listings
and literal blocks with captions, local PNG/JPEG block images, rectangular tables, nested
plain bulleted and decimal numbered lists with continuation paragraphs, clickable
links, local cross-references, nested section bookmarks, generated contents/object
lists, named XAD counters, region-bottom footnotes, and document/section endnotes,
regular/bold/italic/bold-italic/monospace inline runs, superscript/subscript text, the default XAD page master's geometry,
literal note-sink policy selection, section-aware running content, printed page labels,
mirrored duplex margins, front-matter/body numbering sequences, optional recto
chapter starts, PDF viewer page labels, object caption presentation, optional
paragraph hyphenation/justification,
inline and display equations, authored bibliographies with linked citations,
and sequential column flow. Text superscripts/subscripts use 70% size with a
raised/lowered baseline; measurements, line spacing, links and painting use the
same run geometry. This also handles semantic scripts produced by CSL input
markup. Bold and italic can combine using a matching font face, and typed font
spans support independent resets and reversible decorations. Small capitals are
synthesized from uppercase glyphs: lowercase source letters use 80% size while
uppercase letters retain their size. The same segments drive measurement and
painting, while PDF ActualText preserves the original source case and Unicode.
OpenType small-cap alternates are not selected. Custom font sets must supply the
optional `boldItalic` face if combined emphasis is used. Nested text scripts,
proportional/monospace font combinations and other unsupported content fail
explicitly. Layout programs, named regions, per-side body dimensions, column balancing, spanning or nested table cells,
part-scoped sinks, paragraph-wide line optimization, bidi, font fallback, and
tagged PDF accessibility remain outside the supported subset.

## Authored bibliographies

Native PDF accepts the existing AsciiDoc bibliography syntax on an unordered list
or a section. A bibliography section also applies to unordered lists in its
subsections; the following sibling section returns to ordinary list handling.
The role form `[.bibliography]` works too.

```asciidoc
See <<knuth:1984>> and <<lamport,an explicit citation>>.

[bibliography]
== References

* [[[knuth:1984,Knuth 1984]]] Donald E. Knuth. _The TeXbook_. 1984.
* [[[lamport,2]]] Leslie Lamport. _LaTeX: A Document Preparation System_. 1994.
+
A continuation paragraph belonging to the same entry.
* [[[other]]] An entry whose key is also its label.
```

Default citations and entry labels are `[Knuth 1984]`, `[2]`, and `[other]`.
Explicit citation text stays as authored. Keys may contain colons or file-like
suffixes when they identify actual local entries; cross-document references are
unsupported. Duplicate keys, collisions with other block IDs, and missing
references fail explicitly, before the CLI replaces an existing output.

Each bibliography list measures its widest label and aligns all entry text to a
shared hanging indent. A label appears only on the entry's first line; wrapping,
paragraph continuations, column/page breaks, and widow/orphan handling preserve
the text column. Labels are right-aligned in their gutter. Unanchored items keep
their position without acquiring a label. Optional list titles stay with their
first entry. Entries can contain ordinary inline styles, equations, links,
citations, and notes, with citations also supported inside tables and all three
note placements. Final PDF destinations target the start of each labeled entry.

Processed CSL/presentation labels retain bold, italic, combined emphasis,
small caps, underline, monospace and superscript/subscript/baseline styling. Their measured
run widths determine flush gutters and margin-label positions; the first row's
height and entry destination include label script/equation geometry. Markers paint once
and keep logical text for PDF extraction. Layout JSON includes optional styled
marker `runs`; ordinary plain markers retain their previous representation.
Labels may contain styled text, inline equations and HTTP(S)/mailto links.
Linked fragments retain their fonts and scripts, paint with the link color and
underline, and receive annotations over their measured gutter positions. Plain
prefixes/suffixes remain outside the annotations. Empty link text displays the
URI. Local explicit block references also receive annotations. Empty `xref`
text resolves to the target label before the gutter is measured; explicit text
keeps its font/script styling. Missing targets, cross-document references, nested
links, display math, notes, opaque content and control characters in labels are
unsupported. Inline equations use their typeset boxes for gutter widths, first-row
height, destinations, painting and link annotations. Layout JSON equation records
include label equations. Linked-equation underlines clear the complete box in
labels and body text, and row spacing reserves their stroke bounds. Equation labels
are atomic; an oversized equation fails instead of wrapping or scaling down.
Presentation clients supply semantic math nodes; ordinary CSL strings are not
reparsed as equations. Custom font sets need a
`boldItalic` face when label styling combines bold and italic.

Oblique text uses a 12-degree synthetic shear of the upright regular or bold
face. Advance widths and vertical metrics are retained; link rectangles expand
horizontally to cover the shear's overhang. Adjacent linked runs merge by their
union, avoiding duplicated overhang at style boundaries. Slant works in body
text and bibliography markers, including scripts, small caps and hyphenated
fragments. Italic retains its configured font faces, and normal resets end either
style within their scope. No separate oblique face is needed; monospace/slant
combinations remain unsupported. Layout runs carry an optional `oblique` flag.

Light text uses the bundled Noto Serif Light and Light Italic faces. It combines
with small caps, scripts and underline; oblique shears the upright Light face.
Normal and bold overrides restore the surrounding weight when their scopes end.
Custom `NativePDFFontSet` values can supply optional `light` and `lightItalic`
URLs; using a missing face fails before layout measurement. Native monospace
combinations remain unsupported.

Underline decoration follows font/script scopes and supports explicit resets.
Native rules span the measured text width, including expanded spaces and
inserted hyphens, and continue on subsequent lines. Script rules follow their
shifted baselines; equation rules sit below the complete equation box. Rule
bounds contribute to row height. Layout JSON records decoration through the
optional `underline` flag on styled runs, including bibliography markers.

Through the Swift API, the `.bibliography` text role controls size, leading, and
entry spacing. `bibliographyMinimumLabelWidth`, `bibliographyLabelGap`, and
`bibliographyParagraphSpacing` control the label gutter and continuation spacing
in points. Bibliography text remains left-aligned; optional paragraph hyphenation
also applies to these entries. An oversized label or unusably narrow text column
fails instead of overlapping the entry body. Debug JSON includes
`bibliographyEntries`, recording each key, label, semantic paragraph, and final
line indices after page numbering, duplex translation, and endnote placement.

This handles authored entries in source order. It does not sort, automatically
number, collapse citation clusters, format author/date records, or import a
bibliographic database. Continuation blocks currently support plain paragraphs;
nested lists, tables, and listings inside entries fail explicitly. Labels use
plain text. [CSL-JSON import and an initial in-process CSL formatting subset](CSL.md)
now run in shared semantic processing before PDF, HTML, and DocBook rendering.
They support multiple files and category-specific citation rules. BibTeX/BibLaTeX
import remains subsequent work, with
[SwiftyBibtex](https://github.com/MaxHaertwig/SwiftyBibtex) a candidate for the
BibTeX import layer; no BibTeX dependency is added here.

## Document API and CLI

Add this package's `AsciiDocNativePDF` library product to a client and import the
module with the same name. The API accepts already-parsed semantic content:

```swift
import Foundation
import AsciiDocCore
import AsciiDocNativePDF

let document = AdocParser().parse(
    text: source,
    preprocessorOptions: .init(sourceURL: inputURL),
    xadOptions: .init(enabled: true)
)
let renderer = NativePDFRenderer(options: .init(
    columns: 2,
    columnGap: 18,
    metadata: .init(author: "Example author")
))
let result = try renderer.render(document, sourceURL: inputURL)
try result.data.write(to: outputURL, options: .atomic)
print(result.pageCount)
```

`sourceURL` is required when the document contains local block images, and is
otherwise optional. Parsing, template ingestion, source reads, and destination
writes belong to the caller. Parser warnings remain available on `document`.
Without an explicit metadata title, the document title supplies it.
`NativePDFResult.style` exposes the resolved style; backend warnings are returned
in `warnings` (and printed by the document CLI); `layoutJSON` supplies debug
positions/source mappings with an experimental schema. It does not expose the
internal flow or paginator as public API. Unsupported input throws
`NativePDFError`; underlying file/font errors can also propagate.

Each render owns its fonts, subsets, and image catalog. A renderer is a Sendable
value and can be reused or called concurrently without sharing mutable assets.
Headers, footers, page numbering, and column rules are off by default. Callers
can enable them with `NativePDFDecoration`; document-level running attributes
also opt into headers/footers. The regression harness exercises both styles.

```sh
swift run asciidoc-swift pdf --engine native \
  --columns 2 --column-gap 18 input.adoc --output output.pdf
```

This executable writes the requested PDF atomically after successful rendering;
it does not generate metrics, typography probes, or extra PDFs. Input and output
must differ. Native rendering enables XAD parsing and supports the shared
`--attribute`, `--extension`, `--stdin`, `--xad-strict`, and `--output` options.
File input defaults to an adjacent `.pdf`; stdin requires `--output`. The FOP
engine remains the default. Native layout options (`--columns`, `--column-gap`,
`--notes`, `--note-sink`, `--body-start`, `--chapter-starts`) require `--engine native`.
Stencil templates, XAD template ingestion, intermediate files, and shell escape
are options for the external engines. Use the library API to supply resolved
styles or custom fonts to native rendering.

## Style resolution and XAD

`NativePDFStyle` separates typography, block spacing, padding, list gutters,
image-caption gaps, running-text size, and the drawing palette from layout.
Configure its text roles with `NativePDFTextStyle`:

```swift
var style = NativePDFStyle()
style[.body] = .init(size: 12, leading: 18, spaceAfter: 9)
style.tablePadding = 8
style.accentColor = try NativePDFColor(hex: "#94552D")
let renderer = NativePDFRenderer(options: .init(style: style))
```

The caller's style is the base. XAD's existing typed `style` object overlays it:

```asciidoc
= Styled document
:style: {"font":{"body":"Noto Serif","heading":"Noto Serif","mono":"Noto Sans Mono"},"size":{"body":"10pt","h1":"22pt","h2":"13pt"},"line":{"leading":1.45},"color":{"text":"#243447","muted":"#586579","accent":"#94552D"}}

Body text.
```

The initial bridge supports these fields:

- `font.body`, `font.heading`, and `font.mono` must match the supplied font set's
  declared families. The bundled set is Noto Serif and Noto Sans Mono. A heading
  currently uses the body family's bold face; a separate heading family fails
  explicitly. This does not discover installed fonts or substitute missing ones.
- `size.body` sets prose and list text, `size.h1` the document title, and `size.h2`
  all section headings. Values accept `pt`, `mm`, `cm`, and `in`. Other text-role
  sizes are configurable through the Swift API.
- Size changes preserve that role's current leading-to-size ratio unless
  `line.leading` supplies a numeric multiplier. That multiplier applies to all
  text roles, including code, captions, and table cells.
- `color.text`, `color.muted`, and the native extension `color.accent` accept
  `#RRGGBB`. Other palette colors are configurable through the Swift API.

Unknown fields, malformed objects, unavailable font roles, and invalid values
fail explicitly. Sizes must be positive, leading at least 1.2 times size, and
spacing/padding finite and nonnegative. Tabs accept widths of 1...32 graphemes.
Parse with XAD enabled to obtain typed values. The renderer uses the document's
resolved attributes; it does not ingest templates or evaluate layout programs.
A caller can merge a template's typed attributes into the document before render.
The shipped XAD templates request Libertinus/Iosevka, so they require matching
font files and cannot be passed unchanged to the bundled Noto configuration.

`NativePDFFontSet` accepts explicit regular, bold, italic, and monospace font
URLs with their declared family names, plus an optional `math` TrueType font URL.
A nil `math` uses the bundled STIX Two Math face independently of the prose faces. `bundled()` returns the default URLs.
The same selected files are used for measurement and PDF emission. Supplying
custom fonts does not establish fallback, bidi, or arbitrary script support.

`page.masters.default` continues to supply page geometry. A complete
`NativePDFOptions.pageGeometry` overrides that object, including its own column
count and gap. Without an explicit geometry, `columns` and `columnGap` options
combine with the document master. The full XAD layout DSL remains future work.

## Equations

The native engine handles both inline and display math from the semantic model.
Inline forms include `$x_i^2$`, `stem:[x_i^2]`, `latexmath:[\frac{a}{b}]`, and
`asciimath:[sqrt(frac(a,b))]`. Display forms include `$$...$$` in prose,
`stem::[...]` / `asciimath::[...]` block macros, and raw delimited math blocks:

```asciidoc
[[quadratic]]
.The quadratic formula
[stem]
++++
x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}
++++
```

Use `[latexmath]` or `[asciimath]` on the same fences to select the flavor.
Fenced bodies preserve raw commands and line breaks. Display math in a prose
paragraph becomes its own flow block, with any preceding/following prose in
source order. Display math nested in an inline container is rejected.

Supported LaTeX constructs are grouped expressions, sub/superscripts in either
order, fractions (`\frac`, `\dfrac`, `\tfrac`), square roots, parentheses and
brackets, paired `\left`/`\right` delimiters, Greek letters, common relation and
arithmetic symbols, `\sum`, `\prod`, `\int`, `\lim`, upright functions such as
`\sin`, `\cos`, `\log`, and plain `\text` / `\mathrm` / `\operatorname` groups.
Explicit positive spaces include `\,`, `\:`, `\;`, `\quad`, and `\qquad`.
AsciiMath supports grouped expressions, scripts, `sqrt(...)`, `frac(a,b)`, infix
`a/b`, Greek names, functions, and the same common operators.

Each inline equation is atomic during wrapping and hyphenation. Measurement,
painting, and annotations use one cached box of shaped glyphs, ink bounds, and
vector rules. Tall boxes enlarge their row above/below the shared baseline;
paragraph pagination, widow/orphan checks, heading keeps, table rows, image
captions, footnotes, and endnotes consume those measured heights. An equation
that cannot fit a fresh region fails; it is never broken into source characters,
silently clipped, or automatically shrunk.

Display equations default to centered alignment inside their current column or
list indent. Set `style.equationAlignment` through the Swift API or use
`[stem,align=left|center|right]` per block. The `.equation` text role controls size,
minimum leading, and spacing. A display equation and its visible caption stay
together. Equations support existing `captionpos` / `captionalign`,
`objects.equation.caption`, `counter-map.equation`, collection attributes,
anchors/reftext, cross-references, and `listof::equation[]`. Counter labels follow
the existing caption policy; this does not add a separate right-margin equation
numbering scheme.

STIX Two Math is bundled and subset into PDFs that contain equations. The math
face can be replaced via `NativePDFFontSet.math`; missing glyphs fail explicitly.
PDF `ActualText` retains each equation's exact input source, including commands,
inside the surrounding logical line. It is not a MathML accessibility tree.
Debug JSON includes final `equations` with source/flavor, inline/display mode,
page/column, origin/baseline, ink extents, glyphs, and rules; enlarged rows expose
`baselineOffset` and their actual `leading`.

This is a bounded native typesetter. It uses TrueType ink metrics and proportional
spacing rules, not a complete TeX engine or OpenType MATH assembly implementation.
Other multiline environments such as `multline`, column rules/spans in arrays,
and automatic row pagination remain unsupported. Indexed roots, arbitrary macros,
negative spacing, font variants, automatic equation breaking, bidi, and tagged
math accessibility remain unsupported. Unknown commands, malformed groups,
duplicate scripts, missing arguments, inputs over 16384 UTF-8 bytes, and nesting
over 48 levels or 4096 expression nodes fail before output is replaced. `\dfrac`/`\tfrac` currently share
the ambient inline/display fraction sizing policy.

`native-equations.pdf` exercises the supported forms, source extraction, display
captions/counters/references, growing delimiters, large-operator limits, table
rows, and a note. Tests compare glyph ink bounds to independent HarfBuzz extents;
the regression validator checks the emitted glyph sizes/positions and vector
rules, source extraction, final navigation, and row geometry. `native-matrices.pdf`
extends these checks to nested grids, alignment columns, and stretched delimiters.

### Matrices and aligned environments

The supported forms follow the [amsmath conventions](https://ctan.math.illinois.edu/macros/latex/required/amsmath/amsldoc.pdf)
and [AsciiMath row-list syntax](https://asciimath.org/#syntax), within the limits below.

LaTeX environments use `&` between cells and `\` between rows. Supported
matrix forms are `matrix`, `pmatrix`, `bmatrix`, `Bmatrix`, `vmatrix`, `Vmatrix`,
and `smallmatrix`. The first has no delimiters; the others select parentheses,
square brackets, braces, single/double determinant bars, or smaller inline cells.
All matrix columns are centered on their measured widths. Empty cells and shorter
rows are padded; nested environments, fractions, roots, scripts, and
`\ldots` / `\cdots` / `\vdots` / `\ddots` are supported in cells.

```asciidoc
[stem]
++++
A=\begin{bmatrix}a&\frac{1}{x}\\c&d\end{bmatrix}
++++

[stem]
++++
\begin{aligned}
x^2-y^2&=(x-y)(x+y)\\[3pt]
\frac{x^2-y^2}{x-y}&=x+y
\end{aligned}
++++
```

`aligned` alternates right/left columns in pairs, with shared relation edges.
`alignedat` requires a pair count (`\begin{alignedat}{2}`) and omits the automatic
gap between pairs; use explicit spaces such as `\quad` where needed. `split`
provides one pair. `gathered` centers each row. `cases` supplies a left brace and
two left-aligned columns. `array` accepts a plain `l`/`c`/`r` specification such
as `\begin{array}{lcr}`. `aligned`, `alignedat`, `gathered`, and `array` accept
`[t]`, `[c]`, or `[b]` before any required column argument to select the first-row,
centered, or last-row baseline when used inside a larger expression.

`align`, `align*`, `alignat`, `alignat*`, `gather`, `gather*`, and `split` require
display math. They render as naturally sized grids using the same column rules.
Each complete display remains one XAD equation object with one caption/counter;
starred forms currently have the same appearance. This does not implement TeX's
per-row equation numbering, `\tag`, `\label`, `\nonumber`, or `\notag`.

Positive literal row spacing such as `\\[2pt]` or `\\[0.5em]` adds to the measured
ink gap. Units are `pt`, `mm`, `cm`, `in`, `em`, and `ex` (currently half an em).
Negative, computed, or excessive spacing is rejected. Bare `&` and `\` outside
environments fail; `\&` produces a literal ampersand. Environments are bounded
to 64 rows, 32 columns, and 512 explicitly parsed cells, with the existing
whole-expression depth/node limits. Unknown/mismatched environments, unsupported
array modifiers, excess alignment cells, and missing pair counts fail explicitly.

AsciiMath row lists use the same grid layout: `[[a,b],[c,d]]`,
`[(a,b),(c,d)]`, and `((a),(b))` produce square-bracket matrices or parenthesized
column vectors. Rows may contain fractions, roots, or nested matrices.

Matrices and aligned groups stay atomic, including when nested in a paragraph,
table, footnote, or endnote. A display moves intact to the next region together
with its caption; a box larger than a fresh region fails. Automatic row splitting
across pages is not implemented. Tall delimiters use vertical-only PDF scaling
so their width does not grow with the number of rows. This is measured stretching,
not OpenType MATH glyph assembly.

PSV table cells have their own escaping layer: write `\\` in the document to
preserve a math `\` row separator in a cell, and escape any literal table
separator. AsciiMath row lists avoid this additional backslash escaping.

Debug equation boxes include `grids`, with cell extents, row baselines and gaps,
column origins/widths, and alignment choices. Glyphs record `scaleY` for stretched
delimiters. The regression validator checks the emitted transforms and every
matrix glyph against this geometry, including the normal CLI's output.

## Run

Requires Swift 6.3+, HarfBuzz with subsetting support, libpng, zlib, and pkg-config.
The regression script exports artifacts through an opt-in Swift test using
`NATIVE_PDF_ARTIFACTS`, and also requires `uv` and runs the pinned `pypdf==7.3.1`
validator in an isolated environment (downloaded on the first run).
Poppler (`pdfinfo`, `pdffonts`, `pdftotext`, `pdftoppm`, `pdfimages`, `pdftohtml`)
supplies independent checks.

```sh
# macOS
brew install harfbuzz libpng pkg-config poppler uv

# Debian / Ubuntu
apt-get install libharfbuzz-dev libpng-dev zlib1g-dev pkg-config poppler-utils

# From the repository root; the script sets Homebrew's pkg-config paths.
scripts/native-pdf/run.sh
swift test --filter AsciiDocNativePDFTests
```

On macOS, the same `PKG_CONFIG_PATH` exported in `scripts/native-pdf/run.sh` is needed for
direct `swift test` commands. Windows has not been tested; system-library discovery
and linking still need an isolated Windows investigation.

The default output is `output/pdf/native-pdf/`:

- `native-bibliography.pdf`: authored labels, forward/repeated citations, notes,
  tables, section inheritance, and continuation paragraphs. The same source also
  produces `native-bibliography-columns.pdf` and `native-bibliography-cli.pdf`.
- `native-matrices.pdf`: two pages of inline/display matrices, nested cells, aligned derivations, and cases.
- `native-equations.pdf`: inline and block equations, measured tall rows, captions, and notes.
- `native-specimen.pdf`: a two-page semantic-flow specimen with four embedded fonts.
- `native-columns.pdf`: a two-page A5 specimen using two columns, explicit breaks,
  and natural continuation into the fourth region.
- `native-lists.pdf`: a two-page mixed-content specimen with three list levels,
  multi-paragraph items, numbering restarts, and items crossing region boundaries.
- `native-verbatim.pdf`: a two-page specimen with a long source listing, aligned
  literal data, captions, and code attached to a list item.
- `native-images.pdf`: a two-page specimen with distinct/reused PNGs, a JPEG,
  transparency, a tall figure, and an image attached to a list item.
- `native-tables.pdf`: a two-page specimen with a ledger crossing columns and a
  page boundary, repeated headers, cell alignment, and a table inside a list item.
- `native-generated.pdf`: a three-page specimen with contents, figures, listings,
  tables, a named requirements collection, and independently scoped counters.
- `native-navigation.pdf`: a two-page specimen with 19 annotations, five nested
  bookmarks, forward/back references, mixed link styles, and a linked table.
- `native-footnotes.pdf`: a two-page specimen with column-bottom notes, forward
  named references, repeated notes, styled bodies, and table/caption notes.
- `native-footnotes-single.pdf`: the same content in three single-column pages,
  with notes at the page bottom.
- `native-note-continuation.pdf`: a three-page specimen with long-note fragments
  alongside body text,
  active named-reference reuse, and completion in note-only regions.
- `native-document-endnotes.pdf`: a three-page specimen with one final note
  collection, styled entries, shared named notes, and long entries crossing regions.
- `native-section-endnotes.pdf`: the same source with separate preamble and
  top-level section collections, over three pages.
- `native-note-counters.pdf`: two pages sharing a zero-based named counter
  between listings, a table, and formatted page-footnote references.
- `native-note-sinks.pdf`: three pages using a literal chapter sink, section
  counter resets, and scoped identities for repeated named definitions.
- `native-page-footnotes.pdf`: a two-page specimen with one full-width note
  area beneath two body columns, cross-column named reuse, continuations,
  table/figure references, and column rules ending above the sink.
- `native-running.pdf`: four A5 pages with side-specific running text, mirrored
  margins, Roman labels in contents, and shifted links/note destinations.
- `native-book.pdf`: seven pages with Roman front matter, a body-numbering restart,
  recto chapter openings, blank versos, contents, figures, and note destinations.
- `native-book-cli.pdf`: the same book body layout from the document CLI.
- `native-page-labels.pdf`: two pages with a Unicode label format containing
  a repeated number and a suffix, preserved exactly in viewer metadata.
- `native-page-label-prefix.pdf`: the same source with a simple Unicode prefix
  encoded as one compact numbering range.
- `native-paragraphs.pdf`: two A5 pages with measured discretionary hyphens,
  bounded justification, logical source text, links, lists, and page notes.
- `native-captions.pdf`: three A5 pages with top/bottom/hidden captions,
  independent alignment, split tables/listings, counters, and caption notes.
- `native-styled.pdf`: a one-page specimen using the XAD style bridge.
- `native-document.pdf`: the same styled content from the document-only CLI,
  without the harness decorations.
- `typography-probes.pdf`: kerning, ligature, combining-mark, and accented-text probes.
- `metrics.json`: all twenty-three specimen layouts' page/column positions, image asset/placement
  records, destinations, bookmarks, link rectangles, object registries, generated
  entries, convergence evidence, footnote regions/destinations, verbatim sources/fragments,
  and independent HarfBuzz evidence.
- `verification.json` / `probe-extraction.txt`: Poppler geometry and extraction results.

```sh
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-specimen.pdf /tmp/native-specimen
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-columns.pdf /tmp/native-columns
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-lists.pdf /tmp/native-lists
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-verbatim.pdf /tmp/native-verbatim
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-images.pdf /tmp/native-images
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-tables.pdf /tmp/native-tables
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-generated.pdf /tmp/native-generated
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-navigation.pdf /tmp/native-navigation
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-footnotes.pdf /tmp/native-footnotes
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-footnotes-single.pdf /tmp/native-footnotes-single
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-note-continuation.pdf /tmp/native-note-continuation
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-document-endnotes.pdf /tmp/native-document-endnotes
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-section-endnotes.pdf /tmp/native-section-endnotes
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-note-counters.pdf /tmp/native-note-counters
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-note-sinks.pdf /tmp/native-note-sinks
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-page-footnotes.pdf /tmp/native-page-footnotes
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-running.pdf /tmp/native-running
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-book.pdf /tmp/native-book
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-page-labels.pdf /tmp/native-page-labels
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-page-label-prefix.pdf /tmp/native-page-label-prefix
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-paragraphs.pdf /tmp/native-paragraphs
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-captions.pdf /tmp/native-captions
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/native-document.pdf /tmp/native-document
pdftoppm -scale-to 1200 -png output/pdf/native-pdf/typography-probes.pdf /tmp/typography-probes
```

The probe uses the pinned fork's `TrueTypeFont` and `show`. The blue marker is
the font API's measured width; the red marker is the positioned glyph run's
advance. Verification independently obtains that advance from Poppler's PDF text
geometry. It also checks every probe glyph position against independent HarfBuzz
advances and offsets, and requires exact source strings in extracted text.
Nominal unpositioned advances remain in `metrics.json` for comparison.

## Page masters and columns

The parser enables XAD typed attributes. A document can supply the same
`page.masters` object used by XAD templates, for example:

```asciidoc
= Example
:page.masters: {"default":{"size":"A5","margins":{"top":"18mm","right":"14mm","bottom":"16mm","left":"14mm"},"duplex":false}}

Text flows in the selected native body region.
```

Only the `default` master is selected. Sizes are A4, A5, Letter, Legal, or a pair
of physical lengths such as `148mm 210mm`; optional `portrait` and `landscape`
suffixes select orientation. Margins use `pt`, `mm`, `cm`, or `in`. Missing sides
retain the renderer defaults. Invalid geometry, unsupported units, unknown
default-master properties, and incompatible side dimensions fail explicitly.
Duplex margins are described below.

Columns are renderer options, pending the bridge from XAD layout programs:

```sh
swift run asciidoc-swift pdf --engine native \
  --columns 2 --column-gap 18 \
  Tests/AsciiDocNativePDFTests/Resources/column-specimen.adoc --output /tmp/columns.pdf
```

The gap is in points. Columns fill left to right, then advance to the next page.
Titles and headings occupy their current column. Heading chains keep with the
first two lines of following prose; paragraph fragments keep at least two lines.
An unfit heading group fails explicitly. Legacy static decorations are omitted
when they cannot fit; running templates use ellipsis and validate their bands.

The renderer interprets `columnbreak::[]` and `pagebreak::[]` block macros.
A page break advances to the first column of the next page. Breaks at an empty
region coalesce, and trailing breaks do not add blank pages. These are
native renderer controls; the production converters do not acquire these semantics.

The bundled column specimen exercises both explicit controls and automatic
overflow. `scripts/native-pdf/run.sh` validates the bundled specimens: Poppler checks paper
dimensions, font embedding, body text staying within columns, and every source
line's extraction in flow order. Its two-page assertions apply to these fixtures,
not arbitrary custom input.

## Running content, page labels, and duplex margins

`NativePDFDecoration.running` accepts section-aware header/footer templates:

```swift
let renderer = NativePDFRenderer(options: .init(
    pageGeometry: .init(left: 64, right: 32, top: 54, bottom: 48, duplex: true),
    decoration: .init(running: .init(
        header: "{section}",
        footer: "{page} / {last-page}",
        versoHeader: "{document}",
        headerAlignment: .outer,
        footerAlignment: .outer,
        suppressFirstPage: true
    )),
    pageNumbering: .init(style: .lowerRoman, start: 5)
))
```

Templates support `{document}`, `{chapter}`, `{section}`, `{page}`, `{pages}`,
and `{last-page}`. `{pages}` is the physical page count; `{page}` and
`{last-page}` use the configured printed labels. `{{` and `}}` escape braces.
Unknown placeholders, unmatched braces, newlines, and control characters fail
explicitly. Substituted titles are text, and are not interpreted as templates.

Chapter context is the latest top-level semantic heading; section context is the
latest heading at any depth. Visible counter prefixes are retained and inline
note markers/bodies are excluded. Headings at the opening of a page update its
running context immediately. A heading after body content, including one in a
later column, updates the context carried to the following page. Generated
Contents/Notes headings do not change semantic context. Context works even when
`sectionBookmarks` is disabled, and note-only continuation pages inherit it.

Common `header` and `footer` templates can be overridden with `rectoHeader`,
`versoHeader`, `rectoFooter`, and `versoFooter`; an empty override suppresses that
band. Alignment accepts `left`, `center`, `right`, `inner`, or `outer`.
The first physical page is recto, regardless of numbering start or format.
`suppressFirstPage` hides both bands on that page. `headerRule` defaults to true.
Running text uses the regular body font at `style.runningTextSize`. It stays
within the page's body width, with grapheme-safe ellipsis for long text. It needs
a reserved margin of at least three text sizes (minimum 24pt), with enough room
for the actual font metrics; insufficient margins fail explicitly. Running
content and the legacy static `header`/`footer`/`pageNumbers` decoration options
cannot be combined. `columnRules` remains independent.

Document-level `running.header` and `running.footer` attributes supply templates
when the API does not provide `decoration.running`. This is also available to
the document CLI:

```asciidoc
= A book
:page.masters: {default:{size:"A5",duplex:true,margins:{top:"54pt",bottom:"48pt",inner:"64pt",outer:"32pt"}}}
:counters: {page:{within:"doc",start:10,format:"Page {n}"}}
:running.header: {section}
:running.footer: {page} / {last-page}

== Introduction

Body text.
```

Section-scoped running attributes are not yet represented in the semantic AST;
this bridge reads document-level attributes and derives changing context from
headings. It does not evaluate running-content expressions from layout programs.

`NativePDFPageNumbering` supports decimal, lower Roman, and upper Roman labels,
a positive integer start, and literal text with `{n}`. Roman labels are limited
to 1...3999 and integer overflow fails explicitly. Without an explicit API
numbering option, `counters.page` supplies the start/format with decimal digits.
The reserved page counter cannot be mapped to semantic objects. Its scope is
`doc`; arbitrary section restarts fail. The book policy below supplies an explicit
front-matter/body boundary. Unknown scopes retain the usual warning and fall
back to `doc`. Printed labels feed running templates, static page-number
furniture, and generated contents/object lists. Navigation retains physical page
indices. The book policy below can restart numbering at the body boundary. Final labels
also supply PDF viewer `/PageLabels` metadata, as described below.

With `duplex:true`, `left`/`right` describe recto margins and mirror on verso.
Alternatively, use `inner`/`outer` for a left-to-right binding edge. Explicit
`margins.recto` and `margins.verso` dictionaries accept `inner`, `outer`, `top`,
and `bottom`, inheriting unspecified values from the common margins. Binding margins cannot be mixed with `left`/`right`. The Swift API
also accepts `versoLeft`/`versoRight` overrides. Both sides must retain equal
horizontal margin totals and identical top/bottom margins, so body width,
column widths, and body height stay constant. Unsupported side dimensions fail.
Without a book policy, chapter pagination follows source flow and explicit breaks.
The renderer translates
body text, markers, images, table cells, verbatim panels, note areas, links,
bookmarks, and destinations together after pagination has converged.

`native-running.pdf` demonstrates four A5 pages, mirrored margins, side-specific
headers, first-page suppression, Roman labels, clickable contents, tables,
images, listings, and page-footnote links. The independent verifier compares
painted running text with its recorded positions, checks every source line,
and verifies annotations and outline destinations on the mirrored pages.
Debug JSON includes per-page `pageFrames` (side, margins, label, chapter,
section), `pageLabels`, and `runningText` (full/painted text, truncation, bounds).

## Front matter and chapter starts

`NativePDFOptions.bookLayout` splits the document at an anchored top-level
semantic section. It keeps prefaces and other earlier sections in front matter,
then restarts the body's page numbering independently:

```swift
let renderer = NativePDFRenderer(options: .init(
    decoration: .init(running: .init(header: "{section}", footer: "{page}")),
    pageNumbering: .init(style: .decimal, start: 1),
    bookLayout: .init(
        bodyStartID: "body",
        frontMatterNumbering: .init(style: .lowerRoman, start: 1),
        chapterStarts: .recto
    )
))
```

The body section has an anchor such as `[[body]]` before `== First chapter`.
A missing ID, a nested section, or an ID on another block fails explicitly.
The boundary is selected by identity, not by heading text or a guessed page
number. The body always starts on a new page in the first column. Sections
before that boundary keep their authored page-flow behavior.

Front matter defaults to lower Roman numbering from one. The body uses
`pageNumbering`, or the existing document-wide `counters.page` policy, with
decimal numbering from one as the fallback. Each policy supports its own
start/format. If the body is the first content, the empty front-matter sequence
is omitted. A document title before the body is front matter. The opt-in book
policy does not change semantic heading, figure, listing, table, or note counters.

`chapterStarts` applies to the body section and subsequent top-level semantic
sections, including their subtrees. It has three choices:

| Policy | Behavior |
| --- | --- |
| `.flow` | Start the body on a new page, then let later chapters flow normally. |
| `.page` (default) | Start each body chapter on a fresh page in the first column. |
| `.recto` | Start each body chapter on a fresh physical recto page, inserting a blank verso when needed. |

Nested headings do not acquire chapter breaks. Authored `pagebreak::[]` controls
coalesce with automatic chapter breaks, and a trailing break does not add a
blank page. Recto is determined by the physical page index; changing the printed
numbering start does not change sheet parity. Recto starts work with symmetric
margins too; `page.masters.default.duplex:true` independently enables mirroring.

Alignment blanks count in the sequence to which they belong. With one page of
front matter and two short recto chapters, the labels are `i`, `ii` (blank),
`1`, `2` (blank), `3`. No blank is appended after the final chapter. Blanks have
no headers, footers, rules, body content, notes, or annotations. This remains
true with either static decorations or running templates enabled. `{pages}`
counts all physical pages, including blanks, and `{last-page}` is still the
last printed label of the whole document. For simple book folios, use `{page}`.

Chapter breaks are applied after section endnote collection, keeping the prior
section's Notes before the next chapter. Long note continuations can consume
body regions without placing a chapter in the second column. Recto blanks are
inserted after note reflow, so they never become note sinks or receive queued
continuations. Notes may continue across a numbering boundary with their
existing note identity and counter; the book policy changes page numbering.

Generated contents/object lists, numbering sequences, and recto alignment
resolve inside the same bounded layout iteration. Both Roman-label width and
inserted-page shifts participate in convergence. Printed labels use their
sequence, while annotations and outlines retain final physical destinations.
Images, table cells, verbatim panels, note fragments, and all navigation
positions are remapped together before mirrored margins and running text are
resolved. The maximum layout-pass option and explicit convergence failures
remain in force.

The document CLI exposes the body anchor and chapter-start policy:

```sh
swift run asciidoc-swift pdf --engine native \
  --body-start body --chapter-starts recto \
  input.adoc --output output.pdf
```

`--body-start` alone uses fresh-page chapter starts. `--chapter-starts` requires
`--body-start`; duplicate options, invalid policies, and bad boundaries fail
before replacing the requested output. Custom front-matter numbering is
currently configured through the Swift API. This is a native book policy, not
an implementation of XAD layout-program page sequences or arbitrary scoped
page-counter resets. Final numbering sequences also supply PDF viewer labels.

`native-book.pdf` has two Roman-numbered front-matter pages, body chapters
labelled 1/3/5, and two empty versos: seven physical pages. The independent
checks compare final labels and targets, verify that blank pages have no paint
operations or annotations, and check remapped images, panels, and table-cell
rectangles against the emitted PDF. The CLI generates the same body layout in
`native-book-cli.pdf`. Debug JSON records `blankPages`, `pageSequences` (name,
start page, count, numbering policy), and each frame's `sequence`/`isBlank` flags.

## PDF viewer page labels

Every rendered document now emits a `/PageLabels` number tree, using the final
`pageSequences` and `pageLabels`. This is automatic and independent of whether
headers, footers, or printed page numbers are enabled. A book's viewer labels
restart at the same physical body boundary as its printed numbering. Counted
blank versos retain their labels while remaining empty and unannotated.

Decimal and Roman numbering with a format ending in one `{n}` token uses a
compact range per sequence, with the corresponding PDF numbering style,
positive start, and optional prefix. Formats with a suffix or repeated `{n}`
use exact prefix-only labels for individual pages. For example,
`Å-{n} ({n})` yields viewer labels `Å-4 (4)`, `Å-5 (5)`, without dropping any
part of the authored format. Prefixes use UTF-16BE PDF text strings. The
[W3C PDF17 technique](https://www.w3.org/WAI/WCAG22/Techniques/pdf/PDF17)
illustrates the standard page-label dictionaries.

Labels do not change physical page indices, Link annotation destinations,
outline destinations, or body layout. The renderer checks that the metadata
policies reproduce the exact finalized labels before writing the PDF. This
does not add tagged-PDF structure or change text-extraction order.

The independent verifier reads every document's labels through pypdf and
compares them with finalized printed labels. It checks compact Roman/decimal
book ranges, body restarts, counted blanks, a Unicode prefix, and a format with
both a repeated token and suffix. A macOS PDFKit reader check also confirms the
book, document CLI, running-text specimen, and both custom-format specimens;
`pdfkit-page-labels.txt` records that check in the output directory. Other viewer
UIs and Linux/Windows reader behavior have not been checked here.

## Paragraph hyphenation and justification

Both features are opt-in. The default remains ragged body paragraphs without
automatic hyphenation. Enable them through the resolved style:

```swift
var style = NativePDFStyle()
style.paragraphAlignment = .justified
style.hyphenate = true
style.hyphenationLanguage = "en-US"
style.maximumWordSpaceExpansion = 1.5
let renderer = NativePDFRenderer(options: .init(style: style))
```

The native XAD bridge accepts `style.line.align` (`left` or `justify`) and boolean
`style.line.hyphenate`; the document's ordinary `lang` attribute selects the
hyphenation language. These paragraph properties are native style extensions,
not execution of XAD layout programs:

```asciidoc
= Measured prose
:lang: en-US
:style: {line:{align:"justify",hyphenate:true}}

Body paragraphs use measured discretionary breaks and bounded word spacing.
```

Automatic hyphenation and justification apply to body paragraphs, including
list items and continuation paragraphs. Headings, captions, generated lists,
verbatim blocks, table cells, and note bodies keep their existing policies.
Justification excludes the paragraph's final line and lines ending at an authored
hard break. A column/page boundary does not itself make a line final. Paragraph
keeps, widow/orphan rules, list gutters, and note reflow still apply.

Only ordinary U+0020 spaces outside inline code are stretched. Nonbreaking
U+00A0/U+202F spaces retain their semantics. Inline code retains its internal
spacing. The extra space is uniform across eligible spaces on a line and cannot
exceed `maximumWordSpaceExpansion` times that line's narrowest natural space;
the default 1.5 permits at most 2.5 times the natural space in total. The option
accepts finite values of 0...4. A line that cannot fill its measure within that
limit remains ragged, with `justificationLimited` recorded in the layout.

The bundled Liang patterns support American English (`en-US`, `en_US`, or `en`).
They include the upstream exception list and use left/right minima of 2/3
extended graphemes. Other languages fail clearly while automatic hyphenation is
enabled unless the caller supplies a matching `NativePDFHyphenator`:

```swift
let dictionary = try NativePDFHyphenator(
    language: "sv", patterns: patternText, exceptions: exceptionWords,
    leftMinimum: 2, rightMinimum: 2
)
style.hyphenationLanguage = "sv"
let renderer = NativePDFRenderer(options: .init(style: style, hyphenator: dictionary))
```

Caller pattern data is whitespace-separated Liang data, such as `hy3phen`, not a
TeX program. Exceptions use `hy-phen-ation`; an exception without hyphens forbids
breaks. Data is bounded and validated. Language matching is explicit and uses
the document-level attribute; per-span language changes are future work. There
is no dependency on an installed spellchecker, TeX executable, or OS hyphenator.

Body prose also honors authored U+00AD soft-hyphen hints without an automatic
dictionary. They remain invisible unless selected as a break. Automatic breaks
avoid inline code, acronyms, numeric tokens, and URL-like words. Words attached
to note markers stay together. The existing grapheme-safe emergency wrapping
remains available for oversized tokens without a usable discretionary break.
The algorithm is greedy with measured break candidates; it does not add
paragraph-wide optimization, hyphen ladders, justification by glyph scaling,
space shrinking, or general Unicode line-breaking/bidi support.

Inserted hyphens are painted but do not become source text. The complete logical
word is attached to its first fragment through `ActualText`; subsequent fragments
have empty replacements, including across columns/pages. ActualText-aware copy
and search see the word once. Selection can therefore locate it at that first
fragment. Poppler and macOS PDFKit were checked; this does not establish reading
order in all readers or change the existing PDFKit list-order limitation.

Painting and navigation share the same run advances, including expanded spaces,
so link rectangles and note-reference destinations follow the justified text.
Debug JSON retains `paragraphSources`, per-run logical `sourceText` replacements,
`naturalWidth`, `wordSpacing`, `justificationLimited`, and `hyphenated` flags.

`native-paragraphs.pdf` exercises two A5 pages and four body columns, styled and
linked prose, manual hints, a list crossing a column boundary, literal code,
nonbreaking spaces, and full-width page notes. The verifier checks 17 hyphenated
and 45 justified lines, complete logical source coverage, final-line policy,
annotations, and painted text edges. It independently reads 53 logical text
spans and 180 expanded spaces from PDF text-position operators and embedded CID
font widths. A PDFKit whole-word extraction check is recorded in
`pdfkit-paragraph-extraction.txt` in the output directory.

## List layout

Lists are lowered from `AdocList` and `AdocListItem`, including nested children
and attached continuation paragraphs. Each list reserves a gutter based on its
widest marker, with an eight point gap before the text. Wrapped lines and later
paragraphs share that text edge. Each nested list measures a new gutter inside
its parent's region. The remaining width is used for wrapping, and excessive
indentation fails explicitly.

```asciidoc
[start=8]
. A numbered item with *emphasis*.
+
A continuation paragraph belonging to the same item.
** A nested bullet.
** Another nested bullet.
. The next numbered sibling.
```

Numbering is decimal, starts at one for each list, and accepts a positive
`start` attribute. Bullets use the embedded font's U+2022 glyph. A marker is
painted on its item's first line only. Long principals and continuation
paragraphs can span regions; short principals keep with the start of their
children. Unstyled open blocks attached to items can contain multiple paragraphs.
Leaving a list restores the surrounding text region's full width.

List titles, alternate numbering styles, callouts, and unsupported child blocks
fail explicitly. Definition lists and task lists remain outside this subset;
the current core list parser does not preserve task-checkbox state.

The verifier checks every marker's first-line association, each sibling list's
stable indent, and the painted marker/text bounds against Poppler's PDF geometry.
It also verifies that all source lines and markers extract in flow order, and
that split paragraphs retain at least two lines per region. The specimen spans
all four regions; a long item crosses a page boundary with one marker.

The fork's `withActualText` API groups a marker and its first styled text line
into one logical PDF span. Poppler preserves this order. A manual macOS PDFKit
check found that `PDFDocument.string` still groups some right-aligned numbers
into a separate column (for example `8. 9. 10. 11.` before their text), despite
these spans. `pdfkit-list-extraction.txt` records that result. Source strings are
preserved, but PDFKit's reading order is not reliable for this specimen. Tagged
PDF structure and broader reader interoperability remain future work.

## Listings and literal blocks

Fenced listings (`----`), source listings (`[source,swift]`), and delimited
literal blocks (`....`) use their parsed `text.plain` directly. Inline-looking
stars, underscores, and backticks remain literal. Rendering does not undo
preprocessing or attribute expansion already applied by the core parser.

The initial style uses the embedded Noto Sans Mono face at 9.2 pt with 14 pt
leading. Leading, repeated, and trailing spaces and blank source lines are
preserved. CRLF and CR line endings become LF. Tabs advance to four-character
stops, counting extended graphemes. Other control characters fail explicitly.
An empty block still occupies one blank row and a shaded box.

Long lines prefer whitespace wrap boundaries without trimming the whitespace.
Oversized tokens split at extended grapheme boundaries. A soft-wrapped fragment
has an eight point visual inset and a small bent arrow drawn in its gutter;
neither inserts characters into the source text. Syntax highlighting and line
numbering are not implemented. Source-language metadata is retained in metrics.

Block titles become italic captions kept with the first two rows (or the sole
row of a one-line block). Code can continue through columns and pages. Each
region receives a shaded fragment with eight point padding on every side, with
a small top-edge mark when the block continues from a previous region. Split
blocks retain at least two rows per fragment. Listings and literals attached to
list items inherit the item's inset, and later paragraphs restore the item text
edge outside the code padding.

`verbatimSources` in each layout records parsed source text and expanded logical
lines. Each positioned code row records its source line and soft-wrap fragment;
`verbatimFragments` records the surrounding boxes. The verifier reconstructs
every expanded source line without discarding spaces, checks nonblank row text
and bounds against Poppler, and checks padding and region bounds for every box.
Blank rows retain vertical space and participate in those fragment checks.
Generic PDF extractors may return soft-wrapped rows as separate lines; the
source-line mapping in metrics provides reconstruction of the logical lines.

The bundled specimen exercises three blocks across all four regions. Its long
listing crosses a page boundary, and its literal block also crosses a region.
Callout lists, custom substitution requests, highlighting, and line-numbering
options remain unsupported and fail explicitly.

## Object caption presentation

The existing XAD `objects` policy now controls caption position and alignment
for `figure`, `table`, `listing`, and `literal` objects:

```asciidoc
= Object presentation
:objects: {figure:{caption:{position:"top",align:"left"}},table:{caption:{position:"bottom",align:"right"}},listing:{caption:{position:"bottom",align:"center"},label:{show:false}}}

.An authored title
image::plot.png[Plot,width=50%,align=right]
```

`caption.position` accepts `top`, `bottom`, or `none`; `caption.align` accepts
`left`, `center`, or `right`. Caption alignment is independent of the image's
`align` attribute. Lines align within the object's available body frame,
including any list indentation, rather than a narrow image's raster bounds.
Wrapped captions align each line independently and use their existing text role;
paragraph justification/hyphenation does not apply to them.

Renderer defaults are preserved: figure captions are below their images and
inherit image alignment; table/listing/literal captions are above their bodies
and left-aligned. A missing title never invents a caption. `position:"none"`
omits both caption text and its visible counter prefix. `label.show:false` or
`label.style:"none"` hides only the prefix while retaining caption text.

Per-block attributes override the document policy:

```asciidoc
.An authored override
[captionpos=bottom,captionalign=right]
image::plot.png[Plot,align=left]
```

The same `captionpos` and `captionalign` attributes apply to tables, listings,
and literal blocks. The API supplies base policies through the resolved style:

```swift
var style = NativePDFStyle()
style.captions["figure"] = .init(position: .top, alignment: .left)
style.captions["table"] = .init(position: .bottom, alignment: .right)
let renderer = NativePDFRenderer(options: .init(style: style))
```

Effective precedence is per-block attributes, typed document `objects` policy,
API style, then renderer defaults. Individual missing document fields retain
their base values. Unknown kinds/properties, malformed values, `justify`, and
side/margin placements fail explicitly. The existing label bridge still accepts
`show` and `style`; separate label position/alignment and other object kinds
remain unsupported. Only document-level policies are read; this does not add
section-scoped policy snapshots or XAD layout-program evaluation.

Figure bodies and captions fit as one unit, with the existing image-caption gap
on either side. A top table/listing caption stays with the first body group.
For a bottom caption, the last table row (plus repeated headers when needed) or
last listing/literal fragment reserves the complete caption and its initial
note fragments. The caption does not keep with the following paragraph. Long
objects can still span columns/pages, with captions emitted once. Impossible
keep groups fail rather than leaving an orphan caption. Authored spacing and
caption text-role spacing remain in effect.

Counters are assigned in semantic source order before captions move. Object
numbers, titles, list membership, and reference labels remain available when a
caption or just its prefix is hidden. Generated contents/object lists resolve
against final object positions. Bottom-caption references, bookmarks where
applicable, and generated-list links target the beginning of the body rather
than its trailing caption. Top-caption objects retain their caption as the
first rendered destination. Mirrored frames move caption text and annotations
with the rest of the layout.

Visible caption links and notes keep their metadata and final positions for
footnotes, page-wide sinks, and endnote collection. Suppressed captions are not
lowered into visible inline content, so they create no phantom notes. A named
note definition needed elsewhere must be supplied in visible content rather
than only inside a suppressed caption.

`native-captions.pdf` demonstrates three A5 pages and six columns, five visible
captions, two suppressed titles retained in object lists, a table and a listing
crossing columns, independent figure/caption alignment, label-only suppression,
caption notes, and mirrored margins. Independent checks verify text edges,
actual image placement, object-body destinations, final-fragment caption keeps,
source rows, note placement, generated pages, and annotation rectangles. Debug
JSON adds `captions` records with object kind, body/caption block IDs, resolved
position/alignment, and caption line indices; images also expose caption policy.

## Block images

`image::target[alt,width,height]` accepts positional or named `alt`, `width`,
`height`, and `align` attributes. Quoted positional alt text can contain commas
and equals signs. A block title supplies a caption below the image by default;
object policy or caption attributes can move, align, or suppress it.

```asciidoc
= Example
:imagesdir: Images

.An example figure
image::pipeline-a.png[Teal bars,width=50%,align=center]
```

Relative targets resolve from the source document's directory and its
`imagesdir`; absolute file paths also work. Targets and directory names can
contain spaces. The renderer loads local files only. Missing files, unsupported
formats/options, invalid dimensions, and remote targets fail explicitly.

Bare dimensions and `px` use 96 pixels per inch (0.75 points per pixel). Physical
lengths accept `pt`, `mm`, `cm`, and `in`; percentages are accepted for width and
refer to the current region, including any list inset. Width and height are
bounding dimensions: fitting always preserves aspect ratio and also respects
the available page-body height. Natural size is the pixel dimensions at 96 dpi,
with no default upscaling. Explicit dimensions can upscale within the region.

Alignment is left, center (default), or right. Captions wrap to the region width
and follow the same alignment. Image/caption groups are indivisible. A tall
image is fitted after reserving caption space and preceding heading/short-parent
keeps, so the complete group can move into a fresh region. Images attached to
list items use the item's narrower region. Image-only pages count correctly
even when they contain no caption text.

PNG samples up to 8 bits are decoded to RGB with a soft mask for transparency.
16-bit PNGs are explicitly rejected: their color-conversion path has not been
validated for this renderer. JPEG bytes are embedded directly. Color profiles
and EXIF orientation are not managed; use prepared, upright RGB assets. SVG,
PDF, inline images, image links, remote loading, and tagged alternative text
remain outside the subset. Alt strings are retained in placement metrics.

Decoded assets are cached and repeated placements share PDF image objects.
The pinned fork fixes resource identity to cover all image samples, encoding
metadata, and alpha data. The two PNG charts deliberately share their initial
pixels but remain distinct; the repeated chart and badge reuse their objects.

`pdfimages` verifies embedded RGB samples, JPEG bytes, alpha masks, dimensions,
and resource reuse. Expected fixture pixels come independently from ImageMagick
at fixture-generation time. `pdftohtml` verifies the actual painted positions
and dimensions, while text geometry checks verify captions. The test tools do
not require ImageMagick: fixtures and their expected fingerprints are bundled.
Rebuilding fixtures with `scripts/native-pdf/make-image-fixtures.py` requires ImageMagick 7.

## Tables

Structured `AdocTable` rows become a measured rectangular grid in the current
region, including any list inset. All columns together fill that width. The
`cols` subset accepts positive integer proportions with optional `<`, `^`, or
`>` alignment, plus repetition such as `3*` or `2*^1`. Without `cols`, columns
have equal widths and use the AST's column alignments where present.

```asciidoc
.A small ledger
[cols="1,3,>1",options="header"]
|===
| Step | Evidence | Count
| 01 | *Measure* before painting. | 12
| 02 | Keep the row together. | 7
|===
```

By default, each cell has six points of padding and uses ten point text with
fifteen point leading. The resolved style can change these values. Cell text wraps at its own available width with the same grapheme-safe
line breaker as prose. Data, header, strong, emphasis, and monospace cell styles
are supported. Data cells parse inline styles; monospace cells retain literal
inline-looking characters while using prose whitespace handling. Proportional/monospace font
styles retain the renderer's explicit rejection. Empty cells still occupy one
line. Cell overrides and column defaults support left/center/right alignment;
cell overrides also support top/middle/bottom vertical alignment.

The row height comes from its tallest cell. Rows remain indivisible. A row that
cannot fit after the repeated headers moves to the next column or page; a row
and header group taller than a fresh region fail explicitly. All leading header
rows repeat together at every continuation, shaded and bold by default. A
header group stays with at least one data row, except in a header-only table.
Captions appear once above the table and keep with the first header/data group,
as do preceding headings and short list principals. Table continuations do not
repeat the caption. Ordinary prose resumes at its original text edge.

The renderer accepts the structured rows supplied by the core parser, including
its current PSV/CSV/TSV/DSV parsing semantics. It does not repair malformed input
or add CSV quoting semantics. Ragged grids, row/column spans, nested AsciiDoc or
passthrough cells, literal cells, footer rows, custom widths/borders/backgrounds,
and unsupported `cols` styles/options fail explicitly. Row splitting, automatic
content-based column widths, tagged table structure, and table accessibility
remain future work.

`tableSources` records source cell text after inline interpretation, column
weights, and header counts. `tableRows` records each primary or repeated row,
its cell geometry, alignment, and indices into positioned text lines. The
verifier checks source cells in order, intact rows, repeated header groups,
caption keeps, padding, alignment, and proportional widths. Poppler independently
checks painted text positions, extraction order, and column boundaries. The
bundled ledger crosses a page boundary; smaller tables exercise list insets and
vertical alignment. Unit tests also cover multiple header rows, empty/header-only
tables, unsupported cells, and unfit rows.

## Links, cross-references, and bookmarks

Text links use the existing semantic link/xref nodes. The renderer also accepts
HTTP(S) and mailto inline macros produced by the parser for ordinary URL syntax:

```asciidoc
Read https://example.com[the project site] or mailto:reader@example.com[email us].
Jump forward to xref:details[] or <<details,an explicit label>>.

[[details,Detailed explanation]]
== Details

Return with link:#details[an internal link].
```

HTTP(S) URLs require a host; mailto links require a nonempty address. URI paths
are percent-encoded through Foundation before emission. Relative file links,
other schemes, and cross-document/Antora references are outside this subset and
fail explicitly. Links are embedded as annotations; rendering does not open or
fetch them. Plain URLs in verbatim/monospace table cells remain literal text.

Local references require explicit block IDs (`[[id]]` or `[#id]`), matched
case-sensitively. Automatic section IDs and inline anchors are not generated.
`xref:id[]` and `<<id>>` choose reference text, then a block/section title, then
the ID itself. Explicit labels can contain supported inline font styles. Links
inside link labels fail explicitly. Missing targets, duplicate/empty IDs, and
anchors with no rendered content fail before a PDF is returned.

Destinations follow the first rendered content of a block: a heading, the
caption above a table/listing/figure, or the body when the caption is hidden or
below it. List and item IDs use their first text/marker position.
Forward and backward references resolve after pagination, so column/page moves
do not leave stale destinations. The PDF uses explicit page/XYZ destinations;
it does not publish an externally addressable named-destination tree yet.

Link targets stay attached to styled runs through word wrapping and grapheme
splitting. Linked text uses the resolved accent color and an underline. Each
contiguous linked span on a rendered line receives an annotation, bounded by its
actual advance, font ascent, and descent. A long label can receive multiple
annotations across columns/pages; unlinked neighbours keep their own metadata.
Table links, including repeated headers, use each final cell placement. Image
links and tagged link structure remain outside this subset.

All semantic sections become nested PDF bookmarks using their AST hierarchy and
final heading positions. Titles preserve Unicode, including surrogate pairs.
Bookmarks do not require section IDs. Set `NativePDFOptions.sectionBookmarks`
to `false` to omit the outline while retaining internal link destinations.
Bookmarks currently expand their complete hierarchy. Printable contents and
object lists are described below; inline page-number references remain future work.

The layout diagnostics record `destinations`, `bookmarks`, and `links`. Poppler
checks painted text positions and exact extraction. Independently, pypdf reads
the actual annotation dictionaries, rectangle coordinates, URI actions, internal
page references, Unicode outline titles, parent/sibling links, descendant counts,
and bookmark coordinates. Every emitted specimen is checked, including outputs
with no links or bookmarks. The new fixture has a forward jump to page two,
back links, a Unicode URI, a mixed-style label, and table-cell links. Unit tests
also exercise image anchors and a linked paragraph crossing columns and pages.
A macOS PDFKit reader check independently recognized all five bookmarks, all 19
annotations, and 11 internal link actions; `pdfkit-navigation.txt` records it in
the output directory. This does not change the separate PDFKit list-reading-order
limitation documented above.

Navigation testing exposed debug-stack exhaustion when nested sections retained
the parser's large leaf-block dispatch frame at every level. Section recursion
now uses a smaller wrapper; metadata/scoped-attribute behavior remains covered
by the full core suite and a five-level section regression.

## Generated lists and XAD counters

A shared registry supplies contents, figures, listings, tables, named collections,
and named counter series. The native block controls place a generated list at
its source position:

```asciidoc
toc::[title=Contents,levels=3]
listof::figure[]
listof::listing[]
listof::table[]
listof::requirements[title=Requirements]
```

`toc` selects headings in document order, indented by semantic nesting depth.
Its default maximum depth is six. `listof` accepts an object kind, an authored
collection name, or a counter name; selecting a shared counter can combine kinds.
A block title can supply the generated list's title instead of `title=`.
Known empty lists display “No entries.” Unknown sources fail explicitly.
Generated titles/entries do not register themselves or advance source counters.
Controls can occur in section bodies, but are not yet supported inside list items.
These are native block controls; they do not add full XAD Layout DSL evaluation.

The implementation follows XAD's existing draft counter attributes:

```asciidoc
= Example
:counters: {section:{within:"doc",start:1,format:"{n}"},figure:{within:"doc",start:1,format:"Figure {n}"},sample:{within:"section",start:1,format:"Listing {n}"},requirement:{within:"doc",start:100,format:"R{n}"}}
:counter-map: {heading:"section",figure:"figure",listing:"sample",requirements:"requirement"}
:counter-placement: {heading:"prefix","figure-caption":"prefix","listing-caption":"prefix"}
:objects: {listing:{label:{show:false}}}

listof::requirements[]

[collect=requirements,order=2]
An authored requirement.
```

Counter names are arbitrary except for the reserved `page` sequence described
above. A mapping normally selects the semantic object kind
(`heading`, `figure`, `listing`, `literal`, `table`, `paragraph`, or `list`).
The native extension also allows a `collect` name as the mapping key; that
mapping takes precedence over the object's kind. Each object advances one mapped
series. Mapping multiple kinds to one series shares its sequence in source order.
Without a mapping, no counter label is invented.

`within:doc` runs through the whole document. `within:section` resets on entry to
each top-level semantic section; nested sections do not reset it. A preamble uses
an initial scope. In accordance with the XAD draft, unknown scopes fall back to
`doc`, with a backend warning. Starts must be representable integers; numeric
zero/one stay distinct from JSON booleans. Formats accept literal text and `{n}`.
Unknown format placeholders, undefined mappings, overflow, and unsupported
placement/presentation policies fail explicitly.

Labels are assigned once, before pagination passes. Prefix placement is the
default; `counter-placement` can select `prefix` or `none`. Caption placement keys
include `figure-caption`, `listing-caption`, `literal-caption`, and `table-caption`.
The initial `objects.K.label` bridge supports boolean `show` and `style` of
`prefix`/`none`. It affects visible source labels while retaining counter values
for generated entries and references. Caption position/alignment is supported
as described above; margin labels and separate label positioning remain unsupported.

Headings receive a space after the formatted label; captions and numbered
paragraphs receive `: `. Captions remain absent when no title was authored.
Unlabeled xrefs use the formatted counter label plus title when one is available;
authored reference text and explicit xref labels retain precedence.
Section numbering currently follows the configured flat series; hierarchical
number formats are not implemented.

Headings and captioned objects participate in their kind lists. Untitled objects
still advance mapped counters but are omitted from ordinary object lists.
`collect=name` opts a block into a named collection without removing it from flow.
Collected paragraphs use their title or principal text as the entry title; other
collected objects need a title or counter label. Collection `order` is a finite
number, defaults to zero, and sorts ties by source order. Invalid values warn and
use zero. Collection sorting never changes counter assignment in source order.
Slots, movable/copied flows, and arbitrary object rendering remain
outside this renderer's current block subset.

Entries wrap within their region and retain their page number on the last line.
Each entry stays intact when moving to another column/page; an unfit entry fails
explicitly. Titles and page numbers are clickable, with vector dot leaders in
the gap. They use the `contentsEntry` text role, `generatedListIndent`, and
`generatedListPageGap` from `NativePDFStyle`.

Pagination repeats with the previous target positions and a reserved page-number
column. The column grows for additional page digits. A sorted geometry signature
must stabilize and every displayed page number must match the final target.
Cycles or the pass limit throw `layoutDidNotConverge`, and no PDF is returned.
`NativePDFOptions.maximumLayoutPasses` defaults to eight (valid range 1...32).
Documents without generated lists use one pass. Page numbers currently refer to
physical, one-based decimal pages; page-counter policies/roman labels and inline
page references are not implemented.

Diagnostics expose `registeredObjects`, `generatedEntries`, and `generation`
(pass count, stability, warnings). Independent checks compare each printed page
number and link destination with the final object location, counter formats and
scope resets, source-vs-collection ordering, hidden caption labels, wrapped entry
geometry, and all emitted annotation/outline objects. Tests include digit growth
past ten pages, repeated renders, bounded failure, empty lists, invalid policies,
and integer overflow. No source numbering is incremented during repeated passes.

The scalar bridge also fixes a core JSON conversion issue: bridged numeric `0`
and `1` previously matched `Bool`. It now uses the actual CF scalar type before
conversion, with core regressions for numbers/booleans in dictionaries and arrays.

The document CLI also verifies that invalid boolean counter starts preserve an
existing output, and that successful scope fallbacks report their warnings.

## Footnotes

Anonymous notes use `footnote:[Note text.]`. A named definition uses
`footnote:source[Note text.]`; `footnote:source[]` references it, including before
the definition. By default, numbers are assigned at the first reference in
document order and remain decimal and document-scoped. XAD counter policies
below can change their starts, formats, and numbering scopes. Reusing the renderer or repeating
pagination for generated lists does not increment them again. Missing named
notes, duplicate definitions, empty anonymous notes, and nested notes fail.

Notes can appear in supported text blocks, headings, lists, table body cells,
and captions. Body text supports the same inline styles, URI links, and local
cross-references as prose. The core inline parser now matches bracket pairs
inside a footnote, so embedded link/xref macros do not truncate its body.
Footnote content and reference markers are omitted from generated-list titles,
reference labels, PDF metadata titles, and section bookmarks.

Each reference uses a measured superscript numeral with a link to its local
note fragment. A short rule separates notes from the main flow. Wrapped notes
use a hanging indent. A short named note appears once per referenced region;
references in a later region repeat the same number. If that note is still
continuing, a new reference joins its active sequence and links to the local
continuation, rather than restarting the complete body. Its number/continuation
heading links back to the reference that began that sequence.

For native `notePlacement: .footnotes`, a region is the page body in a
single-column document and the current body column in multi-column flow. A
literal XAD page sink instead spans the page, as described below. Notes sit at its bottom and reserve space
before reference lines are admitted. Paragraph widow/orphan rules, heading and
short-parent keeps, atomic table rows/repeated headers, and complete figures
include their notes when checking available space. Tall figures scale within
the space left after their caption and initial note fragments. Reservations
from rejected lines do not shorten the previous region.

`NativePDFStyle.footnoteMaximumFraction` defaults to `0.4` and accepts finite
values greater than zero and at most one. This caps the share of a body region
used for notes while body text flows. A body keep can reduce that allowance
further. Notes that fit the available allowance stay intact; longer notes split
between measured source lines. Each split fragment has at least two source lines, with
no single-line tail. One- to three-line notes remain intact. Each reference's
first fragment must fit beside it, including when several notes begin on the
same line. An unusably small note region fails explicitly.

Continuation fragments begin with `N. (continued)` and preserve the original
number, inline styles, URI links, cross-references, and back-link. Narrow
regions use `N. cont.` or `N. +` when the complete label does not fit. The label
is separate from source text and does not count towards the two-line minimum.
Pending fragments remain in source order across columns and pages. Explicit
breaks carry the queue to the next requested region. If an older continuation
cannot coexist with the next body group/reference, or notes outlast the final
body paragraph, note-only regions finish the queue using the full body height.
A progress check rejects geometry/leading that cannot fit a continuation.

`style[.footnote]` supplies note size (8.8 pt), leading (12 pt), and spacing
between bodies (4 pt); the separator and clearance use a fixed 10 pt allowance.
The debug JSON records `footnotes`, sequence IDs, source-line intervals,
continuation flags/heading indices, local reference IDs, and `noteDestinations`.
`footnoteSources` records the measured styled source lines. The independent
validator checks complete source coverage for every sequence, fragment order,
continuation labels, emitted superscript sizes/baselines, every annotation's
rectangle and page/XYZ target, hanging indents, the note-area limit, bottom
alignment, source extraction, named reuse, and absence of body/image/table
overlap. Tests also cover note-only completion, generated-list convergence,
multiple long notes on one line, three-line reference groups, invalid limits,
and impossible continuation geometry.

This remains a region-bottom policy without full XAD Layout DSL sink execution.
Part-scoped sinks, nested notes, and notes in repeated
table headers remain unsupported. Footnotes inside link labels also fail as
nested links; verbatim blocks and monospace table cells retain source literally.

## Endnote placement

Choose the note policy through the renderer's public options:

```swift
let renderer = NativePDFRenderer(options: .init(notePlacement: .sectionEndnotes))
// .footnotes is the default; .documentEndnotes collects at document end.
```

The document CLI exposes the same choices:

```sh
swift run asciidoc-swift pdf --engine native \
  --notes document-endnotes input.adoc --output output.pdf
swift run asciidoc-swift pdf --engine native \
  --notes section-endnotes input.adoc --output output.pdf
```

`.documentEndnotes` adds a single Notes collection after all body content.
`.sectionEndnotes` collects notes after each complete top-level semantic section,
including its nested subsections. References before the first top-level section
belong to a separate preamble collection. A named note appears once per
collection that references it; document mode shares one entry across the whole
document. Each collection sorts entries by their document-wide number. Numbers
continue to come from first references in semantic source order, including
forward definitions. They do not restart per section unless an XAD counter
policy explicitly requests it.

Each reference links to its collected entry. The entry's number links back to
the first reference in that collection. Notes in section headings, lists,
table body cells, and captions use the same policy. Bodies retain inline styles,
URI links, and local cross-references; a note can consist solely of a forward
cross-reference, whose text resolves before the empty-body check.

A Notes heading keeps with the start of its first entry. Entries use a shared
measured number gutter and hanging text edge, with shorter labels aligned on
the right. Long entries flow across ordinary columns/pages with prose's widow
and orphan rules; the number/back-link appears once. They use
`style[.endnote]` (10.5 pt size, 16 pt leading, 8 pt spacing after each entry).
These collections consume the ordinary text flow and reserve no bottom note
area. They do not use `footnoteMaximumFraction` or footnote continuation headings.
Authored trailing breaks remain after the collection so they still advance the
following section. Empty collections produce no heading.

Collection insertion happens after semantic counters and local reference labels
resolve, before generated contents pagination. Original block/object IDs remain
stable. Synthetic Notes headings do not acquire counters, entries in the
contents/object registry, or section bookmarks. Contents passes see final note
geometry and converge on the final body page numbers. Disabling PDF bookmarks
does not change section collection boundaries.

Debug JSON records `notePlacement`, `endnotes` (entry scope, owning section,
collection heading, references, and rendered line indices), and `endnoteSources`
(the original styled runs keyed by entry block ID). `noteDestinations` contains
both reference and entry targets. Independent checks require complete source
coverage, one entry per named note/collection, correct scope ordering, hanging
indents, final contents pages, exact PDF text/geometry, and annotation targets.
Both endnote fixtures use the same source, making the placement difference
reviewable. CLI smoke checks exercise all three policies and preserve an
existing output after an invalid choice or failed render.

Endnote testing also found a core section-boundary bug: an anchor or other block
metadata before a sibling/ancestor heading could make it a child of the previous
section. Section parsing now looks through that metadata without consuming it,
so the owning section's attribute scope closes first. Regressions cover anchors,
shorthand IDs, roles/titles/reftext, and restoration of scoped attributes.

These policies do not evaluate XAD's complete sink DSL. Top-level section
collections supply the current chapter-like boundary; arbitrary chapter/part
roles, custom sink locations, mixed footnote/endnote routing, additional
numbering scopes/format tokens, nested notes, and notes in repeated table
headers remain future work.

## XAD note counters and literal sinks

Inline notes use the semantic `footnote` key in the existing counter map,
regardless of their final placement. For example:

```asciidoc
:counters: {notes:{within:"section",start:0,format:"({n})"}}
:counter-map: {footnote:"notes"}
```

This supports `within:"doc"` or `within:"section"`, any representable integer
start, and the existing `{n}` plus literal-text format. Unknown scopes use the
document fallback with a warning. A note label must be nonempty single-line
text without outer whitespace/control characters. Internal spaces are supported:
`format:"Note {n}"` remains one atomic superscript marker through wrapping.
Bare numeric entry labels receive a period and space; other labels are emitted
as formatted, followed by a space. Continuation labels retain that same format.
Note labels cannot be suppressed by `counter-placement.footnote:"none"` or
`objects.footnote.label.show:false`, because references/back-links need them.

Notes and block objects can map to the same series. One source-order pass
assigns values to each object before its inline references, including caption
and table-cell notes. Repeated named references within the same numbering scope
do not increment the sequence. Generated-content/layout passes never increment
it again. Notes remain separate from the object registry: sharing a counter
does not add inline notes to `listof::counter[]` object lists.

For section-scoped note counters, the preamble and each top-level section are
separate numbering scopes; subsections do not reset them. A named definition
can be reused across scopes, but receives a separate numbered identity in each.
It is numbered at its first reference in that scope and shares that entry on
later references there. Link IDs and layout block IDs are independent of the
displayed number, including zero/negative starts and repeated numbers. A flat
document-endnote collection rejects section-scoped note counters; choose
section endnotes/footnotes or a document-scoped counter instead. Chapter page
breaks remain an author/layout choice for footnote numbering resets.

The native bridge also accepts one literal declaration from the existing XAD
Layout DSL parser, without executing a complete layout tree:

```swift
let sink = try NativePDFNoteSink(
    expression: #"sink(kind:"endnote", scope:"chapter")"#
)
let renderer = NativePDFRenderer(options: .init(noteSink: sink))
```

`NativePDFNoteSink(node:)` accepts a caller-selected `LayoutNode` from an already
parsed template. It validates the same literal arguments. A sink in options
overrides `notePlacement`; it is not read from an invented document attribute.

| Literal declaration | Native policy |
| --- | --- |
| `sink(kind:"footnote", scope:"page")` | Page-bottom notes spanning all body columns |
| `sink(kind:"endnote", scope:"doc")` | One document-endnote collection |
| `sink(kind:"endnote", scope:"chapter")` | Top-level section/subtree collections |

A page sink spans all configured body columns. Native `notePlacement: .footnotes`
retains column-bottom notes. Wrapped programs, children, duplicate/unknown arguments, variable
expressions, part scopes, and unsupported kind/scope combinations fail. This
bridge selects a policy; it does not place arbitrary sinks, evaluate grids/page
masters from a layout program, or infer note routing from surrounding nodes.

The CLI accepts the same literal declaration:

```sh
swift run asciidoc-swift pdf --engine native \
  --note-sink 'sink(kind:"endnote",scope:"chapter")' input.adoc --output output.pdf
```

`--note-sink` and `--notes` are mutually exclusive. Unsupported declarations
and incompatible numbering/placement fail before an existing output is replaced. Debug JSON includes `noteSink`,
`numberLabel`, and `counter` on note sources/references/entries. Independent
checks compare the emitted markers, body labels, shared sequence values,
section resets, scoped named reuse, source coverage, and final link targets.

## Full-width page footnote sinks

A literal page sink collects references from every body column into one note
area between the page margins:

```sh
swift run asciidoc-swift pdf --engine native \
  --columns 2 --note-sink 'sink(kind:"footnote",scope:"page")' input.adoc --output output.pdf
```

The body keeps its configured columns, gap, and sequential reading order. Note
text is measured at the full content width. A named note is emitted once per
page, even when both columns reference it. Later-page references join an active
continuation, or repeat a completed note with the same numbering identity.
Formatted counters and scoped named definitions retain their existing semantics.

A bounded page pass first lays out the body, plans notes in page order, and
reflows all columns against their shared reservation. This handles a reference
introduced after an earlier column has filled. Displaced references acquire
stable page boundaries if they would return to an earlier page. Reservations
without notes are released and artificial empty pages are removed. Each
reference stays on the page containing its first/local fragment. Paragraph
widows/orphans, heading keeps, repeated table headers and atomic rows, and
complete figures remain part of the body fit checks. A tall figure's smaller
note allowance does not permanently restrict a later reference on a fresh page.

Notes use at most `footnoteMaximumFraction` while body text flows. A body keep
can reduce that allowance. Continuations may finish on note-only pages using
the full body height, including when a continuation cannot progress within the
preferred allowance. Empty or intrinsically unplaceable atomic reference groups
fail explicitly. Numbering is assigned before these passes. Contents pagination
runs outside the page-note pass and resolves the final object page numbers.

`NativePDFOptions.maximumPageNotePasses` defaults to 128 (valid range 1...1024),
independently of `maximumLayoutPasses` for generated contents. Exhaustion throws
`pageNotesDidNotConverge` before returning a PDF. The CLI continues to replace
an existing output only after successful rendering. Column balancing remains
outside this sequential-flow policy.

The note separator is drawn once per page; optional column rules stop above
the shared area and are omitted on note-only pages. Navigation is rebuilt after
final placement so superscript links, note back-links, links within note text,
semantic destinations, and bookmarks use the final coordinates.

Debug JSON records `pageNotePasses`, `pageFootnoteAreas` (page, bounds, note-only
status, local reference IDs), and `spansColumns` on note fragments/text lines.
The body paginator also records requested note-budget limits. The independent
validator checks source coverage, shared named bodies, reference pages, full
text width, absence of overlap in every column, exact annotation destinations,
blank-page removal, final contents pages, and the actual PDF vector endpoints
of column rules. Regressions include two/three columns, late-reference eviction,
reservation release, formatted counters, long continuations, tables, tall
figures, bounded failure, and unplaceable reference groups.

This completes the page-note policy for the current rectangular body geometry;
it does not execute arbitrary XAD layout programs or add custom sink regions.

## Baseline findings and fork results

On macOS, 237 renderer swift-testing tests (including opt-in artifact export) and all
231 core parser tests pass, together with the other package test suites.
The fork's suite also passes its image-identity and navigation regressions. Poppler verifies
the seven original two-page specimens, the three-page generated-list specimen,
both one-page styled outputs, the two-page column-note specimen, and the
three-page single-column note specimen, the continued-note specimen, and both
three-page endnote specimens, both XAD note-policy specimens, and the two-page
full-width page-sink specimen, the four-page running-content specimen, and both
seven-page book outputs, both two-page page-label formats, and the two-page
paragraph typography specimen, and the three-page caption-policy specimen, with
four embedded, subset fonts and ToUnicode maps in each. The two-page equation
specimen adds a subset STIX Two Math face; its normal CLI output and the
matrix/alignment specimen are also independently verified. Bibliography specimens
exercise authored labels, shared hanging indents, continuation paragraphs,
citations from tables/notes, and both the normal CLI and two-column layout.
Their PDF labels, source coverage, annotation targets, and embedded fonts are
independently checked. The typography probe adds one page. All caption-policy,
equation, matrix/alignment, and bibliography pages have been visually reviewed
alongside the baseline specimens.
CLI smoke checks also confirm one requested output, clear errors, preservation of an existing output after failure, and same-path input protection.
The original upstream revision
`4c31650b77366a61cc6c63815d5a0efacc8c8f11` produced these baseline defects:

| Probe at 25 pt | Observed result |
| --- | --- |
| `AVATAR To WA` | HarfBuzz and `width` agree at 178.025 pt; emitted PDF advance is 188.025 pt, independently confirmed by Poppler. |
| `office affinity efficient` | Ligatures look correct, but extraction returns `ofce afnity efcient`. |
| `a\u0301 a\u0323\u0301` (decomposed scalars) | One glyph requires a positioning offset; `show` emits no offset. Extraction returns `a aa`. |
| `Ångström café déjà vu` (precomposed scalars) | Width and extraction both agree with the source. |

The original font layer shapes text, but `DrawingContext.show` emits only glyph
IDs in a `Tj` operator. The PDF advances use nominal font widths, so shaped
kerning and mark placement are lost. Its ToUnicode map records one scalar per
glyph ID, which cannot preserve ligatures and combining clusters. These defects
also affected ordinary prose in the baseline specimen, including selection and searching.

The pinned [fork fix](https://github.com/lorrden/swift-pdf/commit/a766814ca15c76f0484f20ea5ecd3b23442504ea)
adds optional positioned glyph runs, paints their advances and offsets, expands
ToUnicode mappings to full clusters, and preserves each run's exact source in
UTF-16BE `ActualText`. Existing `EmbeddedFont` conformers retain their legacy path.

With that revision, Poppler confirms the kerning probe at **178.025 pt**, matching
measurement. All four probes preserve their exact source strings, including
ligatures and decomposed combining marks, and every emitted probe position
matches independent shaping. The verifier now fails if these regress.
macOS PDFKit's `PDFDocument.string` was also checked and preserves the exact
source strings for all four probes; its extracted text is saved as
`pdfkit-extraction.txt` in the output directory from that manual check.

This establishes a usable foundation for further layout experiments. It does not
establish general Unicode typesetting or reader interoperability: paragraph bidi,
font fallback, script itemization, and broader reader checks remain future
work. Linux and Windows execution remain unverified.

## Provenance and licenses

- [swift-pdf](https://github.com/lorrden/swift-pdf) is pinned to commit
  `64ef00b04f4adb301859c31e5211ad62f4effc09`, under its MIT license. This fork of
  [tripleclabs/swift-pdf](https://github.com/tripleclabs/swift-pdf) starts at
  `4c31650b77366a61cc6c63815d5a0efacc8c8f11` and adds the font-emission fix above
  plus logical text scopes, complete image identity, font descent metrics,
  Link annotations, Unicode outlines, and viewer page-label number trees.
  It is fetched by the main package without a local override.
- Bundled fonts are unmodified Noto Serif Regular/Bold/Italic/BoldItalic/Light/LightItalic and Noto Sans Mono
  Regular from [notofonts/noto-fonts](https://github.com/notofonts/noto-fonts/tree/ffebf8c1ee449e544955a7e813c54f9b73848eac),
  pinned to `ffebf8c1ee449e544955a7e813c54f9b73848eac`. Source paths are
  `hinted/ttf/NotoSerif/NotoSerif-{Regular,Bold,Italic,BoldItalic,Light,LightItalic}.ttf` and
  `hinted/ttf/NotoSansMono/NotoSansMono-Regular.ttf`. Copyright 2018 The Noto Project
  Authors; SIL Open Font License 1.1. The Light and Light Italic files also retain
  their embedded “Copyright 2015-2021 Google LLC. All Rights Reserved.” notice.
  The original full license and file checksums
  are in `Sources/AsciiDocNativePDF/Resources/Fonts/LICENSE` and `SHA256SUMS`.
- The unmodified STIX Two Math TrueType font comes from
  [STIX Fonts v2.13b171](https://github.com/stipub/stixfonts/tree/744a22a4dd626cd14d75728aef34fc8ad7c85db0),
  commit `744a22a4dd626cd14d75728aef34fc8ad7c85db0`, path
  `fonts/static_ttf/STIXTwoMath-Regular.ttf`. Copyright 2001-2021 The STIX Fonts
  Project Authors; SIL Open Font License 1.1. The original license, reserved-name
  notice, provenance, and checksums are retained under
  `Sources/AsciiDocNativePDF/Resources/MathFonts`. This font has its own license.
- The unmodified American English patterns and exception list come from
  [hyphenation/tex-hyphen](https://github.com/hyphenation/tex-hyphen/blob/5684c0f51c0b81133db2efbe60a408b4155a3ff5/hyph-utf8/tex/generic/hyph-utf8/patterns/tex/hyph-en-us.tex),
  pinned to `5684c0f51c0b81133db2efbe60a408b4155a3ff5`.
  Copyright 1990, 2004, 2005 Gerard D.C. Kuiken; the file retains its original
  permissive copying/distribution notice and Donald E. Knuth's exception list.
  The full notices, source provenance, and SHA256SUMS are retained under
  `Sources/AsciiDocNativePDF/Resources/Hyphenation`. This data has its own license
  and is not covered by the renderer's Apache-2.0 license. Only data is read;
  no TeX code is executed.
- Renderer code follows the repository's Apache-2.0 license. HarfBuzz is a system
  library and is not vendored here.
- The image fixtures are original diagrams generated by
  `scripts/native-pdf/make-image-fixtures.py` under the repository's Apache-2.0 license.
  Their README and SHA256SUMS are in
  `Tests/AsciiDocNativePDFTests/Resources/Images`. Labels use the bundled OFL font. The negative 16-bit fixture
  checks the explicit format boundary.
