# Bundled CSL locale data

The unmodified British English, French and German locale files come from the
[Citation Style Language locales repository](https://github.com/citation-style-language/locales),
maintained by the [CSL project](https://citationstyles.org/), pinned to commit
[`1d8cae8dcf374f0afc637d4b2085ccba99efde97`](https://github.com/citation-style-language/locales/tree/1d8cae8dcf374f0afc637d4b2085ccba99efde97).

- [`locales-en-GB.xml`](https://github.com/citation-style-language/locales/blob/1d8cae8dcf374f0afc637d4b2085ccba99efde97/locales-en-GB.xml)
  credits Andrew Dunning, Sebastian Karcher and Rintze M. Zelle.
- [`locales-fr-FR.xml`](https://github.com/citation-style-language/locales/blob/1d8cae8dcf374f0afc637d4b2085ccba99efde97/locales-fr-FR.xml)
  credits Grégoire Colly and Collectif Zotero francophone.

- [`locales-de-DE.xml`](https://github.com/citation-style-language/locales/blob/1d8cae8dcf374f0afc637d4b2085ccba99efde97/locales-de-DE.xml)
  credits Till A. Heilmann, Ulrich, Rintze M. Zelle, Sebastian Karcher, jakov,
  Patrick O'Brien and Nicolas Chachereau.

All files retain their upstream attribution and revision metadata.

The locale data is licensed under
[Creative Commons Attribution-ShareAlike 3.0 Unported](https://creativecommons.org/licenses/by-sa/3.0/).
The accompanying `LICENSE-CC-BY-SA-3.0.txt` contains the license text. This
license applies to the locale data; the project's Swift implementation retains
its own license. Redistribution must retain the locale attribution and license;
adaptations of the locale data are subject to its ShareAlike terms.

The project-authored en-US/en fallback remains in `CSLStyle.swift`. Explicit
caller-supplied locale XML overrides bundled locale selection. Style-local
generic, language and dialect overrides are applied afterward.
Language-only selections `fr` and `de` load the corresponding `fr-FR` and
`de-DE` files; `en` selects the project-authored `en-US` fallback. The resolved
primary dialect also selects exact in-style overrides, while the public locale
selection remains unchanged. Explicit XML can match the requested language or
its resolved primary dialect. Unbundled secondary dialects require supplied XML.
