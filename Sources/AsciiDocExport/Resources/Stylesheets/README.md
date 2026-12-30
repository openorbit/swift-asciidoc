# Bundled DocBook stylesheets

These upstream files are copied verbatim. Relative imports, localization data,
and HTML support assets are retained so conversion never needs a separately
installed DocBook stylesheet distribution. `SHA256SUMS` records every bundled
upstream file. This README, `THIRD-PARTY-NOTICES.txt`, and the `xsltng-html.xsl` /
`docbook-fo.xsl` wrappers are package-owned files under Apache-2.0. The HTML
wrapper sets the browser resource path through a normal XSLT customization layer.

* `docbook-xsl-ns-1.79.2`: DocBook XSL 1.79.2, namespace-aware distribution,
  from https://github.com/docbook/xslt10-stylesheets/releases/tag/release/1.79.2
  (the Homebrew `docbook-xsl` 1.79.2 installation). Includes `fo`, `common`, `lib`,
  `highlighting`, `images`, `html/chunker.xsl`, `VERSION.xsl`, and upstream
  `COPYING` / `AUTHORS`. The FO import graph is retained; documentation and
  unrelated output formats are omitted.
  The original `COPYING` contains the DocBook Project's MIT-style terms,
  including notice preservation, restrictions on promotional use of contributor
  names, and distinct naming/versioning for modified stylesheet distributions.
* `docbook-xsltng-2.7.1`: DocBook xslTNG 2.7.1, commit `43e25a0b`, from
  https://github.com/docbook/xslTNG/releases/tag/2.7.1. Includes the distribution's
  generated `xslt`, browser `resources`, and MIT `LICENSE`. JVM binaries, samples,
  and build tools are omitted. Use Saxon 10.1 or later with XSLT 3.0 support.

The xslTNG browser resources additionally contain Highlight.js 11.6.0 / 11.10.0
(BSD-3-Clause), PrismJS 1.29.0 (MIT), and highlightjs-line-numbers.js 2.9.0 (MIT).
`THIRD-PARTY-NOTICES.txt` includes release-specific source URLs and the complete
upstream copyright/license notices for these assets and both stylesheet packages.
It is copied alongside the assets in generated HTML output. The original
upstream files, including their embedded notices, remain unchanged.

To update, replace the relevant directories from a pinned upstream release,
retain its license and notices, regenerate `SHA256SUMS`, update the versioned
paths in `ExternalRenderer`, and run both real conversion pipelines. The HTML
renderer copies the browser resources beside its output under a versioned name.

The package-owned wrappers also map the emitted inline emphasis roles for small
capitals, light weights, oblique styling, individual font resets and underline
decoration to explicit CSS/XSL-FO
properties. The HTML inline customizations run in xslTNG’s DocBook mode. Upstream
files and their checksums remain unchanged.
