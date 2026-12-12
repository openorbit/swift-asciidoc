# Bundled DocBook stylesheets

These upstream files are copied verbatim. Relative imports, localization data,
and HTML support assets are retained so conversion never needs a separately
installed DocBook stylesheet distribution. `SHA256SUMS` records every bundled
upstream file. This README and `xsltng-html.xsl` are package-owned files;
the latter sets the browser resource path through a normal XSLT customization layer.

* `docbook-xsl-ns-1.79.2`: DocBook XSL 1.79.2, namespace-aware distribution,
  from https://github.com/docbook/xslt10-stylesheets/releases/tag/release/1.79.2
  (the Homebrew `docbook-xsl` 1.79.2 installation). Includes `fo`, `common`, `lib`,
  `highlighting`, `images`, `html/chunker.xsl`, `VERSION.xsl`, and upstream
  `COPYING` / `AUTHORS`. The FO import graph is retained; documentation and
  unrelated output formats are omitted.
* `docbook-xsltng-2.7.1`: DocBook xslTNG 2.7.1, commit `43e25a0b`, from
  https://github.com/docbook/xslTNG/releases/tag/2.7.1. Includes the distribution's
  generated `xslt`, browser `resources`, and MIT `LICENSE`. JVM binaries, samples,
  and build tools are omitted. Use Saxon 10.1 or later with XSLT 3.0 support.

To update, replace the relevant directories from a pinned upstream release,
retain its license and notices, regenerate `SHA256SUMS`, update the versioned
paths in `ExternalRenderer`, and run both real conversion pipelines. The HTML
renderer copies the browser resources beside its output under a versioned name.
