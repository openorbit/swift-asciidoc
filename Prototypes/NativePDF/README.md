# Native PDF prototype

An isolated feasibility spike for `AdocDocument` -> styled runs -> measured lines
-> paginated pages -> PDF. It does not add a native engine or a new dependency to
the production package. The ordinary CLI and its external converters are unchanged.

The supported subset is document titles, section headings, paragraphs,
regular/bold/italic/monospace inline runs, the default XAD page master's geometry,
and sequential column flow. Combined font styles and unsupported content fail
explicitly. Layout programs, named regions, duplex, column balancing, tables,
lists, images, footnotes, hyphenation, justification, bidi, font fallback,
navigation, and accessibility remain outside this spike.

## Run

Requires Swift 6.3+, HarfBuzz with subsetting support, libpng, zlib, and pkg-config.
Poppler (`pdfinfo`, `pdffonts`, `pdftotext`, `pdftoppm`) supplies independent checks.

```sh
# macOS
brew install harfbuzz libpng pkg-config poppler

# Debian / Ubuntu
apt-get install libharfbuzz-dev libpng-dev zlib1g-dev pkg-config poppler-utils

# From the repository root; the script sets Homebrew's pkg-config paths.
Prototypes/NativePDF/scripts/run.sh
swift test --package-path Prototypes/NativePDF
```

On macOS, the same `PKG_CONFIG_PATH` exported in `scripts/run.sh` is needed for
direct `swift test` commands. Windows has not been tested; system-library discovery
and linking still need an isolated Windows investigation.

The default output is `output/pdf/native-pdf-prototype/`:

- `native-specimen.pdf`: a two-page semantic-flow specimen with four embedded fonts.
- `native-columns.pdf`: a two-page A5 specimen using two columns, explicit breaks,
  and natural continuation into the fourth region.
- `typography-probes.pdf`: kerning, ligature, combining-mark, and accented-text probes.
- `metrics.json`: both layouts' page/column positions and independent HarfBuzz evidence.
- `verification.json` / `probe-extraction.txt`: Poppler geometry and extraction results.

```sh
pdftoppm -scale-to 1200 -png output/pdf/native-pdf-prototype/native-specimen.pdf /tmp/native-specimen
pdftoppm -scale-to 1200 -png output/pdf/native-pdf-prototype/native-columns.pdf /tmp/native-columns
pdftoppm -scale-to 1200 -png output/pdf/native-pdf-prototype/typography-probes.pdf /tmp/typography-probes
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
retain the prototype defaults. Invalid geometry, unsupported units, unknown
default-master properties, and duplex requests fail explicitly.

Columns are prototype CLI options, pending the bridge from XAD layout programs:

```sh
swift run --package-path Prototypes/NativePDF native-pdf-prototype \
  --columns 2 --column-gap 18 /tmp/native-pdf-column-run \
  Prototypes/NativePDF/Sources/NativePDFPrototype/Resources/column-specimen.adoc
```

The gap is in points. Columns fill left to right, then advance to the next page.
Titles and headings occupy their current column. Heading chains keep with the
first two lines of following prose; paragraph fragments keep at least two lines.
An unfit heading group fails explicitly. Running labels stay inside the page
margins and are omitted where they cannot fit.

This prototype interprets `columnbreak::[]` and `pagebreak::[]` block macros.
A page break advances to the first column of the next page. Breaks at an empty
region coalesce, and trailing breaks do not add blank pages. These are native
prototype controls; the production converters do not acquire these semantics.

The bundled column specimen exercises both explicit controls and automatic
overflow. `scripts/run.sh` validates the bundled specimens: Poppler checks paper
dimensions, font embedding, body text staying within columns, and every source
line's extraction in flow order. Its two-page assertions apply to these fixtures,
not arbitrary custom input.

## Baseline findings and fork results

On macOS, eighteen swift-testing tests pass, including parameterized geometry and
shaping cases. Poppler verifies both two-page specimens and four embedded, subset
fonts with ToUnicode maps in each. All five rendered pages were visually
inspected. The original upstream revision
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
  `a766814ca15c76f0484f20ea5ecd3b23442504ea`, under its MIT license. This fork of
  [tripleclabs/swift-pdf](https://github.com/tripleclabs/swift-pdf) starts at
  `4c31650b77366a61cc6c63815d5a0efacc8c8f11` and adds the font-emission fix above.
  It is fetched by this prototype package only, without a local override.
- Specimen fonts are unmodified Noto Serif Regular/Bold/Italic and Noto Sans Mono
  Regular from [notofonts/noto-fonts](https://github.com/notofonts/noto-fonts/tree/ffebf8c1ee449e544955a7e813c54f9b73848eac),
  pinned to `ffebf8c1ee449e544955a7e813c54f9b73848eac`. Source paths are
  `hinted/ttf/NotoSerif/NotoSerif-{Regular,Bold,Italic}.ttf` and
  `hinted/ttf/NotoSansMono/NotoSansMono-Regular.ttf`. Copyright 2018 The Noto Project
  Authors; SIL Open Font License 1.1. The original full license and file checksums
  are in `Sources/NativePDFPrototype/Resources/Fonts/LICENSE` and `SHA256SUMS`.
- Prototype code follows the repository's Apache-2.0 license. HarfBuzz is a system
  library and is not vendored here.
