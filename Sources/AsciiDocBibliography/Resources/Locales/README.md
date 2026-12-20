# Bundled CSL locale data

`locales-en-GB.xml` is an unmodified British English locale from the
[Citation Style Language locales repository](https://github.com/citation-style-language/locales),
maintained by the [CSL project](https://citationstyles.org/), pinned to commit
[`1d8cae8dcf374f0afc637d4b2085ccba99efde97`](https://github.com/citation-style-language/locales/blob/1d8cae8dcf374f0afc637d4b2085ccba99efde97/locales-en-GB.xml).

The file credits Andrew Dunning, Sebastian Karcher and Rintze M. Zelle and
retains its upstream attribution and revision metadata.

The locale data is licensed under
[Creative Commons Attribution-ShareAlike 3.0 Unported](https://creativecommons.org/licenses/by-sa/3.0/).
The accompanying `LICENSE-CC-BY-SA-3.0.txt` contains the license text. This
license applies to the locale data; the project's Swift implementation retains
its own license. Redistribution must retain the locale attribution and license;
adaptations of the locale data are subject to its ShareAlike terms.

The project-authored en-US/en fallback remains in `CSLStyle.swift`. Explicit
caller-supplied locale XML overrides bundled locale selection. Style-local
generic, language and dialect overrides are applied afterward.
