# Unicode superscript data

The generated `CSLUnicodeSuperscriptData.swift` table contains the 249
`<super>` decomposition mappings from the Unicode Character Database 16.0.0.
It uses the direct mapped characters, without general compatibility or
canonical normalization. All runtime lookup uses the compiled Swift table.

- Source: [UnicodeData.txt, version 16.0.0](https://www.unicode.org/Public/16.0.0/ucd/UnicodeData.txt).
- Source SHA-256: `ff58e5823bd095166564a006e47d111130813dcf8bf234ef79fa51a870edb48f`.
- Data copyright: © 2024 Unicode, Inc., as recorded by the
  [versioned UCD readme](https://www.unicode.org/Public/16.0.0/ucd/ReadMe.txt).
- The derived mapping data retains the [Unicode License v3](https://www.unicode.org/license.txt),
  included in `LICENSE-UNICODE-3.0.txt`. This license applies to the mapping
  data; project-authored processing and generation code remains Apache-2.0.

To regenerate, download the source above and run:

```sh
python3 scripts/csl-unicode/generate-superscripts.py /path/to/UnicodeData.txt
```

The generator checks the pinned digest before writing the table. The full UCD
is not bundled, and there is no runtime download or call to platform
compatibility-normalization APIs. A future Unicode version requires an explicit
data/pin update.

CSL output projects these characters into semantic superscript nodes after
formatting. Following combining marks stay with the superscript. Explicit
script/code scopes, opaque payloads and link destinations keep their supplied
text. Plain bibliography column labels retain their original glyphs, preserving
the native renderer's existing plain-label contract.
