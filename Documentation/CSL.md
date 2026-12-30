# CSL bibliography data and styles

`AsciiDocBibliography` imports CSL-JSON and interprets an initial subset of CSL
1.0 formatting rules in portable Swift. It runs in process using Foundation and
FoundationXML, with no executable, JavaScript runtime, browser, or network access.
It is independent of the output backend. HTML, DocBook, and native PDF consume
identical formatted semantic inlines and bibliography entries, including their
labels and links. The CLI applies processing before backend selection; the
library renderers also recognize the configuration below.

## Document configuration

```asciidoc
= A publication
:csl-files: ["standards.json", "references.json"]
:csl-style: numeric.csl

See cite:[standard,article(12–14)].

bibliography::[]
```

`csl-files` accepts one literal local file path, or an XAD JSON5 array of paths.
Structured values use the same XAD attribute parser and typed attribute tree as
other XAD attributes; CSL does not parse a separate list syntax. For example,
`:csl-files: ['standards.json', /* background */ 'references.json',]` supports
JSON5 single quotes, comments, and trailing commas. Enable XAD when parsing arrays
(`--xad` for HTML/DocBook, `XADOptions(enabled: true)` in the library; the native
PDF CLI enables XAD automatically). Empty arrays and non-string elements fail
explicitly. A semicolon is part of a filename, not a list separator.

Multiple sources merge in declaration order. Duplicate IDs fail with both
source names, including duplicates within a single file. Files and styles resolve
relative to the document file; stdin uses the current directory. `csl-style`
selects a local independent or dependent `.csl` style. There is no implicit style
download.
A bibliography layout and `bibliography::[]` directive are optional. Without a
directive, citations create no links to absent bibliography entries. A directive
requires a style with a bibliography layout.
Errors occur before the CLI replaces an existing output.

### Dependent styles

A dependent style delegates formatting to its `independent-parent` link and may
supply an overriding `default-locale`. Set `csl-parent-style` to an explicit local
copy of that independent parent:

```asciidoc
:csl-style: journal.csl
:csl-parent-style: parent.csl
```

A bibliography directive can override the parent with
`bibliography::[style=journal.csl,parent-style=parent.csl]`, including in separate
category contexts. Both paths resolve relative to the document, just like
`csl-style`. The parent URI in the dependent file is an identifier; the document
loader uses the explicitly selected parent file and does not download the URI or
infer a filename from it. The caller is responsible for selecting the matching
parent. Independent styles ignore the parent-file setting without reading it.

Library clients can resolve parent identifiers from their own catalog:

```swift
let style = try CSLStyle(xml: journalXML, parentStyleResolver: { uri in
    try localStyleCatalog.xml(for: uri)
})
```

The resolver receives the link's `href` unchanged and is called once during
initialization; the resulting `CSLStyle` stores only the parsed style data. Missing
resolvers, lookup failures, duplicate/empty parent links, dependent formatting
instructions, template links and parents that are themselves dependent fail
explicitly. A parent must be an independent CSL 1.0 style, so cycles and chains
cannot recurse. XML parsing and unsupported-format checks apply to the parent
as they do to a directly selected style.

The dependent style inherits the parent's class, macros, formatting options,
locale overrides and bibliography layout. Its `default-locale` overrides the
parent's default; other dependent root options are ignored, as required by the
[CSL specification](https://docs.citationstyles.org/en/stable/specification.html#dependent-styles).
An explicit processor/document locale still selects localization data, while the
effective style default controls whether items without `language` metadata receive
English title case. Resolving a parent is shared by HTML, DocBook, LaTeX and
native PDF, including note-style citations.

Each external data file remains a standard CSL-JSON item array, rather than JSON5.
Items require `id` (string or number)
and `type`. Fields retain their JSON structure, including name particles,
corporate/literal authors, date parts/ranges, categories, numeric values, booleans,
and custom metadata. Values do not pass through `NSNumber` or CoreFoundation.
Formatting consumes the supported fields without converting metadata into
AsciiDoc source, so a title containing `*` or `&` stays literal text. Missing
bibliographic fields remain missing; records are not dropped for lacking a title.

Library callers importing legacy or partial records can explicitly use
`CSLItem(fields: fields, validation: .allowMissingType)` or
`CSLSource(name: name, data: data, validation: .allowMissingType)`. This accepts
an absent `type` without adding one to the source. `CSLItem.type` returns an empty
string for those records, type conditions match no real type, and the `type`
variable remains absent. An explicitly empty, null or non-string type is still
rejected, as are invalid IDs and malformed name/category fields. Standard imports
and direct `JSONDecoder` use remain strict. To decode an untyped record explicitly,
set `decoder.userInfo[CSLItem.validationUserInfoKey]` to
`CSLItem.Validation.allowMissingType`; encoding retains the original absent field.
Raw-date projection and all renderers preserve this untyped state.

For legacy records containing `"type": ""`, select
`CSLItem.Validation.allowMissingOrEmptyType` instead. It accepts both absent and
empty string types and retains that distinction when encoding. Null and non-string
types, invalid IDs and malformed name/category fields remain errors. Neither
compatibility mode invents a fallback type. Automatic name parsing and raw-date
projection preserve the accepted source type unchanged.

`cite:[key]`, `cite:[one,two]`, and `cite:[key(pages)]` use the macro syntax of
[asciidoctor-bibtex](https://github.com/asciidoctor-contrib/asciidoctor-bibtex).
Parentheses introduce a page locator; commas inside that locator stay together.
`bibitem:[key]` inserts a complete formatted entry inline. The current CSL pipeline
requires a bibliography location for that context. Narrative `citenp` citations
fail explicitly for now. BibTeX/BibLaTeX parsing and the remaining `bibtex-*`
configuration/behavior compatibility are subsequent work; this increment adds no
BibTeX dependency and does not claim complete asciidoctor-bibtex compatibility.
Ordinary `<<xref>>` nodes keep their existing meaning.

For `class="note"` styles, each `cite` cluster creates an ordinary document note.
A citation already inside `footnote:[...]` stays inline within that note, including
through emphasis/strong wrappers; it does not create a nested note. HTML produces
footnote references and definitions, DocBook embeds footnotes, and native PDF
uses the configured footnote/endnote placement. Note numbering belongs to the
shared document note model. Ordered-batch history supports subsequent et-al
thresholds and all five position conditions, including `near-note`.
Automatic note punctuation adjustment remains unsupported.

## Host-supplied occurrence context

Library clients that already manage citation history can supply optional context
on each `CSLCitationItem`:

```swift
let occurrence = CSLCitationItem(
    id: "book", locator: "23", position: .ibidWithLocator,
    nearNote: true, firstReferenceNoteNumber: 7)
```

`position` accepts `.first`, `.subsequent`, `.ibid` and `.ibidWithLocator`.
The latter two imply subsequent, and ibid-with-locator also implies ibid.
`nearNote: true` implies subsequent; an explicit first position combined with
near-note is rejected. A first-position override clears computed near-note status.
`nearNote: false` suppresses only that occurrence's near-note condition.
`firstReferenceNoteNumber`, when supplied, must be positive.

Nil fields retain automatic classification from the ordered batch. Overrides
apply to the supplied occurrence without changing the source record or the
history used by later automatic occurrences. They are not document attributes
and are not inferred from CSL-JSON records. Bibliography rendering, registration
helpers and generic ambiguity probes remain independent of supplied occurrence
context. Sort conditions remain position-neutral; an explicit first-reference
note number is available to citation sort keys just like a computed one.
Incremental updates retain these fields until the host replaces the occurrence;
hosts that renumber external history must update their supplied numbers too.

The conformance adapter honors the legacy fixture protocol's numeric position
codes 0–3, boolean `near-note` and integer `first-reference-note-number` through
this same API. Unknown position codes and malformed context remain explicit
rejections, and competing transaction/cluster protocols are not discarded.

## Citation updates

Library clients can keep a `CSLCitationSession` per bibliography context. Supply
stable citation IDs and the complete order after an edit; note indices include
ordinary notes and come from the document, rather than a citation-only counter.

```swift
var session = try CSLCitationSession(style: style, items: items)
_ = try session.update(id: "first", citation: .init(items: [.init(id: "book")], noteIndex: 1))
let update = try session.update(
    id: "second", citation: .init(items: [.init(id: "book")], noteIndex: 3),
    before: [.init(id: "first", noteIndex: 1)])
```

`before` and `after` exclude the edited citation and describe the entire new
active order. Omitted IDs leave the document. `reorder(_:)` can move, renumber,
restore or remove registered citations, including clearing the document. Content
for inactive IDs stays registered for undo/reinsertion. Reusing an ID in `update`
replaces its content.

Each successful edit returns the complete `order` and `result`, plus `changes`
with citation IDs, new indices and semantic inlines. Changes include the edited
citation even when its output is unchanged, as well as newly visible and
differently rendered citations. Pure position changes are carried by the complete
`order`; moving an unchanged citation no longer resends its content. Comparisons
use semantic inlines, so formatting and link changes are significant even when
plain text is identical.

For note styles that reference `first-reference-note-number` in the citation,
renumbering an item's first note also notifies the other note citations containing
that item. This preserves first-note dependency invalidation even when a first
citation's displayed text is unchanged. Dependency detection follows reachable
macros, sort keys and conditions; unused macros and bibliography-only variables
do not cause citation notifications.

Clients should cache content by citation ID, apply `changes`/`removedIDs`, and use
`order` to position it. `result` always contains the complete fresh snapshot.
`bibliographyChanged` independently signals a bibliography refresh.

Outputs use the same semantic nodes as
batch formatting and all three rendering backends. Unknown or duplicate citation
IDs, invalid note numbers and formatting failures leave both registry and output
unchanged. Session copies have independent state.

The session recomputes the complete active order through the existing Swift
formatter on each transaction. This supports insertion, replacement, deletion,
undo and note renumbering without adding another processor or runtime. It does
not yet optimize for large interactive documents. Unsupported CSL formatting
rules still fail explicitly.

## Categories and independent citation rules

Records may contain `"categories": ["applicable"]` or
`"categories": ["reference"]`. Separate bibliography contexts have separate
styles, numbering, and destinations:

```asciidoc
:csl-files: ["applicable.json", "reference.json"]
:csl-style: applicable.csl

See cite:[standard] and cite:[background].

== Applicable documents
bibliography::[category=applicable,style=applicable.csl]

== Reference documents
bibliography::[category=reference,style=reference.csl]
```

The styles can produce `[AD.1]` and `[RD.1]` independently, with separately
formatted entry labels such as `AD.1` and `RD.1`. Prefixes come from actual CSL
rules such as `<text variable="citation-number" prefix="AD."/>`.
A reference must match exactly one context, or use an explicit category target,
e.g. `cite:applicable[standard]`. A cluster cannot implicitly combine categories
with different styles. Each category has one bibliography location; duplicate
locations, missing keys, and ambiguous references fail explicitly.

Bibliographies contain cited entries by default. `include=all` also includes the
uncited records in that category. Sorting is controlled by the `.csl` style;
numbering follows the resulting bibliography order. Source IDs remain intact in
the catalog; output destination IDs use an XML-safe encoding of category and ID,
so numeric IDs, punctuation, and the same item in different contexts remain safe.

## Initial formatting subset

The interpreter supports:

- Independent `version="1.0"`, `class="in-text"` and `class="note"` styles, a required
  citation layout and optional bibliography layout, named macros, and variable/macro
  sort keys with ascending/descending order. Dependent styles use an explicitly
  resolved independent parent and optional overriding default locale.
- Integer style options accept surrounding XML whitespace (space, tab, carriage
  return and line feed), including character references. The loader normalizes
  these options once, so validation, inherited name limits, sort-key overrides,
  note distance and bibliography spacing use the same value. Existing bounds
  still apply; internal whitespace, fractional values and non-XML whitespace
  such as nonbreaking spaces are rejected. Literal text, affixes, delimiters,
  locale terms and imported CSL-JSON retain their supplied spacing.
- Missing/empty whole sort keys follow populated keys in both ascending and
  descending sorts, for direct variables and macros. When both keys are empty,
  comparison continues to the next key; complete ties retain citation/input
  order. Empty components within a populated name/date key retain their normal
  comparison. Zero and explicit macro fallback text are populated values. This
  applies equally to citation and bibliography ordering across all backends.
- Direct and macro prose keys compare decoded text with Unicode punctuation
  removed, including input quotes, apostrophes, commas, brackets and dashes.
  Whitespace, letters, digits and non-punctuation symbols retain the existing
  locale-aware, case-insensitive/numeric comparison. Style-generated quotation
  marks are excluded during sort evaluation, including quoted literal fallbacks
  and nested macros. Short-title aliases and rich prose use the same derived
  comparison view; imported values and rendered quotes/fonts remain unchanged.
  Equivalent keys use secondary keys or stable input order. Punctuation-only
  prose keys are empty and sort last in both directions. Compound macros retain
  structured date/name components and numeric key handling; identifier fields
  and number macros retain their own comparison punctuation rules.
- Macro sort keys accept `names-min`, `names-use-first` and `names-use-last`.
  These override the corresponding et-al settings even on local name rules,
  throughout nested macros and name substitutes. Overrides apply only to that
  key, not another key or displayed citations/bibliography entries. Direct
  name-variable keys retain their complete long-form lists. Labels and et-al
  terms do not enter structured name sort keys.
- Name-based macro sort keys honor `initialize-with`, `initialize` and the
  style's `initialize-with-hyphen` rule, after name parsing and before comparison.
  Initialized given names can tie, allowing later names or secondary keys to
  decide order. These settings inherit through the normal style/citation/
  bibliography/names/name scopes and apply to name substitutes as well.
  `initialize="false"` retains full given words while normalizing existing
  initials; absent `initialize-with` retains the full given value. Short-form
  keys omit given names. Direct name-variable keys continue to compare complete
  long-form names regardless of display initialization. Input records remain
  unchanged, including rich markup stripped from given names for initialization
  in the derived macro key.
- Direct and macro name sort keys compare recognized rich markup's text and
  omit Unicode punctuation from family, given, particle and suffix components.
  Editorial brackets and leading apostrophes therefore do not sort before the
  name's letters. Structured particle components retain comparison word
  boundaries before punctuation removal; display retains tight apostrophe/hyphen
  joins. The existing demotion rules select primary/secondary components. Corporate-name
  article handling uses the decoded comparison view. Entities are decoded once;
  spaces, letters, digits and non-punctuation symbols retain their existing
  comparison behavior. Equal keys use secondary keys or stable input order.
  This normalization affects comparison only; imported and displayed names
  retain their text and punctuation.
- Non-demoted structured particles and family names compare as separate words;
  combined secondary particles retain their own word boundary too. A display
  such as `d’Wade` or `al-One` therefore sorts using the particle/family boundary,
  without inserting a space into the displayed name. Both direct and macro
  keys follow this rule, including ascending/descending and short-form keys.
  Raw-family particle extraction remains opt-in through per-name `parse-names`
  or the caller-selected automatic name-parsing mode; explicit
  particle fields, including empty strings, keep their existing priority.
- Et-al abbreviation requires both a minimum list length and a retained-name
  count after inheritance and local overrides. A lone `et-al-min` does not
  implicitly retain one name. Citation and bibliography settings remain
  independent. Subsequent-citation overrides replace each corresponding setting
  independently and may complete a previously incomplete pair. Explicit zero
  retained-name settings keep their existing suppression behavior. This follows
  the [CSL name abbreviation rules](https://docs.citationstyles.org/en/v1.0.2/specification.html#name).
  When abbreviation does not call for a name delimiter, terms beginning with
  Han, hiragana or katakana attach directly to the retained name (`王等` or
  `Smith等`); this depends on the term, not the name's script or processor locale.
  A term's supplied leading whitespace provides its own separator. Other terms
  retain the ordinary space (`王 et al.`), including Korean word terms.
  `delimiter-precedes-et-al` still selects explicit delimiters for contextual,
  always and inverted-name cases; those delimiters keep their literal spacing.
  Styled abbreviation terms retain their fonts and protection offsets; existing
  name-affix scopes remain intact.
- Name-conjunction terms that begin or end with whitespace supply their own
  padding on both sides. Text and symbol forms retain the exact term, including
  nonbreaking or punctuation spaces, without automatic extra spaces. Terms with
  only interior whitespace keep ordinary automatic padding. Explicit
  `delimiter-precedes-last` choices still insert the requested name delimiter.
  This lets a locale author control prefix conjunctions, including Hebrew vav,
  through literal term spacing rather than inferred language rules.
- Structured personal names whose family and given parts use Han, hiragana,
  katakana or Hangul render family-first without an added space, initialization
  or inversion separator. Short form prints only the family; sort keys retain
  the full given part. Name-part formatting and affixes stay with their own
  components. Recognition uses decoded name text rather than the processor
  locale; romanized and mixed-script names retain existing order rules. Names
  with particles, suffixes or a literal field retain the existing rendering path
  so those fields are preserved. This bounded handling follows the
  [CSL name-part order rules](https://docs.citationstyles.org/en/v1.0.2/specification.html#name-part-order).
  All publication backends receive the same semantic order; native PDF still
  requires fonts with glyph coverage for the supplied scripts.
- Structured names can explicitly set the CSL-JSON `static-ordering` hint to
  keep family-first order regardless of `name-as-sort-order`. It uses the same
  bounded true encodings as other supported name flags. Unlike native-script
  CJK recognition, the hint retains ordinary spacing and style-controlled given
  name initialization (`Murakami H.` with `initialize-with=". "`). It does not
  infer an order from the processor locale or a romanized spelling.
  Non-dropping particles stay with the family in display and sorting; dropping particles,
  suffixes and name-part formatting/affixes remain visible in their own scopes.
  Short form still prints only the family and non-dropping particle. Literal
  institutions keep their literal handling. Equivalent flag types share repeat
  identity; a flag that changes a personal name's effective order distinguishes
  it from the ordinary order. Source JSON remains unchanged. This implements the
  [explicit fixed-order input hint](https://github.com/zotero/citeproc-js/blob/master/attic/citeproc-doc.rst#non-byzantine-names),
  without adding multilingual transliteration or locale-based order guessing.
- `name form="count"` (also inherited via `name-form`) returns the number of
  rendered names after et-al truncation, including a retained last name but not
  et-al terms or ellipses. Empty lists remain empty and allow substitutes or
  enclosing-group suppression. Literal organizations each count as one name.
  Normal formatting and affix scopes apply to displayed counts; role labels
  are omitted. Counts used in macro sort keys compare numerically, with missing
  counts last in either direction. Subsequent-citation abbreviation affects
  displayed counts without changing bibliography or helper-citation counts.
  Counts sum all selected role lists after abbreviation and editor/translator
  collapsing.
- `citation collapse="citation-number"` collapses increasing runs of at least
  three numeric cites, using an en dash. Two cites, descending order, gaps and
  duplicates remain separate boundaries; sorting remains controlled by `sort`.
  A cite must render exactly one ordinary numeric `citation-number` and no other
  variable value, with no margin field, locator or per-item prefix/suffix.
  Rendered structure must match across the run, including conditional literals
  and semantic formatting. Numeric forms such as Roman/ordinal and repeated
  number calls stay separate. Literal digits in affixes are never rewritten.
  Endpoint element/group affixes, styles and individual links are retained;
  the range dash stays outside endpoint links. Layout styling and affixes apply
  to the resulting cluster. `after-collapse-delimiter` overrides the separator
  only after a real collapsed range and preserves explicit whitespace or an
  empty value. Hidden middle cites still register numbering, history and complete
  bibliography entries; editing citation sessions recomputes ranges normally.
  This is shared by HTML, DocBook and native PDF. Year-suffix collapsing
  remains unsupported.
- `cite-group-delimiter` activates grouping in in-text citations. Cites whose
  first nonempty `names` element has identical rendered text form stable groups
  at the first member's position after citation sorting and disambiguation.
  The comparison includes name substitutes and the names element's own
  text casing and affixes; later name elements do not change the key. Cites with no
  rendered names remain independent. Et-al and given-name disambiguation output
  are compared as displayed. Grouping alone retains complete names and years.
  The attribute supplies the within-group delimiter, including an explicit empty
  value or preserved whitespace; the layout delimiter separates groups.
  Existing `collapse="citation-number"` also activates grouping, with a default
  within-group delimiter of `, ` when none is supplied. Numeric range collapsing
  and its after-collapse delimiter continue to apply. Note styles group adjacent
  matching names while retaining their citation order. Links, occurrence affixes and locators travel with each cite;
  occurrence positions/history are classified before presentation reordering,
  and bibliography order stays independent. Session edits recompute groups.
  HTML, DocBook and native PDF use the same grouped inlines.
- `collapse="year"` suppresses the first rendered names element on later
  members of each cite group. The formatter re-renders those members
  with semantic name suppression, retaining unrelated matching text, later name
  elements, date formatting, locators, fonts and citation links. Enclosing groups
  suppress their own now-empty descriptive text and affixes, while successful
  name/field substitutes remain consumed. Empty remainders add no orphan affixes
  or invented dates; bibliography entries and their helper citations retain names.
  A date hidden inside a suppressed name substitute does not consume suffix
  placement for the first year that remains visible.
  `cite-group-delimiter` separates members (default `, `); an explicit
  `after-collapse-delimiter` applies after collapsed groups and visible locator
  boundaries. Other group boundaries retain the layout delimiter. First/subsequent
  positions and history stay based on source occurrences, and session edits
  recompute presentation. Note styles collapse adjacent matching names without
  reordering, using the layout delimiter within groups unless an explicit
  `cite-group-delimiter` overrides it.
  Generated year suffixes remain attached to every printed year (`2000a, 2000b`).
- `collapse="year-suffix"` additionally suppresses repeated years, producing
  `2000a,b` with `year-suffix-delimiter=","`. Both the source year and rendered
  year form must match, and both cites must actually render generated suffixes.
  Implicit suffixes retain date-part styling; explicit `year-suffix` calls retain
  their own formatting. Matching title text, later dates, locators, occurrence
  affixes, links and bibliography entries keep their content. Date-only styles
  can also collapse repeated years. Literal, missing and ranged dates do not
  acquire suffix-only output.
  `year-suffix-delimiter` takes precedence over an explicit `cite-group-delimiter`,
  then falls back to the citation layout delimiter; empty strings and whitespace
  remain significant. A locator prevents suffix-only output for its cite and the
  following cite. Disabling suffix disambiguation falls back to year collapsing.
  Suffixes remain individual values past `z` (`z,aa,ab`) in this mode.
- `collapse="year-suffix-ranged"` additionally replaces increasing runs of at
  least three consecutive generated suffixes with an en-dash (`2000a–c,e–g`).
  Pairs, gaps, descending values and duplicate occurrences remain separate;
  assignment order governs sequences past `z` (`y–ac`). Date-only styles work
  with the same rules. Missing/literal/ranged dates and disabled disambiguation
  retain the year-collapse behavior described above.
  A range requires equivalent suffix-only semantic output for every member.
  Extra fields, repeated affixes, different fonts/case, locators and occurrence
  prefixes/suffixes prevent intermediate cites from disappearing. The first and
  last cite keep separate links and their own styling; intermediate bibliography
  entries and source occurrence history remain available. Existing suffix,
  group and after-collapse delimiters keep their scopes.
- `disambiguate-add-names="true"` reveals names hidden by et-al abbreviation
  before conditional disambiguation or year-suffix assignment. Still-ambiguous
  entries add one leading name at a time; successful subsets retain only the
  useful additions, and unsuccessful trials revert to their prior abbreviation.
  Roles are attempted in rendered selection order, with independent minimum
  visible counts for each item/role. This also handles name substitutes, repeated
  role lists and the merged editor/translator role. `et-al-use-last` preserves its
  last-name/ellipsis rules as the leading list grows, without duplicating names.
  First/subsequent probes, included uncited entries and current note back-references
  use the same comparison policy as the other disambiguation methods below.
  After name additions distinguish citations, bibliography probes can add further
  names if its own shorter formatting would otherwise hide the distinguishing
  detail. Bibliography-only collisions do not initiate this method. Repeat-author
  markers are excluded from these probes. Sort macros retain their original
  abbreviation rules. Final name lists, name-part formatting and name counts
  use the computed visible sequence; role-label plurality still follows the
  original list. Each session edit recomputes these
  derived counts without changing imported name arrays. The default/`false`
  setting retains ordinary abbreviation. Given-name expansion follows the
  by-cite rules below.
- `if`/`else-if disambiguate="true"` conditionally expands otherwise identical
  citations. Conditions activate progressively in encounter order: a title may
  distinguish some items, while only a still-ambiguous subset needs an edition
  from a later condition. Nested conditions and repeated macro calls participate
  in the same progression, bounded by the formatter evaluation limit. Each
  item's expansion is retained in bibliography output and generated entry
  citation text. New expanded text is compared against the whole selection.
  The comparison uses the same suffix-free first/subsequent-form probes as
  year-suffix assignment below, including selected uncited records and restrictive et-al
  settings. It excludes occurrence affixes/locators and does not consume history.
  Conditions combine with other tests through `match="all/any/none"`; `true` is
  the only allowed disambiguate value. Sort macros evaluate this condition false,
  retaining the pre-disambiguation bibliography order. Unused and sort-only
  macros do not trigger expansion. Each formatting transaction/session edit
  recomputes state from the selected records without changing their source fields.
  If extra text cannot fully distinguish records, year suffixes can resolve the
  remaining groups.
- `disambiguate-add-givenname="true"` supports the default and explicit
  `givenname-disambiguation-rule="by-cite"`. Only ambiguous personal names in
  colliding citations expand: surname-only names acquire initials when the style
  supplies `initialize-with`, then full given names if initials still collide.
  Without initialization, expansion goes directly to full names. Expansion stops
  at the first distinguishing person; identical full names retain their ordinary
  abbreviation. Given names are tried before additional coauthors, conditional
  disambiguation text, and year suffixes, including newly revealed coauthors.
  Bibliographies retain the required minimum detail without abbreviating names
  already printed in full. Retained last et-al names use their original person
  index. Rich name formatting survives expansion; sort macros keep their original
  rules. Selection/session edits recompute forms without changing source records.
  The other four rules compare individual names across the selection, even
  when complete citations already differ, following the
  [CSL given-name rules](https://docs.citationstyles.org/en/stable/specification.html#disambiguation).
  `all-names` progressively expands every rendered ambiguous person, including
  distinct people within one cite. `primary-name` limits that comparison and
  expansion to the first rendered name of each cite, including names reached
  through substitutions. Corporate first names do not promote later people to
  primary status. `all-names-with-initials` and `primary-name-with-initials`
  stop at initials; they do nothing without `initialize-with` or with
  `initialize="false"`. Entirely unsuccessful trials retain ordinary abbreviation;
  successful partial splits retain their distinguishing initials. Hidden et-al
  names do not initiate expansion, but participate when additional-name
  disambiguation reveals them. First/subsequent forms, selected uncited records,
  bibliography minimums and session edits use the same derived state.
- `disambiguate-add-year-suffix="true"` assigns `a` through `z`, then `aa`,
  `ab` and so on to records with identical nonempty first- or subsequent-form text after
  conditional disambiguation.
  Names are compared using the more restrictive first/subsequent et-al settings,
  so later abbreviation can require suffixes on first cites.
  Each group starts at `a`, following bibliography sort order (selection
  order without a bibliography sort). Included uncited records participate too;
  per-occurrence locators, prefixes, suffixes and citation history do not affect
  the comparison. Bibliography-only similarities do not create an ambiguity.
  Suffixes are computed for each formatting transaction without changing input
  records; citation-session insertions/removals can update earlier citations.
  By default a suffix follows the first year actually rendered through `date`
  in each cite or bibliography entry, before that date part's formatting/affixes.
  Later dates and range endpoints do not repeat it, and missing years or literal
  dates do not acquire an invented year. An explicit `text variable="year-suffix"`
  reachable from either output layout, including nested macros and conditional
  branches, disables automatic placement in both scopes: styles must explicitly
  place the suffix wherever wanted. Unused macros, sort-only macros and variable
  conditions alone do not disable automatic placement. Direct and macro citation
  sort keys for suffixes follow assignment order beyond `z`. Generated values take precedence
  over any input `year-suffix` field.
  Assignment does not sort cites: without a citation `sort`, input order is
  retained through grouping/collapse, even when it yields `2000b, 2000a` after
  suffixes are assigned in bibliography order. This follows the
  [CSL sorting rule](https://docs.citationstyles.org/en/stable/specification.html#sorting)
  rather than silently imposing an ascending suffix sort.
  Ambiguity confined to ibid/near-note-specific branches remains outside this
  increment. HTML, DocBook and native PDF use
  the same generated inlines.
- Styles with reachable position tests additionally compare generic subsequent
  forms, even if the corresponding full first forms are distinct. Note-style
  probes use each item's real first-reference note number; different back-references
  can distinguish shortened cites without extra text. If a note style also has
  main-text citations, a separate subsequent probe omits note back-references.
  Ibid and near-note states are not synthesized: their abbreviated output relies
  on actual citation adjacency or note distance. Probes do not advance history.
  An item advances at most one conditional step per round, and only while a
  colliding form still has an untried condition. Overlapping first/subsequent
  ambiguity groups receive one shared year-suffix sequence in bibliography order.
- `citation-label` uses a nonempty supplied string/numeric value when present;
  otherwise it derives a name/year label using the established citeproc default
  [pattern](https://discourse.citationstyles.org/t/citation-label-formatting/1585)
  `Aaaa00:AaAa00:AaAA00:AAAA00`: four letters from one name, two from each of
  two names, two/one/one for three names, and one from each of the first four
  names for longer lists. It selects the first nonempty author/editor/translator
  list. Labels use family or literal names, falling back to a sole given name.
  Raw lowercase leading family words and leading English articles are omitted
  from the label's derived view without enabling particle parsing for display.
  When no name yields a prefix, the title is used after removing exact English
  CSL stop-word tokens. Recognized markup/entities are decoded once; punctuation
  and spaces are omitted from generated name/title prefixes. Unicode letters and
  digits are retained, and width counts use Swift characters, including mononyms
  and scripts outside the Latin alphabet. The first prefix letter is uppercased
  and the remainder lowercased. The final two digits of the first issued year
  follow it; missing/zero years use `00`, and a one-digit year stays one digit.
  Range end years and literal/raw date prose do not replace the first year.
  Explicit labels keep their original text/markup instead of these transformations.
  Labels are independent of item IDs and citation keys; source fields stay intact.
  Duplicate rendered labels participate in ordinary disambiguation. Each label
  includes its computed year suffix, including supplied labels and repeated calls;
  an explicit `year-suffix` text call renders that suffix separately. Date-year
  suffix placement remains governed by the date rules above. Direct and macro
  label sort keys keep assigned suffix order beyond `z`. Generated values also
  participate in variable conditions and all three output backends. Other label
  formats can be supplied explicitly; this does not add a custom pattern attribute.
- Access dates rendered by `date variable="accessed"` are omitted from
  ambiguity probes, so different access dates do not avoid otherwise required
  year suffixes. Descriptive groups around an omitted date undergo ordinary
  empty-variable suppression during the probe. Source-presence conditions
  still use the real data, and other rendered dates, months/days and text can
  still distinguish citations. Actual citations and bibliography/helper entries
  retain their complete access dates, including literal dates. Direct/macro
  date sort keys continue to use real date metadata under the existing sorting
  rules. Normal first-year or explicit suffix placement still applies.
  Included uncited records participate, and citation edits recompute suffixes
  without changing imported data.
- A `year-suffix` variable call activates enclosing groups even when no suffix
  has been assigned. This keeps descriptive text such as `n.d.` visible while
  suffixes are still being determined, or when an entry needs no suffix.
  Activation survives invisible nested groups/macros; those empty containers
  and the empty suffix call still emit no affixes or formatting. Ordinary empty
  variables retain normal group suppression. This control state neither
  invents a suffix value nor makes `variable="year-suffix"` conditions true;
  conditions continue to test the computed assignment. Empty suffix macros
  retain missing sort keys and allow ordinary name-substitute fallbacks.
- Adjacent ASCII spaces from style prefixes, suffixes and delimiters lose one
  duplicate per boundary. The edge provenance survives macros, nested groups,
  semantic formatting and citation links, so nested affixes and a delimiter
  beside an affix do not create accidental doubled spacing. Trimming retains
  inline containers and remaps case-protected positions. Internal spaces and
  repeated spaces within one affix are retained; field/literal text,
  citation-item prefixes/suffixes, nonbreaking spaces and line breaks keep their
  supplied whitespace. This is a boundary rule rather than a global whitespace
  normalization pass.
- A citation-item suffix whose last visible character is a period, comma or
  semicolon displaces an immediately adjoining automatic period, comma or
  semicolon at the next citation boundary. The remainder of the chosen delimiter
  stays intact: a supplied `source,` followed by the layout delimiter `; `
  becomes `source, next`, retaining the separating space. No spacing is invented
  for an empty delimiter. Trailing suffix whitespace and delimiters beginning
  with whitespace or other characters retain their supplied behavior.
  Rich suffixes use visible semantic text; punctuation fonts, case protection,
  quote placement and citation links survive. The rule follows actual visible
  order after sorting/grouping/collapse and skips suppressed occurrences.
  Explicit next-item prefix punctuation still takes precedence, without
  deduplicating punctuation supplied in both affixes. Ordinary style/body
  punctuation is unaffected.
- Layout affixes participate in the layout's formatting, casing, quotes and
  period stripping, as required by the [CSL affix rule](https://docs.citationstyles.org/en/stable/specification.html#affixes).
  Other elements' own affixes remain outside those transformations.
- Number variables support `numeric`, `ordinal`, `long-ordinal` and `roman` forms.
  Ordinals share locale suffix rules with dates and use the gender of the variable's
  long noun term (or the locator label). Long ordinals use individually inherited
  locale terms for 1–10 and ordinal suffixes for larger values. The day-1-only
  option affects dates, not number variables. Roman output covers 1–3999; zero,
  larger values and integers outside the platform's integer range retain their
  input text. Text-case and semantic formatting apply to the generated result.
- Number formatting and `is-numeric` share a grammar for integers with attached
  letter affixes, comma/ampersand lists and hyphen/en-dash ranges. Lists normalize
  spacing, and non-page ranges use en dashes. Affixed tokens such as `D2` or
  `2nd` remain literal while bare integers transform individually. Leading zeros
  are preserved in numeric form. Nonnumeric content such as `2nd edition` stays
  literal. Supported rich-input tags and entities are interpreted once before
  `is-numeric` tests the source's visible text, matching number-form eligibility.
  Encoded tags, unknown/malformed markup and nonnumeric prose remain nonnumeric;
  generated ordinal text and range abbreviation do not affect the condition.
  Default/explicit numeric forms preserve source digit and separator fonts while
  normalizing numeric-list spacing; leading zeros remain intact.
  Number macros used for sorting return numeric keys regardless of their display
  form. This processing is shared by HTML, DocBook and native PDF.
- Numeric-list ampersands use the locale's `and` term in `symbol` form, with
  one space on each side. This applies to `number` output and recognized page
  and locator lists in text output, including Roman pages and rich input. Name
  lists using `and="symbol"` use the same term; English defaults to `&`.
  Written conjunctions remain as supplied and do not broaden `is-numeric`.
  Arbitrary prose, titles and mixed literal locators retain their ampersands.
  Symbol replacements keep the source symbol's formatting and case protection;
  locale text is inserted literally and never reinterpreted as markup or ranges.
  Source metadata and sort keys are unchanged.
- Text terms support `long`, `short`, `symbol`, `verb` and `verb-short`, including
  the standard fallback chains (`symbol` → `short` → `long`, `verb-short` →
  `verb` → `long`). Text variables continue to accept only `long` and `short`.
- Short titles are supplied metadata. `title-short` and `container-title-short`
  take precedence over their CSL-JSON aliases `shortTitle` and
  `journalAbbreviation`. Missing, null or empty-string canonical values allow
  the alias to supply the value. `form="short"` uses the resolved short field
  and falls back to the full variable when no short value is available.
  Explicit short-variable lookups and conditions only use supplied short data;
  a full title alone does not make `title-short` present. The same resolution
  applies to direct/macro sorts, rich input and node formatting such as
  `strip-periods`. Imported field names and values remain intact through
  rendering and JSON round trips. HTML, DocBook and native PDF share the result.
- Page ranges support `expanded`, `minimal`, `minimal-two`, `chicago` (an alias
  for Chicago 15), `chicago-15` and `chicago-16`. Abbreviated endpoints expand
  before applying the selected rule. Compatible letter prefixes, leading zeros,
  Roman ranges and arbitrarily long decimal identifiers are preserved; literal
  identifiers and escaped hyphens are not abbreviated. The locale's
  `page-range-delimiter` is inserted once as literal text (English defaults to an
  en dash). Without the option, page fields retain their range punctuation;
  locators normalize ranges even without abbreviation. Programmatic callers can
  select `CSLStyle.PageRangeNormalization.always` with
  `CSLStyle(xml: xml, pageRangeNormalization: .always)` for historical styles
  that normalize page delimiters without `page-range-format`. This changes
  delimiter presentation without inventing endpoint digits or abbreviating pages;
  explicit formatting rules still apply. The default remains `.whenFormatted`. Abbreviation applies only
  to page fields and page locators, not other locator types or `page-first`.
  Both text rendering and the numeric form of `number` retain rich formatting and
  case protection. Ordinal, long-ordinal and Roman number forms apply after
  endpoint expansion/abbreviation: minimal `321-328` can render as `321st–8th`
  or `cccxxi–viii`. Other locator types receive number forms without page
  abbreviation. Ordinal suffixes inherit the last retained digit's formatting;
  word/Roman replacements inherit the first retained digit's formatting. Locale
  delimiters and symbols remain literal even when they contain digits, markup
  characters or hyphens. Numeric conditions, sorting, contextual plurality and
  source records keep their original interpretation and values.
  Ordinal, long-ordinal and Roman forms also operate on rich numeric content in
  editions, volumes and other number variables, including pages without a range
  format. Source digits are parsed before generated number text is inserted, so
  locale ordinal terms stay literal rather than being parsed as input markup.
  Suffixes inherit the last digit's font and word/Roman replacements inherit the
  first digit's font. Case protection and the separator's own font survive list
  spacing changes. When conversion removes zero padding, retained digits keep
  their own fonts: `0<b>2</b>` becomes bold `2nd`, not an unstyled replacement
  inherited from the discarded zero. Numeric forms and values outside a form's
  conversion range retain their padding. Textual values and encoded tags retain
  their literal behavior.
- Citation-item locator strings use a derived view with leading/trailing
  whitespace removed, including tabs, line breaks and nonbreaking edge spaces.
  An empty result counts as no locator for display, variable/type conditions,
  labels, ibid history and numeric-collapse eligibility. Internal spacing stays
  intact, and locator formatting still follows its normal range/number rules.
  Caller-owned citations, catalog fields such as `page`, and citation-item
  prefixes/suffixes retain their supplied data. Sessions recompute history using
  the same normalized view after edits.
- `page-first` is derived from the visible `page` value, including recognized
  ranges/lists of Arabic or canonical Roman page numbers and attached letter
  affixes. Commas, ampersands, English `and` and a supplied locale's conjunction
  are understood, including comma-plus-conjunction lists. Leading zeros are kept.
  A supplied page range takes precedence over explicit `page-first`/short values;
  without a nonempty page value, an explicit first-page value remains usable.
  Unsupported literal patterns such as `3-B` or hyphenated words remain intact.
  Derived output is plain text, with the original page field's markup and source
  metadata unchanged. Encoded literal text is not reinterpreted or decoded twice.
  The value is shared by text/number rendering, variable/numeric conditions and
  direct/macro sort keys in citations and bibliographies across all backends.
- Contextual numeric labels distinguish identifiers from totals: `volume 2` is
  singular, while a supplied `number-of-volumes=2` selects `volumes`. Page and
  volume totals are input metadata and are never inferred from page ranges.
  Numeric totals greater than one select plural forms, including large integer
  strings. Recognized lists/ranges select plurals for pages and locators; literal
  hyphens alone do not. A leading locator range/list retains its plurality before
  a trailing embedded label. English terms include first-page, page-count,
  volume and volume-count labels, with locale overrides and short-form fallback.
  `always`/`never` (and existing boolean aliases) override contextual plurality.
  Missing/whitespace-only values suppress labels, and an empty localized term
  emits neither its own affixes nor a group delimiter. Label types are not inferred
  from arbitrary embedded locator text.
- Text, numeric values, affixes, delimiters, groups with empty-variable suppression,
  and `choose`/`if`/`else-if`/`else` tests for type, variable, numeric value, and locator.
- Groups and macros suppress their descriptive text when all called variables
  are empty. A nonempty nested group or macro counts as a populated variable
  for enclosing group suppression, including literal-only output and margin
  labels. An empty literal-only group does not introduce a variable call;
  an empty group that called a variable retains that fact for outer suppression.
  Empty terms do not manufacture output through group/macro affixes, and
  suppressed output discards its sort/quote metadata. Empty rendered children
  contribute no delimiters, including an explicit empty substitute term that
  stops further fallback. These rules apply through
  conditional branches and nested macros in all three backends. The minimal
  English vocabulary includes `in`, with normal locale overrides.
- The legacy citation-item locator label `sub verbo` is normalized to the
  canonical `sub-verbo` identifier in the derived occurrence view. Term lookup,
  locale overrides, locator conditions and ibid comparisons therefore agree for
  both spellings. Caller-owned citation metadata retains its original spelling;
  arbitrary locator labels are not otherwise rewritten.
  Balanced locator quotes use the selected locale's quote terms and ordinary
  quote-punctuation placement. Unmatched quotes, measurements and internal
  apostrophes stay literal; caller-owned locator text is not rewritten.
- The built-in English vocabulary includes presentation/document-type terms
  from the [English CSL locale](https://github.com/citation-style-language/locales/blob/master/locales-en-US.xml):
  `presented at` renders `presented at the`; `letter` uses long `letter` and short
  `let.`; `interview` uses long `interview` and short `int.`. Other forms follow
  normal form fallback, and style/locale overrides remain form-specific and may
  be empty. Case conversion, period stripping and enclosing group suppression
  use the existing shared rules. A presentation term does not keep a group
  visible when its associated event variable is missing. This adds built-in
  English terms, with no external locale file or runtime processor requirement.
- One or more name variables per `names` element, literal/corporate names, particles,
  suffixes, initials, name order, conjunctions, et-al thresholds, and substitutes.
  Populated role lists render in the requested order; empty lists leave no
  delimiters. Each role restarts first-name inversion, applies et-al independently,
  and uses its own label and original-count plurality. Substitution occurs only
  when all selected lists are empty. Shorthand substitutes inherit the name,
  label, et-al and list-delimiter rules, while explicit child rules take priority.
  A `names` element's own formatting/affixes enclose the joined result once;
  its `name` formatting/affixes apply to each list.
- Corporate names in a name object's `literal` field, and family-only names
  with absent/empty given names, use the shared recognized input-markup renderer
  whether or not a `name-part` rule is present. Italic,
  bold, scripts, small caps, font resets and protected-case spans retain their
  structure through name/list formatting, role substitution, et-al abbreviation
  and bibliography output. Outer styles still apply font reversal and case
  protection. Entity decoding happens once; encoded tags and unsupported markup
  remain literal. Corporate literal wording/apostrophes remain intact; family-only
  names retain their existing particle, suffix and apostrophe display rules.
  Source fields stay intact.
  Direct and macro sorts continue to compare plain decoded corporate text, and
  repeated-author identity uses canonical source parts as described below. A supplied
  corporate literal takes priority over personal given/family fields and is not
  initialized or inverted. HTML, DocBook and native PDF share the resulting inlines.
- Personal names use one semantic rendering path with or without `name-part`
  rules. Recognized rich markup in family/given names, particles and suffixes
  retains its font/case structure. Given-name initialization and normalization
  operate on visible text rather than markup syntax: a bold `John` becomes a bold
  `J.`, including its generated period. Compound hyphens and gaps keep their
  source styling; multi-letter initials preserve the styles of their individual
  letters. Separately styled combining marks retain their own styling, while
  generated punctuation inherits the base glyph's font. Case-protected positions
  are remapped after truncation. Existing particle, `initialize="false"`, hyphen
  and exact `initialize-with` separator rules still apply. Generated terminators
  are literal text; source entities are decoded only once. Direct and macro
  sort keys continue to use plain name components and the same initialization
  plan, independently of display fonts. Source fields remain unchanged, and the
  shared inlines reach HTML, DocBook and native PDF. This is formatted-name
  initialization; ambiguous citations can additionally expand given names as described above.
- An exact `editor translator` selection (in either order) collapses identical
  complete lists before abbreviation and uses the `editortranslator` label.
  Equality compares structured input, so distinct full lists with identical
  abbreviated display remain separate. Other role combinations are independent.
  The [CSL names rule](https://docs.citationstyles.org/en/stable/specification.html#names)
  also applies without a label or with an explicitly empty combined term: names
  still render once, and an empty term suppresses only the label and its affixes.
  The built-in English vocabulary includes long, short, verb and verb-short
  combined-role terms; style/locale overrides and label plurality still apply.
- Bibliography `subsequent-author-substitute` supports its default and explicit
  `subsequent-author-substitute-rule="complete-all"` behavior. The first nonempty
  `names` element in an entry is compared with its counterpart in the immediately
  preceding entry, after bibliography sorting. A complete match replaces its
  entire inner output, including name-level affixes, role labels, conjunctions
  and et-al text. The `names` element's own affixes and styling still apply to
  the literal replacement marker. An empty marker hides the list while retaining
  those outer affixes. Later name elements remain unchanged.
  Comparison uses the canonical structured parts of names retained by abbreviation,
  including given names even under short surname-only display, and any retained
  last name. Omitted et-al names do not affect a match. Parsing flags, empty parts
  and unused personal fields of literal organizations do not change identity.
  A family-only name with no other personal name parts shares the identity of
  a literal name containing exactly the same field text, including recognized
  rich markup. This accommodates common institution encodings without altering
  imported data. Given names, explicit particles, suffixes and given-only names
  retain their structured identities; textual field fallbacks remain separate.
  This normalization applies to all four repeated-name rules and role fallbacks.
  Shorthand name fallbacks and repeated rendered field fallbacks also participate;
  successful field consumption persists when the marker is empty. Entries without
  a rendered name/fallback break the run. Citations, helper citations, sort keys
  and input records retain their original names. Session edits recompute markers.
  Output is shared by all three backends.
- The other [subsequent-author substitution rules](https://docs.citationstyles.org/en/stable/specification.html#reference-grouping)
  replace individual names. `complete-each` requires the same complete match as
  `complete-all`, then replaces every rendered name. `partial-each` replaces a
  matching prefix, stopping at the first differing name. `partial-first` replaces
  only the first matching name. Later matching names after a mismatch remain
  intact. Comparisons follow name order across role lists within that first
  `names` element. Each entry retains its original identity for the following comparison,
  independently of printed markers.
  These three rules keep conjunctions, et-al terms, role labels, list affixes and
  surrounding styling; name-part styling is removed only from replaced names.
  Empty markers retain that list punctuation and still count as successful
  fallbacks. Exact repeated field fallbacks are treated as single values;
  scalar `form="count"` output is unchanged by these individual-name rules.
  Nested name fallbacks, the first eligible element, case protection, independent
  citations/helpers/sorts and edit recomputation follow the same rules above.
  Unknown rule values fail when loading, including unused bibliography rules.
- `name-part` rules independently format `given` and `family` components.
  Given rules style given names and dropping particles; family rules style
  family names and non-dropping particles, including particles moved by demotion.
  Natural-order given affixes enclose the given name; family affixes enclose
  preceding particles and the suffix. In inverted order, given affixes enclose
  its demoted particles and the suffix stays outside both part affixes. Suffixes
  retain their text and are outside part-specific font/case formatting.
  Short names use the family rule; literal organizations use family formatting
  without personal-name affixes. Missing parts produce no affixes. Initialization
  precedes part formatting, and shorthand substitutes inherit the parent rules.
  Conjunctions, delimiters, role labels and et-al terms stay outside part-specific
  decorations. Direct/macro name sorts retain their structured keys, independent
  of displayed affixes and case. Rules are validated for unique given/family
  names and supported attributes in unused branches too. Output remains shared
  across HTML, DocBook and native PDF.
- Supported name options inherit from `style` through `citation`/`bibliography`
  to local `names`/`name` rules. `name-form` and `name-delimiter` map to local
  name form/delimiter; `names-delimiter` separately joins role lists, with a local
  `delimiter` on `names` taking priority. Initialization uses the exact separator
  specified by `initialize-with`, including an empty string. `initialize-with-hyphen` controls
  hyphens between initials; `initialize="false"` retains full given-name tokens
  while punctuating existing separate or period-delimited initials, including
  explicitly period-marked multi-letter groups such as `Ph.M.E.`. This does
  not add language-specific name parsing or infer initials from every spelling.
  A leading run of capital letters followed by lowercase text encodes a
  multi-letter initial: `TSerendorjiin` becomes `Ts.`, and `PHilip` becomes
  `Ph.`. Fully capitalized words still initialize to one letter; explicitly
  period-marked initials and `initialize="false"` retain their existing rules.
  This shared transformation also applies to initialized macro sort keys.
- Personal names may contain only a `given` value, with an absent or empty
  `family`. Long-form output preserves the full identifying name despite
  `initialize-with` or name inversion options. Given-name part formatting and
  role substitution still apply. Short form does not invent a family name.
  Direct and long-form macro sort keys compare the complete given name as the
  primary name component; they do not initialize it. The source fields remain
  unchanged. Names with neither a family, given nor literal field still fail.
- Lowercase-leading words embedded in a given-name value remain full text
  during initialization, with a space separating them from neighboring initials.
  This covers particle text such as `de` or `van der`, including its supplied
  punctuation and lowercase-leading compounds such as `al-Rahman`. Within an
  uppercase-leading compound given name, lowercase continuations are omitted
  when initializing (`Jean-luc` becomes `J.`); capitalized components retain the
  normal initial/hyphen rules. `initialize="false"` keeps the full compound.
  Lowercase-only given names remain full without an invented leading space.
  The shared rule applies to name-part formatting, role substitutes and macro
  sort keys; direct name-variable keys retain their full-name behavior. It uses
  a derived formatting view, leaving the imported name fields intact.
- Structured Western name particles honor `demote-non-dropping-particle` on
  `style`: `never`, `sort-only`, and `display-and-sort` (the default). Display
  and sorting are independent; variable and macro name sort keys retain separate
  family, particle, given, and suffix components. Short names retain non-dropping
  particles and omit dropping particles. Apostrophe/hyphen-ended particles join
  without an extra space. Literal corporate names remain intact for display;
  English leading articles are omitted from their sort keys. By default,
  particles embedded in `family` stay part of that field.
- Optional personal-name particle inference is enabled per name with `parse-names`:
  boolean `true`, numeric `1`, or string `"true"`/`"1"`. It derives lowercase
  family prefixes before an uppercase family component and trailing lowercase
  given-name words as particle fields, including apostrophe/hyphen boundaries
  and dotted family prefixes such as `v.d.` and `v.`.
  Explicit particle strings, including empty strings, take precedence.
  All-lowercase families, markup-bearing fields, comma-delimited
  given names and literal institutions are not heuristically split into particles.
  This is a limited
  [input-rescue extension](https://github.com/Juris-M/citeproc-js/blob/master/attic/citeproc-doc.rst#input-data-rescue),
  separate from CSL's structured-name rules. Both direct and macro sorts use
  the same derived view; the original records and flags remain intact.
  Library callers can select `CSLStyle(xml: xml, nameParsing: .automatic)` to
  infer particles by default for legacy name data. The normal `.explicit` mode
  retains the per-name opt-in policy. Automatic parsing operates on a derived
  catalog view shared by names, direct/macro sorts, label generation, repeat
  identity, ambiguity probes, sessions and publication backends. It includes
  custom variables called by `names` or name sort keys. Per-name opt-outs,
  explicit particle strings (including empty strings), protected family wrappers
  and literal institutions retain precedence. Temporary default flags are not
  stored in source data, and the original records remain unchanged.
- Matching outer straight double quotes in a plain `family` value are a legacy
  protection marker for the entire surname. The derived view removes the pair
  with `parse-names` absent or enabled, without requiring particle inference.
  For example, `"\"van Vale\""` renders as `van Vale` and stays one family field.
  Explicit parsing opt-outs retain the original quotes. Literal institutions,
  unbalanced/curly quotes and markup-bearing family fields keep their own syntax.
  Explicit particle strings retain priority. Initialization, name-part formatting,
  suffix rescue, direct/macro sorts, disambiguation and repeated-author identity
  share this preparation, while source fields stay unchanged. This follows the
  [legacy family-quote convention](https://github.com/Juris-M/citeproc-js/blob/master/attic/citeproc-doc.rst#particles-as-part-of-the-last-name);
  ordinary unquoted names still require opt-in for particle inference.
- Legacy suffix syntax in a plain personal-name `given` field is recognized in
  the derived view: `John, III` becomes given `John` plus suffix `III`, while
  `John,! Jr.` additionally requests a comma before the suffix. This requires
  a nonempty family name, one comma, and nonempty given/suffix components.
  Explicit `suffix` fields (including an empty string) and `comma-suffix`
  choices take precedence; parsing opt-outs leave the entire input untouched.
  Marked-up, double-quoted, multi-comma, given-only and literal institution
  inputs are not guessed. Particle inference remains opt-in and can run after
  suffix extraction. Display, initialization, part affixes, direct/macro sorts
  and repeated-author identity share this preparation, without changing source
  CSL-JSON or inferring new name text.
- The `comma-suffix` name flag accepts Boolean `true`, numeric `1`, and strings
  `"true"`/`"1"` (case-insensitive), matching the existing `parse-names` and date
  `circa` flag interpretation. Missing, null, false/zero, empty and other values
  do not request a comma. Explicit flags still override suffix rescue.
  Repeated-author identity compares equivalent true encodings as one choice;
  a comma flag without a nonempty suffix does not distinguish an otherwise
  identical name. Source fields and their JSON types are preserved.
- Personal-name display normalizes straight apostrophes adjacent to letters to
  typographic apostrophes, including given names and explicit particles. This
  operates after entity decoding over visible rich text: `O&#39;Vale` and
  `O<b>'</b>Vale` receive the same punctuation as `O'Vale`, retaining the
  apostrophe's font and case-protection offsets. Literal institutions retain
  their supplied text; markup tag attributes and literal tag spellings are not
  edited. Entity decoding runs once. Display transformation and punctuation
  normalization in comparison keys are
  independent; the source data stays unchanged.
  Inferred particles use the same initialization, demotion, part-formatting and
  affix rules as supplied particles in HTML, DocBook and native PDF.
- Name-list abbreviation supports contextual/always/never/after-inverted-name
  delimiter rules and `et-al-use-last`, which retains the last author after an
  ellipsis when at least two names would be omitted from the leading list.
  Abbreviation options inherit through the same name-option hierarchy. Et-al
  terms can use independent inline formatting and select `et-al` or `and others`;
  labels continue to use the original name count. Sorting macros use the selected
  abbreviated name sequence. `et-al-use-first="0"` and
  `et-al-subsequent-use-first="0"` suppress leading names when their truncation
  threshold is active. A wholly hidden list emits no et-al term, role label,
  affixes or font spans, and does not consume variables used by later renderers.
  Lists below the threshold still render normally. With `et-al-use-last="true"`,
  retaining only the last name adds neither an ellipsis nor a leading delimiter.
  Count form reports the retained count, including zero. Explicitly hidden
  leading names are not revived by another list's disambiguation expansion.
  Negative counts and zero minimum thresholds remain rejected; sort-key
  `names-use-first` retains its existing positive-count validation.
  `et-al-subsequent-min` and
  `et-al-subsequent-use-first` independently override the normal thresholds on
  repeated citations. History follows input occurrence order before citation
  sorting, is independent per context/format call, and does not affect bibliography
  entries, generated entry citation text, or sort keys. `bibitem` registers an
  entry without counting as a citation. Main-text citations (`noteIndex == 0`)
  and citations in notes have independent first/subsequent and ibid histories;
  they share bibliography selection/numbering. Intervening citations in the other
  stream do not interrupt adjacency or abbreviate an item on its first appearance
  in this stream. Interactive edits use the citation session API above.
- `is-uncertain-date` tests the selected source date objects’ `circa` flags in
  `if` and `else-if`, including lists combined with other conditions through
  `match="all/any/none"`. It accepts date variables `accessed`, `available-date`,
  `event-date`, `issued`, `original-date` and `submitted`. Boolean `true`, numeric
  `1`, and strings `"true"` (case-insensitive) or `"1"` mark an approximate date.
  Missing dates/flags, false/zero flags and unrecognized values test false.
  This is a source-metadata test: it does not infer uncertainty from literal/raw
  date prose or add a circa marker automatically. Styles control marker text,
  formatting and placement. The built-in English `circa` term is `circa` in long
  form and `c.` in short form, with normal form fallback and locale overrides.
  Date output, source metadata and sort values remain
  unchanged unless the style explicitly selects a different branch.
- Position conditions support `first`, `subsequent`, `ibid`, and
  `ibid-with-locator`, including multiple values with `match="all/any/none"`.
  Within a cluster, ibid requires the immediately preceding cite to reference
  the same item. Between clusters in one note, it can follow the last cite of a
  multi-item cluster. Across notes, the note numbers must be consecutive and the
  entire preceding note must contain exactly one cite, counted across all its
  clusters (even repeated references to the same item). Ordinary intervening
  notes break ibid adjacency while leaving near-note behavior intact. Direct API
  batches count the supplied clusters; the document processor also counts cites
  in other bibliography categories sharing the same note. Main-text clusters
  retain the single-cite requirement within their independent stream.
  Adding/changing a locator
  (including its label) selects `ibid-with-locator`; removing a locator selects
  only `subsequent`. `ibid-with-locator` also satisfies `ibid` and `subsequent`.
  Position conditions are false in bibliography entries, helper text, and sort
  keys. Registrations do not interrupt citation adjacency.
- `near-note` checks the distance from an earlier note citing the same item.
  `near-note-distance` on `citation` defaults to 5; nonnegative integer overrides
  include the boundary distance. Ordinary notes and notes in other categories
  count toward distance. Multiple citations within one note share its index;
  named references reuse their resolved number. A citation outside notes never
  satisfies or refreshes note-distance history. Direct API callers supply the
  document note number as `CSLCitation.noteIndex` (default 0, meaning outside notes).
  The document processor assigns it automatically for generated citation notes,
  existing notes, captions and table cells. Each context retains its own item
  history while using the shared document note numbers.
- `first-reference-note-number` is computed per item/context from the complete
  citation batch in a note style. A cite in a strictly later note can render it
  with `text` or numeric `number`, test it with `variable`/`is-numeric`, and use
  it in direct or macro citation sort keys. The first note and all citations in
  that same note have no back-reference number. It is also empty outside notes,
  in in-text styles, bibliography entries and generated entry citation text.
  Ordinary notes still count, and forward named definitions use their resolved
  document number. `bibitem` registrations do not establish a first note; input
  metadata cannot override this processor-generated value. This supplies a plain
  note number; style text such as “see note” controls its presentation.
- Name labels inherit the enclosing variable, respect their position before/after
  `name`, and support contextual/always/never plurality. Contextual plurality uses
  the original name count before et-al truncation; one corporate name is singular.
  Shorthand name substitutes inherit the name and label rules while selecting
  the substitute's own role term. Explicit substitute rules take precedence.
  Label forms support long/short/symbol/verb/verb-short with CSL form fallback;
  missing name-label terms produce no label or affixes. The small built-in English
  vocabulary includes editor and translator labels; local term overrides can supply
  other roles. This does not add a bundled third-party locale file.
- Variables rendered through a [name substitute](https://docs.citationstyles.org/en/stable/specification.html#substitute)
  are suppressed for the rest of that output occurrence, including later uses
  inside the selected substitute's
  macros. Earlier output stays intact; ordinary repeats outside substitution are
  unchanged. Suppressed values contribute neither repeated text nor orphaned
  labels, affixes or group descriptions. Conditions still inspect source data.
  Names (including both collapsed editor/translator roles), counts, text, numbers
  and dates participate; label-only output does not consume its source value.
  Invisible/discarded output does not consume fields, and failed substitute
  candidates restore their suppression state. An explicit empty term still stops
  fallback without consuming a variable. Suppression resets for each citation
  occurrence, bibliography entry, generated helper citation and macro sort key.
  Flush-margin bibliography fields are evaluated in source order before the body.
  Input records remain unchanged in every backend.
- Localized text/numeric date templates from inline or external locale XML,
  with built-in minimal English formats. `date-parts` selects year, year-month,
  or year-month-day; child date-part overrides retain locale order and affixes.
  Generic, language, and dialect overrides apply in increasing specificity.
- Explicit year/month/day date-part rules, partial dates, literal dates, and
  compact date ranges. Shared year/month fields appear once, and the largest
  differing rendered part selects its `range-delimiter` (en dash by default).
  Part formatting and locale display order are preserved. Endpoint precision is
  compared over selected date parts: an omitted day does not prevent year/month
  compaction. When a selected part is missing from one endpoint, the endpoints
  retain their full available fields when selected values differ and use the
  same part-specific delimiter selection as equal-precision ranges.
  When differences occur only in omitted parts, shared selected parts appear
  once: a year-only rendering of `[[2000], [2000, 5]]` is `2000`.
  Source range endpoints and direct/macro chronological sort keys are unchanged.
  Localized template delimiters,
  date-call overrides, literal delimiter text and explicitly empty delimiters
  apply in both cases. Day/month validation rejects unusable values.
- Structured two-ended ranges recognize an all-zero endpoint (`[0]`, `[0,0]`
  or `[0,0,0]`, including string zeros) as an unknown boundary: `[[1987], [0]]`
  and `[[1987], [0,0]]` render `1987–`, while `[[0], [1987]]` renders
  `–1987`. Partially nonzero endpoints remain finite. The visible endpoint
  retains its locale format and styling. The
  largest visible date part supplies the range delimiter; boundary part affixes
  are trimmed while date-level affixes remain. Entirely unknown ranges, or
  selections with no visible concrete part, produce no naked range delimiter.
  Standalone year zero remains unchanged, and empty endpoint arrays are rejected.
  Open starts sort before finite starts; with equal starts, open ends sort after
  finite ends. Entirely unknown ranges have empty keys and sort last in either
  direction. These rules apply to direct and macro citation/bibliography keys.
  Source metadata is preserved; general EDTF string parsing remains separate.
  Legacy trailing empty month/day strings are normalized as missing components
  in the derived date view. Empty years, interior empty strings and noninteger
  components fail explicitly when rendered or used as a date sort key, rather
  than being dropped and changing endpoint positions or open-bound status.
  Imported arrays retain their original values and padding.
- Date calls with no renderable selected parts still count as variable calls,
  so enclosing groups suppress their descriptive text and affixes. This includes
  missing months/days, empty literal dates and empty localized month/season
  terms, through nested macros and locale templates. Other populated variables
  and visible date margin labels still keep a group present. Source-presence
  conditions remain independent of display precision. Date macros with no
  renderable selected part produce empty sort keys; direct date-variable keys
  continue to use all supplied date parts.
- Legacy empty `date-parts: []`, empty date objects and empty literal/raw
  representations emit no date text, affixes or descriptive groups. This is
  import tolerance: the current [CSL-JSON schema](https://github.com/citation-style-language/schema/blob/master/schemas/input/csl-data.json)
  requires at least one endpoint. Malformed endpoints such as
  `[[]]` and `[[2000], []]` remain rejected. A nonempty string `raw` value falls
  back to verbatim date text when it has no structured representation, or only
  `date-parts: []`, and is not projected by the bounded ISO parser below.
  Explicit `literal` values, including an empty literal, keep precedence.
  Empty representations test false in date-variable presence conditions; a
  populated date still tests true even when its selected month/day is absent.
  Auxiliary source metadata such as `circa` retains its existing presence and
  uncertainty semantics but supplies no invented printable date. An object
  containing only `circa` and absent/empty `raw` or `literal` fields also renders
  empty, without requiring an explicit `date-parts: []`. Nonempty date text and
  structured dates retain their normal precedence; malformed representations
  and season-only objects without a year remain errors. Empty direct
  and macro sort keys sort last in either direction, and empty date substitutes
  allow a later fallback. Imported fields are preserved across all backends.
- Raw date objects support ASCII `YYYY`, `YYYY-MM`, `YYYY-MM-DD` and closed
  slash-separated ranges of those forms, with years 0001–9999. Month/day validity
  follows the proleptic Gregorian calendar, including leap years. A derived
  per-formatting view supplies equivalent `date-parts` to the existing renderer,
  conditions, sort keys and disambiguation; imported records retain their raw
  strings and auxiliary metadata. Supplied `date-parts` or `literal` keys prevent
  structured projection, including empty representations; literal display fallback
  follows the rules above. No localized prose, timestamps,
  time zones, unspecified digits, unknown empty bounds, signed/expanded
  years or broader EDTF forms are inferred. Unparsed raw text uses the literal
  display fallback: date parts do not truncate it or add part affixes, while the
  date element's fonts, case conversion, quotes and affixes retain their normal
  scope. It is not reparsed as input markup or AsciiDoc. No chronological parts
  or uncertainty flags are guessed; sorting follows existing explicit-literal
  behavior. Nonempty or malformed structured representations are never replaced
  by the raw fallback. This parser has no platform calendar, locale-dependent
  date formatter or external processor dependency.
  Explicit [EDTF open intervals](https://www.loc.gov/standards/datetime/) also
  accept `YYYY/..` and `../YYYY`, with month/day precision on the finite endpoint
  supported too. Exactly one endpoint must be finite. These project to the same
  zero-bound representation as structured open ranges and use its rendering and
  unbounded sorting. A standalone `..`, `../..` and empty unknown bounds such as
  `YYYY/` remain unsupported; unknown and open bounds are not conflated.
  Single finite dates also accept one trailing EDTF `?` (uncertain), `~`
  (approximate) or `%` (both). These supply a derived `circa: true` when no
  explicit `circa` key exists, making them available to `is-uncertain-date`.
  The existing CSL flag has one date-level truth value; the original raw text
  retains the exact qualification. Explicit flags, including false values,
  retain their existing semantics. Styles control whether and how uncertainty
  is printed; no literal qualifier character is appended automatically.
  Component-level qualifiers, stacked markers and qualified interval endpoints
  remain unsupported rather than being flattened into a whole-range flag.
  Raw year-season forms `YYYY-21` through `YYYY-24` use the existing localized
  Spring/Summer/Autumn/Winter terms. Seasonal endpoints work in supported closed
  and explicit-open intervals; single year-season dates accept the whole-date
  qualifiers above. A season cannot carry a day. Raw legacy codes 13–16 and
  additional EDTF sub-year codes remain unsupported. Sort keys use the existing
  season policy rather than inventing calendar months or a hemisphere.
- Seasonal dates accept a numeric/string `season` field from 1–4 when a
  structured date lacks a month, plus month codes 13–16 and 21–24. All three
  representations use the same `season-01` through `season-04` locale terms.
  English defaults to Spring/Summer/Autumn/Winter. Short month form uses a short
  season term with long-form fallback; numeric month forms use the long season
  term rather than an invented calendar month. Actual month data takes precedence
  over the fallback season field. Equivalent encodings collapse identically in
  ranges, including supplied range delimiters and locale date order. Locale
  text remains literal inside the month part's formatting. Invalid fallback
  seasons and unsupported month codes fail explicitly. Raw year-season strings
  use the bounded parser described above.
  A year-only structured date may instead provide a nonempty, non-integer string
  `season`, such as `"Trinity"`. The named label renders verbatim in the selected
  month position in every month form, without locale translation, input-markup
  parsing or entity decoding. Date-part fonts, casing, period stripping and
  affixes still apply. Literal dates and supplied calendar months retain priority.
  Named seasons work in finite and explicit-open ranges and keep year-only sort
  precision, without inventing a calendar or hemisphere-specific position.
  Numeric season indices other than integers 1–4, empty strings and invalid value shapes
  remain errors. No missing year is inferred. This follows the
  [literal-season input convention](https://github.com/zotero/citeproc-js/blob/master/attic/citeproc-doc.rst#dates).
- Year output appends the locale's `ad` term for years 1–999 and `bc` for
  negative years, using their absolute magnitude. English defaults to `AD`/`BC`;
  locale terms control any spacing and are inserted literally inside the date
  part's formatting. Short years retain their two-digit form and era term.
  The full signed integer range is safe, including the minimum integer year.
- Date sort keys use chronological year/month/day values rather than localized
  month names, short years or era text. Negative years sort inversely by magnitude;
  missing month/day parts sort as zero. Equal starts compare range ends, with a
  single date before a range. Direct variable keys use all supplied parts;
  date macros use only their rendered parts, including localized `date-parts`
  selections. Season components are ignored for chronological sorting, so they
  do not impose a hemisphere-specific order. If a macro selects only ignored
  season components and no calendar endpoint supplies a selected part, its key
  is empty and sorts last in either direction. Open-bound tags cannot create a
  key by themselves. Year-based keys retain the seasonal date's year, and
  populated composite macros retain their other sort components.
  The same rules apply to citation and bibliography sorts in either direction,
  and source records are unchanged.
  Literal date text is not parsed; general EDTF handling remains follow-up work.
- Ordinal days use locale suffix rules, month gender, whole-number/last-two-digit/
  last-digit matching, and the legacy CSL suffix scheme. Locale ordinal overrides
  replace the suffix set atomically. `limit-day-ordinals-to-day-1` restricts ordinals
  to day 1, with other days rendered numerically. Inline and external locale XML
  share the same rules; generic/language/dialect precedence applies to options too.
  The four-term CSL 1.0 suffix scheme uses the same grammatical-gender selection
  as modern ordinals: prefer the target noun/month's variant, then the neuter
  variant. An explicitly empty matching variant stops fallback. A missing variant
  must not select another gender's suffix merely because it was declared first.
  The legacy last-digit/teen routing remains unchanged, and long-ordinal fallback
  beyond 10 shares the same behavior.
- `punctuation-in-quote` places adjoining commas/periods inside or outside
  CSL-generated closing quotes. English defaults to inside; explicit locale
  overrides can select outside. Placement works through macros, parent affixes,
  delimiters, and semantic styles/links. Generated nested quotes alternate outer
  and inner locale terms at each depth, including through macros. Closing quote
  chains retain punctuation inside the innermost generated quote. Adjoining
  punctuation is deduplicated and common terminal/colon/semicolon collisions are
  resolved across fragments. In prose fields and within a CSL-generated quote
  context, matched straight,
  curly, and guillemet pairs in a field's visible text are normalized to the
  locale's quote levels. Pairs can cross supported rich-text spans, including
  italic/bold reversals, small caps and scripts. Each source delimiter retains
  its own font state, and spans split during normalization are rejoined without
  changing their nesting. Separately styled combining marks retain their text
  during quote replacement and punctuation edits. Case protection follows the source characters through
  replacements, including multi-character locale quote terms. Parent macros
  contribute quote depth, and punctuation placement applies to the whole rich pair.
  Word-internal apostrophes are not quote delimiters. Unmatched marks,
  measurement marks without an opener and non-prose fields retain their existing
  literal handling. Pairing stays within each source field;
  separate fields and style literal values are independent. Catalog records
  retain their original text.
- Prose `text variable` output converts a straight apostrophe between Unicode
  letters to `’` (`Let's` becomes `Let’s`). It also converts a trailing apostrophe
  after an alphabetic word ending in `s`/`S` at a whitespace, terminal-punctuation
  or end-of-field boundary (`authors'` becomes `authors’`). Single-letter and
  numeric-prefixed endings remain literal. This applies to title/short-title,
  container/collection/original/reviewed/volume titles, abstracts, notes, genres,
  publisher/archive/event descriptions and their place fields, references,
  sources, keywords, media, authorities, jurisdictions and status text.
  Recognition uses the whole visible field after one markup/entity parse, so a
  word can cross font spans or separately styled combining marks. Each
  apostrophe keeps its own semantic font, source span and case protection;
  `nocase` still protects casing, and locale quote terms remain independent.
  Short-form aliases and selected fallback variables follow the same rule.
  Source fields remain unchanged; display disambiguation compares the resulting
  text, including straight/curly equivalents. Sorting uses the separate derived
  comparison keys described above.
  URL/identifier fields, locators, name records, literal date text, style literals
  and citation-item affixes keep their separate existing policies. Leading
  elisions, numeric apostrophes, other unmatched word endings and existing curly
  marks retain their existing handling. Balanced quotation pairs continue to use
  locale quote terms, including pairs whose quoted word ends in `s`. This is not a general
  smart-punctuation or language-aware apostrophe engine. HTML, DocBook and native
  PDF share the resulting inlines.
- Prose fields also normalize balanced straight, curly and guillemet quote pairs
  without a style-generated outer pair. Nesting begins at the locale's outer
  level and alternates through nested input pairs and quoted parent macros.
  `quotes="false"` omits an added outer pair while existing input pairs still
  normalize. Punctuation placement follows the existing locale rules, including
  terminal affixes and punctuation after an internal pair. Quotes can cross font
  spans, and multi-character locale terms retain each source delimiter's style
  and protected-case offsets. Pairs never cross separate source fields or style
  affixes. Short-title aliases, selected fallback prose variables and display
  disambiguation use normalized pairs; source records remain unchanged and
  sorting uses the separate comparison keys described above. Unmatched marks, leading elisions, measurement marks, opaque
  input markup and the separate identifier/name/locator/affix policies retain
  their existing handling. All three publication backends share these inlines.
- A term at the start of a note-style citation cluster receives an initial
  capital, including through macros, groups, quotes and formatting. Later cites
  in the cluster retain their original case unless their own citation-item
  prefix permits a new capital. The conservative prefix heuristic requires at
  least two whitespace-separated tokens and a final `.`, `!`, `?`, `:`, or `;`,
  ignoring trailing whitespace and closing quotation marks. Thus `See ` and
  `cf. ` keep `ibid.` lowercase, while `This was said. ` allows `Ibid.`. Unicode
  whitespace is recognized. This capitalization heuristic uses the visible
  affix text; it does not add punctuation rewriting, an abbreviation dictionary, or general
  natural-language sentence detection. Explicit `text-case` rules
  still take precedence. Variable values and literal style text keep their own
  case. The minimal English vocabulary includes `ibid` (`ibid.`); local term
  overrides continue to apply.
- A citation-item prefix beginning directly with `.`, `,`, or `;` replaces the
  automatic delimiter before that cite. Prefix punctuation stays literal and
  outside any quoted title in the preceding cite; it is not folded into style
  affix punctuation. Existing punctuation in the preceding output is preserved.
  Other leading characters (including whitespace) retain the normal delimiter.
  This applies to linked and unlinked output, preserves first-cite punctuation,
  and leaves internal style group delimiters unchanged.
- Balanced straight quote pairs in citation-item prefixes and suffixes use the locale's
  outer/inner quote terms at successive nesting levels. Existing curly and
  guillemet pairs keep their supplied delimiters and establish the level of
  nested straight pairs. Internal commas
  and periods stay in their supplied positions, independently of the style's
  punctuation-in-quote option. Apostrophes, unmatched marks and measurement marks
  without an opener remain literal. Pairing is confined to each individual
  affix; pairs do not cross from the prefix through the cite into the suffix.
  Unquoted catalog fields and literal style affixes keep their existing treatment.
  Citation-item data stays unchanged. Prefixes and suffixes recognize the same
  bounded input-markup dialect as catalog fields: italic, bold, small caps,
  superscript/subscript, nocase and nodecor spans become semantic inlines.
  Unknown/unbalanced tags remain literal, and entities are decoded only once.
  Quote pairing operates on visible affix text across font boundaries, keeping
  each source delimiter's formatting. Prefix delimiter/capitalization rules use
  that visible text; an empty markup-only prefix supplies no prose. Layout case
  rules honor affix protection masks, and explicit suffix punctuation fonts
  survive movement inside a style-generated closing quote. Literal style affixes
  keep their existing treatment. A suffix's leading comma/period still follows the existing
  punctuation boundary rule for a preceding style-quoted cite, while punctuation
  within the suffix remains in its supplied position. Both affix quote passes
  apply to note and in-text styles.
- Locale terms, singular/plural labels, quotation marks, and inline term overrides.
  US English (`en-US`, also selected by `en`) loads the complete pinned vocabulary
  as the final fallback for all locales. Established project-authored core terms,
  their plural fallbacks and date templates retain priority for compatibility;
  explicit locale XML and in-style definitions still override individual units.
  British English (`en-GB`), French (`fr-FR`, `fr-CA`), German (`de-DE`,
  `de-AT`, `de-CH`), Danish (`da-DK`), Swedish (`sv-SE`), Norwegian Bokmål
  (`nb-NO`), Norwegian Nynorsk (`nn-NO`), Finnish (`fi-FI`), Icelandic (`is-IS`),
  Greek (`el-GR`), Romanian (`ro-RO`), Czech (`cs-CZ`), Polish (`pl-PL`),
  Slovak (`sk-SK`), Turkish (`tr-TR`), Spanish (`es-ES`), Italian (`it-IT`),
  Dutch (`nl-NL`), Portuguese (`pt-PT`, `pt-BR`),
  Chinese (`zh-CN`, `zh-TW`), Khmer (`km-KH`) and Arabic (`ar`) load pinned, bundled locales from the
  [CSL project](https://citationstyles.org/), including their terms, date templates
  and punctuation rules. The unmodified locale data is licensed under CC BY-SA
  3.0; provenance, attribution and the license text are bundled in
  [Resources/Locales](../Sources/AsciiDocBibliography/Resources/Locales/README.md).
  Language-only selections `en`, `fr`, `de`, `da`, `sv`, `nb`, `nn`, `fi`, `is`,
  `el`, `ro`, `cs`, `pl`, `sk`, `tr`, `es`, `it`, `nl`, `pt`, `zh` and `km` resolve
  to their primary dialect for loading and exact
  in-style override matching, following
  [CSL locale fallback](https://docs.citationstyles.org/en/v1.0.2/specification.html#locale-fallback).
  `CSLStyle.locale` retains the requested selection. A supplied XML file may
  match either that language selection or its resolved primary dialect.
  Canonical language-region selections for these supported languages inherit
  missing terms, date templates and options from their primary locale; the
  built-in US English data remains the final fallback. An unbundled region
  such as `fr-BE` uses that primary data. Simple language or language-region
  selections without a bundled locale (for example `gx` or `gx-ZZ`) use in-style
  overrides and fall back to US English for missing units. Their requested locale
  remains intact, including for title-case language decisions. Matching supplied
  XML (`csl-locale` and `csl-locale-file`) can provide the missing locale data.
  Script/private-extension tags still require supplied XML; they are not reduced
  to a simpler tag. Empty and malformed selections remain errors.
  Explicit XML for the chosen dialect replaces its bundled file, retaining
  primary fallback; an explicit non-US primary-locale file replaces that primary.
  The complete English base remains available beneath supplied locale units.
  Style-local generic, language and chosen-dialect overrides apply afterward.
  Locale XML supports terms, date templates and both locale grammar options.
  Swedish uses symmetric right-hand quotation marks and `:a`/`:e` ordinals,
  including the exceptions for 11 and 12. Norwegian Bokmål and Nynorsk retain
  distinct terms and season names; neither is inferred from the generic `no`
  language code. All five Nordic files preserve their pinned date templates.
  In particular, the upstream Icelandic numeric template uses a month name;
  a style can override the month part with `form="numeric"` when needed.
  Khmer date templates retain zero-width spaces between text-date parts and
  slash-separated numeric dates. The unmodified pinned file still has English
  placeholders for some general terms. Khmer dates reach shared semantic inlines;
  native painting requires a font with the appropriate glyph coverage.
  Arabic loads its language-level locale directly; region selections such as
  `ar-EG` inherit from it. Its text dates preserve the Arabic comma and month
  names, while numeric dates use unpadded slash-separated parts. Arabic terms
  and text dates reach shared semantic inlines and HTML/DocBook/LaTeX emission;
  native Arabic painting still requires suitable fonts and bidirectional layout.
  ASCII numeric dates work with the bundled native fonts.
  Spanish text dates preserve `de` separators and Spanish/Italian numeric dates
  use zero-padded slash-separated parts. Dutch numeric dates use unpadded parts
  separated by hyphens; day/month ranges retain the pinned template’s slash
  range delimiter. All three locales retain their own name-list terms and
  quotation marks. Their localized dates work with the bundled native fonts.
  Czech dates retain ordinal dots and spaced numeric separators; Polish dates
  retain padded numeric parts; Slovak text dates retain padded days; Turkish
  month names and dotted/dotless-I casing follow locale and item language. The
  pinned Slovak file still contains English ordinal placeholders. Style-local
  ordinal terms or explicit locale XML can replace them without changing the
  bundled source data.
- The built-in English label vocabulary covers book, chapter, column, figure,
  folio, issue, line, note, opus, paragraph, part, section, sub-verbo and verse,
  alongside page and volume. Numeric metadata labels include chapter-number,
  collection-number, edition, number and version. Long/short forms carry their
  singular/plural spellings; chapter, paragraph and section also have symbol
  forms (`c.`/`cc.`, `¶`/`¶¶`, `§`/`§§`). Symbol requests without a specific symbol
  retain the usual short/long fallback. Contextual ranges/lists and explicit
  plural options select forms through the existing label rules. The `accessed`
  term supports access-date output and normal text casing. Retrieval vocabulary
  includes `retrieved` (short `rtvd.`) and `from` (short `fr.`), following the
  English locale spellings linked below. Styles compose these with URL/access
  fields explicitly; no access date or retrieval phrase is invented for missing
  metadata. Normal form fallback, casing and period stripping apply.
  Inline/external locale definitions, including explicit empty terms, override
  these defaults independently for each form.
  Term names/forms follow the [CSL term vocabulary](https://docs.citationstyles.org/en/stable/specification.html#appendix-ii-terms)
  with conventional [English locale spellings](https://github.com/citation-style-language/locales/blob/master/locales-en-US.xml).
  The bundled US-English data supplies the remaining pinned vocabulary, including
  compiler, curator, chair, host, organizer, performer and script-writer labels,
  noun plurals, verb forms, type terms and reference vocabulary. Unknown terms
  outside the supported data still report an explicit missing-term error.
- Built-in English `no date` has distinct long (`no date`) and short (`n.d.`)
  forms. The interviewer noun form is intentionally empty; its verb form is
  `interview by`, also used by the normal `verb-short` fallback. Locale overrides
  remain form-specific: replacing a long form leaves an inherited short or verb
  form available. A known empty `text` term emits no affixes or formatting and
  retains its existing explicit-term substitution behavior. Unknown terms still
  report a missing-term error.
- English `container-author`, `original-author`, and `reviewed-author` verb
  labels use `by`; recipient verbs use `to`. Their omitted `verb-short` forms
  follow normal verb fallback. Composer verbs distinguish `composed by` and
  `comp. by`. Ordinary author labels remain blank, as do the noun forms of these
  roles; short/symbol noun fallback therefore adds no invented label or affixes.
  Name-label placement, formatting, plurality, substitutes and local term
  overrides continue to use the shared locale/label rules. The same terms are
  available to explicit `text term` calls and all publication backends.
- English `anonymous` has long `anonymous` and short `anon.` forms;
  `no-place` and `no-publisher` have long `no place`/`no publisher` and short
  `n.p.` forms. Styles select these explicitly through term calls, conditions or
  name substitutes. They do not populate missing source fields automatically.
  Normal form fallback, casing, period stripping, local overrides and explicit
  empty terms apply, including sorting through macros and all three backends.
- `capitalize-first` uses the same word-based semantic casing engine as the
  other word forms. It changes only the initial character of a lowercase first
  word, preserving mixed-case words such as `iPad`/`eBay` and uppercase words.
  Leading whitespace, punctuation and quotation marks do not consume the first
  word. Word recognition crosses font/link boundaries; a protected first word
  does not move capitalization to a later word. Locale-sensitive initials,
  Unicode expansion and combining-mark styles use the shared rewriting rules.
  Period stripping runs first; ordinary element affixes retain their own scope,
  while layout affixes participate in the layout's casing.
- Ordinary CSL fields emitted with `text`/`number` recognize nested `<i>`,
  `<b>`, `<sup>`, `<sub>` and `<span class="nocase">` input markup. These become
  semantic inlines, shared by HTML, DocBook and native PDF. No raw HTML is emitted.
  `nocase` spans (including nested formatting) resist case rules on the field,
  macros and enclosing elements. Input superscript/subscript spans are implicitly
  case-protected too. Protection survives quotes, affixes, punctuation edits,
  period stripping and Unicode case expansion; period stripping still applies.
  Recognized markup is excluded from direct and macro sort keys.
  Entity decoding handles `amp`, `lt`, `gt`, `quot`, `apos`, `nbsp` and valid
  decimal/hex Unicode references allowed in XML once, after tag recognition:
  encoded tags stay literal. Unknown entities/tags/attributes and malformed recognized markup stay
  literal. Nesting is bounded to 64 levels; deeper input remains literal.
  Source metadata is unchanged. By default, style literal values and citation prefixes/suffixes
  retain their existing literal handling; name components use the shared semantic
  name renderer described above.
  `<sc>` and `<span style="font-variant:small-caps;">` input spans produce
  small caps and are implicitly case-protected. Input italic, bold and small-caps
  decorations reverse independently against their inherited font state, even
  when the surrounding decoration is applied by a macro or parent element.
  Nested toggles restore the previous state. `<span class="nodecor">` resets
  these three font properties in its own scope, without protecting text case by default.
  Styles support `font-variant="small-caps"`/`"normal"` and individual
  `font-style="normal"`/`font-weight="normal"` resets; other font properties
  continue to inherit. Redundant resets emit no extra HTML/DocBook wrappers.
  Typed `AdocInline.styled` spans carry font changes to all backends and to ASG
  export (the `styled` span variant with its `style` fields is a package extension).
  HTML uses CSS; DocBook uses emphasis roles `italic`, `normal`, `normal-weight`,
  `smallcaps` and `normal-variant`. The package-owned DocBook HTML/FO wrappers
  map those roles to CSS/XSL-FO without changing vendored upstream stylesheets;
  other DocBook consumers need equivalent role handling. LaTeX emits scoped font
  commands. Native PDF supports combined bold italic, font resets and synthesized
  small caps: lowercase source letters paint as uppercase glyphs at 80% size,
  with measurements/links using the same geometry. Logical text keeps its original
  case through PDF ActualText. This synthesis does not select OpenType small-cap
  alternates. Custom PDF font sets need a matching `boldItalic` face when used.
  General HTML/CSS and additional font properties remain unsupported. Native PDF
  also supports script sizing/positioning and linked scripts; nested text scripts
  and proportional/monospace font combinations remain unsupported.
- Historical input conventions can be selected independently through
  `CSLStyle(xml: xml, inputOptions: [...])`; the default is an empty option set.
  `.richStyleLiterals` interprets recognized input markup and balanced quotes in
  `cs:text` values. `.curveUnmatchedApostrophes` curves unmatched prose apostrophes
  after quote pairing, preserving numeric measurements, generated locale quote
  terms and literal tag attributes. `.literalNumberMarkup` renders `cs:number`
  source tags as literal text after one entity decode; generated ordinal terms
  remain literal. `.nodecorProtectsCase` extends input nodecor spans' font resets
  to case protection. `.historicalTextCase` selects historical title/sentence
  rules: uppercase titles remain uppercase, lone Greek symbols and non-initial
  one-letter words retain their casing unless a capitalization boundary applies,
  and sentence text after the first word is lowercased outside protected spans.
  The first sentence word retains its internal case while its initial is capitalized.
  `additionalTitleStopWords: Set<String>` supplies independent, case-insensitive
  additions to English title stop words, including compound phrases. It defaults
  to an empty set; the bundled versioned MIT stop-word data are unchanged.
  These opt-ins do not change ordinary field/import defaults or interpret
  arbitrary HTML; recognized input stays semantic across backends.
- `font-weight="light"` carries a distinct weight through semantic inlines and
  structured bibliography labels, groups and macros. `normal` and `bold` override
  it within their scopes; the surrounding light weight resumes afterward. Slant,
  small capitals, scripts and underline remain independent. HTML emits CSS
  `font-weight:300`; DocBook emits the `light` emphasis role, mapped to weight 300
  by the package-owned HTML/FO wrappers. Other DocBook consumers need equivalent
  role handling. LaTeX emits `\fontseries{l}\selectfont`; actual light rendering
  requires a selected font family with that series. Browser and FO output likewise
  depend on available fonts. Native PDF uses bundled Noto Serif Light and Light
  Italic faces; oblique shears the upright Light face. Custom font sets require
  `light` or `lightItalic` URLs when the corresponding style is used; missing faces
  fail before measurement. Native monospace combinations remain unsupported.
  Optional `AdocInlineStyle.weight` metadata preserves old JSON. Legacy `bold`
  changes take precedence when a span supplies both fields.
- `font-style="oblique"` carries a distinct slant through semantic inlines and
  structured bibliography labels, groups and macros. `normal` restores upright
  text and `italic` selects italic styling within that scope; surrounding oblique
  styling resumes afterward. Input italic spans select/toggle italic styling
  using the existing markup rules. HTML uses `font-style:oblique`; DocBook uses
  the `oblique` emphasis role, mapped by the package-owned HTML/FO wrappers;
  LaTeX emits `\slshape` with the selected fonts' slanted shape.
  Native PDF synthesizes a deterministic 12-degree shear of the upright regular
  or bold face, retaining ordinary glyph advances and vertical metrics. It
  combines with synthesized small caps, scripts and underline in text and labels.
  Link rectangles include horizontal overhang, coalescing shared edges without
  counting that overhang twice. Hyphenated fragments preserve slant and logical
  source text. No additional oblique font file is required. Native monospace
  combinations retain their explicit unsupported boundary. The optional
  `AdocInlineStyle.slant` and native run `oblique` metadata preserve old JSON;
  legacy italic changes take precedence if a span supplies both style fields.
- `text-decoration="underline"` underlines generated text; `"none"` ends an
  inherited underline within its own scope, and surrounding text resumes it.
  Decoration is independent of font changes, small capitals, case protection
  and script/baseline positioning. Element affixes retain their normal scope;
  layout affixes participate in the layout's decoration. Publication projection
  splits underline scopes around resets, rather than relying on a child CSS
  declaration to cancel an ancestor's line. Structured bibliography planning
  retains decoration on separate label/body pieces, including inherited group,
  macro and layout scopes; child resets keep their own boundaries. HTML uses decorated spans; DocBook
  uses the `underline` emphasis role, mapped by the package-owned HTML/FO
  wrappers; LaTeX uses breakable `\uline` from `ulem`, loaded with `normalem` in
  the bundled template. Custom LaTeX templates need the same package. Native
  PDF paints rules from measured run widths, including justified spaces and
  hyphenated fragments; rules follow script baselines and clear equation boxes.
  Rule bounds contribute to row height. Bibliography label columns carry the
  same decoration. Optional semantic `underline` and native run metadata retain
  compatibility with older JSON; source records remain unchanged. These rules
  govern CSL decoration; ordinary hyperlink styling follows the selected backend.
- Unicode superscript compatibility characters in generated citation and
  bibliography text become semantic superscript nodes, including ordinal
  suffixes and style affixes. A pinned Unicode 16.0.0 table supplies only the
  249 `<super>` decomposition mappings; accents, ligatures, subscripts and
  other compatibility forms retain their supplied text. Following combining
  marks stay within the generated superscript. Projection happens after
  formatting, retaining fonts, case protection and source records. Link targets,
  explicit script/code scopes, math and opaque payloads keep their source text.
  Bibliography column labels use the same semantic projection. The compiled table has no
  runtime processor, download or platform compatibility-normalization call. Its pinned
  source, digest, regeneration command and Unicode License v3 are documented in
  [Unicode data provenance](../Sources/AsciiDocBibliography/Resources/Unicode/README.md).
- `vertical-align="baseline"` restores normal text position and size inside
  inherited superscript/subscript scopes. Surrounding scripts resume afterward;
  fonts, links, plain text and source records are retained. HTML, DocBook and
  LaTeX split the surrounding script containers around the reset; native PDF
  uses ordinary-sized, unshifted runs for that region. A new script can start
  inside a baseline region. Unrelated nested scripts retain native PDF's existing
  unsupported boundary. Baseline-only bibliography labels normalize to plain
  text before native label validation.
  `AdocInlineStyle.verticalAlignment` carries baseline/superscript/subscript
  intent through semantic/ASG metadata; older style JSON remains compatible.
  Existing script-only trees retain their structure.
- Italic, bold, superscript/subscript semantic inlines, strip-periods, uppercase,
  lowercase, capitalize-first, capitalize-all, legacy sentence case and English
  title-case text transformations. `capitalize-all` capitalizes each lowercase
  word while preserving mixed-case words and acronyms. Deprecated `sentence`
  follows the [CSL specification](https://docs.citationstyles.org/en/stable/specification.html#sentence-case-conversion):
  uppercase input becomes sentence case; lower/mixed input only capitalizes its
  first word if lowercase, preserving subsequent words. Both forms apply in any
  language. Explicit case transformations use the item’s nonempty `language`
  identifier, falling back to the selected processor locale when absent or empty.
  This includes Turkish dotted/dotless I in upper/lower and word capitalization.
  Unrecognized identifiers use Foundation’s tolerant locale handling.
  Case-protected text is excluded from sentence-case classification.
  Period stripping precedes word casing, including across formatting boundaries.
  Title case capitalizes lowercase words, preserves mixed-case words and acronyms
  in mixed-case titles, and normalizes all-uppercase titles. CSL stop words and
  phrases are lowercased except at title boundaries or after sentence punctuation;
  hyphenated word parts are handled individually. Unicode letters and nonbreaking
  spaces are supported. Words can cross semantic text leaves without losing
  italics or link destinations; superscript/subscript and code spans retain their
  case. Separately styled combining marks retain their formatting, and Unicode
  case expansion preserves the positions of protected spans. Each element's own
  affixes are added after its case conversion, except for layout affixes as
  described above.
  Item `language` metadata selects whether title case applies. Without it, the
  style's `default-locale` determines the English/non-English assumption; a
  processor locale override does not change that assumption. Explicit English
  items can be title-cased under non-English styles, while non-English items
  retain their original title case. These rules apply to citations and
  bibliography entries in all three backends.
- Separate left-margin/right-inline fields, `second-field-align="flush"`, hanging
  indents, line spacing, and entry spacing. Entry identity, citation text, and visible
  label are separate; author-date bibliographies acquire no invented bracket label.

- Bibliography `display="block"` fields retain full-width boundaries and their
  order relative to left-margin/right-inline rows. Repeated-author substitution
  can suppress a heading without suppressing the entry's labeled row; missing
  blocks do not leave empty paragraphs. Standalone margin fields and right-inline
  fields without a visible margin label extend across the entry. Child formatting,
  quotes and layout font/affix scopes are retained. A tracked leading style space
  is removed only when an omitted heading leaves a margin row at the start of an
  entry; authored field whitespace remains intact.
  Display directives do not hide text during citation or sort evaluation, even
  when the same macro supplies all three layouts.
  Group and macro wrappers retain their scope around display fields. Nested
  wrappers support fonts, vertical alignment, prefixes/suffixes and group
  delimiters. Affixes occur once at the first/last visible field, outside that
  wrapper's own font scope; ancestor fonts still apply. Delimiters separate child
  containers once, including when a child produces several display parts.
  Groups with only missing variable calls suppress descriptive literal blocks
  and affixes; a populated literal child group activates its parent under the
  existing group rules. Empty wrappers do not leave orphan parts. Child quote
  metadata remains available for terminal affix punctuation, and wrappers around
  margin/body rows retain label formatting and boundary affixes.
  Conditional display containers select the first matching `if`/`else-if` or
  the `else` branch using the ordinary condition evaluator. Only that branch
  renders, preserving disambiguation, repeated-author and variable-consumption
  state. Branches retain their fonts/affixes and propagate group-presence flags
  without themselves acting as groups. Conditional blocks and margin/body rows
  work through macros and all publication backends; all branches are validated
  at style load time, including branches that an item never selects.
  Display wrappers also support `strip-periods`, reusing the inline engine's
  transformation rules for group, macro and conditional scopes. Stripping
  includes descendant affixes and group delimiters, and reaches margin labels
  as well as body fields. A wrapper's own affixes remain outside its period
  scope; layout affixes are inside it, following the existing
  [affix scope rules](https://docs.citationstyles.org/en/stable/specification.html#affixes).
  Layout prefixes precede the margin label when a heading is absent. Stripped
  empty fields do not leave blank blocks, empty labels or orphan wrapper
  affixes; a remaining standalone label becomes a full-width part.
  Rich input formatting and stored source values are preserved.
  Group, macro and conditional display wrappers and bibliography layouts also
  support `text-case="uppercase"` and `text-case="lowercase"`, using the same
  locale-aware conversion as inline output. Body fields and margin labels retain
  protected-case offsets through nesting, period stripping, Unicode expansion,
  affixes, label joins and removal of a leading style space. Standalone labels
  retain that protection when promoted to full-width body parts.
  Wrapper affixes remain outside their own case scope; layout affixes are inside
  it. Existing fonts and input `nocase`/superscript/subscript protection survive,
  and the source catalog is unchanged.
  Word-based `title`, `capitalize-first`, `capitalize-all` and `sentence`
  casing also applies to display wrappers and bibliography layouts. The existing
  word-case engine evaluates the entire selected scope once: first/last words,
  stop words, mixed-case detection and item-language rules do not restart at each
  block or margin/body boundary. Layout boundaries serve as whitespace during
  casing; adjacent inline fields remain contiguous. This temporary text scope
  does not add separators or formatting wrappers to publication output.
  Region ownership, inline styling and case protection survive scalar edits,
  including combining marks split across inline regions. Wrapper affixes stay
  outside their own word scope and layout affixes participate in it. Empty
  branches and suppressed headings do not supply words. Sentence case retains
  the inline engine's deprecated CSL rule.
  Text-macro quotation scopes can span several display regions. The inline
  interpreter's group, conditional and layout quote extensions work with display
  regions too. One opening quote precedes the first visible region and one
  closing quote follows the last, including margin labels and standalone labels.
  Nested scopes use the locale's outer/inner quote terms and preserve closing
  quote chains for punctuation placement. Input quote pairs see the enclosing
  quote depth. Wrapper affixes remain outside their own quote scope; layout
  affixes remain inside it, with the same font and case order as inline output.
  Empty or suppressed containers do not emit quote pairs, and quote depth is
  restored across branches, later entries and citation helpers. Independent
  label quote metadata survives joins, promotion to body text and layout suffix
  punctuation. It also composes with period stripping and shared word casing.
  `display="indent"` produces a separate inset block, including in layouts
  with no full-width heading. Ordered semantic parts expose `indented`; the
  built-in HTML, LaTeX and native PDF renderers use a two-em inset independent
  of label gutters and hanging indentation. Native line breaking uses the
  reduced width and retains the inset across page breaks. DocBook emits
  `bibliomixed role="csl-indent"`; package-owned XSLTng HTML and FO customizations
  preserve the inset without changing bundled upstream stylesheets.
  Empty annotations disappear, while conditional/macro, font, affix, quote and
  word-case scopes retain their normal behavior. The indent follows the
  [CSL display model](https://docs.citationstyles.org/en/stable/specification.html#display);
  the specification leaves its standard amount to the renderer.
  Semantic parts distinguish `display: .flow`, `.block`, `.indent` and `.row`.
  Ordinary text surrounding display regions retains `.flow` instead of acquiring
  an explicit block directive. HTML places it in an entry-body layout container
  without the `csl-block` class, and DocBook omits the explicit block role.
  The conformance serializer emits its plain inline content. Native PDF and
  LaTeX retain the existing full-width paragraph geometry and anchors.
  The existing `fullWidth` and `indented` initializers/accessors remain available,
  derived from the display kind. Missing explicit fields do not reclassify
  visible implicit text.
  `second-field-align="flush"` also works with block/indented display layouts
  when the first layout field is inline. That field becomes the alignment label,
  rendered once with its normal formatting, name-substitution and variable-
  consumption state. The first inline or full-width body region joins its row;
  later independent blocks and indented annotations retain their own geometry.
  Missing/repeated-author labels keep the body in the shared gutter, while an
  entirely unlabeled group does not reserve an empty HTML column gap. A missing
  body leaves a standalone label before any indented annotation.
  Existing layout font, affix, quote and word-case scopes include the aligned
  label and remaining regions. Ambiguous combinations with a displayed first
  layout field or additional explicit left-margin fields are rejected at style
  load, including unselected branches.
  `second-field-align="margin"` uses the same inline-first-field plan but puts
  the label outside the text column. The body and continuation lines retain the
  normal left edge; hanging indentation does not move them. Indented annotations
  retain their independent inset. Plain layouts use the same structured plan
  so layout affixes, quotes and casing also apply to the margin label.
  `AdocBibliographyPresentation.alignment` carries the optional `flush`/`margin`
  setting to publication renderers, with a default of `nil` for existing callers.
  HTML positions the label outside its entry-body container; LaTeX uses a
  zero-width label box. DocBook emits `csl-margin` rows with separate label/body
  phrases, and package-owned XSLTng/FO customizations preserve their geometry.
  The FO label is positioned within the entry's reference area, retaining its
  first-line baseline while the body paginates normally. This follows the
  [CSL margin alignment rule](https://docs.citationstyles.org/en/stable/specification.html#whitespace).
  Actual nested display geometry remains explicitly unsupported.
  Macro display-field expansion is bounded, in addition to the existing XML and
  evaluation limits. Compilation and evaluation use explicit task stacks for
  nested wrappers; wrapper evaluation is charged to the same execution budget.
  Ordered semantic parts are available through `CSLFormattedEntry.parts` and
  `AdocBibliographyPresentation.parts`; the entry's flat body remains a readable
  fallback, and its citation helper still uses the citation layout.

This is incremental CSL support, **not a conformant general CSL processor**.
Unsupported style elements/attributes are rejected when loading the style, including
unused branches. Narrative citations, general literal-input typography
normalization, complete punctuation-collision behavior, general EDTF/raw date
interpretation, additional input markup, and advanced name/date/number behavior
remain outside this subset. Input markup outside the recognized CSL subset stays literal.
Malformed style rules fail rather than falling back to an arbitrary style.
The style/locale XML reader rejects DTDs and custom entity declarations and bounds
tree depth and size; macro cycles
and excessive evaluation fail explicitly.

Fully empty, unnumbered bibliography entries are omitted from publication.
`CSLResult.bibliography` retains every selected formatted record for inspection
and inline `bibitem` lookup; its `CSLFormattedEntry.isOmitted` flag identifies
omissions, and `CSLResult.visibleBibliography` supplies the publication rows.
The document processor and conformance serializer use that same view. A nonempty
label still constitutes an entry, and literal whitespace is not trimmed into
an omission. Repeated-author grouping retains its selected-record adjacency rules.

Citations to omitted entries retain their formatted text and fonts but lose the
bibliography link, avoiding an absent target. Other citation links remain intact.
A bibliography with selected records but no visible rows is valid, including in
native PDF; a bibliography with no selected records retains its selection error.
Styles that render `citation-number` in a reachable citation/bibliography layout
or macro retain their existing numbered slots. Sort-only keys and unused macros
do not opt into numbered handling. Omission does not renumber the underlying
selection or change its citation/disambiguation membership.

A fully empty entry in a numbered style retains its slot and receives
`CSLFormattedEntry.diagnostic = .noPrintedForm(citationNumber: n)`. Its raw label,
body and parts remain available unchanged in `CSLResult.bibliography`.
The publication view supplies a plain diagnostic body,
`n. [CSL STYLE ERROR: reference with no printed form.]`, using the assigned number
after bibliography sorting. This explicit fallback uses decimal numbering rather
than inventing a missing style branch's typography. The diagnostic remains
inspectable on the publication entry too. `bibitem` and all built-in backends use
the same fallback; citation text and links keep their existing behavior, with a
real target at the diagnostic row. Visible label-only entries remain printable
forms, and unnumbered omissions do not acquire numbered diagnostics.

Completely empty citation clusters receive an aligned optional
`CSLCitationDiagnostic.noPrintedForm` in `CSLResult.citationDiagnostics`.
`CSLResult.citations` retains the raw formatted arrays; `visibleCitations` supplies
`[CSL STYLE ERROR: reference with no printed form.]` for an empty cluster. The
document processor, incremental session change text and conformance serializer
use that same publication view. Session snapshots retain raw citations, and
`CSLCitationChange.inlines` is ready for publication. A session with no citations
has no diagnostics or placeholder citation.

This fallback is applied after formatting, keeping ambiguity probes, sorting,
year-suffix assignment and note history unchanged. Nonempty output retains its
fonts and links, and literal whitespace is preserved. The diagnostic has no
invented bibliography link. This is a whole-cluster diagnostic: an otherwise
printed cluster does not gain a separate warning for an item that contributes
no text. Individual bibliography-entry citation helpers remain raw output.

The default LaTeX document template uses T1 font encoding for accented Latin
text. Custom-text internal references use `\hyperref` and retain their semantic
fonts; references without custom text keep numeric `\ref` behavior. CSL bibliography
entries have individual hyperlink anchors whose label names match the citation
targets exactly, including structured and margin-aligned entries. Authored
bibliography block titles and IDs are also preserved before the LaTeX entry list,
including nonempty plain, aligned and structured layouts. Titles retain inline
formatting and escaping; block destinations remain separate from entry destinations.
Titles and IDs are optional and independent, with no automatic heading added.

HTML uses semantic links and a bibliography layout with labels and hanging indents.
DocBook uses `link`, `bibliolist`, and `bibliomixed`; structured block entries use
`bibliography`/`bibliodiv` groups with ordered `bibliomixed` parts, preserving the formatted text,
emphasis, labels, and XML anchors. Entry anchors live inside `bibliomixed`,
so a receiving DocBook stylesheet does not invent an additional label from an
entry ID; final page typography belongs to its receiving
stylesheet. Native PDF uses the same content and measured bibliography geometry,
including per-list line/entry spacing, combined emphasis, font resets, synthesized
small caps and superscript/subscript text. Proportional/monospace combinations and
nested text scripts remain unsupported. Native flush and margin labels support
single-line font styling, synthesized small caps, code text and script/baseline
changes, with widths measured from the actual styled runs. Label HTTP(S)/mailto
links paint and receive annotations in the measured gutter, including styled and
script fragments. Presentation clients supply semantic link nodes; ordinary CSL
URL fields retain their existing text behavior. Empty URI-link text uses the URI.
Local explicit block references are resolved before gutter measurement; an empty
`xref` uses its target label. Explicit reference text keeps its styles. Missing
targets, cross-document references, nested links, display math, notes, opaque
content and control characters produce explicit errors. Presentation labels may
contain semantic inline equations; these use the native equation typesetter for
width, first-row height, painting, link boxes and layout JSON equation records.
Ordinary CSL strings are not reparsed as equations. Equation labels remain
atomic and must fit their available gutter.

## Library API

```swift
import AsciiDocBibliography

let catalog = try CSLCatalog(sources: [
    CSLSource(name: "library.json", data: jsonData)
])
let style = try CSLStyle(xml: styleXML)
let processor = BibliographyProcessor(catalog: catalog, contexts: [
    CSLBibliographyContext(style: style)
])
let processed = try processor.process(parsedDocument)
// Pass processed to DocumentRenderer or NativePDFRenderer.
```

`CSLStyle.format(items:citations:includeUncited:includeBibliography:linkCitations:destination:)`
also exposes direct formatting without a document. `includeBibliography: false`
skips bibliography rendering and returns no entries or bibliography links;
`linkCitations: false` disables the optional links independently. A citation-only
style always returns an empty bibliography. Direct formatting returns note text
for note styles; the document processor owns note placement. Processing remains
in the existing `AsciiDocBibliography` target.

`BibliographyProcessor.prepare(_:sourceURL:)`
loads document-configured files. Processing is repeatable: an already processed
document has no citation/bibliography macros to resolve again.

## Verification and provenance

`Tests/AsciiDocBibliographyTests/Resources` contains project-authored data, styles,
and document specimens. Numeric AD/RD and author-date expectations in `expected.json`
were independently checked against citeproc-js 2.5.0. The runtime uses the Swift
interpreter and pinned locale data with its bundled attribution and license;
applications supply local CSL styles. The implementation
follows the [CSL specification](https://docs.citationstyles.org/en/stable/specification.html)
and [CSL-JSON schema](https://github.com/citation-style-language/schema).
The project-authored input parser follows the documented
[CSL-JSON HTML-like formatting dialect](https://github.com/Juris-M/citeproc-js-docs/blob/master/csl-json/markup.rst#html-like-formatting-tags)
for the supported subset; it bundles no parser code or documentation from that source.

The title-case stop-word data is bundled as a Swift constant in
[CSLTitleCaseStopWords.swift](../Sources/AsciiDocBibliography/CSLTitleCaseStopWords.swift),
converted without entry changes from the schema's
[stop-words.json](https://github.com/citation-style-language/schema/blob/e3ce254a72c4470a5ed3b9d23b428017d25674e9/schemas/styles/stop-words.json)
at revision `e3ce254a72c4470a5ed3b9d23b428017d25674e9`. Source SHA-256:
`e00a7ab53a61368740003b5a7169d1887c2ed12a6800574bf4f6b789e5bde1e5`.
It is © 2007–2018 Citation Style Language and contributors, distributed under
[the upstream MIT license](https://github.com/citation-style-language/schema/blob/e3ce254a72c4470a5ed3b9d23b428017d25674e9/LICENSE.txt),
whose full notice is retained in the source file. This data requires no runtime
file lookup, network access or external processor.

A [pinned upstream conformance harness](../scripts/csl-conformance/README.md) now
records every one of the upstream suite's 845 machine fixtures. Run
`python3 scripts/csl-conformance/run.py` to fetch the pinned test-only checkout,
verify its SHA-256 inventory, and compare the current results with the observed
baseline. Reports distinguish passes, output mismatches, explicit processor
rejections, fixture protocols not yet adapted, and unexpected errors. A matching
baseline is a regression check, not a claim of full CSL compliance. The current
baseline is 845 passes, 0 mismatches, 0 unsupported, 0 unadapted, and 0 unexpected
errors. Accepting both style classes and citation-only styles exposes formatting
cases previously blocked at loading. Contextual name labels add another 21 exact
matches; localized date templates add 28 more and compact ranges add four.
Ordinal-day handling adds one further match, quote punctuation adds 20, and
nested/boundary handling resolves four punctuation-collision fixtures. Matched
input quote handling resolves three further fixtures, and structured particle
handling adds 13 more matches. Initialization and inherited name options add 65, and et-al formatting adds 19. Ordered-batch subsequent-citation thresholds add nine; citation position conditions add four. Note-distance support adds one. Transaction replay adds ten matches and exposes
one main-text-versus-note history mismatch; 31 newly adapted cases reach explicit
CSL feature limits. Independent main-text/note histories and leading note-term
capitalization then fix the mixed-history case and an existing term mismatch,
and add two formerly blocked matches, reaching 332. All 328 prior passes remain
unchanged. Six additional cases now expose prefix capitalization, citation-update
marker, first-note back-reference and cross-note ibid differences; they stay
recorded as mismatches. Cross-note ibid eligibility then fixes one further case,
reaching 333 passes and 99 mismatches, with all prior passes and other compared
output fingerprints unchanged. Prefix-aware term capitalization resolves two
more cases, reaching 335 passes and 97 mismatches. All 333 prior passes remain
unchanged. Citation-prefix delimiter replacement resolves one more fixture,
reaching 336 passes and 96 mismatches, with all prior passes unchanged. The
full-stop-prefix fixture then matches with localized straight-prefix quotes;
the comma-after-quote fixture also matches, reaching 338 passes and 94 mismatches.
All 336 previous passes remain unchanged. The complete-cite-in-prefix fixture
still differs because rich HTML input is escaped, though its straight quotes now
use the locale's typography. Refined transaction notifications then resolve
the ibid-on-insert fixture, reaching 339 passes and 93 mismatches. Position-only
moves use the complete order without resending content, while reachable first-note
dependencies still notify affected citations. All previous passes and other
compared output fingerprints remain unchanged.
Number formatting then adds four formerly blocked passes (ordinal, long-ordinal,
Roman and uppercase Roman output) and resolves two existing mismatches (numeric
conditions with letter affixes and styled number ranges), reaching 345 passes,
91 mismatches and 401 unsupported cases. All 339 prior passes and other compared
output fingerprints are unchanged. English title case then makes 29 more cases
runnable: 17 pass and 12 expose remaining differences, reaching 362 passes,
103 mismatches and 372 unsupported cases. All 345 previous passes and other
compared output fingerprints are unchanged. The new mismatches include rich
input/`nocase` markup, literal quote/apostrophe normalization, number-label
plurality, and upstream case conventions for short all-caps identifiers, numeric
suffixes, Greek symbols and stop words. They remain recorded rather than relaxed
in the comparator. Rich input markup and case protection then resolve seven
existing mismatches, reaching 369 passes and 96 mismatches, with unsupported and
unadapted counts unchanged. All 362 previous passes remain unchanged. Five other
mismatches now include parsed rich formatting but still expose decoration
reversal, small caps or nested rich-quote behavior; their new outputs remain
tracked. Decoration reversal, small caps and font resets then resolve four
existing mismatches and add three formerly blocked passes, reaching 376 passes,
93 mismatches and 368 unsupported cases. All 369 previous passes remain unchanged.
One additional newly runnable fixture exposes a missing page-number value, and
one existing case now has correct font reversal but still lacks a computed page
field; both stay recorded as mismatches. Capitalize-all and sentence conversion
were still unsupported at that point. Whole-field quote matching across rich
spans then resolves
the nested inner-quote reversal fixture, reaching 377 passes and 92 mismatches.
All 376 previous passes and every other compared output fingerprint remain
unchanged. Local tests cover delimiter font state, rich-span boundaries,
case protection, multi-character locale terms, punctuation and macro nesting,
with linked output in all three backends. Unquoted-field typography remains
outside this change. Computed first-page values and contextual numeric labels
then resolve eight existing mismatches, reaching 385 passes and 84 mismatches.
All 377 prior passes remain unchanged. Two other mismatch outputs now have
corrected plurality but still expose page-range punctuation and embedded locator
label handling; both remain tracked. Totals remain supplied metadata, and source
records are not mutated.
Page-range expansion, abbreviation and locator delimiter normalization then
add 13 formerly blocked passes and resolve two existing mismatches, reaching
400 passes, 83 mismatches and 354 unsupported cases. All 385 prior passes and
other compared outputs remain unchanged. One newly runnable fixture exposes
localized ampersand replacement rather than a range error and remains recorded
as a mismatch. Tests cover every range mode, literal/escaped hyphens, affixes,
large identifiers, locale delimiters, rich endpoint styles, source preservation,
sorting and citation/bibliography output in HTML, DocBook and native PDF.
Localized numeric-list symbols then resolve the newly exposed ampersand
fixture, reaching 401 passes and 82 mismatches. All 400 prior passes and every
other compared output remain unchanged. Local coverage includes numeric forms,
Roman pages, written conjunctions, literal prose, rich symbol styling/case
protection, escaped hyphens, opaque range/symbol terms, name conjunctions,
standard term-form fallback and all three output backends. An existing unknown-term
fixture now reaches formatting rather than style validation and still fails
explicitly for its missing interviewer term.
Page-range formatting can then compose with ordinal, long-ordinal and Roman
number forms, removing the earlier style-loading restriction. The pinned suite
has no cases for this combination: all 845 observations remain unchanged at
401 passes and 82 mismatches. Local tests cover every range mode, page/other
locators, affixed and literal input, leading zeros and large values, locale
terms/gender, retained digit styles and case protection, sorting, source
immutability and citations/bibliographies in all three backends.
Localized AD/BC year output and chronological direct/macro date keys then
resolve eight existing mismatches, reaching 409 passes and 74 mismatches.
All 401 prior passes and every other compared output remain unchanged. The gains
cover era labels, negative years, macro precision/conditions and range-end
sorting. Local tests also cover the signed integer limits, short years, literal
locale terms and date-part formatting, partial dates, descending sorts, source
immutability and citation/bibliography output in all three backends.
Direction-independent missing-key placement then resolves five existing
mismatches, reaching 414 passes and 69 mismatches. All 409 prior passes and every
other compared output remain unchanged. The gains cover missing dates in
citations/bibliographies and an absent status field. Local tests cover direct
and macro keys for dates, names, numeric and text fields, both directions,
secondary keys, stable ties, empty rich/structured values, populated composite
keys, zero, explicit fallbacks, substitution, affixes and shared backend output.
Structured season support then adds three formerly blocked season-range passes
and resolves two existing season-output mismatches, reaching 419 passes,
67 mismatches and 351 unsupported cases. All 414 prior passes and every other
compared output remain unchanged. Local coverage includes all three season
representations, four month forms, locale term overrides/fallback, equivalent
range encodings, sorting in both directions, precedence, literal formatting,
invalid inputs, source preservation and all three output backends.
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
mismatch outputs now use typographic name apostrophes but still expose default
particle-inference, rich-span or title-text typography differences; they remain
tracked. Particle input rescue is opt-in and does not change the pinned fixture
inputs to enable parsing. Local tests cover flag forms, explicit-field priority,
quoted families, apostrophe/hyphen boundaries, part-affix scope, literal names,
source/sort-key preservation, direct/macro sorting and all three backends.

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
comparator are unchanged; year collapsing is added below, while year-suffix modes are added incrementally below.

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

Year-suffix disambiguation adds seven exact matches, reaching 492 passes,
78 mismatches, 267 unsupported and 8 unadapted cases, with no unexpected errors.
All 485 prior passes and every previously compared output are unchanged.
The new matches cover citation-update cleanup, mixed creator fallbacks,
subsequent-name abbreviation, explicit suffixes and bibliography order, and
first-year-only automatic placement. Six newly runnable mismatches expose
three generated/supplied citation-label cases and three author-macro sorting
cases; the latter produce the appropriate independent suffix groups but retain
an ordering difference from the reference processor. Three no-date fixtures
advance from style rejection to the missing built-in `accessed` locale term.
These gaps remain visible in the baseline rather than changing fixture data
or the comparator. Local Swift Testing cases cover assignment order, independent
groups, uncited entries, repeated IDs, shorter first/subsequent name forms,
missing/literal/range dates, explicit placement and macro reachability, numeric
suffix sorting beyond `z`, source immutability, transaction edits, twelve nested
macros and HTML/DocBook/native PDF output. Name expansion, alternate-position
ambiguity and citation-label generation remain separate follow-up work.

Initialized macro name sort keys resolve the three
`disambiguate_YearSuffixTwoPairs*Bibliography` ordering mismatches, reaching
495 passes, 75 mismatches, 267 unsupported and 8 unadapted cases, with no
unexpected errors. All 492 previous passes and every other compared output are
unchanged. The full-given-name citation variant still receives no unnecessary
suffixes; the two initialized variants retain independent suffix groups in the
correct bibliography order. Local tests cover empty/spaced/unspaced initial
terminators, full-name direct keys, `initialize="false"`, short form, inherited
citation/bibliography scopes, existing initials, hyphen handling, substitutes,
rich given-name input, source immutability, secondary-key ties, missing keys in
both directions and output order in HTML, DocBook and native PDF. No fixture
or comparator changes are involved.

Expanded built-in English locator/number labels and `accessed` unblock fourteen
fixtures: six now match exactly and eight reach output comparison. The baseline
is 501 passes, 83 mismatches, 253 unsupported and 8 unadapted, with no unexpected
errors. All 495 previous passes and every previously compared output are
unchanged. New matches cover layout delimiters, IEEE bibliography styling,
ibid with different locator types, chapter ranges, folio selection and
opus/sub-verbo handling. Newly exposed mismatches track duplicate whitespace,
no-date group/suffix handling, mixed contributor layout, page-range handling
and numeric-form interpretation. The missing `interviewer` verb term remains
outside this locator/number vocabulary increment. Local Swift Testing cases
cover singular identifiers versus ranges/lists, irregular plurals, numeric
metadata labels, symbol selection and fallback, explicit plurality, locale
and empty-term overrides, missing values, unknown-term errors, and access-date/
section-symbol output through HTML, DocBook and native PDF. No fixture or
comparator changes are involved.

Style-space boundary handling resolves all three `bugreports_DuplicateSpaces*`
fixtures, reaching 504 passes, 80 mismatches, 253 unsupported and 8 unadapted,
with no unexpected errors. All 501 previous passes are unchanged. Eight further
mismatches lose excess style spacing while retaining their separate page-range,
apostrophe, no-date/suffix, literal-group and short-container-title gaps; their
updated output fingerprints remain tracked. The other compared outputs are
unchanged. Local tests exercise affix/delimiter and nested-affix collisions,
punctuation separators, deliberate repeated spaces, field/literal whitespace,
nonbreaking spaces and line breaks, macro formatting, protected casing,
citation-item affixes, links and all three publication backends. Space provenance
and boundary edits remain outside recursive renderer dispatch. No fixture or
comparator changes are involved.

Empty computed year-suffix calls now activate enclosing groups without
inventing visible suffixes or affixes. `date_YearSuffixImplicitWithNoDateOneOnly`
now matches exactly, reaching 505 passes, 79 mismatches, 253 unsupported and
8 unadapted cases, with no unexpected errors. All 504 previous passes and
all other compared outputs are unchanged except for two related no-date
fixtures: both now retain `n.d.`, but still need ambiguity handling that does
not let different access dates distinguish otherwise identical no-date cites.
Their remaining mismatch fingerprints are tracked explicitly. Local tests
cover enabled/disabled suffix assignment, invisible nested containers, ordinary
missing-variable suppression, computed-value conditions and forged input,
empty macro sort keys, name-substitute fallbacks, sorted suffix assignment,
citation-edit recomputation, source immutability, case protection and all three
publication backends. No fixture or comparator changes are involved.

Omitting access-date output only during ambiguity probes resolves
`date_YearSuffixImplicitWithNoDate` and `date_YearSuffixWithNoDate`, reaching
507 passes, 77 mismatches, 253 unsupported and 8 unadapted cases, with no
unexpected errors. All 505 prior passes and every other compared output are
unchanged. Together with the preceding group-activation fix, all three no-date/
access-date fixtures now match exactly. Local tests cover dated and undated
cites, direct/macro access-date sorting, other rendered date variables and
month/day differences, source-presence conditions and distinguishing text,
implicit suffix placement, literal access dates, disabled assignment, uncited
records, citation-edit recomputation, source immutability and all three
publication backends. Source data, conditions, sort keys and final date output
remain available throughout normal processing. No fixture or comparator changes
are involved.

Citation-item suffixes now share the balanced-quote localizer already used by
prefixes. This resolves `affix_MovingPunctuation`, `affix_SpaceWithQuotes` and
`label_EditorTranslator2`, reaching 510 passes, 74 mismatches, 253 unsupported
and 8 unadapted cases, with no unexpected errors. All 507 previous passes and
every other compared output are unchanged. The leading suffix punctuation
continues to respect a preceding style-quoted cite, while punctuation inside
the suffix remains literal. Local tests cover nested straight and supplied
curly/guillemet pairs, custom locale terms, both style classes, separate affix
scopes, unmatched quotes, measurement marks and apostrophes, quote-boundary
punctuation, source immutability, links, formatting, literal markup and output
through HTML, DocBook and native PDF. Style affixes retain their existing
handling; broader prose-field typography is added below.
No fixture or comparator changes are involved.

Preserving lowercase given-name particle text resolves
`name_CeltsAndToffsCrowdedInitials` and `name_CeltsAndToffsSpacedInitials`;
capitalized-compound handling also resolves `name_LowercaseSurnameSuffix`.
The baseline reaches 513 passes, 71 mismatches, 253 unsupported and 8 unadapted
cases, with no unexpected errors. All 510 previous passes and every other
compared output are unchanged. Local tests cover spaced/unspaced/empty initial
terminators, lowercase words and punctuation, multiple particles, compound
names, Unicode case, existing initials, `initialize="false"`, hyphen options,
name-part formatting, role substitution, distinguishing particles in macro
sort keys, source immutability and all three publication backends. Particle
fields are not inferred by this formatting step; optional name parsing retains
its separate behavior. No fixture or comparator changes are involved.

Correct English no-date forms and the interviewer verb term resolve
`date_NoDate` and the formerly rejected `locale_UnknownTerm`, reaching
515 passes, 70 mismatches, 252 unsupported and 8 unadapted cases, with no
unexpected errors. All 513 previous passes and every other compared output are
unchanged. Empty `text` terms now emit no affixes; direct term substitutes keep
their explicit-choice behavior, while invisible macro substitutes can still
fall through. Local tests cover long/short/symbol/verb fallback paths,
form-specific and empty overrides, casing and period stripping, interviewer
role labels and their empty noun form, unknown-term errors, both substitution
paths, source immutability and HTML/DocBook/native PDF output. The built-in
vocabulary remains a subset of the full locale data. No fixture or comparator
changes are involved.

Name comparison keys now omit Unicode punctuation and compare recognized
markup's decoded text. `sort_NameVariable` matches exactly, reaching 516 passes,
69 mismatches, 252 unsupported and 8 unadapted, with no unexpected errors.
All 515 previous passes and every other compared output are unchanged except
`sort_LeadingApostropheOnNameParticle`: leading-apostrophe names now move into
the correct alphabetical region, while one `d’`/`de’` particle-ordering difference
remains tracked. Local tests cover direct and macro keys in both directions,
editorial brackets, apostrophes and other interior punctuation, whitespace,
secondary-key and stable ties, particle joining/demotion, given names and
suffixes, initialization, recognized rich markup, corporate articles,
single-pass entity decoding, source/display preservation and all three
publication backends. Existing apostrophe-display assertions now distinguish
source preservation from normalized comparison keys. No fixture or comparator
changes are involved.

Structured particle sorting now keeps a comparison word boundary between a
non-demoted particle and its family name, and between combined secondary
particles. Display still joins apostrophe/hyphen particles tightly. Authored
regressions cover both key types, all demotion modes, ascending/descending
order, combined secondary particles, short form, opt-in raw-name parsing,
explicit empty-field priority, source preservation and all three backends.
The pinned corpus baseline is unchanged at 516 passes, 69 mismatches,
252 unsupported and 8 unadapted cases, with no unexpected errors or changed
output fingerprints. In particular, the remaining leading-apostrophe fixture
embeds particles in raw family strings without opting into parsing; this
increment preserves that input policy rather than enabling inference globally.
No fixture, comparator or baseline changes are involved.

Locator edge-whitespace normalization resolves `locator_WithLeadingSpace`,
reaching 517 passes, 68 mismatches, 252 unsupported and 8 unadapted cases, with
no unexpected errors. All 516 previous passes and every other compared output
are unchanged. Normalization uses a derived citation-item view before history
classification and rendering; caller-owned metadata remains intact. Local
regressions cover numeric, Roman and literal locators, nonbreaking edge spaces,
internal spacing, absent/empty/type/label conditions, ibid transitions in both
style classes, numeric-collapse eligibility, session edits, other catalog
fields and citation-affix whitespace, and HTML/DocBook/native PDF output.
No fixture or comparator changes are involved.

Language-aware case conversion resolves `textcase_LocaleUnicode`, reaching
518 passes, 67 mismatches, 252 unsupported and 8 unadapted cases, with no
unexpected errors. All 517 previous passes and every other compared output
remain unchanged. Local Swift Testing regressions cover item language versus
selected locale, missing/empty/invalid identifiers, all five applicable case
forms, nested case protection after expansion, styled combining marks,
scientific/code spans, catalog immutability and HTML/DocBook/native PDF output.
The English title-case eligibility policy is unchanged. No fixture or comparator
changes are involved.

Multi-letter given-name initialization resolves `name_LongAbbreviation`, reaching
519 passes, 66 mismatches, 252 unsupported and 8 unadapted cases, with no
unexpected errors. All 518 previous passes and every other compared output
remain unchanged. Local Swift Testing regressions cover capital runs versus
all-capital words, Unicode initials, existing period-marked abbreviations,
terminators, compounds and hyphen options, `initialize="false"`, initialized
macro sort keys, source preservation, name-part styling and role substitutes,
and HTML/DocBook/native PDF output. No fixture or comparator changes are involved.

Given-only personal names resolve `name_OnlyGivenname`, reaching 520 passes,
66 mismatches, 251 unsupported and 8 unadapted cases, with no unexpected errors.
All 519 previous passes and every other compared output remain unchanged.
Local Swift Testing regressions cover missing/empty families, preservation of
full names under initialization and inversion options, short form, literal-name
priority, styled name parts and role substitutes, direct/macro mixed-name sorting,
source preservation, invalid names and HTML/DocBook/native PDF output.
No fixture or comparator changes are involved.

Approximate-date conditions resolve `condition_EmptyIsUncertainDateFalse` and
`date_Uncertain`, reaching 522 passes, 66 mismatches, 249 unsupported and
8 unadapted cases, with no unexpected errors. All 520 previous passes and
every other compared output remain unchanged. Local Swift Testing regressions
cover supported circa flags, missing/empty/false dates, literal date prose,
multiple date variables, combined conditions and else-if branches, whitespace
in condition lists, invalid variables in unused branches, unchanged date output
and source metadata, English circa forms and locale overrides, and
HTML/DocBook/native PDF output. No fixture or comparator changes are involved.

Progressive conditional disambiguation resolves
`disambiguate_DisambiguateTrueReflectedInBibliography`,
`disambiguate_IncrementalExtraText` and `position_NearNoteWithPlugin`, reaching
525 passes, 67 mismatches, 245 unsupported and 8 unadapted cases, with no
unexpected errors. All 522 previous passes and every other previously compared
output remain unchanged. `disambiguate_BasedOnSubsequentFormWithBackref2` advances
from style rejection to a comparison mismatch: first-position citations are
already distinct, while its later shortened position branch needs additional
text. At that stage, probing ambiguity arising only in alternate position branches
remained outside the increment; the interpreted style exposed that mismatch
in the baseline.

Local Swift Testing regressions cover minimal per-item expansion, progressive
and nested conditions, repeated/deep macro calls, bibliography/helper reflection,
remaining year-suffix groups, included uncited records, repeated IDs, independent
transactions and session edits, occurrence affixes/locators and unconsumed
history, match semantics, stable sort macros, new collisions with previously
distinct cites, source preservation, invalid flags in unused branches and
HTML/DocBook/native PDF output. An earlier style-loading test now verifies that
a unique cite remains unexpanded. No fixture or comparator changes are involved.

First/subsequent-form probing resolves
`disambiguate_BasedOnSubsequentFormWithBackref2`, reaching 526 passes,
66 mismatches, 245 unsupported and 8 unadapted cases, with no unexpected errors.
All 525 previous passes and every other compared output remain unchanged.
The shortened note reference now gains its distinguishing title when two works
share a first note; distinct first-note numbers avoid unnecessary expansion.
Local Swift Testing regressions cover shortened forms, real note references,
session note moves, mixed main-text/note streams, overlapping suffix groups,
once-per-round conditional advancement, exhausted versus unambiguous forms,
excluded ibid probes, included uncited entries, unconsumed history, source
preservation and HTML/DocBook/native PDF output. No fixture or comparator
changes are involved.

Default citation-label generation and supplied-label suffixes resolve
`disambiguate_CitationLabelDefault`, `disambiguate_CitationLabelInData` and
`disambiguate_Trigraph`, reaching 529 passes, 63 mismatches, 245 unsupported and
8 unadapted cases, with no unexpected errors. All 526 previous passes and every
other compared output remain unchanged. Local Swift Testing regressions cover
the one/two/three/four-plus-name patterns, explicit/numeric/empty/rich labels,
author/editor/translator and title fallbacks, raw and structured particles,
corporate articles, mononyms and Unicode, missing/short/negative/range years,
independent repeated-label suffixes and explicit year-suffix calls, direct/macro
sort order beyond `z`, computed variable conditions, included uncited entries,
source preservation and HTML/DocBook/native PDF output. No fixture or comparator
changes are involved.

Additional-name disambiguation resolves ten newly interpreted fixtures:
`disambiguate_AddNamesFailure`, `disambiguate_AddNamesSuccess`,
`disambiguate_AndreaEg1a`, `disambiguate_DisambiguateWithThree2`,
`disambiguate_ThreeNoAuthorNoTitleEntries`, `disambiguate_YearSuffixAtTwoLevels`,
`name_AfterInvertedName`, `number_SpacesMakeIsNumericFalse`,
`punctuation_SuppressPrefixPeriodForDelimiterSemicolon` and
`quotes_PunctuationNasty`. The baseline reaches 539 passes, 67 mismatches,
231 unsupported and 8 unadapted cases, with no unexpected errors. All 529 previous
passes and every other previously compared output remain unchanged.

Four additional styles now reach comparison: `affix_WithCommas` exposes a
citation-affix comma/semicolon collision; `magic_SubsequentAuthorSubstituteNotFooled`
expects the historical short translator term `tran.` rather than the current
built-in `trans.`; the two `testers_*AutoGeneratedZoteroPluginTest` fixtures need
rich markup in family-only corporate names. These remain explicit mismatches.
Four further styles advance to missing `presented at` locale terms, and
`flipflop_Apostrophes` reaches invalid input with an empty item type. None are
silently dropped or adjusted by the comparator.

Local Swift Testing regressions cover minimal and deeper additions, unsuccessful
trial rollback and retained successful subsets, ordering before conditional text
and suffixes, last-name ellipses, independent roles and fallback names, extra
bibliography detail, unchanged sorts, disabled/invalid flags, subsequent forms,
included uncited entries, unconsumed history, session edits, deep macros,
source preservation and HTML/DocBook/native PDF output. Ambiguity bookkeeping
caches shared group memberships instead of allocating an item-to-item peer
table. The unsupported-option regression continues to check invalid collapse values. No fixture or comparator changes are involved.

Shared rich formatting for corporate literal and family-only names resolves
`testers_FirstAutoGeneratedZoteroPluginTest` and
`testers_SecondAutoGeneratedZoteroPluginTest`, reaching 541 passes, 65 mismatches,
231 unsupported and 8 unadapted cases, with no unexpected errors. All 539 previous
passes and every other compared output remain unchanged. The two fixtures store
corporate names in family fields with empty given names and legacy institution
metadata; using the shared formatter handles their scripts without requiring
that metadata to be reclassified or rewritten.

Local Swift Testing regressions cover literal/family-only representations,
plain versus name-part formatting, nested font reversal, scripts/small caps and
case protection, single entity decoding and unknown/encoded markup, apostrophes,
role substitutes, et-al output, repeated-author markers, unchanged direct/macro
sorts, literal priority, source preservation and HTML/DocBook/native PDF output.
No fixture or comparator changes are involved.

English presentation/document terms and legacy quoted-locator compatibility
resolve `bugreports_LabelsOutOfPlace`,
`bugreports_MovePunctuationInsideQuotesForLocator`,
`bugreports_ThesisUniversityAppearsTwice` and
`fullstyles_ChicagoNoteWithBibliographyWithPublisher`, reaching 545 passes,
65 mismatches, 227 unsupported and 8 unadapted cases, with no unexpected errors.
All 541 previous passes and every other compared output remain unchanged.
The complete styles now render edited books, theses and publisher data, while
quoted headword locators use the canonical sub-verbo term and locale-aware
terminal punctuation.

Local Swift Testing regressions cover term forms/fallback, group suppression
with missing event data, locale overrides and explicitly empty terms, casing and
period stripping, type conditions, source preservation, legacy/canonical locator
conditions and ibid history, balanced versus unmatched/measurement quotes, and
HTML/DocBook/native PDF output. No fixture or comparator changes are involved.

Semantic personal-name initialization resolves `name_InTextMarkupInitialize`
and `name_InTextMarkupNormalizeInitials`, reaching 547 passes, 63 mismatches,
227 unsupported and 8 unadapted cases, with no unexpected errors. All 545 previous
passes and every other compared output remain unchanged. The duplicate plain-name
rendering branch is removed; one formatter now handles personal and corporate
names with or without name-part rules. Plain sort-key initialization and rich
initialization share the same token/spacing plan.

Local Swift Testing regressions cover styled full names and existing initials,
punctuation and gap fonts, compounds and lowercase particles, initialize=false,
multi-letter initials across font boundaries, separately styled combining marks,
case-protection remapping, name-part fonts/affixes, empty/period/nonbreaking-space
separators, literal generated terminators and one-time entity decoding, rich
family/particle/suffix fields, unchanged sorting and source metadata, and
HTML/DocBook/native PDF output. Existing initialization/sorting regressions also
pass. No fixture or comparator changes are involved.

Default/by-cite given-name disambiguation adds 41 corpus passes, reaching
588 passes, 69 mismatches, 180 unsupported and 8 unadapted cases, with no
unexpected errors. All 547 previous passes and their compared outputs remain
unchanged. The 48 changed observations comprise those passes, six newly exposed
mismatches and one style reaching an existing missing short-form `anonymous`
term error. The new mismatches concern historical citation-update markers
(`bugreports_OldMhraDisambiguationFailure`, `disambiguate_DisambiguationHang`),
raw page-range hyphens (`simplespace_case1`), family-field versus literal corporate
repeat-author identity (`sort_ChicagoYearSuffix1/2`), and a role label lost during
repeat-author substitution (`sort_SeparateAuthorsAndOthers`). These remain
recorded limitations; fixtures, adapter and comparator are unchanged.

Swift Testing regressions cover initials/full-name escalation, failed trials,
multiple coauthors and retained last names, interaction with additional-name,
conditional and year-suffix methods, bibliography detail, selection/session edits,
rich fonts, unchanged sorting/source records, deep macros, unknown
rules and HTML/DocBook/native PDF output. The full suite passes 1,101 tests.

Global given-name disambiguation (`all-names`, `all-names-with-initials`,
`primary-name`, and `primary-name-with-initials`) adds 12 corpus passes, reaching
600 passes, 70 mismatches, 167 unsupported and 8 unadapted cases, with no
unexpected errors. All 588 previous passes and every previously compared output
remain unchanged. The one newly exposed mismatch, `bugreports_ByBy`, concerns a
missing contributor “by” label in bibliography output; it is recorded separately
from name expansion. No fixtures, adapter or comparator are changed.

Swift Testing regressions cover already-distinct years, expansion of every
ambiguous person versus only the first, initials-only failures and partial splits,
repeated identities in eligible positions, a single cite containing distinct
people with the same surname, hidden and newly revealed coauthors, substitutions
and corporate first names, selection/session edits and included uncited records,
deep macros, first/subsequent et-al sequences in both directions, repeated roles
with different initialization settings, disabled flags, source immutability and
rich name output in HTML, DocBook and native PDF. The full suite passes 1,115 tests.

English author-related and recipient verb terms resolve `bugreports_ByBy`,
reaching 601 passes, 69 mismatches, 167 unsupported and 8 unadapted cases, with
no unexpected errors. All 600 previous passes and every other compared output
remain unchanged. The fix adds locale data and uses the existing form fallback;
there are no formatter, fixture, adapter or comparator changes. The missing
reviewed-author “by” label noted above is now resolved.

Swift Testing regressions cover explicit text and inherited name labels, empty
noun forms, original/container/reviewed authors, recipient and composer verbs,
local overrides including explicit empty forms, plurality, substitutes, label
fonts and affixes, source immutability and review output through HTML, DocBook
and native PDF. The full suite passes 1,121 tests.

Empty structured-date handling resolves `date_LiteralFailGracefullyIfNoValue`,
reaching 602 passes, 69 mismatches, 166 unsupported and 8 unadapted cases, with
no unexpected errors. All 601 previous passes and every other compared output
remain unchanged. `date_String` still reports unsupported raw date input.
No fixture, adapter or comparator changes are involved.

Swift Testing regressions cover empty outer arrays and objects, empty raw/literal
representations, auxiliary circa metadata, date-variable presence across all six
standard date fields, literal precedence, descriptive-group/affix suppression,
substitute fallback, direct and macro sorting in both directions, malformed field
and endpoint types, source preservation and HTML/DocBook/native PDF output. The
full suite passes 1,127 tests.

Semantic citation-item affix markup resolves `affix_PrefixWithDecorations`,
`affix_WordProcessorAffixNoSpace`, `flipflop_CompleteCiteInPrefix`,
`flipflop_LeadingMarkupWithApostrophe`, and `flipflop_LongComplexPrefix`, reaching
607 passes, 64 mismatches, 166 unsupported and 8 unadapted cases, with no
unexpected errors. All 602 previous passes and every other compared output
remain unchanged. No fixture, adapter or comparator changes are involved.

Swift Testing regressions cover prefix/suffix fonts, small caps and super/subscript,
quote pairs across font boundaries and separate affix scopes, explicit punctuation
fonts inside/outside quoted citations, duplicate boundary punctuation, nocase
masks and nodecor/toggle fonts under layout casing, bounded/malformed/unknown
markup, one-time entity decoding, visible prefix delimiter and note-capitalization
rules, empty markup-only prefixes, citation links, source preservation and
HTML/DocBook/native PDF output. The full suite passes 1,134 tests.

Canonical family-only/literal repeat-name identity resolves
`sort_ChicagoYearSuffix1` and `sort_ChicagoYearSuffix2`, reaching 609 passes,
62 mismatches, 166 unsupported and 8 unadapted cases, with no unexpected errors.
All 607 previous passes and every other compared output remain unchanged.
The change affects matching only; source names, sorting and citation text retain
their existing behavior. No fixture, adapter or comparator changes are involved.

Swift Testing regressions cover alternating institution encodings across all
four rules, empty/default fields, individual and partial-list replacements,
personal-name parts and field-fallback isolation, rich names and marker affixes,
empty markers, fallback roles, session reordering, source preservation and
HTML/DocBook/native PDF output. The full suite passes 1,140 tests.

English missing-metadata terms allow `bugreports_ChicagoAuthorDateLooping` to
reach output comparison instead of failing for a missing `anonymous` term.
The baseline is 609 passes, 63 mismatches, 165 unsupported and 8 unadapted cases,
with no unexpected errors. All 609 previous passes and every other compared
output remain unchanged. The new comparison mismatch is citation order: the
fixture expects `(Anon.; Anon.; Manstein 1982)`, while this style has no citation
sort and its input places Manstein first. A development-only check with
citeproc-js 2.5.0 also returns `(Manstein 1982; Anon.; Anon.)`. Citation input
order is retained; no fixture, adapter or comparator changes are involved.

Swift Testing regressions cover long/short forms and ordinary fallback, style-
selected anonymous/place/publisher substitutes, populated metadata precedence,
absence of automatic source values, descriptive-group suppression, locale
and explicit empty overrides, casing/period stripping, macro sorting, unchanged
source records and HTML/DocBook/native PDF output. The full suite passes
1,145 tests.

Word-based `capitalize-first` preserves mixed/uppercase first words and finds
lowercase first words after leading punctuation or whitespace, including across
semantic font/link boundaries. It now shares tokenization, protection, Unicode
rewriting and locale-sensitive initials with the other word-casing forms; the
old first-text-character branch is removed. The pinned corpus baseline is
unchanged at 609 passes, 63 mismatches, 165 unsupported and 8 unadapted cases,
with no unexpected errors or changed compared outputs. No fixture, adapter,
comparator or baseline changes are needed.

Swift Testing regressions cover mixed/uppercase words, punctuation/quotes and
leading whitespace, numeric first words, compounds, first words split across
fonts/links, protected first words, Unicode expansion and separately styled
combining marks, Turkish/French casing, period stripping, element/layout affix
scope, source preservation and HTML/DocBook/native PDF output. The full suite
passes 1,151 tests.

Citation grouping resolves `sort_CiteGroupDelimiter`, reaching 610 passes,
63 mismatches, 164 unsupported and 8 unadapted cases, with no unexpected errors.
All 609 previous passes and every other compared output remain unchanged.
Groups use first rendered names/substitutes after sorting and disambiguation,
retain full citation text, and keep source occurrence history independent from
presentation order. No fixture, adapter or comparator changes are involved.
Year/year-suffix collapsing is added incrementally below.

Swift Testing regressions cover stable group positions and member order,
sorting before grouping, explicit empty/whitespace delimiters, first-name-only
comparison, name/field substitutes, disambiguated and et-al display, links,
locators and rich occurrence affixes, note styles, numeric ranges, session edits,
deep macros, original first/subsequent positions and subsequent history, source
preservation and HTML/DocBook/native PDF output. The full suite passes
1,163 tests.

Year collapsing adds 36 corpus passes, reaching 646 passes, 66 mismatches,
125 unsupported and 8 unadapted cases, with no unexpected errors. All 610 previous
passes and every other previously compared output remain unchanged. The 46
changed observations comprise 36 passes, three new comparison mismatches, six
styles reaching a missing `retrieved` term, and one reaching an invalid empty
input type. No fixture, adapter or comparator changes are involved.

The newly exposed mismatches are `collapse_ChicagoAfterCollapse` (delimiter choice
in an uncollapsed cluster), `magic_CitationLabelInBibliography` (automatic suffixes
on bibliography years in a citation-label style), and `textcase_RepeatedTitleBug`
(raw page hyphens when no page-range format is requested). These remain recorded
limitations; the other compared output is unchanged. Note-style year groups use
adjacency and their note delimiter, preserving order; in-text groups retain the
stable sorting/grouping behavior introduced above. Year-suffix collapsing is
added below, followed by suffix ranges.

Swift Testing regressions cover targeted first-name suppression, own affixes and
surrounding descriptive groups, unrelated matching title text and later names,
name/field/date fallback consumption, empty dates, explicit/default delimiters,
locator boundaries, rich affixes, links, given-name disambiguation, generated year
suffixes and first-visible-year placement, first/subsequent history and session
edits, adjacent note groups, deep macros, source/bibliography preservation and
HTML/DocBook/native PDF output. Re-rendering uses isolated formatter copies while
charging the existing shared execution budget. The full suite passes 1,176 tests.

Year-suffix collapsing adds 14 corpus passes, reaching 660 passes, 66 mismatches,
111 unsupported and 8 unadapted cases, with no unexpected errors. All 646 previous
passes and every other compared result remain unchanged. The new passes cover
implicit and explicit suffix placement, custom/default suffix delimiters,
lopsided date precision, mixed dates, grouped sorting and trailing delimiters.
No fixture, adapter or comparator changes are involved.

Swift Testing regressions cover implicit and explicit suffix styling, delimiter
precedence and significant empty/whitespace values, locator boundaries, rich
affixes and links, date-only styles, disabled disambiguation and unavailable
suffixes, missing/literal/ranged dates, hidden date substitutes, suffixes past
`z`, session edits, deep macros, unrelated matching title text and all three
publication backends. Source and displayed years are compared as structured
metadata; suppression never replaces matching strings in rendered prose. The
full suite passes 1,190 tests. Suffix ranges are added below.

Year-suffix ranges add three corpus passes, reaching 663 passes, 67 mismatches,
107 unsupported and 8 unadapted cases, with no unexpected errors. All 660 previous
passes and every other previously compared result remain unchanged. Explicit and
implicit suffix ranges, gaps and layout delimiter fallbacks now match the pinned
fixtures. The fourth newly runnable case,
`name_CiteGroupDelimiterWithYearSuffixCollapse2`, expects nonadjacent in-text
author runs to remain separate. The formatter retains its existing stable cite
grouping after sorting/disambiguation, producing one Aalto range before Bartleby;
this remains a recorded comparison mismatch. No fixture, adapter or comparator
changes are involved.

Swift Testing regressions cover minimum run length, gaps, descending and repeated
suffixes, multiple ranges, date-only styles, assignment past `z`, explicit and
implicit formatting, extra fields/affixes, mixed fonts and multi-letter case,
locators, rich occurrence affixes, separate endpoint links, bibliography helper
citations, year/author boundaries, delimiters, disabled disambiguation, adjacent
note runs, source preservation, session edits/history, deep macros and all three
publication backends. Range eligibility uses isolated semantic re-renders,
charged to the existing execution budget. The full suite passes 1,202 tests.

Retrieval vocabulary makes six previously blocked styles runnable, reaching
667 passes, 69 mismatches, 101 unsupported and 8 unadapted cases, with no
unexpected errors. All 663 previous passes and every previously compared output
remain unchanged. The four new passes are `bugreports_NoTitle`,
`date_AccessedCrash`, `disambiguate_ByCiteIncremental1` and
`group_ComplexNesting`. No fixture, adapter or comparator changes are involved.

The two new comparison mismatches expose separate remaining gaps.
`label_NameLabelThroughSubstitute` embeds reviewed-title, genre and reviewed-author
metadata inside a `note` string and expects the processor's note-field extension
to extract those fields; the formatter currently retains the supplied note as a
literal field. `sort_SubstituteTitle` differs only in the
straight versus typographic apostrophe in an ordinary title. Neither is a
retrieval-term or locale-fallback discrepancy.

Swift Testing regressions cover retrieval phrases with and without access
dates, missing URLs, abbreviated/symbol/verb fallback, form-specific locale
overrides and explicit empty terms, casing/period stripping, source preservation,
citations, bibliography entries and all three publication backends. The full
suite passes 1,205 tests.

Word-internal apostrophe typography resolves four existing corpus mismatches,
reaching 671 passes, 65 mismatches, 101 unsupported and 8 unadapted cases, with
no unexpected errors. All 667 previous passes remain unchanged. The new passes
are `display_SecondFieldAlignClone`, `flipflop_LeadingSingleQuote`,
`sort_SubstituteTitle` and `textcase_NoSpaceBeforeApostrophe`.
Three existing mismatches also acquire correct apostrophes while retaining their
other differences: raw page-range hyphens in
`display_SecondFieldAlignMigratePunctuation`, unquoted balanced pairs in
`flipflop_SingleBeforeColon`, and title casing in
`textcase_SkipNameParticlesInTitleCase`. Every other compared output is unchanged;
no fixture, adapter or comparator changes are involved.

Swift Testing regressions cover contractions/possessives, Unicode words and
separately styled combining marks, apostrophes across font spans, protected case,
single-pass entities, short-title aliases and fallback variables, independent
locale quotes, identifier/URL/locator/corporate-name/affix boundaries, style
literals, source preservation, display-based disambiguation, citations,
bibliography entries and all three publication backends. Four existing
quote/font/capitalization assertions now expect curly word-internal apostrophes
while retaining their original source input and other punctuation checks.
The full suite passes 1,212 tests. Leading elisions, numeric apostrophes and
trailing possessives remain outside this bounded rule.

Balanced prose quotes resolve `flipflop_SingleBeforeColon` and
`textcase_InQuotes`, reaching 673 passes, 63 mismatches, 101 unsupported and
8 unadapted cases, with no unexpected errors. All 671 previous passes remain
unchanged. The existing `sort_Quotes` mismatch also gains correct quote glyphs
while retaining its separate ordering difference; every other compared result
is unchanged. No fixture, adapter or comparator changes are involved.

Swift Testing regressions cover nesting with and without generated outer quotes,
quoted macros, locale punctuation, multi-character locale terms, per-delimiter
fonts, protected case, unmatched marks, measurement marks, separate fields,
style/occurrence affixes, identifier boundaries, short-title aliases,
display-based disambiguation, source preservation, citations, bibliography
entries, deep macros and all three publication backends. Five existing assertions
now expect normalized prose pairs while retaining their original source input
and other font/punctuation checks. The full suite passes 1,218 tests. Quote sort
normalization is added below; unmatched-mark rescue remains separate work.

Prose comparison keys resolve `sort_Quotes`, reaching 674 passes, 62 mismatches,
101 unsupported and 8 unadapted cases, with no unexpected errors. All 673 previous
passes and every other compared result remain unchanged. No fixture, adapter
or comparator changes are involved.

Swift Testing regressions cover direct/macro citation and bibliography ordering,
ascending/descending sorts, raw punctuation and generated quotes, secondary keys
and stable ties, punctuation-only/rich-empty keys, quoted literal fallbacks,
short-title aliases, mixed prose/date/number macro components, identifier and
negative-number controls, source preservation, deep macros and all three
publication backends. Formatting is evaluated separately from comparison;
structured sort metadata retains its component boundaries. The full suite passes
1,226 tests.

Bibliography block layout makes three fixtures runnable and all three pass:
`display_AuthorAsHeading`, `bugreports_NoCaseEscape` and
`bugreports_SmallCapsEscape`. The baseline reaches 677 passes, 62 mismatches,
98 unsupported and 8 unadapted cases, with no unexpected errors. All 674 previous
passes and every other compared result remain unchanged. The conformance adapter
now serializes the new ordered parts as block and label/body elements; upstream
fixtures and comparison/normalization rules are unchanged.

HTML uses a shared grid for margin-label widths and full-width blocks, with
anchors on visible layout boxes. DocBook preserves the same ordered entry parts
as grouped bibliographic blocks; margin labels retain their existing semantic
label markup. LaTeX retains paragraph boundaries. Native PDF uses separate flow
paragraphs inside one anchored entry: headings use the full column width, labeled
rows share a bibliography gutter, and entry spacing and pagination retain their
existing rules. Native row labels retain the existing plain-text limitation.
Legacy items mixed with structured parts retain their content in the templates.

Swift Testing regressions cover repeated/changed author headings, empty blocks,
standalone margins, quotes/fonts/layout affixes, transparent deep macros,
explicit unsupported nesting, bounded macro expansion, source preservation,
style versus authored spaces, bibliography-only display behavior in shared citation
and sort macros, entry anchors, mixed legacy entries, shared native
gutters, long-entry pagination and HTML/DocBook/LaTeX/native PDF output. The full
suite passes 1,238 tests. Scoped bibliography wrappers are added below.

Scoped group and macro wrappers retain the observed baseline of 677 passes,
62 mismatches, 98 unsupported and 8 unadapted cases, with no unexpected errors.
Every corpus status and compared output is unchanged; this increment covers
layout combinations absent from the pinned fixtures. No adapter, fixture,
baseline or comparison-rule changes are involved.

Swift Testing regressions cover transparent/styled nested groups, macro font and
affix scopes, empty-group suppression, populated literal child groups, nested
delimiter boundaries, suffixes after missing fields and quotes, repeated-author
headings, row-only wrappers, label fonts, source preservation and all publication
backends. A 32-macro chain exercises the dedicated small recursive walker;
container decoration is evaluated after child traversal to avoid accumulating
large inline-formatting frames. Existing display-field and evaluation budgets
remain in force. The full suite passes 1,248 tests. Nested display geometry and
wrapper case/quote transformations remain separate work.

Conditional bibliography display containers retain the same 677 passes,
62 mismatches, 98 unsupported and 8 unadapted cases, with no unexpected errors.
Every corpus status and compared output is unchanged. No adapter, fixture,
baseline or comparison-rule changes are involved.

Nine additional Swift Testing regressions cover first-match and fallback
selection, all/any/none conditions, absent branches, branch font/affix scopes,
group-presence propagation, margin/body rows through macros, unselected
repeated-author state, progressive disambiguation, validation of unreachable
branches and all publication backends. Compilation and evaluation now use
explicit task stacks: a 32-macro conditional chain renders without exhausting
the thread stack, while excessive expansion in an unselected branch still
fails at style load. The full suite passes 1,257 tests. Actual nested display
geometry and wrapper case/quote/period transformations remain separate work.

Scoped period removal for bibliography displays retains the same 677 passes,
62 mismatches, 98 unsupported and 8 unadapted cases, with no unexpected errors.
Every corpus status and compared output is unchanged. No adapter, fixture,
baseline or comparison-rule changes are involved.

Nine additional Swift Testing regressions cover macro/group/conditional period
scopes, own versus descendant affixes, delimiters, margin labels and body fields,
layout affixes and fonts, a missing heading before a labeled row, period-only
fields, standalone labels, rich input and unchanged source values. HTML,
DocBook, LaTeX and native PDF consume the same transformed semantic parts.
The full suite passes 1,266 tests. Wrapper case/quote transformations, nested
display geometry and indented display blocks remain separate work.

Uppercase/lowercase display scopes retain the same 677 passes, 62 mismatches,
98 unsupported and 8 unadapted cases, with no unexpected errors. Every corpus
status and compared output is unchanged. No adapter, fixture, baseline or
comparison-rule changes are involved.

Nine additional Swift Testing regressions cover group/macro/conditional and
layout case scopes, own versus descendant affixes, fonts, protected body and
margin text, joined labels, standalone labels, leading style-space removal,
period stripping and Unicode expansion. Turkish item-language rules exercise
both uppercase and lowercase conversion. All publication backends receive the
same semantic parts, and source fields remain unchanged. The full suite passes
1,275 tests. Word-based casing remains rejected on display wrappers and layouts;
it requires a shared first/last-word scope across display regions.

Shared word-based display scopes retain the same 677 passes, 62 mismatches,
98 unsupported and 8 unadapted cases, with no unexpected errors. Every corpus
status and compared output is unchanged. No adapter, fixture, baseline or
comparison-rule changes are involved.

Nine additional Swift Testing regressions exercise first/last words and stop
words across blocks, whole-scope sentence-case detection, a single first-word
decision spanning a margin label and body, layout versus wrapper affixes,
protected text through stripping and Unicode expansion, and adjacent inline
regions forming one word. A combining mark split across styled regions retains
its original ownership without emitting temporary wrappers. Non-English title
case, empty conditional branches, a 32-macro chain, source preservation and all
publication backends are covered. The prior unsupported-case regression now
checks all four word-based forms on macros and layouts. The full suite passes
1,284 tests. Wrapper/layout quotes, nested display geometry and indented display
blocks remain separate work.

Quotation scopes spanning bibliography displays retain the same 677 passes,
62 mismatches, 98 unsupported and 8 unadapted cases, with no unexpected errors.
Every corpus status and compared output is unchanged. No adapter, fixture,
baseline or comparison-rule changes are involved.

Eleven additional Swift Testing regressions cover macro and nested container
quotes, raw quote pairs at the enclosing depth, margin/body rows and standalone
labels, promoted label punctuation, layout affixes and fonts, later-entry and
citation depth restoration, suppressed/unselected containers, locale quote terms
and punctuation policy, word-case/period-strip composition, a 32-scope macro
chain, all publication backends and source preservation. Body and label quote
boundaries use compact immutable shared state, retaining value semantics without
enlarging recursive rendering frames. The full suite passes 1,295 tests,
including the existing deep name/macro regressions. Nested display geometry,
indented blocks and second-field alignment combined with blocks remain separate
work.

Indented bibliography displays leave 677 cases passing, with 63 mismatches,
97 unsupported and 8 unadapted cases, and no unexpected errors. Every prior
status and compared output is unchanged. The newly enabled
`display_DisplayBlock` fixture renders its indented annotations correctly but
remains a strict mismatch: implicit text before an annotation receives an extra
`csl-block` wrapper. This remaining implicit-flow serialization gap is recorded
in the baseline; the comparator and upstream fixtures are unchanged. The adapter
now serializes semantic indented parts as `csl-indent`.

Eight additional Swift Testing regressions cover indent-only layouts, source
order among headings/rows/annotations, missing fields, conditional macros and
formatting scopes, shared word decisions, invalid nested geometry, publication
templates and anchors, independence from native gutters/hanging indentation,
and native pagination without text loss. The full suite passes 1,303 tests.
Manual Saxon/XSLTng and xsltproc/FO checks verify the package customizations;
a CLI-generated LaTeX document compiles with pdfLaTeX, and PDF text coordinates
confirm distinct paragraphs, a two-em annotation inset and a normal following
paragraph. Nested display geometry and second-field alignment combined with
blocks remain separate work.

Preserving implicit flow fixes `display_DisplayBlock`, bringing the corpus to
678 passes, 62 mismatches, 97 unsupported and 8 unadapted cases, with no unexpected
errors. Every previously passing case and compared output is unchanged. The
single mismatch-to-pass transition is recorded in the baseline. The adapter now
serializes the formatter's flow provenance; comparison rules and upstream
fixtures are unchanged.

Seven additional Swift Testing regressions cover implicit groups before
annotations, interleaved explicit/implicit regions, missing explicit fields,
conditional macro provenance, quote/word-case scopes, entry anchors, source
preservation, all publication backends and unchanged native geometry. The
semantic display kind distinguishes flow, block, indent and row while retaining
the existing geometry initializers and accessors. The full suite passes
1,310 tests. This resolves the implicit-flow serialization gap described above;
nested display geometry and second-field alignment combined with blocks remain
separate work.

Flush alignment with an inline first field and subsequent display regions
retains the same 678 passes, 62 mismatches, 97 unsupported and 8 unadapted cases,
with no unexpected errors. Every corpus status and compared output is unchanged;
this increment covers combinations absent from the pinned fixtures. No adapter,
fixture, baseline or comparison-rule changes are involved.

Nine additional Swift Testing regressions cover a displayed first body, inline
body flow before later independent blocks, missing labels sharing the native
gutter, repeated-author omission, label substitution consumption, layout scopes,
validation of conflicting display labels on unselected branches, standalone
labels before annotations, all publication backends and annotation geometry.
An entirely unlabeled group suppresses the empty HTML column gap. The full suite
passes 1,319 tests. Displayed first layout fields, additional explicit margin
labels combined with automatic alignment, margin alignment and actual nested
display geometry remain separate work.

Margin alignment retains the same 678 passes, 62 mismatches, 97 unsupported and
8 unadapted cases, with no unexpected errors. Every corpus status and compared
output is unchanged. No adapter, fixture, baseline or comparison-rule changes
are involved.

Seven additional Swift Testing regressions cover plain/display layouts, semantic
alignment metadata and compatible defaults, labels outside the native text
column, normal body edges across page breaks, hanging-indent precedence,
independent annotation insets, missing labels, publication templates and anchors,
source preservation and layout decoration of the first field. Plain margin
layouts share the structured-row formatter rather than the older label path.
The full suite passes 1,326 tests.

Manual Saxon/XSLTng, xsltproc/FO and pdfLaTeX checks exercise the package-owned
conversion paths. PDF text coordinates confirm that FO labels share the body's
first baseline outside its normal left edge, and that LaTeX restores the normal
body margin while retaining the annotation inset. A three-page FO sample retains
its final word and prints its margin label once without layout overflow warnings.
Displayed first layout fields, additional explicit margin labels combined with
automatic alignment, and actual nested display geometry remain separate work.

Zero-name et-al truncation enables `etal_UseZeroFirst`, bringing the corpus to
679 passes, 62 mismatches, 96 unsupported and 8 unadapted cases, with no unexpected
errors. Every previously passing case and compared output is unchanged. The
single unsupported-to-pass transition is recorded in the baseline; no adapter,
fixture or comparison-rule changes are involved.

Nine additional Swift Testing regressions cover active versus inactive
thresholds, independent later uses of the same names, suppression of labels/terms/
affixes, retaining only the last name, subsequent-cite overrides, substitution
rollback, retained-name count form, disambiguation without resurrecting hidden
names, invalid numeric options, source preservation and all publication
backends. The full suite passes 1,335 tests. Zero use-first values are accepted
for ordinary/subsequent et-al options; minimum thresholds and sort-key
`names-use-first` retain their existing positive bounds.

Citation-suffix delimiter precedence fixes `affix_WithCommas`, bringing the
corpus to 680 passes, 61 mismatches, 96 unsupported and 8 unadapted cases, with
no unexpected errors. Every previously passing case and compared output is
unchanged. The single mismatch-to-pass transition is recorded in the baseline;
no adapter, fixture or comparison-rule changes are involved.

Nine additional Swift Testing regressions cover terminal period/comma/semicolon
suffixes, untouched suffix endings and delimiter spacing, rich text and protected
case, style quotes under both punctuation policies, citation links, explicit
prefix/suffix punctuation, ordinary body punctuation, sorted/hidden occurrences,
numeric range collapse, source preservation and all publication backends.
The full suite passes 1,344 tests. Boundary provenance travels with the rendered
occurrence, so delimiter selection uses actual visible citation order rather
than source-array positions.

Legacy personal-name suffix parsing fixes `magic_NameSuffixNoComma` and
`magic_NameSuffixWithComma`, bringing the corpus to 682 passes, 59 mismatches,
96 unsupported and 8 unadapted cases, with no unexpected errors. Every
previously passing case and compared output is unchanged. The two
mismatch-to-pass transitions are recorded in the baseline; no adapter, fixture
or comparison-rule changes are involved.

Eight additional Swift Testing regressions cover plain and comma-separated
suffixes, initialization, short and inverted forms, family-name affixes,
explicit-field precedence, parsing opt-outs, ambiguous input, composition with
opt-in particle inference, sorting, repeated-author identity, source preservation
and all publication backends. The full suite passes 1,352 tests. Suffix rescue
uses a derived name view; it does not rewrite catalog records or broaden
automatic particle inference.

Bundled British English enables four further corpus passes:
`disambiguate_AllNamesWithInitialsBibliography`,
`disambiguate_DisambiguateTrueAndYearSuffixOne`, `disambiguate_SetsOfNames`
and `name_CiteGroupDelimiterWithYearCollapse`. The corpus now has 686 passes,
60 mismatches, 91 unsupported and 8 unadapted cases, with no unexpected errors.
Every previously passing case and compared output is unchanged. The newly
evaluated `disambiguate_InitializeWithButNoDisambiguation` exposes a year-suffix
ordering mismatch (`1965b, 1965a` rather than `1965a, 1965b`);
`quotes_QuotesUnderQuotesFalse` remains unsupported because its whitespace-bearing
`et-al-use-first="3 "` is rejected by the current numeric validation. These five
status/output transitions are recorded in the baseline;
no adapter, fixture or comparison-rule changes are involved.

Seven additional Swift Testing regressions cover locale selection, text/numeric
dates, nested quotes, punctuation placement, generic/language/dialect override
precedence, explicit empty terms, external XML precedence and language checks,
unchanged US English defaults, instance isolation, source preservation and all
publication backends. The full suite passes 1,359 tests. The official en-GB XML
is bundled unchanged with its pinned provenance, contributor attribution and
CC BY-SA 3.0 license text; other locales still require supplied XML.

Integer-option XML whitespace normalization enables
`quotes_QuotesUnderQuotesFalse`, bringing the corpus to 687 passes,
60 mismatches, 90 unsupported and 8 unadapted cases, with no unexpected errors.
Every previously passing case and compared output is unchanged. The single
unsupported-to-pass transition is recorded in the baseline; no adapter, fixture
or comparison-rule changes are involved.

Eight additional Swift Testing regressions cover XML whitespace character
references, inherited/local/subsequent name limits, zero retained names,
macro-sort overrides, bibliography spacing, note-distance boundaries, invalid
integers on unused branches, untouched prose/affixes/terms, source preservation
and all publication backends. They also preserve unsorted citation input order
when bibliography-based suffix assignment yields descending suffix labels.
The full suite passes 1,367 tests. The remaining
`disambiguate_InitializeWithButNoDisambiguation` fixture difference is retained:
its expected implicit suffix reordering conflicts with the specified behavior
without a citation sort.

Bundled French (`fr-FR`) enables nine further corpus passes:
`bugreports_AccidentalAllCaps`, `bugreports_AllCapsLeakage`,
`bugreports_DoubleEncodedAngleBraces`, `bugreports_FrenchApostrophe`,
`bugreports_LegislationCrash`, `disambiguate_WithOriginalYear`,
`locale_TitleCaseEmptyLangNonEnglishLocale`,
`locale_TitleCaseGarbageLangNonEnglishLocale` and `name_DelimiterAfterInverted`.
The corpus now has 696 passes, 67 mismatches, 74 unsupported and 8 unadapted
cases, with no unexpected errors. Every previously passing case and compared
output is unchanged. All 16 formerly locale-blocked cases now reach comparison;
their status/output transitions are recorded in the baseline. No adapter,
fixture or comparison-rule changes are involved.

Seven of those newly evaluated cases retain compatibility differences: three
expect automatic range punctuation replacement without a page-range option,
three expect superscript Unicode characters to become explicit superscript
markup, and `number_LimitOrdinalsToDayOne` embeds its date metadata in a note
rather than a structured date field. The latter remains ordinary note prose.
Structured French date fields already honor ordinal gender and the first-day
limit, as verified by the local regressions.

Seven additional Swift Testing regressions cover default/explicit French
selection, text/numeric dates, first-day ordinal gender, nested quotes and
nonbreaking spacing, localized conjunctions/labels, the non-English title-case
gate, inline and external override precedence, locale isolation, source
preservation and all publication backends. The full suite passes 1,374 tests.
The official French XML is bundled unchanged at the same pinned revision as
British English, with its contributor attribution and CC BY-SA 3.0 license.
Other locale tags still require supplied XML.

Bundled German (`de-DE`) enables five further corpus passes:
`bugreports_MissingItemInJoin`, `display_LostSuffix`,
`name_BibliographyNameFormNeverShrinks`, `substitute_SharedMacro` and
`textcase_TitleCaseNonEnglish2`. The corpus now has 701 passes, 67 mismatches,
69 unsupported and 8 unadapted cases, with no unexpected errors. Every
previously passing case and compared output is unchanged. The five
unsupported-to-pass transitions are recorded in the baseline; no adapter,
fixture or comparison-rule changes are involved.

Six additional Swift Testing regressions cover default/explicit German
selection, ordinal and numeric dates, date ranges and partial dates, nested
quotes, the non-English title-case gate, conjunctions and nonbreaking et-al
spacing, inline/external override precedence, locale isolation, source
preservation and all publication backends. Name-list punctuation remains a
style choice independent of the localized conjunction. The full suite passes
1,380 tests. The official German XML is bundled unchanged at the same pinned
revision as British English and French, with its contributor attribution and
CC BY-SA 3.0 license. Other locale tags still require supplied XML.

Language-only primary-dialect resolution enables three further corpus passes:
`label_PluralWithCommaLocalizedAnd`, `label_PluralWithLocalizedAnd` and
`page_WithLocaleAndWeirdDelimiter`. The corpus now has 704 passes,
68 mismatches, 65 unsupported and 8 unadapted cases, with no unexpected errors.
Every previously passing case and compared output is unchanged. The newly
evaluated `number_StrangeError` retains the established range-punctuation
difference: it expects a nonbreaking hyphen without a page-range option, while
the supplied hyphen is preserved. These four status/output transitions are
recorded in the baseline; no adapter, fixture or comparison-rule changes are
involved.

Seven additional Swift Testing regressions cover default and forced language
selection, primary-dialect override precedence for terms/date templates/options,
explicit empty terms, external XML language/dialect matching, rejection of
unrelated XML and unavailable locales, alias/dialect output equivalence, source
preservation and all publication backends. The full suite passes 1,387 tests.
The requested `CSLStyle.locale` value remains intact. Language-only `en`, `fr`
and `de` select their primary dialect for loading and exact in-style overrides;
this increment does not add fallback for unbundled secondary dialects.

Secondary-dialect locale support retains 704 corpus passes, 68 mismatches,
65 unsupported and 8 unadapted cases, with no unexpected errors. Every status
and compared output is unchanged, so no baseline, adapter, fixture or
comparison-rule changes are involved. `bugreports_StyleError001` now gets past
its missing French Canadian locale but remains unsupported because it uses
`vertical-align="baseline"`.

Eight additional Swift Testing regressions cover French Canadian terms,
Austrian January names, Swiss quotations, real terms absent from secondary
files, primary fallback for region selections without a bundled exact file,
partial caller-supplied dialect XML, empty terms, inherited date/ordinal/quote
rules, exact in-style override precedence without primary-style leakage,
validation of overridden external date templates, unsupported-tag boundaries,
source preservation and all publication backends. The full suite passes
1,395 tests. The three new dialect files are bundled unchanged at the existing
pinned revision with their contributor attribution and CC BY-SA 3.0 license.
Missing units follow the US English → primary locale → chosen dialect →
generic/language/exact in-style override chain. Explicit primary-locale XML
still replaces its bundled primary file; explicit secondary XML replaces its
bundled secondary file while retaining primary fallback.

Baseline alignment enables `bugreports_StyleError001`, bringing the corpus to
705 passes, 69 mismatches, 63 unsupported and 8 unadapted cases, with no
unexpected errors. Every previously passing case and compared output is
unchanged. The newly evaluated `decorations_Baseline` differs in HTML structure:
the fixture expects `<sup>...<span style="baseline">normal</span>...</sup>`,
while output closes the script before normal text and resumes it afterward.
This restores normal size and position without keeping the reset inside a
shifted parent. Both status/output transitions are recorded in the baseline;
no adapter, fixture or comparison-rule changes are involved.

Nine additional Swift Testing regressions cover sup/sub resets and restoration,
normal native size/baseline coordinates, nested explicit scripts after a reset,
font and link preservation, empty-link fallbacks, semantic/ASG metadata and
older style JSON, idempotent resolution, unchanged script-only trees and the
native nested-script boundary, word-case protection across reset scopes,
macro/display containers, plain bibliography labels, source preservation and
all publication backends. The full suite passes 1,404 tests. Shared alignment
resolution runs before backend rendering; CSL results also resolve before
semantic bibliography-label validation. Footnote bodies resolve in their own
alignment context.

Unicode superscript projection fixes `bugreports_NumberAffixEscape`,
`number_NewOrdinalsEdition`, `number_NewOrdinalsWithGenderChange` and
`number_SeparateOrdinalNamespaces`, bringing the corpus to 709 passes,
65 mismatches, 63 unsupported and 8 unadapted cases, with no unexpected errors.
Every previously passing case and compared output is unchanged.
`magic_SuperscriptChars` also improves: its only remaining differences are the
legacy mappings for U+02C0, U+02C1, U+06E5 and U+06E6, which have no `<super>`
decomposition in the pinned Unicode data and retain their supplied characters.
All five status/output transitions are recorded in the baseline; no adapter,
fixture or comparison-rule changes are involved.

Eight additional Swift Testing regressions cover representative Unicode forms
including supplementary-plane mappings, combining marks, untouched unrelated
compatibility characters, numeric affixes and French ordinal terms, fonts and
case protection, unchanged link destinations, explicit script/code/math/opaque
scopes, single entity decoding without markup reparsing, structured and legacy
plain column labels, idempotent projection, source preservation and all
publication backends. Native layout checks verify raised, reduced-size ordinal
text independently of run coalescing. Existing French ordinal regressions now
check semantic superscript output as well as readable plain text. The full suite
passes 1,412 tests. The generated 249-entry table reproduces byte-for-byte from
the pinned source, with its source digest, generator, attribution and Unicode
License v3 included in the repository and package resources.

Bundled Danish, Greek, Romanian and Portuguese locales enable four further
corpus passes: `bugreports_GreekStyleProblems`, `bugreports_GreekStyleTwoEditors`,
`name_RomanianTwo` and `sort_LeadingA`. The corpus now has 713 passes,
66 mismatches, 58 unsupported and 8 unadapted cases, with no unexpected errors.
Every previously passing case and compared output is unchanged. The newly
evaluated `fullstyles_ABdNT` differs only in issue/page range punctuation:
`3-4` and `159-181` versus en-dash forms. All five status/output transitions
are recorded in the baseline; no adapter, fixture or comparison-rule changes
are involved.

Six additional Swift Testing regressions cover language aliases and primary
dialects, localized date formats and conjunctions, the non-English title-case
gate, Portuguese/Brazilian quotation and first-day ordinal differences,
Portuguese region fallback, partial explicit XML, exact in-style override
precedence, instance isolation, source preservation and all publication
backends, including native Greek text. The full suite passes 1,418 tests.
The five new XML files are bundled unchanged at the existing pinned revision,
with contributor attribution and the CC BY-SA 3.0 license. Bare `pt` selects
`pt-PT`; `pt-BR` retains its own dialect rules.

Formatted native bibliography labels retain 713 corpus passes, 66 mismatches,
58 unsupported and 8 unadapted cases, with no unexpected errors. Every status
and compared output is unchanged, so no baseline, adapter, fixture or
comparison-rule changes are involved.

Seven additional Swift Testing regressions cover flush/margin labels, bold
italic and small-cap faces in measured widths and painted font resources,
Unicode/explicit scripts and baseline resets, first-row script bounds, shared
gutters and multi-page bodies without repeated markers, structured row labels
across all publication backends, source preservation, unchanged plain-marker
representation and older layout JSON, explicit rejection of unsupported label
payloads/controls, and validation of a missing combined font used only by a
label. The full suite passes 1,425 tests. Native marker records now carry
optional styled runs; plain markers keep their previous representation.
Label geometry contributes to first-row height and entry destinations. Unicode
superscript projection now applies consistently to column labels as well as
body/citation text. Links, math, notes, opaque content and multiline labels
remain unsupported in native label columns.

Underline decoration makes `bugreports_BadDelimiterBeforeCollapse` runnable
and passing, reaching 714 corpus passes, 66 mismatches, 57 unsupported and
8 unadapted cases, with no unexpected errors. Its prior blocker was an explicit
`text-decoration="none"`. All other statuses and compared outputs are unchanged;
the single improvement is recorded without adapter, fixture or comparison-rule
changes.

Ten additional Swift Testing regressions cover inherited underline resets and
restoration, nested font/script scopes, element/layout affix boundaries,
name-part/date/number rules, invalid decoration values, links/code and independent
note bodies, idempotent projection, semantic/ASG and older native JSON,
hyphenated fragments and merging boundaries, unchanged measured text widths,
flush/margin labels, structured bibliography parts across all publication
backends, source preservation, and script/equation rule bounds. The full suite
passes 1,435 tests. Real Saxon, FOP and pdfLaTeX conversions pass; the native CLI
also emits underlined labels and wrapped bodies with intact extracted text.
The Saxon check exposed and corrected the package-owned inline role template's
missing xslTNG rendering mode, covering existing font resets as well as underline.
The bundled LaTeX template now loads `ulem` with `normalem` for breakable rules.
Upstream stylesheet files and checksums remain unchanged.

Requiring a complete resolved et-al option pair fixes
`nameattr_EtAlUseFirstOnCitationInBibliography`, bringing the corpus to
715 passes, 65 mismatches, 57 unsupported and 8 unadapted cases, with no
unexpected errors. The bibliography no longer invents a retained-name count
when only its minimum threshold is set. Every other status and compared output
is unchanged; only this reviewed mismatch-to-pass transition is recorded, with
no adapter, fixture or comparison-rule changes.

Six additional Swift Testing regressions cover incomplete pairs, inherited and
local settings, citation/bibliography independence, independently resolved
subsequent overrides, full and explicitly zero name counts, all publication
backends and source preservation. The full suite passes 1,441 tests. Existing
zero-name, sort-key and disambiguation regressions remain passing.

Script-based family-first name rendering fixes `name_AsianGlyphs`, reaching
716 corpus passes, 64 mismatches, 57 unsupported and 8 unadapted cases, with no
unexpected errors. Every other status and compared output is unchanged. The
single mismatch-to-pass transition is recorded without adapter, fixture or
comparison-rule changes.

Five additional Swift Testing regressions cover Han, hiragana, katakana and
Hangul names, initialization/inversion overrides, short forms, name-part fonts
and affixes, full given-name sort keys, source preservation, recognized input
markup, mixed-script/romanized/Greek/Cyrillic names, and preservation of explicit
particles, suffixes and literals. The full suite passes 1,446 tests. HTML,
DocBook and LaTeX retain the semantic order and formatting; native lowering
retains the same styled runs. Native glyph coverage remains a font requirement.

Bundled Simplified and Traditional Chinese locales enable `name_EtAlKanji`
and `name_EtAlWithCombined`. The first passes; the second differs only by the
ordinary et-al separator before `等` after a romanized name (`Ziggy Zither 等`
versus `Ziggy Zither等`). The corpus reaches 717 passes, 65 mismatches,
55 unsupported and 8 unadapted cases, with no unexpected errors. Every previously
evaluated output and status is unchanged. Both newly evaluated transitions are
recorded without adapter, fixture or comparison-rule changes.

Five additional Swift Testing regressions cover the `zh` primary alias,
localized text/numeric dates, Simplified/Traditional terms and quotation marks,
the non-English title-case gate, region fallback, explicit XML and exact in-style
overrides, et-al terms, source/instance isolation, HTML/DocBook/LaTeX output and
native semantic lowering. The full suite passes 1,451 tests. Both XML files are
bundled unchanged at the existing pinned revision with contributor attribution
and the CC BY-SA 3.0 license. Bare `zh` selects `zh-CN`; `zh-TW` retains its
own dialect data. Native glyph coverage remains a font requirement.

Native bibliography label URI links retain 717 corpus passes, 65 mismatches,
55 unsupported and 8 unadapted cases, with no unexpected errors. Every status
and compared output is unchanged, so no baseline, adapter, fixture or
comparison-rule changes are involved.

Four additional Swift Testing regressions cover HTTP(S)/mailto annotations in
the measured gutter, bold and superscript geometry, PDF URI emission, unlinked
prefix/suffix exclusion, empty-link URI fallback, flush/margin labels through
presentation metadata, multi-page bodies without repeated markers/annotations,
source preservation and explicit rejection of local, invalid and nested links.
The full suite passes 1,455 tests. Label painting retains font/script styles and
uses the native link color and underline. Ordinary CSL URL fields keep their
existing text behavior; presentation clients supply semantic links. Math,
notes, opaque content and local cross-references remain unsupported in labels.

Local native bibliography label cross-references retain 717 corpus passes,
65 mismatches, 55 unsupported and 8 unadapted cases, with no unexpected errors.
Every status and compared output is unchanged, so no baseline, adapter, fixture
or comparison-rule changes are involved.

Four additional Swift Testing regressions cover forward references with empty
text, flush/margin measurement and annotations, PDF destinations, consistent
marker/entry metadata, source preservation, explicitly styled reference text,
local links, unresolved/cross-document targets, and empty or control-bearing
resolved labels. The full suite passes 1,459 tests. Label runs resolve through
the existing explicit block registry before gutter measurement. An empty `xref`
uses the target label; supplied text retains its styling. Nested links, math,
notes and opaque label content remain unsupported.

Bounded raw ISO date projection retains 717 corpus passes, 65 mismatches,
55 unsupported and 8 unadapted cases, with no unexpected errors. Every status
and compared output is unchanged, so no baseline, adapter, fixture or
comparison-rule changes are involved. The legacy `date_String` fixture remains
outside this strict ISO subset.

Five additional Swift Testing regressions cover year/month/day precision and
closed intervals against equivalent structured dates, Gregorian leap years and
invalid days, explicit representation priority, auxiliary metadata and original
source preservation, direct/macro chronological sorting, and all publication
backends including native PDF. The full suite passes 1,464 tests. Projection
occurs in a derived per-formatting view and retains raw text in imported items;
unsupported raw forms keep their existing explicit rendering error.

Explicit raw EDTF open bounds retain 717 corpus passes, 65 mismatches,
55 unsupported and 8 unadapted cases, with no unexpected errors. Every status
and compared output is unchanged, so no baseline, adapter, fixture or
comparison-rule changes are involved.

Five additional Swift Testing regressions cover both open directions at
year/month/day precision against equivalent structured ranges, rejection of
unknown empty bounds and malformed intervals, ascending/descending direct and
macro sorts, every date variable, suppression of unrendered date parts, source
preservation, and HTML/DocBook/LaTeX/native PDF output. The full suite passes
1,469 tests. Only explicit `..` bounds paired with a finite supported date are
projected; entirely unbounded intervals and unknown empty bounds remain outside
the raw parser's supported subset.

Whole-date raw EDTF qualification retains 717 corpus passes, 65 mismatches,
55 unsupported and 8 unadapted cases, with no unexpected errors. Every status
and compared output is unchanged, so no baseline, adapter, fixture or
comparison-rule changes are involved.

Six additional Swift Testing regressions cover `?`, `~` and `%` at each date
precision, the existing uncertainty condition in citations and bibliographies,
raw/source preservation and projection idempotence, explicit false/null flag
precedence, structured/literal priority, rejection of malformed and per-component
or interval qualifiers, unchanged direct/macro chronological sorting, and all
publication backends. The full suite passes 1,475 tests. The derived date-level
`circa` flag supplies existing CSL semantics while the original raw string
retains the qualification's exact meaning; no qualifier is appended to output
without an explicit style rule.

Raw EDTF year-season support retains 717 corpus passes, 65 mismatches,
55 unsupported and 8 unadapted cases, with no unexpected errors. Every status
and compared output is unchanged, so no baseline, adapter, fixture or
comparison-rule changes are involved.

Six additional Swift Testing regressions cover all four season codes and
localized terms, numeric month forms without invented month numbers, source
preservation, equivalent structured closed/open ranges, whole-date qualifiers,
actual-season precedence over fallback metadata, locale overrides, invalid raw
codes and season/day combinations, existing direct/macro season sorting, and
all publication backends. The full suite passes 1,481 tests. Only raw year-season
codes 21–24 are accepted; the structured-date compatibility encodings 13–16
remain outside the raw parser's supported syntax.

Native bibliography label equations retain 717 corpus passes, 65 mismatches,
55 unsupported and 8 unadapted cases, with no unexpected errors. Every status
and compared output is unchanged, so no baseline, adapter, fixture or
comparison-rule changes are involved.

Five additional Swift Testing regressions cover LaTeX/AsciiMath label boxes,
measured gutter widths and first-row bounds, math-font PDF emission, linked
equation annotations and explicit/implicit underline clearance, script-scaled
boxes and baselines, structured margin parts across pages without repeated
equation markers, and rejection of display, malformed and oversized equations.
The full suite passes 1,486 tests. Labels and body text share the equation
painter, and layout JSON equation records now include labels. Linked-equation
underlines clear the complete box in both regions, with row spacing reserving
their stroke bounds. Presentation clients supply semantic math nodes; ordinary
CSL strings retain their existing handling.

Structured bibliography underline inheritance retains 717 corpus passes,
65 mismatches, 55 unsupported and 8 unadapted cases, with no unexpected errors.
Every status and compared output is unchanged, so no baseline, adapter, fixture
or comparison-rule changes are involved.

Four additional Swift Testing regressions cover layout decoration on margin
labels and affixes, group/macro scopes across displayed block/indent parts,
child resets and re-enabled decoration, all publication backends including
native marker runs, and source preservation. The full suite passes 1,490 tests.
The display planner now uses one shared inherited-inline-attribute set for
separate label/body pieces, retaining `text-decoration` in both paths. Existing
first-field and nested-display validation remains intact.

Oblique font styling retains 717 corpus passes, 65 mismatches, 55 unsupported
and 8 unadapted cases, with no unexpected errors. Every status and compared
output is unchanged, so no baseline, adapter, fixture or comparison-rule changes
are involved.

Eight additional Swift Testing regressions cover distinct oblique backend output,
normal/italic overrides and restored outer scopes, input italic toggles, combined
bold/small-cap/script/underline flags, unchanged native advances and baselines,
ASG/JSON compatibility and normalization, hyphenated fragments and logical text,
link overhang unions, structured labels/macros across all publication backends,
source preservation and unsupported monospace combinations. The full suite
passes 1,498 tests. An old invalid-locale regression now uses an actually invalid
font style instead of the newly supported oblique value. Real native PDF,
Saxon, FOP and pdfLaTeX conversions pass; the native content stream contains the
expected shear transforms and extracted text remains intact. No PDF dependency
change or additional font resource is required. Only package-owned stylesheet
wrappers changed; vendored files and checksums remain unchanged.

Light font weights now reach HTML, DocBook, LaTeX and native PDF, including
structured bibliography labels. Seven additional Swift Testing regressions cover
backend output, normal/bold overrides and restored outer scopes, independent
slant/caps/scripts/underline, ASG/JSON compatibility, label geometry and source
preservation, missing custom faces and unsupported monospace combinations. The
full suite passes 1,505 tests. The pinned corpus remains at 717 passed, 65 mismatch,
55 unsupported, 8 unadapted and 0 errors, with no changed observations. Native
PDF smoke output embeds the real Light and Light Italic fonts and preserves
extracted text. Saxon, xsltproc/FOP and pdfLaTeX conversions exercise the emitted
weight properties; downstream font availability determines their light appearance.
The smoke test’s default FOP serif and Computer Modern LaTeX fonts substitute
regular faces because light faces are unavailable.
The two unmodified Noto faces share the existing source pin and SIL OFL license;
provenance and checksums are recorded with the bundled fonts.

Dependent styles now resolve an independent parent through a caller-supplied
in-process resolver, or an explicitly configured local `csl-parent-style` file.
Per-bibliography `parent-style` selection supports separate category contexts.
The parent supplies class, macros and layout; only the dependent default locale
is overlaid. Seven additional Swift Testing regressions cover one-shot resolution,
locale/title-case precedence, inherited note/in-text behavior, all publication
backends, lazy parent-file reads, per-directive overrides, resolver and file errors,
invalid dependent structures and unsupported parents. The full suite passes 1,512
tests. Real CLI HTML, DocBook, LaTeX and native PDF conversions resolve the local
parent; a missing-parent failure preserves existing output. The pinned corpus
remains at 717 passed, 65 mismatch, 55 unsupported, 8 unadapted and 0 errors, with
no changed observations. No stylesheet download, parent-chain recursion or new
dependency is introduced.

Swedish, Norwegian Bokmål/Nynorsk, Finnish and Icelandic now load five additional
unmodified locale files at the existing CSL locale pin. Language aliases and
canonical region fallback use their primary dialects without conflating the two
Norwegian written standards. Seven additional Swift Testing regressions cover
text/numeric date templates, local terms and title-case defaults, nested quotation
marks and outside punctuation, Swedish ordinal exceptions, distinct Norwegian
terms/seasons, explicit XML and in-style precedence, source isolation and all
publication backends. The full suite passes 1,519 tests. CLI HTML, DocBook, LaTeX
and native PDF emission passes for all five locales; native text extraction keeps
the localized dates, role terms and Nordic letters. The pinned corpus remains at
717 passed, 65 mismatch, 55 unsupported, 8 unadapted and 0 errors, with no changed
observations. The Icelandic numeric template is preserved literally, including
its named month. All 18 bundled locale XML files have verified checksums; source
links, translator credits and the existing CC BY-SA 3.0 license remain with the
data. The supported-subset summary now reflects dependent styles and the font
properties implemented in preceding increments.

Unparsed nonempty raw dates now use literal date display when structured parts
are absent or `date-parts` is empty. Explicit literal/structured representations
retain priority, and raw text cannot mask malformed endpoint structures. Six
additional Swift Testing regressions cover all six date variables, date-part
selection and affixes, representation priority, explicit uncertainty flags,
source presence/substitution, existing literal sort behavior, escaped input
markup and all publication backends. Previous raw-date boundary regressions still
assert that invalid/unsupported ISO, open-bound, qualified and seasonal forms
acquire no derived structure; they now also assert verbatim fallback output.
The full suite passes 1,525 tests. `date_String` moves from unsupported to passed,
reaching 718 passed, 65 mismatch, 54 unsupported, 8 unadapted and 0 errors; all
other corpus observations remain unchanged.

Of the 40 date-family fixtures still unsupported at this point, 38 omit the
required item `type` and fail input validation before date formatting. One needs
Khmer locale data, and one expects tolerant treatment of invalid structured month
codes. These are distinct from an unimplemented date template. The harness keeps
source fixtures intact and does not invent item types to turn those cases into
passes. Name-family mismatches are reviewed separately from these input failures.

Localized name-abbreviation spacing now attaches Han/hiragana/katakana terms
without an automatic space when no name delimiter is selected. This fixes both
`王等` and romanized-name forms such as `Ziggy Zither等`, while explicit
contextual/always/inverted-name delimiters retain their literal spacing. Supplied
leading whitespace in an abbreviation term supplies its own separator. Latin and
other word-script terms keep their ordinary automatic space. Five additional
Swift Testing regressions cover term/name script independence, delimiter modes
and inversion, empty and whitespace-prefixed terms, Korean word spacing, styled
terms, source isolation, HTML/DocBook/LaTeX output and native semantic lowering.
The full suite passes 1,530 tests. Native CJK painting still requires fonts with
appropriate glyph coverage.

`name_EtAlWithCombined` now passes, reaching 719 passed, 64 mismatch,
54 unsupported, 8 unadapted and 0 errors. Every prior pass remains unchanged.
The existing `label_EditorTranslator1` mismatch loses exactly one automatic ASCII
space before a whitespace-only `and others` term; the source term's literal
newline/indentation remains, so the case is still a mismatch. Its previous
fingerprint was reproduced by restoring that one space before recording the
new fingerprint. All other observations are unchanged; fixtures and the output
comparator were not altered.

Name conjunctions now honor explicitly supplied boundary whitespace in the
localized term for both text and symbol forms. Automatic padding remains for
terms without boundary whitespace, and explicit name delimiters keep their
normal precedence. Four new Swift Testing regressions cover Hebrew prefix terms,
nonbreaking/punctuation spaces, ordinary and multiword terms, delimiter choices,
source isolation and all publication backends, including native PDF output with
Latin names and a spaced symbol. `name_HebrewAnd` now matches exactly.

The unmodified Khmer locale is bundled at the existing source pin, with its
CC BY-SA 3.0 notice, revision metadata and checksum. Three additional Swift
Testing regressions verify all six localized date forms with schema-valid data,
alias/region fallback, override precedence, title-case defaults, source isolation,
HTML/DocBook/LaTeX output and native semantic lowering. CLI conversions verify
Khmer text dates in HTML, DocBook and LaTeX; numeric dates work in native PDF with
the bundled fonts, preserving exact nonbreaking conjunction spaces in extracted
text. Khmer text painting still needs suitable font coverage. The pinned locale
retains English placeholders for some general terms; no translations are invented.

The full suite passes 1,537 tests. The corpus reaches 720 passed, 63 mismatch,
54 unsupported, 8 unadapted and 0 errors. Every prior pass is unchanged. The only
other observation change is `date_LocalizedDateFormats-kh-KH`, which advances
from a missing-locale style rejection to the existing required-`type` input
rejection. That original fixture also omits `type`; all 39 localized-date fixtures
now expose this input problem. Of 40 unsupported date-family cases, 39 fail input
validation and one expects tolerant handling of invalid structured month codes.
Source fixtures and the comparator remain intact. The current-baseline summary
and runtime locale-provenance paragraph above are updated to match this state.

Legacy outer straight-quote family markers now work with `parse-names` absent
as well as explicitly enabled. The derived view removes the marker and protects
the entire surname; ordinary unquoted names still require opt-in for particle
inference, and explicit parsing opt-outs retain the original input. Six new Swift
Testing regressions cover flag modes, protection without inference, unchanged
literal/curly/unbalanced/markup input, explicit particles, suffix and part-font
scopes, direct/macro sorts, repeated-author identity, source isolation and all
publication backends. The full suite passes 1,543 tests. Real CLI HTML, DocBook,
LaTeX and native PDF output prints `Dick Van Dyke` without marker quotes, while
the source JSON retains its quoted family field.

`name_ParticleCaps3` now passes, reaching 721 passed, 62 mismatch,
54 unsupported, 8 unadapted and 0 errors. Every prior pass is unchanged.
`bugreports_parseName` remains a mismatch because its unmarked `von Hoppel`
family does not opt into particle inference; its output improves only by removing
the explicit quote markers around `van Happel`. The prior fingerprint was
reproduced by restoring exactly those two encoded quotes before recording the
new fingerprint. All other observations are unchanged. Source fixtures and the
comparator were not altered.

Unprinted entries in unnumbered bibliographies now have an explicit omission
flag and a shared `visibleBibliography` publication view. Raw formatted records
remain available for inspection and `bibitem` lookup. The document processor
and conformance serializer consume the same publication view. Citation text
and font scopes survive removal of links to omitted entries; visible labels,
numbered slots, sort-only counter keys and selected-record repeated-author
adjacency retain their existing behavior. Empty selected bibliographies work in
native PDF, and built-in HTML/DocBook/LaTeX templates avoid empty list structures
while preserving authored titles. The no-selection error remains distinct.

Five new Swift Testing regressions cover ordinary/structured entry omission,
link cleanup under nested styling, disabled-link callbacks, counter detection,
number preservation, selected-record adjacency, label-only entries, source
isolation, all-omitted lists and inline `bibitem` lookup across publication
backends. The full suite passes 1,548 tests. Mixed and all-omitted real CLI
exports pass across HTML, DocBook, LaTeX and native PDF; native text extraction
keeps the unlinked citation, and two-pass pdfLaTeX conversions pass, including
an authored title on an all-omitted bibliography. Both cases also pass Saxon HTML
and xsltproc/FOP conversions.

`sort_OmittedBibRefNonNumericStyle` now passes, reaching 722 passed,
61 mismatch, 54 unsupported, 8 unadapted and 0 errors. Every prior pass is
unchanged. `number_LimitOrdinalsToDayOne` remains a mismatch because its date
metadata exists only in nonstandard note text, which is not imported as fields;
its two formerly empty entry wrappers are now omitted. The previous fingerprint
was reproduced from exactly those two empty wrappers. All other observations
are unchanged. Source fixtures and the comparator were not altered; the fixture
serializer now uses the same public publication view as the document processor.
Numbered missing-form diagnostics remain outside this increment.

Numbered bibliography entries with no printed label or body now carry a
structured `.noPrintedForm(citationNumber:)` diagnostic. Raw records preserve
their empty style output, while the shared per-entry publication projection
supplies the reserved number and the standard visible missing-form message.
Both `visibleBibliography` and inline `bibitem` use that projection, so numbered
citations retain a real bibliography target. Unnumbered omissions and visible
label-only entries retain their prior behavior.

Four additional Swift Testing regressions cover raw/visible diagnostics,
number preservation after bibliography sorting, structured layouts, label-only
entries, unnumbered omissions, source isolation, inline `bibitem` and every
publication backend. The full suite passes 1,552 tests. Four real CLI exports
contain the diagnostic in the bibliography and inline; the HTML citation target
is present, native PDF extraction retains both messages, and two-pass pdfLaTeX
conversion passes.

`sort_OmittedBibRefMixedNumericStyle` now passes, reaching 723 passed,
60 mismatch, 54 unsupported, 8 unadapted and 0 errors. Every prior pass and every
other observation is unchanged. The source fixtures and output comparator were
not altered. Empty-citation diagnostics are separate from bibliography-entry
missing forms and remain outside this increment.

Completely empty citation clusters now expose an aligned
`CSLCitationDiagnostic.noPrintedForm` and a shared `visibleCitations` publication
view. Raw citation arrays remain empty for inspection and ambiguity probes;
publication adds the standard missing-form message only after formatting. The
document processor, incremental session change text and conformance serializer
consume that same projection. Nonempty clusters, including partially printed
clusters and authored literal whitespace, retain their exact output. No diagnostic
is invented for a session with no citations, and entry citation helpers remain raw.

Five additional Swift Testing regressions cover raw/visible diagnostics, source
isolation, unchanged nonempty output, ambiguity isolation, incremental transitions
between empty and printed output, empty sessions and both note/in-text styles
across every publication backend. The full suite passes 1,557 tests. Real CLI
exports in both style classes pass for HTML, DocBook, LaTeX and native PDF;
native text extraction and two-pass pdfLaTeX retain the diagnostic.

`date_DateNoDateNoTest` now passes, reaching 724 passed, 59 mismatch,
54 unsupported, 8 unadapted and 0 errors. Every prior pass and every other
observation is unchanged. The source fixtures and output comparator were not
altered. Diagnostics currently apply to completely empty clusters; individual
empty items inside a partially printed cluster do not receive separate messages.

The unmodified Arabic language locale is bundled at the existing upstream
locale pin, with its four named translators, CC BY-SA 3.0 rights and SHA-256
inventory retained. Arabic `ar` loads that language-level file; canonical region
selections such as `ar-EG` inherit its data. Explicit primary XML replaces the
bundled primary, while regional XML and style-local overrides retain the existing
fallback order and explicit empty terms.

Four additional Swift Testing regressions cover all six date forms with
schema-valid records, regional fallback, abbreviated Arabic name-list terms,
source isolation, explicit locale precedence, empty terms, non-English title-case
behavior, shared semantic lowering and every publication backend. The full suite
passes 1,561 tests, and all 20 bundled locale checksums match. Real CLI Arabic
text-date exports pass for HTML, DocBook and LaTeX source; ASCII numeric dates
also pass native PDF extraction and two-pass pdfLaTeX. Arabic text painting in
native PDF remains dependent on suitable fonts and bidirectional layout; this
increment adds locale data, not those layout capabilities.

`bugreports_ArabicLocale` now passes, reaching 725 passed, 59 mismatch,
53 unsupported, 8 unadapted and 0 errors. Every prior pass and every other
status and compared output is unchanged. Diagnostics for unavailable locales
now list Arabic among the bundled choices. Source fixtures and the comparator
were not altered; localized-date fixtures missing the required item `type`
remain explicit input rejections.

Library hosts can now supply optional position, near-note status and first
reference note numbers on citation occurrences. A typed position preserves the
ibid/subsequent implications; explicit near-note implies subsequent, contradictory
first/near-note context is rejected, and supplied first-note numbers must be
positive. Automatic classification remains the default. Overrides affect only the
current occurrence, leaving the automatic history and source records unchanged.
Registration helpers and bibliography output stay neutral, generic ambiguity
probes ignore supplied context, and citation sort keys can use an explicit note
number. Session edits can set or remove overrides without losing atomic failure
behavior.

Eight additional Swift Testing regressions cover position implications in both
style classes, independent history and note registries, near-note overrides,
registration/bibliography and sort isolation, explicit-number sorting, ambiguity
probe isolation, session edits and validation, semantic fonts in HTML/DocBook/
LaTeX/native lowering, and strict fixture-context validation. The full suite
passes 1,569 tests. The adapter now honors legacy fixture position codes 0–3,
boolean near-note and integer first-note metadata through the same public API;
unknown fields and codes are still rejected, with no fixture or comparator edits.

Five formerly unadapted cases now pass: `bugreports_UndefinedInName3`,
`position_IbidWithLocator`, `position_IfIbidIsTrueThenSubsequentIsTrue`,
`position_IfIbidWithLocatorIsTrueThenIbidIsTrue` and `position_NearNoteFalse`.
The baseline reaches 730 passed, 60 mismatch, 54 unsupported, 1 unadapted and
0 errors. Every prior pass and every other compared output is unchanged.
`bugreports_FourAndFour` advances to comparison and exposes only its existing
straight-versus-curly apostrophe difference in titles; this increment does not
change title punctuation. `bugreports_DemoPageFullCiteCruftOnSubsequent` advances
to an explicit unsupported private-locale selection. `bugreports_EnvAndUrb`
remains unadapted because it supplies competing cluster and transaction protocols;
neither is silently discarded.

Prose typography now normalizes a trailing straight apostrophe after an
alphabetic word ending in `s`/`S` at a recognized boundary, including `authors'`,
`James'` and the fixture's `his' Years`. Single-letter/numeric-prefixed endings,
other unmatched endings, identifiers, locators, style literals, occurrence affixes,
corporate literal names and source records keep their existing handling. Balanced
quote pairs still use locale quote levels; rich delimiter fonts and case-protected
characters survive the one-glyph replacement.

Six additional Swift Testing regressions cover bounded possessives, numeric and
unmatched exceptions, quote nesting, rich spans/entities/case protection, separate
identifier/name/affix policies, short aliases, ambiguity probes, source isolation
and every publication backend. Two existing possessive expectations now reflect
the intended display behavior. The full suite passes 1,575 tests. Real CLI exports
pass for HTML, DocBook, LaTeX and native PDF; native extraction and two-pass
pdfLaTeX retain both displayed possessives while input JSON remains unchanged.

`bugreports_FourAndFour` now passes, reaching 731 passed, 59 mismatch,
54 unsupported, 1 unadapted and 0 errors. Every prior pass and every other
observation is unchanged. Source fixtures and the output comparator were not
altered. Investigation of the remaining `bugreports_EnvAndUrb` case confirmed
that its simultaneous `CITATION-ITEMS` and `CITATIONS` sections violate the
[pinned upstream fixture protocol](https://github.com/citation-style-language/test-suite/blob/6eefc5b07c6969ab8999e48542acbcc131cba864/README.rst#citation-items),
which permits only one. The adapter continues to reject this malformed
combination.

Spanish, Italian and Dutch now load unmodified bundled locale files from the
existing pinned upstream revision. The source translators, CC BY-SA 3.0 rights
and SHA-256 inventory are retained. Language aliases `es`, `it` and `nl` select
`es-ES`, `it-IT` and `nl-NL`; canonical regional selections inherit the primary
locale, and caller XML and in-style overrides retain the established precedence.
Spanish text dates keep their `de` separators, Spanish/Italian numeric dates keep
leading zeros, and Dutch numeric dates keep hyphens and slash range delimiters.
Name conjunctions, abbreviation terms, role labels and quotes use each locale's
own data. Non-English title-case behavior remains controlled by item language.

Six additional Swift Testing regressions exercise all six date forms per locale,
language/dialect equality, plural role labels and abbreviated names, punctuation,
English item overrides, regional fallback, explicit and empty locale overrides,
Dutch numeric ranges, source isolation and every publication backend. The full
suite passes 1,581 tests, and all 23 bundled locale checksums match. Each language
passes real CLI HTML, DocBook, LaTeX and native PDF exports, native text extraction
and two-pass pdfLaTeX with the bundled fonts.

The pinned corpus remains at 731 passed, 59 mismatch, 54 unsupported, 1 unadapted
and 0 errors. All statuses, stages and compared output fingerprints are unchanged;
missing-locale diagnostics now include the new bundled choices. The localized-date
fixtures embed their own date templates and still omit the required record type,
so this runtime locale coverage does not change their explicit input rejections.
Source fixtures, the comparator and the observed baseline were not altered.

Czech, Polish, Slovak and Turkish now load unmodified bundled locale files from
the existing pinned upstream revision, retaining source translator attribution,
CC BY-SA 3.0 rights and SHA-256 inventory. Language aliases `cs`, `pl`, `sk` and
`tr` select their primary dialects and support canonical regional fallback.
Their date templates retain distinct padding, separators and month spellings;
name conjunctions, abbreviation/role terms and quote rules use the locale data.
The pinned Slovak file still has English ordinal placeholders, which remain
explicitly documented and can be replaced by style-local ordinal terms or caller
locale XML. Turkish casing follows the item language with the selected locale
as fallback, including dotted/dotless I and English item overrides.

Six additional bibliography regressions cover 24 date forms for language/dialect
selections, names and plural role labels, ordinal data/overrides, Turkish casing,
regional and explicit locale precedence, quotes, source isolation and every
publication backend. CLI verification exposed two existing LaTeX emission issues:
OT1 fonts decomposed Czech accented letters in PDF extraction, and custom citation
text used numeric references with padded label names. The default template now
uses T1, custom labels use `\hyperref`, and CSL entries get individual anchors
with exact target names. Numeric references without custom text remain unchanged.
An additional core renderer regression covers formatted/escaped custom labels and
numeric references, and bibliography tests check link/anchor correspondence.

The full suite passes 1,588 tests and all 27 bundled locale checksums match.
Each language passes real CLI HTML, DocBook, LaTeX and native PDF exports;
native extraction and two-pass pdfLaTeX retain the dates, accented edition terms
and Turkish dotless I. LaTeX citations resolve without undefined-reference markers.
The pinned corpus remains at 731 passed, 59 mismatch, 54 unsupported, 1 unadapted
and 0 errors. All statuses, stages and compared output fingerprints are unchanged;
missing-locale diagnostics include the new bundled choices. Source fixtures,
the comparator and the observed baseline were not altered.

Nonempty CSL bibliographies now retain their authored title and block anchor in
LaTeX, matching the existing empty-bibliography path. Titles preserve inline
formatting and escaping and appear once before the entry list. The block anchor
is independent of entry destinations, and untitled/id-only cases remain valid;
no automatic bibliography heading is introduced. Plain, flush-aligned,
margin-aligned and structured layouts share this behavior.

Two additional Swift Testing regressions exercise five bibliography layouts,
including an all-omitted bibliography, and four title/anchor combinations.
Checks cover title formatting/position, exact LaTeX link/label correspondence,
existing HTML/DocBook output, and native PDF links that land on the bibliography
heading. The full suite passes 1,590 tests. All five layouts pass real CLI HTML,
DocBook, LaTeX and native PDF exports; native text extraction and two-pass
pdfLaTeX retain the heading once and resolve bibliography-block references
without undefined-reference markers.

The pinned corpus remains at 731 passed, 59 mismatch, 54 unsupported, 1 unadapted
and 0 errors. All 845 statuses, stages and compared output fingerprints are
unchanged. Source fixtures, the comparator and the observed baseline were not
altered.

Date/name conformance now uses explicit public compatibility options for legacy
input. `CSLItem.Validation.allowMissingType` accepts an absent record type without
adding one; malformed present types and other invalid shapes remain rejected.
Normal imports and decoding stay strict. Existing initializer signatures remain
available, including initializer function references. Encoding and opt-in decoding preserve
untyped records exactly, and raw-date projection retains their absent type.
Type-dependent branches match no invented type. This lets all 39 localized-date
fixtures reach the formatter using their original records and embedded templates.

`CSLStyle.NameParsing.automatic` supplies a legacy default for particle inference
in a derived catalog view. The default `.explicit` policy is unchanged.
Per-name opt-outs, explicit particles, quoted family protection and literal names
retain precedence. The shared view reaches direct/macro sorts, custom name
variables, label generation, repeat identity, ambiguity probes, sessions and all
publication backends without rewriting source data. Dotted family prefixes such
as `v.d.` and `v.` now split correctly while spaces after apostrophes retain their
existing meaning.

Ten new Swift Testing regressions cover strict/compatible imports and round trips,
malformed values, absent type conditions, structured/raw date templates, source
isolation, automatic/default name policies, opt-outs, null literal fields, dotted
particles and font scopes, protected names, custom variables, sessions and all
publication backends. The full suite passes 1,600 tests.

The corpus gains 50 passes, reaching 781 passed, 52 mismatch, 11 unsupported,
1 unadapted and 0 errors. Date-family results are now 100 passed and 1 unsupported
(previously 61/40); the remaining rejection involves invalid/legacy month codes.
Name-family results are 107 passed and 4 mismatches (previously 101/10).
Hyphenated and apostrophe particle cases, name sorting and particle font scopes
now pass. Related `bugreports_parseName` and `sort_LeadingApostropheOnNameParticle`
also pass. The four remaining name mismatches concern cite grouping, an empty
combined editor/translator term, and older translator abbreviations.

All 731 previous passes are unchanged. Outside the 51 reviewed transitions,
all statuses, stages and compared output remain unchanged. Those transitions
comprise 50 passes and `bugreports_SingleQuote`, which
advances from missing-type rejection to a mismatch involving a spaced apostrophe.
The adapter selects the public legacy modes; fixtures, style XML, source records
and the output comparator are unchanged. No type or particle metadata is inserted
into the original records to obtain these passes.

Legacy records with an explicitly empty type now have a separate public import
policy, `CSLItem.Validation.allowMissingOrEmptyType`. The existing strict and
missing-only policies retain their validation behavior. Empty string types are
preserved through JSON round trips, raw-date projection and automatic name
parsing; neither missing nor empty types acquire a fallback record category.
Null/non-string types and malformed IDs, names and categories remain errors.
The same accepted records reach HTML, DocBook, LaTeX and native PDF output.

The corpus now reaches 782 passed, 53 mismatch, 9 unsupported, 1 unadapted and
0 errors. `flipflop_Apostrophes` passes after import; `flipflop_NumericField`
advances from input rejection to an honest output mismatch: its legacy expected
output escapes superscript markup in a numeric field, while the current renderer
retains that markup. All 781 prior passes and every other observation are
unchanged. Fixtures and comparison rules are unchanged. The full Swift suite
passes all 1,602 tests.

Missing locale files no longer prevent a simple language or language-region
selection from using in-style localization. Matching style overrides apply in
exact/language/generic order above supplied or bundled locale units, and missing
units ultimately use US English, following the
[CSL fallback order](https://docs.citationstyles.org/en/stable/specification.html#locale-fallback).
The requested locale remains unchanged; no file is fetched or generated.
Explicitly empty terms stop fallback. Date templates and grammar options retain
their independent precedence. Complex script/private-extension selections still
require matching XML, and unrelated XML and malformed tags remain errors.
Duplicate application of language-only style overrides is also avoided.

`locale_NonExistentLocaleDef` now passes with its original `gx` locale and
`edxitor` term override. The pinned corpus reaches 783 passed, 53 mismatch,
8 unsupported, 1 unadapted and 0 errors. All 782 previous passes and every other
observation remain unchanged; fixtures and comparison rules are unchanged.
Regression tests cover missing language/dialect files, override specificity,
empty terms, supplied XML, independent date/grammar fallback, citation sessions
and HTML, DocBook, LaTeX and native PDF output. The numeric-field superscript
fixture remains a recorded mismatch against its escaped-markup expectation;
existing rich numeric output behavior is retained. The full Swift suite passes
all 1,608 tests.

Number-form generation now follows input-markup parsing for ordinal,
long-ordinal and Roman output across number variables. Previously, styled digits
outside the explicit page-range-format path could remain unconverted, and an
ordinal term containing markup-like text could be reinterpreted as input markup.
Generated terms now enter as literal text. Ordinal suffixes retain the last
source digit's font; word/Roman replacements retain the first source digit's
font. Number-list separators retain their own fonts while surrounding padding
is removed. Source values, numeric macro sorting, nonnumeric prose and encoded
tags retain their existing handling. Existing page/locator range decisions and
literal locale delimiters take precedence over general range normalization.

Seven additional Swift Testing regressions exercise rich and plain numeric lists,
source-digit fonts and case protection, literal generated terms, variable-specific
range policies, out-of-range values, nonnumeric and encoded input, numeric
macro sorting, source preservation and HTML/DocBook/LaTeX/native PDF output.
The pinned corpus is unchanged at 783 passed, 53 mismatch, 8 unsupported,
1 unadapted and 0 errors: all 845 observations and report metadata are identical.
These newly covered combinations are absent from the pinned fixtures; no baseline,
fixture or comparator change is needed. The full Swift suite passes all 1,615
tests.

Numeric eligibility now reads supported input markup and entities consistently
for `is-numeric` and number forms. A styled digit such as `<b>2</b>` previously
received an ordinal/Roman form but could select a style's nonnumeric branch.
It now selects the numeric branch. Nonnumeric prose, encoded tags and unknown or
malformed markup remain nonnumeric, with no second markup/entity interpretation.
Normal numeric output, including an omitted `form` attribute, now follows rich
input parsing too, retaining zero padding and source digit/separator fonts.
Range normalization and literal localized conjunctions keep their existing rules.

Two further Swift Testing regressions exercise numeric conditions across edition,
volume, page and locator variables; rich/decoded versus literal/malformed input;
source preservation; default/explicit numeric forms; leading zeros and separator
fonts; and literal symbols containing digits, markup-like text and entities.
The publication-backend regression now takes its Roman-output branch through
`is-numeric`, checking HTML, DocBook, LaTeX and native PDF. The pinned corpus
remains at 783 passed, 53 mismatch, 8 unsupported, 1 unadapted and 0 errors;
all 845 observations and metadata are identical. No baseline, fixture or
comparison-rule changes are needed. The full Swift suite passes all 1,617 tests.

Personal-name `comma-suffix` flags now honor Boolean, numeric-1 and string
true/1 encodings consistently with existing `parse-names` and date `circa`
flags. Previously only the Boolean encoding supplied the comma. A shared bounded
flag reader preserves the established parsing/date behavior; it does not apply
general string or nonzero-number truthiness. Explicit false flags remain
independent of inferred legacy suffix syntax, and source fields retain their
original values and JSON types.

Repeated-author identity now canonicalizes equivalent true flags and ignores a
comma hint when no suffix exists. This keeps repeat markers stable across flag
encodings and avoids treating a meaningless comma hint as a personal-name
component on a family-only institution. Actual comma/no-comma suffix choices
remain distinct. Five additional Swift Testing regressions cover accepted and
false/unsupported flags, JSON round trips, suffix-rescue precedence, all four
repeat-name rules, citation-session edits, source preservation and HTML, DocBook,
LaTeX and native PDF output. The pinned corpus remains at 783 passed,
53 mismatch, 8 unsupported, 1 unadapted and 0 errors; all 845 observations and
metadata are identical. No baseline, fixture or comparator changes are needed.
The full Swift suite passes all 1,622 tests.

Structured personal names now honor an explicit `static-ordering` flag. This
keeps the family first without applying a style's inversion separator or
non-dropping-particle demotion. Romanized names retain ordinary spacing and
style-controlled initialization; existing native-script CJK recognition retains
its separate unspaced/uninitialized behavior. Particles, suffixes and name-part
fonts/affixes are preserved, and short form retains the family selection.
No processor-locale order guessing or multilingual transliteration is added.

Direct and macro sorts keep non-dropping particles with a fixed-order family's
primary key. Repeat-name identity canonicalizes equivalent true encodings,
distinguishes order-changing hints, and ignores hints that do not alter an
already recognized CJK name's order. Given-name disambiguation and citation
session edits retain the fixed order. Seven additional Swift Testing regressions
cover true/false flags, initialization, short form, native/literal names,
particles/suffixes and part formatting, direct/macro sorts in both directions,
all four repeat-name rules, disambiguation/session edits, source preservation
and HTML, DocBook, LaTeX and native PDF output.

The pinned fixtures contain no explicit static-order flags. The corpus remains
at 783 passed, 53 mismatch, 8 unsupported, 1 unadapted and 0 errors; all 845
observations and metadata are identical. No baseline, fixture or comparator
changes are needed. The full Swift suite passes all 1,629 tests.

Year-only structured dates now accept explicit named seasons such as
`"season": "Trinity"`, following the legacy CSL-JSON literal-season convention.
Previously these records failed season validation. The label occupies the
selected month part without locale translation, numeric coercion, markup parsing
or entity decoding. Month-part fonts, casing, period stripping and affixes still
apply. Numeric indices retain their existing localized season terms, and actual
calendar months and explicit literal dates keep precedence. Empty labels,
out-of-range integer indices and malformed value shapes remain errors.

Named seasons keep year-only chronological precision in direct/macro sorts and
work in finite, repeated-endpoint, mixed-precision and explicit-open ranges.
No calendar month or hemisphere-specific position is invented. Six additional
Swift Testing regressions cover month forms, locale independence, literal text
and part styling, precedence and validation, finite/open range boundaries,
direct/macro sorting in both directions, citation sessions, unchanged source
metadata and HTML, DocBook, LaTeX and native PDF output. The pinned corpus
remains at 783 passed, 53 mismatch, 8 unsupported, 1 unadapted and 0 errors;
all 845 observations and metadata are identical. No baseline, fixture or
comparison-rule changes are needed. The full Swift suite passes all 1,635 tests.

Structured two-ended date ranges now recognize padded all-zero bounds such as
`[0,0]` and `[0,0,0]`, including string zeros, alongside the existing `[0]`.
Previously the padding reached month/day validation and failed. Display, part
selection, literal range delimiters, chronological sort keys and entirely unknown
ranges now share the same open-bound interpretation. Standalone year zero stays
finite, and nonzero components do not become an unknown bound.

Date endpoint preparation now preserves legacy trailing empty optional fields
while rejecting noninteger components, empty years and interior empty fields.
Rendering and direct date sorting use the same validated components instead of
silently dropping values and shifting their positions or open-bound meaning.
This deliberately tightens the former behavior for a nonnumeric structured year,
which could previously disappear into empty output; raw/literal prose support is
unchanged, and populated malformed parts do not fall back to raw prose.
The normalized view leaves imported arrays intact and gives year-only precision
to legacy empty-month/day records, including their explicit season fallback.

Six additional Swift Testing regressions cover numeric/string padding, source
preservation, trailing empty fields, entirely unknown ranges, standalone zero,
malformed inputs in rendering and direct/macro sorts, ascending/descending
unbounded ordering, citation sessions, named-season ranges and HTML, DocBook,
LaTeX and native PDF output. The pinned corpus remains at 783 passed,
53 mismatch, 8 unsupported, 1 unadapted and 0 errors; all 845 observations and
metadata are identical, including `date_EmptyStrings`. No baseline, fixture or
comparison-rule changes are needed. The full Swift suite passes all 1,641 tests.

The complete US-English locale vocabulary is now bundled unchanged at the same
pinned locale revision as the other languages. It supplies missing standard
contributor-role nouns, plurals and verb forms, type terms and reference
vocabulary without requiring external locale XML. Existing project-authored
core spellings, plural fallbacks and date templates retain priority for
compatibility; explicit locale XML and in-style units continue to override each
supplied definition normally. The complete base also fills missing units beneath
other locale files and simple unbundled language selections.

`locales-en-US.xml` has SHA-256
`ac864c7c21166b4390d82c31792cdc509400727fa0060b43d8aa17e07f9cb079` and retains
its upstream translator credits and CC BY-SA 3.0 notice. The locale README and
root README document provenance/licensing, and all 28 bundled locale files match
the updated SHA256SUMS manifest. No third-party parser or processor code is added.

Six additional Swift Testing regressions cover role forms and contextual name
labels, verb fallback, type/reference vocabulary, unknown-term errors, partial
locale files, language aliases, explicit empty/style overrides, preserved core
June/era spellings, higher-priority explicit replacements, instance isolation,
citation sessions, source preservation and HTML, DocBook, LaTeX and native PDF
output. The full Swift suite passes all 1,647 tests. The corpus remains at
783 passed, 53 mismatch, 8 unsupported, 1 unadapted and 0 errors; all 845
observations and report metadata are identical. No baseline, fixture or
comparison-rule changes are needed.

The automatically recognized four-term CSL 1.0 ordinal scheme now selects a
target noun/month's grammatical-gender variant before its neuter fallback.
Previously the first matching term name was used regardless of gender, making
output depend on XML declaration order and potentially selecting another
gender's suffix. Explicitly empty matching variants stop fallback; missing
variants with no neuter definition add no suffix. Last-digit and teen routing
remain unchanged. Date ordinals, number ordinals and long-ordinal fallback beyond
10 share the corrected selection, without adding a processor compatibility mode.

Four additional Swift Testing regressions exercise gender and declaration-order
independence, neuter/missing/empty fallbacks, month genders, the first-day-only
date option, long-ordinal fallback, rich-digit fonts, source preservation and
HTML, DocBook, LaTeX and native PDF output. The pinned corpus remains at
783 passed, 53 mismatch, 8 unsupported, 1 unadapted and 0 errors; all 845
observations and report metadata are identical. No baseline, fixture or
comparison-rule changes are needed. The full Swift suite passes all 1,651 tests.

Converted zero-padded numeric values now preserve the formatting of retained
source digits. Removing padding is recorded separately from ordinal suffix and
word/Roman replacements, so discarded leading zeros do not supply their font.
For example, `0<b>2</b>` renders as bold `2nd`; long ordinals and Roman forms
inherit the first retained digit's formatting. This composes with existing page
range abbreviation, case protection and literal locale-generated suffixes.
Numeric forms, nonnumeric/overflow values and Roman values outside its conversion
range keep their original padding and rich formatting. Source records remain
unchanged.

Four additional Swift Testing regressions cover mixed digit fonts, multiple/all
zero padding, long-ordinal fallback, Roman conversion, literal locale suffixes,
case protection, page ranges, conversion boundaries, citation sessions and HTML,
DocBook, LaTeX and native PDF output. The pinned corpus remains at 783 passed,
53 mismatch, 8 unsupported, 1 unadapted and 0 errors; all 845 observations and
report metadata are identical. No baseline, fixture or comparison-rule changes
are needed. The full Swift suite passes all 1,655 tests.

Personal-name apostrophe normalization now runs after input entity decoding,
over visible rich text and before initialization, name-part case formatting and
quote pairing. Previously it edited raw field strings, so encoded apostrophes
and apostrophes isolated in font spans could miss the existing display policy.
`O&#39;Vale`, `O&apos;Vale` and `O<b>'</b>Vale` now use the same typographic
apostrophe as `O'Vale`, retaining the apostrophe's own font. Case-protection
positions, combining marks, explicit particles/suffixes and initialization remain
scoped to their original content. Literal institutions, numeric apostrophes,
literal tag spellings, one-pass entity decoding and caller-owned records retain
their established behavior. Comparison keys remain independent of typography.

Six additional Swift Testing regressions exercise equivalent entity spellings,
natural/inverted display, rich boundaries and combining marks, case protection,
initialization, explicit particles and suffixes, literal institutions, escaped
tag/ampersand handling, direct/macro sorts, given-name disambiguation, citation
sessions and HTML, DocBook, LaTeX and native PDF output. The pinned corpus remains
at 783 passed, 53 mismatch, 8 unsupported, 1 unadapted and 0 errors; all 845
observations and report metadata are identical. No baseline, fixture or
comparison-rule changes are needed. The full Swift suite passes all 1,661 tests.

Mixed-precision finite date ranges now honor the largest differing rendered
part's `range-delimiter`, as equal-precision ranges already do. Previously the
unequal-precision branch always inserted an en dash. For example, a custom year
delimiter can render `2000 / 2001-5`; when the years match, the month's delimiter
instead renders `2000 through 2000-5`. Both endpoints retain their full available
fields. Localized template rules, date-call overrides, display order, literal
and explicitly empty delimiters and date-part formatting follow the shared
selection. Default en-dash rendering, empty partial-output suppression, raw-date
projection and chronological sort keys retain their established behavior.

Five additional Swift Testing regressions exercise year/month/day differences,
both precision orders, localized templates and overrides, part fonts, literal
and empty delimiters, partial/default output, raw projection, direct/macro sorts,
citation sessions, source preservation and HTML, DocBook, LaTeX and native PDF
output. The pinned corpus remains at 783 passed, 53 mismatch, 8 unsupported,
1 unadapted and 0 errors; all 845 observations and report metadata are identical.
No baseline, fixture or comparison-rule changes are needed. The full Swift suite
passes all 1,666 tests.

Mixed-precision date ranges now render shared selected parts once when their
only differences occur in omitted parts. A year-only view of
`[[2000], [2000, 5]]` renders `2000`, and a year/month view of
`[[2000, 5], [2000, 5, 2]]` renders `May 2000`, matching the existing behavior
for equal-precision ranges with shared selected parts. The same selection works
in either endpoint order, localized date templates and explicit date-part rules.
When selected values differ, both available endpoints and their custom range
delimiter remain. Part fonts and affixes apply once to a shared selected value.
The original range is retained for source preservation and chronological keys,
including range-after-single ordering and projected macro keys.

Five additional Swift Testing regressions exercise year/month selection,
reversed precision, season codes, localized numeric/text formats, styled affixes,
raw projection, legacy trailing empty fields, direct/macro sorts, citation
sessions and HTML, DocBook, LaTeX and native PDF output. The pinned corpus remains
at 783 passed, 53 mismatch, 8 unsupported, 1 unadapted and 0 errors; all 845
observations and report metadata are identical. No baseline, fixture or
comparison-rule changes are needed. The full Swift suite passes all 1,671 tests.

Season-only date sort macros now produce empty keys when no selected
chronological component remains after ignoring seasons. Previously month-only
macros produced artificial zero-valued date keys, placing seasonal entries
before calendar months in ascending sorts and separating them from other missing
keys. Named seasons and both numeric season-code families now join missing keys
at the end in either direction; secondary keys and source-order stability apply
normally. The same check excludes season-associated day components and prevents
open-bound tags from inventing a populated key. Year-based keys, standalone year
zero and ranges with a selected calendar endpoint retain their existing keys.
Composite macros retain their other populated components, and rendered seasonal
dates remain unchanged.

Five additional Swift Testing regressions exercise both directions, numeric and
named seasons, selected days, open bounds, standalone year zero, mixed calendar
endpoints, secondary/stable ordering, year-based keys, composite macros, source
preservation, citation sessions and HTML, DocBook, LaTeX and native PDF output.
The pinned corpus remains at 783 passed, 53 mismatch, 8 unsupported, 1 unadapted
and 0 errors; all 845 observations and report metadata are identical. No baseline,
fixture or comparison-rule changes are needed. The full Swift suite passes all
1,676 tests.

Dates containing only `circa` metadata now render as empty without requiring
an explicit `date-parts: []`. The same applies when absent date parts accompany
empty `raw`/`literal` strings. Previously a metadata-only object could abort
rendering even though its equivalent with an empty parts array was supported.
The flag retains its original source-presence and uncertainty semantics while
supplying no invented date, part affixes or descriptive-group output. Empty
substitutes allow a later fallback, and direct/macro sorts use missing keys.
Nonempty raw/literal and structured dates retain their normal precedence;
malformed representations, unknown date shapes and season-only objects without
a year still fail explicitly. Imported values and their JSON types are preserved.

Five additional Swift Testing regressions exercise all six date variables,
true/false and other flag representations, empty representations, localized
text/numeric formats, conditional behavior, sorting in both directions,
substitution, malformed inputs, citation sessions and HTML, DocBook, LaTeX and
native PDF output. The pinned corpus remains at 783 passed, 53 mismatch,
8 unsupported, 1 unadapted and 0 errors; all 845 observations and report metadata
are identical. No baseline, fixture or comparison-rule changes are needed.
The full Swift suite passes all 1,681 tests.

Compact finite date ranges now compare endpoint precision over the selected
date parts, rather than over every stored component. An omitted day no longer
prevents a shared year from appearing once: a year/month selection of
`[[2000, 5], [2000, 6, 2]]` renders `May–June 2000`, with the same fonts,
affix trimming and range-delimiter rules as the equivalent year/month endpoints.
This works in either endpoint order, localized text/numeric selections and
structured season codes. A missing selected part still keeps both endpoints'
full available fields, and a full-date request retains the supplied day.
Source records and direct/macro chronological keys retain their original meaning.

Five additional Swift Testing regressions exercise both precision orders,
shared/differing years, localized selections and overrides, season codes, fonts,
literal delimiters and affixes, truly unequal selected precision, raw projection,
chronological sort precision, citation sessions and HTML, DocBook, LaTeX and
native PDF output. The pinned corpus remains at 783 passed, 53 mismatch,
8 unsupported, 1 unadapted and 0 errors; all 845 observations and report metadata
are identical. No baseline, fixture or comparison-rule changes are needed.
The full Swift suite passes all 1,686 tests.

To target the pinned historical conformance suite's page punctuation, the
adapter now explicitly selects `CSLStyle.PageRangeNormalization.always`.
The reusable library option normalizes page-range delimiters even without a
`page-range-format`, using the existing range engine, locale terms, rich-text
preservation and literal/escaped identifier rules. It does not abbreviate or
expand endpoints unless the style requests a range format. Current CSL behavior
remains the default (`.whenFormatted`), and issue/title fields, locators, first
page extraction, numeric conditions, source records and sort keys keep their
existing policies. All original initializer signatures remain available.

This resolves 17 existing upstream output mismatches and corrects page
punctuation in `fullstyles_ABdNT`, whose remaining difference is an issue range.
The suite reaches 800 passes, 36 mismatches, 8 unsupported, 1 unadapted and
0 errors. All 783 previous passes remain passes. The reviewed baseline records
those 18 changed observations; fixture bytes and the comparison algorithm are
unchanged. The remaining cases continue to be reported as failures to address.

Four additional library regressions cover opt-in/default isolation, explicit
formats, shortened endpoints, ordinal/numeric page forms, rich fonts, opaque
locale delimiters, escapes and affixes, non-page fields, direct/macro sorts,
source preservation, citation sessions and every publication backend. An
additional adapter regression verifies that the historical page behavior runs
inside the formatter and that wrong dash punctuation still fails comparison.
The full Swift suite passes all 1,691 tests, and a fresh normal conformance run
matches the reviewed baseline.

The conformance adapter now ports the upstream runner's registration protocol:
missing item IDs use its JavaScript `"undefined"` cache key, the last record wins
for duplicate keys, and deduplicated registration retains the last occurrence's
position. Production imports still require valid explicit IDs. Null, empty and
control-character IDs remain rejected, and retained records retain normal type
validation. The adapter follows the
[runner cache](https://github.com/Juris-M/citeproc-test-runner/blob/b1e72d5cb1363b7f4abbe1f6546c9e2c443db726/lib/sys.js)
and [registry](https://github.com/zotero/citeproc-js/blob/faa2816a94bf2d7e2c03fa9cecad298622ac86d8/src/registry.js)
semantics without copying or executing their code. Three newly adapted fixtures
pass; two expose previously hidden apostrophe-rendering mismatches.

The adapter also supplies a project-authored historical English locale overlay
through the ordinary locale XML API for `en`/`en-US`. Singular short translator
and editor/translator terms use `tran.` and `ed. & tran.`, with their existing
plural forms. In-style overrides still win, other locales are unchanged, and
normal library English terms retain their current spellings. This resolves three
additional name/role-label mismatches. Fixture input/style bytes and the HTML
comparison rules remain unchanged.

The suite reaches 806 passes, 35 mismatches, 3 unsupported, 1 unadapted and
0 errors, retaining all 800 previous passes. Three adapter regressions cover
registration handles, numeric/string duplicate keys, replacement order,
collisions and retained validation. Two more cover historical term data,
plurality, in-style override precedence and isolation from other languages and
normal library defaults. All 17 adapter tests pass.

The pinned suite now explicitly selects four independent historical input
options: rich style literals, unmatched prose apostrophes, literal number markup
and case-protecting nodecor spans. These are reusable `CSLStyle.InputOptions`,
not fixture-name exceptions or comparator changes. Balanced quotes are handled
before unmatched apostrophes, so custom locale quote terms remain unchanged;
numeric measurement marks and literal tag attributes stay literal. Number markup
has one entity decode, and generated locale terms are never reparsed as tags.
All existing style initializer signatures and current defaults remain available.

This resolves seven existing mismatches: `bugreports_SingleQuote`,
`flipflop_ApostropheInsideTag`, `flipflop_BoldfaceNodeLevelMarkup`,
`flipflop_ItalicsWithOkAndTextcase`, `flipflop_NumericField`,
`flipflop_QuotesInFieldNotOnNode` and `flipflop_StartingApostrophe`.
The suite reaches 813 passes, 28 mismatches, 3 unsupported, 1 unadapted and
0 errors, retaining all 806 previous passes. Five additional library regressions
cover independent opt-ins and default isolation, bounded markup/entity behavior,
paired/custom quotes, measurements, case/font resets, generated terms, source
preservation, citation sessions and every publication backend.

Default fixture citation clusters now follow bibliography-sorted registry
order, matching the upstream runner's construction when neither explicit clusters
nor transactions are supplied. Explicit citation lists retain their given order.
The formatter shares its existing input preparation and registration-sort path
with an internal order-only query; obtaining registry order does not render an
unused bibliography body. Public document formatting retains the same sorting
and numbering algorithm.

This resolves `bugreports_ChicagoAuthorDateLooping` and
`disambiguate_InitializeWithButNoDisambiguation`, reaching 815 passes,
26 mismatches, 3 unsupported, 1 unadapted and 0 errors. All 813 previous passes
remain passes. Two adapter regressions cover implicit versus explicit citation
order and unused bibliography-body validation; all 19 adapter tests pass.
The full Swift suite passes all 1,703 tests, and a fresh normal conformance run
matches the reviewed baseline.

Historical title/sentence casing is now independently available through
`CSLStyle.InputOptions.historicalTextCase`. Its uppercase-title preservation,
lone-Greek-symbol handling, one-letter capitalization boundaries and sentence
rules follow the [reference formatter's behavior](https://github.com/zotero/citeproc-js/blob/faa2816a94bf2d7e2c03fa9cecad298622ac86d8/src/formatters.js),
implemented in the existing semantic/scalar casing pipeline. Sentence casing
preserves the first word's internal case, capitalizes its initial and lowercases
subsequent unprotected text. Rich styles, protected-case offsets and language
eligibility retain their existing handling. No reference processor code is copied.

Callers can also supply `additionalTitleStopWords`, separately from the input
option. Entries are canonicalized to lowercase with normalized apostrophes;
compound phrases use the existing title-word matching. The conformance profile
supplies the historical English addition `about` as caller data. The bundled
MIT stop-word constant and ordinary library defaults are unchanged. Existing
style initializer signatures remain available, including function references.

This resolves six mismatches: `bugreports_UndefinedNotString`,
`textcase_CapitalsUntouched`, `textcase_LastChar`, `textcase_NonEnglishChars`,
`textcase_SentenceCapitalization` and `textcase_SkipNameParticlesInTitleCase`.
The suite reaches 821 passes, 20 mismatches, 3 unsupported, 1 unadapted and
0 errors, retaining all 815 previous passes. Five additional Swift Testing
regressions cover independent defaults, uppercase/acronym titles, punctuation,
one-letter suffixes, lone versus word-initial Greek letters, accented Latin,
protected sentence text, caller data, rich/language scopes, source preservation,
citation sessions and every publication backend.

### Completing the pinned historical fixture profile

The conformance profile additionally enables three public input options. They
are opt-in; production callers retain current CSL behavior unless they select
the historical profile explicitly.

- `privateLocaleFallback` accepts well-formed private-use payloads on known
  language or language/region bases, loads the bundled base and preserves the
  complete requested tag. Payloads are opaque: this does not implement custom
  collation or transliteration. Malformed payloads and unsupported complex bases
  still require explicit locale XML. Inline generic, language, base and full-tag
  overrides retain their specificity. This follows the fallback principle in
  [BCP 47 lookup](https://www.rfc-editor.org/rfc/rfc4647#section-3.4).
- `noteFieldDirectives` imports newline-separated legacy metadata directives
  from a derived copy of `note`. Recognized name fields accept literal names or
  `family || given`, accumulating repeated name directives. Date fields feed the
  existing bounded raw-date parser. Explicit populated metadata wins, except
  legacy date/type overrides; identifiers cannot change. Consumed lines are
  removed only from the derived note. Ordinary prose, malformed name directives
  and explicit existing name arrays remain intact. Inline brace directives are
  not part of this bounded newline import grammar.
- `historicalFormatting` preserves the old processor's calendar and presentation
  conventions: extra season codes, omitted invalid calendar components, compound
  ordinal/page numbers, numeric field range delimiters, labelled locator
  suppression, guillemet spacing, whitespace-only empty locale terms, four
  historical modifier-letter superscripts, citation-label suffix consumption,
  empty editor/translator label handling, repeated-name role labels, margin-body
  trailing spaces and citation grouping. Speculative name expansion after a
  conditional can resolve the next-condition decision without changing printed
  names, matching the old processor's priority behavior.

Historical citation sessions also retain number and name-disambiguation
metadata dependencies. A renumbered collapsed range can require an update even
when its visible endpoints stay identical. Note styles with conditional
ambiguity rules invalidate affected citations when occurrence counts cross the
single/subsequent threshold. Current sessions keep their minimal visible-change
notifications. Snapshot metadata comes from the same formatter evaluation as the
rendered result; no external processor or second rendering pass is used.

The historical profile preserves semantic baseline-reset nodes through publication.
Normal HTML, DocBook, LaTeX and native PDF still resolve them to ordinary baseline
text. An explicit `HtmlInlineRenderer(historicalCSLAlignment: true)` export policy
reproduces the old CSL HTML spelling, including its nonstandard
`<span style="baseline">` wrapper, for exact archival comparisons. It is not the
normal document renderer's default. No expected output, upstream fixture,
comparison rule or fixture hash is changed.

The hybrid upstream fixture containing both a static citation snapshot and an
edit stream now uses the edit stream as authoritative. Both supplied structures
are validated; the snapshot cannot replace incremental history or change markers.
Unknown transaction properties remain rejected. This is a documented adapter
precedence rule, not a fixture-ID exception.

The input and update conventions were reviewed against the pinned
[reference processor](https://github.com/zotero/citeproc-js/tree/faa2816a94bf2d7e2c03fa9cecad298622ac86d8),
including its note import, conditional priority, registry renumbering and
citation-count invalidation behavior. The Swift implementation is project-authored;
no processor source, additional word list or executable is bundled.

The reviewed historical-profile run matches all **845 of 845** pinned fixtures,
with zero mismatches, unsupported inputs, unadapted protocols or unexpected
errors. The full project test run passes all 1,724 tests, including 21 new
regressions for casing, locale selection, metadata import, historical formatting
and session dependencies. This is coverage of that pinned historical corpus,
not a claim that every current CSL style or extension is implemented.

Upstream fixtures are not bundled as package/runtime resources.

Run `swift test --filter AsciiDocBibliographyTests` with the native PDF build
libraries installed. `scripts/native-pdf/run.sh` additionally exports the CSL
specimens to `output/pdf/native-pdf/`: category, author-date, citation-only note, and
contributor-label PDF, HTML, and DocBook files plus layout metrics. The normal CLI accepts the same input:

```sh
swift run asciidoc-swift html --xad Tests/AsciiDocBibliographyTests/Resources/csl-specimen.adoc -o csl.html
swift run asciidoc-swift docbook --xad Tests/AsciiDocBibliographyTests/Resources/csl-specimen.adoc -o csl.xml
swift run asciidoc-swift pdf --engine native Tests/AsciiDocBibliographyTests/Resources/csl-specimen.adoc -o csl.pdf
```
