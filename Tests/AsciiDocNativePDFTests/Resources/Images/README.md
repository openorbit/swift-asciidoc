# Image fixtures

Original diagrams generated for the native PDF regression suite by
`scripts/native-pdf/make-image-fixtures.py`, under the repository's
Apache-2.0 license. Rebuilding requires ImageMagick; PDF emission does not.
Labels use the bundled Noto Sans Mono font, whose OFL license and provenance
are recorded beside the fonts and in `Documentation/NativePDF.md`.

- `pipeline-a.png` / `pipeline-b.png`: equal-size RGB figures with the same
  initial pixels and different later samples. Exercises resource identity.
- `pipeline.jpg`: an upright JPEG figure for direct DCT embedding.
- `badge.png`: a transparent PNG with a partially transparent circle.
- `portrait.png`: a tall figure for fitting to a page body with a caption.
- `unsupported-16bit.png`: a valid 16-bit PNG rejected by the renderer's
  explicit color-conversion boundary.

`expected-pixels.json` records independent RGB/alpha fingerprints from ImageMagick
and the JPEG byte fingerprint. `SHA256SUMS` records the generated asset files.
