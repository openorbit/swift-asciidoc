#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
OUTPUT_DIR="${1:-${REPO_ROOT}/output/pdf/native-pdf}"
if command -v brew >/dev/null 2>&1; then
  BREW_PREFIX="$(brew --prefix)"
  export PKG_CONFIG_PATH="${BREW_PREFIX}/lib/pkgconfig:${BREW_PREFIX}/opt/harfbuzz/lib/pkgconfig:${BREW_PREFIX}/opt/libpng/lib/pkgconfig${PKG_CONFIG_PATH:+:${PKG_CONFIG_PATH}}"
fi
NATIVE_PDF_ARTIFACTS="${OUTPUT_DIR}" swift test --package-path "${REPO_ROOT}" --filter SpecimenExportTests
swift run --package-path "${REPO_ROOT}" asciidoc-swift pdf --engine native \
  "${REPO_ROOT}/Tests/AsciiDocNativePDFTests/Resources/styled-specimen.adoc" --output "${OUTPUT_DIR}/native-document.pdf"
swift run --package-path "${REPO_ROOT}" asciidoc-swift pdf --engine native \
  --body-start body --chapter-starts recto --note-sink 'sink(kind:"footnote",scope:"page")' \
  "${REPO_ROOT}/Tests/AsciiDocNativePDFTests/Resources/book-specimen.adoc" --output "${OUTPUT_DIR}/native-book-cli.pdf"
swift run --package-path "${REPO_ROOT}" asciidoc-swift pdf --engine native \
  "${REPO_ROOT}/Tests/AsciiDocNativePDFTests/Resources/equation-specimen.adoc" --output "${OUTPUT_DIR}/native-equations-cli.pdf"
swift run --package-path "${REPO_ROOT}" asciidoc-swift pdf --engine native \
  "${REPO_ROOT}/Tests/AsciiDocNativePDFTests/Resources/matrix-specimen.adoc" --output "${OUTPUT_DIR}/native-matrices-cli.pdf"
swift run --package-path "${REPO_ROOT}" asciidoc-swift pdf --engine native \
  "${REPO_ROOT}/Tests/AsciiDocNativePDFTests/Resources/bibliography-specimen.adoc" --output "${OUTPUT_DIR}/native-bibliography-cli.pdf"
uv run --no-project --with pypdf==7.3.1 python3 "${SCRIPT_DIR}/verify.py" "${OUTPUT_DIR}"
