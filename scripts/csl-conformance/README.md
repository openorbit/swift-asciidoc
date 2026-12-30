# CSL upstream fixture harness

Run from the repository root:

```sh
python3 scripts/csl-conformance/run.py
python3 scripts/csl-conformance/run.py --offline
```

The first command fetches the exact commit in `upstream.json` into the ignored
`.cache/csl-conformance/upstream` directory. Subsequent runs reuse that checkout;
`--offline` forbids fetching. An existing checkout can be supplied with `--suite`.
The driver refuses a different Git revision or changed fixture bytes. The source
pin includes fixture count and a SHA-256 digest over sorted filenames and their
individual SHA-256 hashes. It does not update branches or edit supplied checkouts.

Swift 6.3, Python 3.8+, Git, and the package's usual native build libraries are
required. On macOS, the driver discovers Homebrew's pkg-config paths if the caller
has not supplied `PKG_CONFIG_PATH`. The processor and adapter run in process in
Swift. Python/Git are development tooling; there is no reference processor,
JavaScript, browser, or new application dependency.

The driver runs the opt-in `CSLUpstreamConformanceTests`. Normal `swift test` runs
only the self-contained adapter tests, without fetching or reading upstream data.
Both macOS and Linux CI jobs run the pinned upstream baseline separately and
upload the full report. Linux execution remains subject to CI verification.

## Outcomes and comparison

Every machine fixture gets exactly one outcome:

- `passed`: adapted input and style produced matching canonical HTML.
- `mismatch`: formatting ran, but output differs from the upstream expectation.
- `unsupported`: the processor explicitly rejected a style, input, or rendering
  operation. The stage and diagnostic are recorded.
- `unadapted`: the fixture protocol cannot yet be represented faithfully, such as
  unsupported citation-item flags, competing transaction/cluster input,
  item-registry updates, or bibliography filtering. These operations are never dropped.
  HTML outside the comparator's supported XML-fragment representation is also
  reported here, at the comparison stage.
- `error`: unexpected harness/processor errors. These always fail the run and
  cannot be recorded as an accepted baseline.

The adapter preserves upstream styles and records. It adds no dummy bibliography
layouts, changes no style classes, supplies no missing item types, and does not
ignore unsupported citation flags. The default fixture contract requests one
cluster containing all input items; `citation_items` provides explicit clusters,
with numeric/string locators, prefixes, suffixes, and line-separated results.
Only bibliography-mode fixtures request bibliography rendering; citation-mode
fixtures use the original citation layout without evaluating optional bibliography
content. Both style classes are tested as supplied. Static fixtures register all
input items through `includeUncited`; transactions register their active cited
items. Supported transaction fixtures replay through `CSLCitationSession`. When a fixture
supplies both an edit stream and a static cluster snapshot, both structures are
validated and the edit stream determines the result, preserving incremental
history and change markers. Unknown transaction properties remain rejected.

Legacy fixture input uses the public `CSLItem.Validation.allowMissingOrEmptyType`
mode, `CSLStyle.NameParsing.automatic`, and
`CSLStyle.PageRangeNormalization.always`. The explicit page policy matches the
historical suite's delimiter normalization without changing current CSL defaults,
endpoint digits, fixture bytes or comparison rules. Missing types stay absent rather than
being assigned a fallback type; explicit empty strings remain empty, and null or
non-string types still fail. Automatic
name parsing uses a derived view and respects explicit name opt-outs, particle
fields and literal institutions. Normal library imports and name parsing retain
their strict/explicit defaults. These options let the adapter exercise legacy
date/name fixtures without editing fixture records or styles.

The adapter also ports the upstream runner's registration cache: an absent ID
uses the JavaScript `"undefined"` registration key, duplicate IDs use the last
cached record, and registration order keeps the last occurrence. This is test
protocol adaptation; production item/import validation is unchanged. Explicit
null, empty and control-character IDs still fail. The behavior is documented in
[the runner cache](https://github.com/Juris-M/citeproc-test-runner/blob/b1e72d5cb1363b7f4abbe1f6546c9e2c443db726/lib/sys.js)
and [the processor registry](https://github.com/zotero/citeproc-js/blob/faa2816a94bf2d7e2c03fa9cecad298622ac86d8/src/registry.js).
No upstream processor code is copied or executed.

For `en`/`en-US`, the adapter supplies a project-authored historical English
locale overlay: singular short `tran.` and `ed. & tran.`, retaining plural
`trans.` and `eds. & trans.`. It uses the library's ordinary locale XML API;
in-style definitions still win and other locales are unchanged. Normal library
English terms retain their current spellings. No fixture stylesheet is rewritten.

The processor additionally receives explicit `CSLStyle.InputOptions` for rich
style literals, unmatched prose apostrophes, literal number markup and nodecor
case protection. Each option is independently available to library callers;
normal defaults remain unchanged. Paired/generated locale quotes, measurements,
literal tag attributes and one-pass entity decoding keep their own boundaries.
These options resolve seven more mismatches, reaching 813 passes. No output
postprocessing, fixture-specific exceptions or comparator relaxations are used.

When no explicit citation clusters or transactions are supplied, default
clusters use bibliography-sorted registration order, as in the upstream runner.
Explicit clusters retain their own order. The shared formatter registration-sort
query does not render unused bibliography bodies. This resolves two further
mismatches (813 → 815 passes), retaining every previous pass.

The profile also opts into historical title/sentence casing and supplies
`additionalTitleStopWords: ["about"]` through the public constructor. Casing
retains uppercase titles, lone Greek symbols, historical one-letter boundaries
and protected spans. The extra stop word is caller configuration; the versioned
MIT stop-word list is unchanged. Normal defaults remain current CSL behavior.
This resolves six further mismatches (815 → 821 passes) without losing prior passes.

The completed profile also enables known-base private locale fallback, bounded
newline note-field imports and historical formatting through public options.
Historical formatting includes legacy calendars, compound numbers, role labels,
conditional name priority and registry dependency notifications. The ordinary
library defaults remain unchanged. The profile explicitly requests historical
baseline HTML serialization through `HtmlInlineRenderer`; modern document
renderers retain semantic baseline alignment. The nonstandard historical wrapper
is documented rather than normalized away by the comparator. See
[the implementation notes](../../Documentation/CSL.md#completing-the-pinned-historical-fixture-profile)
for the precise boundaries, defaults and provenance.

Comparison preserves text, punctuation, significant whitespace, entry/label
boundaries, tags, and attributes. It decodes XML entities and treats `<i>/<em>`
and `<b>/<strong>` as equivalent. Only pretty-print whitespace around block
wrappers is ignored. The formatter's optional citation hyperlinks are disabled
for this fixture contract; no output nodes are removed by the comparator.
It is not a plain-text comparison and is not a general browser/CSS equivalence test.

Reports are written to `output/csl/conformance.json` and `conformance.md` (ignored
by Git), with a family breakdown, blocking diagnostics, and expected/actual
canonical HTML for mismatches. Override the destination with `--report`.

## Current observed baseline

Pinned upstream revision: `6eefc5b07c6969ab8999e48542acbcc131cba864`.
The current checked baseline covers all 845 machine fixtures:

| Outcome | Fixtures |
| --- | ---: |
| Passed | 845 |
| Output mismatch | 0 |
| Explicitly unsupported | 0 |
| Fixture protocol not adapted | 0 |
| Unexpected error | 0 |

Historical page-range normalization resolves 17 mismatches (783 → 800 passes)
and improves the page portion of `fullstyles_ABdNT`, which then still differed
in its issue range. All prior passes are retained. The remaining 36 mismatches,
8 unsupported inputs/styles and 1 unadapted protocol were then still visible.
Cache/registration adaptation adds 3 passes and exposes 2 apostrophe mismatches;
historical English terms add 3 more passes. Historical input conventions add seven
further passes, registration order adds two, and historical casing adds six. The
completed historical profile resolves the remaining 24 cases, reaching 845/845
passes. Fixture bytes, inventory hashes and comparison version 1 are unchanged.
This covers the pinned corpus; it does not establish support for all current CSL
styles or extensions.

The initial guard-limited baseline had 0 passes. Style-class and optional
bibliography handling produced 126 matches; name labels increased this to 147.
Localized date templates add 27 formerly blocked matches and fix one locale
precedence mismatch, reaching 175. All previous matches remain unchanged.
Three newly reachable cases expose remaining formatting differences.
Compact ranges resolve three existing date mismatches and one previously blocked
custom-delimiter case, reaching 179 matches. All 175 prior matches and remaining
mismatch outputs are unchanged. Ordinal days and the first-day-only option add
one further match, reaching 180. All prior compared outputs remain unchanged.
Quote punctuation adds 13 formerly blocked matches and resolves seven existing
mismatches, reaching 200, with all 180 previous matches retained. Four newly
reachable cases expose collision and nested/literal-quote differences. The known
substitution-suppression mismatch also has corrected quote punctuation while its
remaining duplication stays recorded. Boundary normalization then resolves all
four FullMonty punctuation fixtures, reaching 204 matches with all previous
matches retained. Generated nested quotes are covered by project-authored
cross-backend tests. Matched input quotes within CSL quote contexts resolve three
further fixtures, reaching 207. All 204 prior matches remain unchanged. The
inner-reverse decoration case has corrected quote nesting but still retains
literal HTML markup and remains a recorded mismatch. Unmatched quotes,
apostrophes, measurements without openers and text outside quote contexts are
covered by project-authored tests.
Structured name-particle display and sorting add 11 formerly blocked matches and
resolve two existing mismatches, reaching 220. All 207 previous matches remain.
Six newly reachable cases expose remaining raw-name particle inference,
capitalization and initialization differences. Explicit short-form macro sorting
retains stable ties without introducing given-name tie-breakers.
Initialization and inherited name options add 57 formerly blocked matches and
resolve eight existing mismatches, reaching 285 with all 220 previous matches
retained. Three newly reachable cases remain mismatches (additional et-al
formatting and leading-apostrophe sorting). Period-marked multi-letter initial
groups are preserved while their separators are normalized. Changed known
markup/particle cases remain recorded with their current outputs; they are not
counted as passes.
Et-al delimiters, last-author retention and independently styled terms add 11
formerly blocked matches and resolve eight existing mismatches, reaching 304.
All 285 previous matches and remaining compared outputs are unchanged.
Ordered-batch citation history and subsequent et-al thresholds add nine formerly
blocked matches, reaching 313. All 304 previous matches and remaining compared
outputs are unchanged. Incremental citation-update protocols remain explicitly
unadapted; the style/fixture input is never rewritten to bypass them.
No fixture changed to unadapted or unexpected error.

Citation position conditions add four formerly blocked matches, reaching 317.
All 313 previous matches and all previously compared output fingerprints remain
unchanged. Incremental citation-edit fixtures remain unadapted.

Near-note history adds one formerly blocked match, reaching 318. All 317 prior
matches and all previously compared output fingerprints remain unchanged.
Note indices are supplied by the batch API or collected from document notes;
upstream incremental citation-edit protocols remain unadapted.

First-reference note numbers now use the complete ordered batch and resolved
note indices. Local tests cover first/same/later notes, numeric citation sort
keys, forward named definitions, independent categories, and all three backends.
The transaction adapter now replays each edit through `CSLCitationSession`,
including before/after citation IDs and their updated note numbers. It retains
and compares the final changed/unchanged markers, indices and rendered output.
Citation-mode transactions compare the final active citations; bibliography-mode
transactions compare the active bibliography. Unknown properties/flags remain
unadapted. The later historical-profile completion documents the hybrid
transaction/static-snapshot precedence rule.

This adapts 42 more fixtures: ten match, 31 reach explicit CSL feature limits,
and one exposes main-text-versus-note history behavior. The baseline reaches
328 matches, with eight fixtures still unadapted and no unexpected errors.
All previously compared output fingerprints remain unchanged.

Independent main-text/note histories fix the mixed-history transaction case.
Leading term capitalization for note-style clusters fixes another existing
mismatch; the built-in `ibid` term allows two formerly blocked matches, reaching
332. All 328 previous passes are unchanged. Six additional fixtures reach output
comparison and expose remaining prefix capitalization, update marker,
first-note back-reference and cross-note ibid differences. Replacement at an
inline boundary now keeps a capitalized character in its existing formatting
span. Eight fixtures remain unadapted and no unexpected errors occur.

Cross-note ibid eligibility resolves the multiple-solo-cites fixture, reaching
333 passes and 99 mismatches. The preceding note must be consecutive and contain
one cite across all its clusters; references within the same note may follow the
last cite of the preceding cluster. The document processor preserves ambiguity
from cites in other bibliography categories in the same note. All 332 previous
matches and other compared output fingerprints remain unchanged.

Prefix-aware capitalization resolves the one-word-prefix and term-with-prefix
fixtures, reaching 335 matches and 97 mismatches. All 333 previous passes are
unchanged. The full-stop-prefix fixture now capitalizes the term correctly but
retains its delimiter and literal-quote differences; its changed output stays
recorded as a mismatch. Other compared output fingerprints are unchanged.
The prefix heuristic recognizes multiword terminal prefixes (including Unicode
whitespace and trailing quotation marks), rather than attempting general sentence
or abbreviation analysis. Explicit text-case overrides still win.

Citation-prefix delimiter replacement resolves the leading-comma fixture,
reaching 336 matches and 96 mismatches. All 335 previous passes are unchanged.
The full-stop-prefix fixture now has the correct delimiter as well as its term
capital; its remaining literal-quote difference stays recorded as a mismatch.
No other compared output fingerprints change. A directly leading period, comma,
or semicolon replaces the inter-cite delimiter; prefix punctuation itself stays
literal, including after quoted output and when citation links are enabled.

Localized straight quote pairs in citation-item prefixes resolve the
comma-after-quote and full-stop-prefix fixtures, reaching 338 matches and 94
mismatches. All 336 previous passes remain unchanged. Existing typographic quote
delimiters, apostrophes, unmatched marks and measurement marks are preserved.
Prefix punctuation stays in its supplied position, independently of
punctuation-in-quote. The complete-cite-in-prefix fixture improves its quote
typography but remains a recorded mismatch because rich HTML is escaped.
Other compared output fingerprints are unchanged.

Refined transaction reporting resolves the ibid-on-insert fixture, reaching
339 matches and 93 mismatches. Position-only moves are represented by the complete
order rather than content notifications. First-reference-note-number dependency
invalidation is retained, including reachable macros, conditions and sort keys.
All 338 previous matches and other compared output fingerprints are unchanged.
The comparator still checks the upstream changed/unchanged markers exactly.

Number variables now support ordinal, long-ordinal and Roman forms, sharing
locale grammar with dates and numeric parsing with conditions. Four formerly
blocked fixtures pass, and two existing mismatches (attached-letter numeric
conditions and styled ranges in number macros) are resolved. The baseline reaches
345 passes, 91 mismatches and 401 unsupported cases. All 339 previous passes and
other compared output fingerprints are unchanged. Local tests additionally cover
lists, ranges, gender variants, long-ordinal fallback, numeric macro sorting,
large-value preservation and semantic formatting across all three backends.
Roman conversion covers 1–3999; page-range expansion/collapsing was still
unsupported at that stage.

English title case makes another 29 fixtures runnable: 17 pass, while 12 expose
remaining rich-input/`nocase` markup, quote/apostrophe normalization, number-label
plurality and case-convention differences (short all-caps identifiers, numeric
suffixes, Greek symbols and stop words). The baseline reaches 362 passes,
103 mismatches and 372 unsupported cases. All 345 prior passes and other compared
output fingerprints are unchanged. Local tests cover language defaults/overrides,
stop-word phrases, compounds, all-uppercase and mixed-case titles, Unicode,
semantic text boundaries, links, affixes and all three rendering backends.

Rich input markup and case protection resolve seven existing mismatches:
markup-free sorting, capitalize-first with and without decoration, lowercase,
and three title-case/nocase cases. The baseline reaches 369 passes and 96
mismatches; unsupported/unadapted counts are unchanged. All 362 prior passes are
unchanged. Five other existing mismatches now include parsed formatting but
retain decoration-reversal, small-caps or nested rich-quote differences. Their
new outputs remain recorded. Local tests cover nested markup, malformed/unknown
tags, bounded depth, one-time entities, protected casing through macros/affixes/
Unicode expansion/punctuation, sorting, and all three backends. Native PDF gains
semantic superscript/subscript sizing, baseline offsets, line metrics and links.

Reversible input decorations, small caps and font resets resolve four existing
mismatches and add three formerly blocked passes, reaching 376 passes, 93
mismatches and 368 unsupported cases. All 369 prior passes remain unchanged.
One newly runnable case exposes a missing page value; another existing mismatch
has corrected font markup but still lacks a computed page field. Both outputs
remain tracked. Tests cover independent/nested toggles, macro inheritance,
small-cap case protection, individual resets, nodecor, typed ASG span export,
all three backends, font selection and small-cap measurement/logical text.
A real xsltproc conversion verifies the package-owned FO role mappings; a native
PDF preview was visually reviewed and extracted with Poppler to check original
case and Unicode preservation. Its small capitals are explicitly synthesized,
not OpenType small-cap glyph substitution.

Whole-field rich-quote matching resolves the nested inner-quote reversal fixture,
reaching 377 passes and 92 mismatches. All 376 previous passes and every other
compared output fingerprint remain unchanged. Supported rich spans no longer
interrupt quote pairing; original delimiter font state and nocase positions
survive locale-term replacement and punctuation edits. Tests cover mixed font
boundaries, macro depth, custom/multi-character quote terms, Unicode expansion,
separately styled combining marks, apostrophes, measurements, unmatched marks
and all three backends. A native PDF
preview was visually reviewed and its nested punctuation and Unicode checked
with Poppler. Pairing remains scoped to each field in a generated quote context.

Computed first-page values, contextual numeric plurality and empty-term
suppression resolve eight existing mismatches, reaching 385 passes and 84
mismatches. All 377 prior passes remain unchanged. Two other mismatch outputs
have corrected plurality but still need page-range punctuation or embedded
locator-label handling, and remain recorded. Unsupported/unadapted counts stay
unchanged. Tests cover range/list identifiers, Roman pages, localized conjunctions,
identifier-versus-total semantics, explicit overrides, empty/whitespace values,
empty locale terms, literal/entity preservation, conditions, sorting, source
immutability and citations/bibliographies across all three backends. Page/volume
totals remain input metadata rather than being inferred from page ranges.

Page-range formatting then adds 13 formerly blocked passes and resolves two
existing mismatches, reaching 400 passes, 83 mismatches and 354 unsupported cases.
All 385 prior passes and every other compared output remain unchanged. One
newly runnable fixture exposes localized ampersand replacement and remains a
mismatch. Expansion, minimal/minimal-two, both Chicago variants, escaped hyphens,
letter affixes, Roman endpoints and locale delimiters are covered. Local tests
also check rich endpoint preservation, arbitrarily long decimal identifiers,
source immutability, sorting and all three output backends. At that stage,
nonnumeric number forms combined with page-range formatting still failed
explicitly at style load.

Localized numeric-list symbols resolve that ampersand mismatch, reaching 401
passes and 82 mismatches. All 400 prior passes and every other compared output
remain unchanged. Numeric and name lists now share the locale's symbol term;
text terms accept the standard long/short/symbol/verb/verb-short forms and their
fallback chains. Local tests retain written conjunctions and prose, preserve
rich formatting/case protection, keep locale strings literal through combined
range/symbol edits, and cover citations/bibliographies across all three backends. An existing unknown-term
fixture now reaches formatting rather than style validation and still fails
explicitly for its missing interviewer term.

Ordinal, long-ordinal and Roman number forms now apply after page-range
expansion/abbreviation, removing that style-loading restriction. All 845 pinned
observations remain unchanged (401 passes, 82 mismatches): this combination is
covered by local tests rather than the upstream corpus. Tests include every
range mode, other locator categories, rich retained-digit styles/case protection,
opaque locale terms and gender, affixes/literals, numeric limits, sorting, source
preservation and all three output backends.

Localized era labels and chronological date keys resolve eight existing
mismatches, reaching 409 passes and 74 mismatches. All 401 prior passes and every
other compared output remain unchanged. This covers AD/BC display, negative-year
ordering, date macro precision/conditions and range-end comparisons. Local tests
also check ascending/descending citation and bibliography sorts, signed integer
limits, short years, literal/custom era terms, date-part styling, partial dates,
source immutability and all three output backends. Literal/EDTF parsing remains follow-up work. At that stage, open endpoints,
season support and missing sort-key placement were also pending.

Missing whole keys now sort last in either direction, resolving five existing
mismatches and reaching 414 passes and 69 mismatches. All 409 prior passes and
every other compared output remain unchanged. The newly passing cases cover
missing dates in citation/bibliography order and an absent status field. Local
tests cover direct and macro date/name/numeric/text keys, empty rich/structured
values, both directions, secondary keys and stable ties. Populated composite
keys, zero, explicit fallback text, substitution and affixes retain their normal
semantics, with shared output across all three backends.

Structured seasons add three formerly blocked season-range passes and resolve
two existing season-output mismatches, reaching 419 passes, 67 mismatches and
351 unsupported cases. All 414 prior passes and every other compared output
remain unchanged. Explicit season fields and both numeric encodings share locale
terms and range collapsing; season components do not impose an order on date
sorts. Local tests cover all representations/forms, overrides and fallback,
locale term escaping and styling, sorting in both directions, invalid inputs,
source immutability and all three backends. General EDTF string parsing remains
outside this change. Numeric date templates intentionally retain season labels
consistently across the structured representations.

Empty partial-date output then resolves the descriptive-group suppression
fixture, reaching 420 passes and 66 mismatches. All 419 prior passes and every
other compared output remain unchanged. Local tests cover empty literal dates,
empty month/season terms, nested macros and locale templates, source-presence
conditions, other populated variables, margin labels, missing macro sort keys
in both directions, source immutability and all three output backends.

Structured open date ranges then resolve the zero-endpoint fixture, reaching
421 passes and 65 mismatches. All 420 prior passes and every other compared
output remain unchanged. Local coverage includes open starts/ends, numeric and
localized templates, selected date parts, scoped affixes, literal delimiters and
styling, seasons/eras, standalone zero, empty output, source preservation and
all three backends. Direct/macro sorting treats open bounds as unbounded while
keeping entirely unknown ranges last in both directions. General EDTF string
parsing and empty endpoint arrays are not enabled.

Short-title alias resolution then fixes the journal abbreviation and
strip-periods fixtures, reaching 423 passes and 63 mismatches. All 421 prior
passes and every other compared output remain unchanged. Canonical short fields
precede aliases, empty short forms allow fallback, and explicit short-field
conditions remain distinct from full-title fallback. Local tests cover both
aliases, missing/null/empty values, short-only records, conditions, rich markup
and case protection, direct/macro sorts, JSON source preservation and all three
output backends. Short titles remain supplied metadata.

Nested-group/macro suppression and empty-child joining then resolve the
short-title-condition and empty substitute-term fixtures, and add the formerly
blocked macro-term fixture with the built-in English `in` term. The baseline
reaches 426 passes, 61 mismatches and 350 unsupported cases. All 423 prior passes
and every other compared output remain unchanged. Local tests distinguish
literal groups from direct literal siblings, preserve empty-variable calls,
keep explicit empty-term substitution, avoid dangling delimiters/affixes, and
cover conditions, rich formatting/case protection, margin labels, sort keys
and all three output backends.

Given/family name-part formatting makes 20 formerly blocked fixtures runnable:
16 pass and four expose remaining raw-particle inference, apostrophe normalization
and associated rich-span boundaries. The baseline reaches 442 passes,
65 mismatches and 330 unsupported cases. All 426 prior passes and every other
compared output remain unchanged. Two other name-part styles still stop at
unsupported disambiguation options. Local tests cover natural/inverted affix
scope, particle demotion, suffix isolation, initials, short and corporate names,
nullable literal fields, shorthand substitutes, role labels, conjunctions/et-al,
structured macro sorts, invalid rules, source preservation and all three backends.
The comparator remains strict and records the four newly exposed differences.

Personal-name apostrophe display resolves three existing mismatches, reaching
445 passes and 62 mismatches. All 442 prior passes remain unchanged. Five other
mismatch outputs gain typographic apostrophes but retain particle-inference,
rich-span or title-typography differences. Optional particle rescue requires a
per-name `parse-names` opt-in; fixture inputs are not rewritten to enable it.
The existing default-inference expectations therefore remain tracked rather than
silently changing the meaning of structured CSL-JSON names. Local tests cover
explicit-field and quote protection, flag forms, particle/affix behavior,
source preservation, sort keys and all three backends.

Word-based `capitalize-all` and legacy `sentence` casing make three more fixtures
runnable: one passes and two remain tracked mismatches. The baseline reaches
446 passes, 64 mismatches and 327 unsupported cases. All 445 prior passes and
every other compared output remain unchanged. `textcase_SentenceCapitalization`
expects lowercasing of mixed-case words; the implementation instead follows the
[CSL sentence-case rule](https://docs.citationstyles.org/en/stable/specification.html#sentence-case-conversion)
and preserves their case. `flipflop_ItalicsWithOkAndTextcase` expects a lowercase
`v.` inside a font-reset span; font resets do not imply case protection here.
Local tests cover both forms, language independence, own-affix scope, words
crossing formatting/link boundaries, separately styled combining marks, Unicode
case expansion with protected spans, period stripping, scientific/code spans,
citations, bibliographies and all three output backends. Neither fixture inputs
nor the comparator are relaxed to hide these differences.

Name counts and macro-sort abbreviation overrides add three formerly blocked
passes: `name_AuthorCount`, `sort_NumberOfAuthorsAsKey` and `sort_NamesUseLast`.
The baseline reaches 449 passes, 64 mismatches and 324 unsupported cases. All
446 prior passes and every other compared output remain unchanged. Other
count-bearing styles still stop at unsupported citation collapse/disambiguation.
Local tests cover et-al and retained-last counts, literal organizations, empty
lists and substitutes, inherited count forms, displayed formatting/affixes,
numeric ascending/descending sorting, missing keys, nested macros, override
priority and isolation between keys and display, subsequent citation history,
invalid options in unused bibliography rules and all three output backends.
Multiple name variables and editor/translator collapsing were still follow-up
work at that point.

Multiple name-variable rendering makes 17 formerly blocked fixtures runnable:
14 pass, reaching 463 passes, 67 mismatches and 307 unsupported cases. All
449 prior passes and every other previously compared output remain unchanged.
The newly exposed `name_EditorTranslatorSameEmptyTerm` mismatch records the
specification's collapse rule: identical editor/translator lists render once
and an empty combined term suppresses only the label. The fixture expects two
separate role lists instead. `name_EditorTranslatorSameWithTerm` expects `tran.`
where the built-in short combined term uses `trans.`. `number_PreserveDelimiter`
exposes an existing page-hyphen/range-dash difference. All three remain tracked
without comparator or fixture changes. Further multi-role fixtures still require
citation collapse or disambiguation. Local tests cover role order,
list/name delimiter inheritance and overrides, missing lists and substitutes,
per-role plurality/abbreviation/inversion, exact structured-list collapse,
empty/overridden combined terms, aggregate counts and sorts, rich case protection,
source preservation, invalid variable lists and all three output backends.

Substituted-variable suppression resolves three existing mismatches:
`magic_SuppressDuplicateVariableRendering`,
`name_QuashOrdinaryVariableRenderedViaSubstitute` and
`substitute_SuppressOrdinaryVariable`. The baseline reaches 466 passes and
64 mismatches, with 307 unsupported and 8 unadapted cases. All 463 prior passes
and every other compared output remain unchanged. Local tests distinguish
ordinary repetition from substitution, preserve earlier output and source-data
conditions, suppress nested macro/name/count/date/number duplicates and orphaned
groups/labels, retain original source-variable identity for combined/custom roles,
restore invisible output state, and isolate citation occurrences, bibliography
entries, helper citations and sort keys. Flush-margin fields now evaluate before
the body in source order. Rich formatting and source records are preserved across
HTML, DocBook and native PDF. No fixture or comparator changes are involved.

Numeric citation collapsing makes 21 formerly blocked fixtures runnable: 14 pass
and seven expose remaining whitespace, punctuation/page-range, casing,
abbreviation or transaction-notification differences. The layout-affix scope fix
also resolves `collapse_CitationNumberRangesWithAffixesNoCollapse`, reaching
481 passes, 70 mismatches and 286 unsupported cases. All 466 prior passes remain
unchanged. Five other cases advance from style rejection to explicit input or
missing-term checks (`accessed`, `issue` and `collection-number` terms, or empty
item types). `flipflop_BoldfaceNodeLevelMarkup` now applies the layout's bold font
to the full output but still escapes literal-node markup; its changed output
remains tracked. The new mismatch IDs are `bugreports_DuplicateSpaces`,
`bugreports_IeeePunctuation`, `bugreports_UndefinedNotString`,
`display_SecondFieldAlignMigratePunctuation`, `sort_RangeUnaffected`,
`variables_ContainerTitleShort` and `variables_ContainerTitleShort2`.
Every other compared output is unchanged. Local tests cover run thresholds,
ordering/duplicates, explicit sorting, range separators, nested macros/groups,
endpoint affixes and styling, layout scope, locators/item affixes, nonnumeric or
repeated number calls, margin-only values, conditional structure, history,
linked endpoints, citation edits and all three output backends. Fixtures and the
comparator are unchanged; year-based collapsing remains explicitly unsupported.

The default and explicit `complete-all` repeated-author substitution makes five more
fixtures runnable: three pass, reaching 484 passes, 72 mismatches and 281
unsupported cases. All 481 prior passes and every other compared output remain
unchanged. The new passes are `bugreports_NoEventInNestedMacroWithOldProcessor`,
`magic_SubsequentAuthorSubstitute` and
`magic_SubsequentAuthorSubstituteOfTitleField`. `display_SecondFieldAlignClone`
still exposes apostrophe typography in ordinary titles, and
`name_SubsequentAuthorSubstituteMultipleNames` expects `tran.` rather than the
built-in `trans.` label; both remain tracked. Two other styles advance to missing
`accessed` locale-term checks. Per-name/partial repeat rules were still unsupported
at that point.
Local tests cover sorted adjacency, runs and breaks, the first `names` element,
affix and styling scopes, literal/empty markers, name/field fallbacks,
short and abbreviated names, normalized source parts, margin fields, independent
citations/helpers/sorts, session edits and all three backends. Leaf formatting and
repeat matching are separated from recursive dispatch to reduce stack use;
a regression with twelve nested macros and the full pinned corpus verify this path.
No fixture or comparator changes are involved.

The `complete-each`, `partial-each` and `partial-first` bibliography rules add the
formerly blocked `name_SubstitutePartialEach` pass, reaching 485 passes,
72 mismatches and 280 unsupported cases. All 484 prior passes and every other
compared output remain unchanged. The shared-macro fixture still requires
external German locale XML before its further style rules can be evaluated. Local tests compare all four rules, complete
matches and matching prefixes across role lists, first-mismatch stopping,
abbreviated/short/retained-last names, formatting and role labels, literal/empty
markers, nested name/field fallbacks, source identity, scalar counts, the first
eligible names element, case protection, independent citations/helpers/sorts,
edit recomputation and all three backends. Empty matched name fallbacks remain
successful even when their enclosing group becomes invisible. Twelve nested
macros exercise every new rule; matching work stays outside recursive dispatch.
Unknown rules still fail at load; fixture data and the comparator are unchanged.

The report exposes remaining punctuation, name, date, rich-input markup, and
sorting differences. Common explicit blockers include year/year-suffix citation
collapsing and disambiguation.
Full recomputation supports citation transactions, with separate main-text and
note histories. Further formatting and citation-position rules remain follow-up
work.
These observations identify follow-up work; they do not establish correctness of
rules still hidden behind earlier validation failures.

This is an observed regression baseline, **not a CSL compliance percentage**.
The upstream corpus includes cases beyond the CSL specification, as the
[CSL developers page](https://citationstyles.org/developers/) explains. No fixture
is silently excluded and the harness does not claim all corpus behaviors are
normative CSL 1.0.2 requirements.

## Reviewing changes

The checked-in `Tests/AsciiDocBibliographyTests/Resources/Conformance/baseline.json`
records each fixture ID, outcome, stage, and an output fingerprint when rendering
reaches comparison. A changed output remains visible even if it is still a known
mismatch. Fingerprints use deterministic FNV-1a for regression tracking; upstream
source integrity uses SHA-256 independently.

A successful baseline check means observations are unchanged, not that unsupported
fixtures passed. A change to any outcome or compared output fails the check. After
reviewing the report, intentionally record the new observations with:

```sh
python3 scripts/csl-conformance/run.py --offline --record-baseline
```

Review and commit the baseline diff alongside processor changes. Updating the
upstream corpus additionally requires reviewing its revision and checksums in
`upstream.json`; never replace expectations merely to make a run green.

## Provenance and licensing

Source: [citation-style-language/test-suite](https://github.com/citation-style-language/test-suite),
maintained by the CSL community and Frank G. Bennett, Jr. The checkout retains the
upstream human and machine fixtures, style metadata, and individual rights
statements unchanged. It is a test-only external checkout, not a package resource
or runtime dependency. This repository does not redistribute upstream fixture
text/styles: it stores only the source pin and observed IDs/statuses/fingerprints.
Do not infer a blanket Apache license for upstream material from this project's
license. Consult the original fixture/style rights statements when redistributing
or adapting that material.

The runtime title-case stop-word constant is a separate, intentionally bundled
piece of data, not part of the test-only checkout. Its source pin, SHA-256 and full
upstream MIT notice are in
[CSLTitleCaseStopWords.swift](../../Sources/AsciiDocBibliography/CSLTitleCaseStopWords.swift);
see [the CSL guide](../../Documentation/CSL.md#verification-and-provenance) for its
source and license links. The formatter uses no reference processor at runtime.
