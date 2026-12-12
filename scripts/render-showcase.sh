#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

DOC_PATH="${1:-${REPO_ROOT}/examples/showcase.adoc}"
OUTPUT_DIR="${2:-${REPO_ROOT}/artifacts/showcase}"
TEMPLATE_ROOT="${TEMPLATES:-${REPO_ROOT}/Templates}"

mkdir -p "${OUTPUT_DIR}"
swift build --package-path "${REPO_ROOT}" --product asciidoc-swift

render() {
  local backend="$1"
  local extension="$2"
  local outfile="${OUTPUT_DIR}/showcase.${extension}"
  echo "→ Rendering ${backend} to ${outfile}"
  swift run --package-path "${REPO_ROOT}" --skip-build -q asciidoc-swift "${backend}" \
    --template "${TEMPLATE_ROOT}" \
    --output "${outfile}" \
    "${DOC_PATH}"
}

render html html
render docbook xml
render latex tex

render_xad_example() {
  local name="$1"
  local template="$2"
  local doc="${REPO_ROOT}/examples/xad/${name}/content.adoc"
  local out="${OUTPUT_DIR}/xad-${name}.html"
  if [[ ! -f "${doc}" ]]; then
    echo "⚠︎ XAD example not found at ${doc}; skipping"
    return
  fi
  echo "→ Rendering XAD example ${name} (${template}) to ${out}"
  swift run --package-path "${REPO_ROOT}" --skip-build -q asciidoc-swift xad-paged-html \
    --template "${TEMPLATE_ROOT}" \
    --xad-layout-template "${template}" \
    --output "${out}" \
    "${doc}"
}

render_xad_example trivial trivial
render_xad_example double-column-explicit double-column-explicit
render_xad_example double-column-flow double-column-flow

# External tools are optional for the showcase. The driver reports missing tools
# and conversion failures, including the location of retained intermediate files.
render_optional() {
  local backend="$1"
  local outfile="$2"
  shift 2
  echo "→ Rendering ${backend} to ${OUTPUT_DIR}/${outfile}"
  if ! swift run --package-path "${REPO_ROOT}" --skip-build -q asciidoc-swift "${backend}" \
    --template "${TEMPLATE_ROOT}" --output "${OUTPUT_DIR}/${outfile}" "$@" "${DOC_PATH}"; then
    echo "⚠︎ ${outfile} was not generated; see the driver diagnostics above."
  fi
}

render_optional pdf showcase-docbook.pdf --engine fop
render_optional html showcase-docbook.html --engine xsltng
render_optional pdf showcase-render.pdf --engine pdflatex --shell-escape

echo
echo "Artifacts:"
ls -1 "${OUTPUT_DIR}"
