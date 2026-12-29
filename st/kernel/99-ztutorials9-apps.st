"Assistant pages on grammars, regular expressions, data formats, dates and calendars, the
 spreadsheet, slides, interface texts, widgets and layouts, the native GUI and the object database
 server. English tutorials; every source below is shown, run and tested without a copy."

"grammar of the grammars tutorial: arithmetic with left recursion (left associative)"
Grammar subclass: TutorialCalcGrammar [
  TutorialCalcGrammar class >> grammar [ ^'
expr   = expr:a sp "+" term:b -> [a + b]
       | expr:a sp "-" term:b -> [a - b]
       | term
term   = term:a sp "*" fact:b -> [a * b]
       | fact
fact   = sp <[0-9]+>:s -> [s asNumber]
       | sp "(" expr:e sp ")" -> [e]
sp     = [ \t\n]*
' ]
]

"grammar of the grammars tutorial over structured input: evaluates tagged arrays"
Grammar subclass: TutorialTreeGrammar [
  TutorialTreeGrammar class >> grammar [ ^'
tree = {#plus tree:a tree:b} -> [a + b]
     | {#times tree:a tree:b} -> [a * b]
     | :n ?[n isInteger] -> [n]
' ]
]

Eval [ TutorialCalcGrammar compileGrammar. TutorialTreeGrammar compileGrammar ]

Eval [
  | example other page |
  example := TutorialExample id: #grammarCalc title: 'Parse arithmetic with a PEG grammar'
    source: '{TutorialCalcGrammar parse: ''(1 + 2) * 3''.
 TutorialCalcGrammar parse: ''10 - 2 - 3''.
 TutorialCalcGrammar parse: ''2 * 3'' rule: #term.
 TutorialCalcGrammar matches: ''1 +''.
 TutorialCalcGrammar parse: ''1 +'' ifFail: [:error | {error line. error column. error expected size}]}'
    check: [:value :session | value = #(9 5 6 false #(1 4 3))].
  example browse: Grammar class selector: #parse:ifFail:.
  other := TutorialExample id: #grammarTree title: 'Read structured input: a tree of arrays'
    source: '{TutorialTreeGrammar parse: #(#(#plus #(#times 2 3) 4)).
 TutorialTreeGrammar matches: #(#(#plus 1 #two)).
 TutorialCalcGrammar grammarTree class.
 TutorialCalcGrammar generatedSources notEmpty}'
    check: [:value :session | value = {10. false. GrammarDef. true}].
  other browse: TutorialTreeGrammar class selector: #grammar.
  page := TutorialPage id: #grammars title: 'Grammars: PEG parsers in the style of OMeta' topic: 'Language'
    text: 'A grammar is a subclass of Grammar whose class method grammar answers the rules as text.
Browse TutorialCalcGrammar: each rule is name = choice; a | b tries alternatives in order,
e:x binds the value of e to x, <e> captures the consumed text, [0-9] is a character class,
"+" a literal; a star or a plus after an element repeats it (zero or one or more times, answering
an OrderedCollection), a question mark makes it optional, and -> [code] computes the value of a
sequence in ordinary Smalltalk. The first rule is the default one. Left recursion such as expr = expr "+"
term is supported and associates to the left, as 10 - 2 - 3 shows.

Every rule is compiled into a real method (the grammar is compiled on first use and recompiled
when its text changes), so the Debugger, the profiler and the JIT treat it like any other code.
A subclass inherits rules and may redefine them; ^name calls the rule of the superclass, and
foreign(G, #rule) borrows a rule of another grammar. Predefined rules include spaces, letter,
digit, token(''x'') and end.

parse: answers the value or signals GrammarError (line, column, expected, found); parse:ifFail:
and matches: avoid the exception, parse:rule: starts from another rule. Because the parse is
replayed to build the diagnostic, actions must have no side effects.

A grammar also reads collections: {#plus tree:a tree:b} descends into an element that is itself
an array, :n binds any element and ?[n isInteger] is a semantic predicate. The same tool thus
parses text and rewrites trees. The kernel uses grammars for regular expressions (RegexGrammar),
type annotations (TypeGrammar) and Gherkin features. Inside the grammar string, a quote is
doubled. Define grammars in your own classes; these two belong to the tutorial.'
    examples: {example. other}.
  page prerequisites: #(#basics #objects). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #regexSearch title: 'Search, match and list occurrences'
    source: '| mail digits text |
mail := Regex on: ''[a-z]+@[a-z]+\.org''.
digits := Regex on: ''\d+''.
text := ''a1 b22 c333''.
{mail search: ''write to bob@example.org now''.
 mail fullMatches: ''bob@example.org''.
 (digits allMatches: text) asArray collect: [:pair | text copyFrom: pair first to: pair last - 1].
 (Regex on: ''HELLO'' ignoreCase: true) matches: ''say hello''}'
    check: [:value :session | value = #(#(10 25) true #('1' '22' '333') true)].
  example browse: Regex selector: #allMatches:.
  other := TutorialExample id: #regexTools title: 'Regular expressions in pipes, tests and errors'
    source: '| log |
log := ''ok start'' , String lf , ''error disk'' , String lf , ''ERROR net''.
{log ==> grep: ''^err'' ==> count.
 ((Is matchingRegex: ''^\d+$'') matches: ''2026'').
 [Regex on: ''*a''] on: RegexError do: [:error | error messageText]}'
    check: [:value :session | value = #(1 true 'nothing to repeat at 1 in *a')].
  other browse: Regex class selector: #on:ignoreCase:.
  page := TutorialPage id: #regularExpressions title: 'Regular expressions with Regex' topic: 'Language'
    text: 'Regex is a small backtracking regular expression engine. Regex on: compiles a pattern
(Regex on:ignoreCase: ignores case, Unicode letters included). The pattern language is reduced:
. * + ? alternatives with |, character sets [abc] and [^a-z], anchors ^ and $, the classes \d \w
\s and their negations \D \W \S, \n and \t, and a backslash to protect any other character.
There are no groups, captures, counted repetitions or replacement.

matches: tells whether the pattern occurs anywhere, fullMatches: whether it covers the whole
string. search: and search:from: answer the first occurrence as a pair {start. end} where end is
exclusive (copyFrom: start to: end - 1), or nil; allMatches: answers every occurrence without
overlap. Positions are indexes in the String, which counts bytes: a UTF-8 character is matched
as one character but spans several indexes.

A malformed pattern signals RegexError while compiling, never while matching. The pattern is read
by RegexGrammar, a grammar of the kernel (see the grammars page). Regular expressions appear
elsewhere: grep: in shell pipes filters lines with a Regex (grepFixed: for plain text), the find
command and the text editor search with them, and the matcher Is matchingRegex: checks strings in
tests. For anything structured (nested parentheses, a real language), write a grammar instead.'
    examples: {example. other}.
  page prerequisites: #(#collectionString #shell). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #jsonRoundTrip title: 'Read and write JSON'
    source: '| value |
value := Json parse: ''{"name": "Ada", "langs": ["st", "lisp"], "age": 36, "x": null}''.
{value class. value at: ''langs''. value at: ''x''.
 Json print: value.
 [Json parse: ''{"a": }''] on: JsonError do: [:error | error class]}'
    check: [:value :session | value = {Dictionary. #('st' 'lisp'). nil. '{"age":36,"langs":["st","lisp"],"name":"Ada","x":null}'. JsonError}].
  example browse: Json class selector: #parse:.
  other := TutorialExample id: #csvRoundTrip title: 'Read and write CSV'
    source: '| rows |
rows := Csv parse: ''name,qty'' , String lf , ''"Smith, J",3'' , String lf.
{rows. Csv print: #(#(''a'' ''b,c''))}'
    check: [:value :session | value = {#(#('name' 'qty') #('Smith, J' '3')). 'a,"b,c"' , String lf}].
  other browse: Csv class selector: #parse:.
  third := TutorialExample id: #jsonTyped title: 'Decode JSON with a type as schema'
    source: '| type record |
type := ''{ name -> String; age -> Integer | nil; tags -> Array<Symbol> }'' asType.
record := type fromJson: ''{"name": "Alice", "tags": ["a", "b"]}''.
{record name. record tags. record age. type toJson: record.
 [type fromJson: ''{"name": 3, "tags": []}''] on: TypeDecodeError do: [:error | error path]}'
    check: [:value :session | value = {'Alice'. #(#a #b). nil. '{"age":null,"name":"Alice","tags":["a","b"]}'. #('name')}].
  third browse: Json class selector: #print:.
  page := TutorialPage id: #jsonCsv title: 'Data formats: JSON and CSV' topic: 'Language'
    text: 'Json parse: reads a JSON text into neutral Smalltalk values: objects become a Dictionary
with String keys, arrays an Array, strings a String, numbers an Integer or a Float, true, false
and null the corresponding objects. Json print: writes the canonical text: no blanks and the keys
of every object sorted, so two equal values always print the same. Csv parse: reads RFC 4180
text into an Array of rows, each an Array of Strings (quoted cells may contain commas, quotes
doubled, line ends); Csv print: writes rows back, quoting only when needed.

The readers are bounded (depth 64, 100 000 elements, 4096 digits per number) and only ever
signal JsonError or CsvError, whatever the input: they are safe on data from the network or a
file and are exercised by the fuzzer. A value that has no JSON form (a Symbol key, an infinite
float, an arbitrary object) makes Json print: signal JsonError instead of guessing.

A type can serve as a schema: ''T'' asType fromJson: decodes and checks at once, answering a
TypedRecord for a protocol type or an instance for a class with typed fields; fromCsv: decodes
rows with a header line; toJson: writes back. A mismatch signals TypeDecodeError, whose path
names the faulty field (tags/2 for the second tag). See the gradual types page.

The spreadsheet imports and exports CSV through the same ideas (SheetCsv, separator guessed),
and the object database server, the nodes and the containers use Wire, a binary format, rather
than JSON.'
    examples: {example. other. third}.
  page prerequisites: #(#collectionDictionary #types). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #datesArithmetic title: 'Dates, times and durations'
    source: '| day meeting |
day := Date fromString: ''2026-12-17''.
meeting := DateTime fromString: ''2026-12-17T10:00:00+01:00''.
{day dayOfWeek. (day addDays: 20) printString.
 ((Date fromString: ''2027-01-31'') addMonths: 1) printString.
 day daysUntil: (Date fromString: ''2027-01-01'').
 (meeting + 90 minutes) isoString. meeting asUTC hour.
 (Duration fromString: ''1h30'') = 90 minutes}'
    check: [:value :session | value = #(4 '2027-01-06' '2027-02-28' 15 '2026-12-17T11:30:00+01:00' 9 true)].
  example browse: Duration class selector: #fromString:.
  other := TutorialExample id: #calendarRecurrence title: 'A calendar with a weekly recurrence'
    source: '| work week text |
work := EventCalendar named: ''Work'' color: #green do: [:c |
  c event: ''Review'' at: ''2026-12-17 10:00'' for: 90 minutes.
  c event: ''Holiday'' on: ''2026-12-25''.
  c event: ''Stand-up'' at: ''2026-12-01 09:30'' for: 15 minutes do: [:e |
    e every: #week. e onDays: #(1 3). e until: ''2026-12-31''. e except: ''2026-12-16'']].
week := work occurrencesFrom: (Date fromString: ''2026-12-14'') to: (Date fromString: ''2026-12-20'').
text := work dslString.
{(week collect: [:o | o title]) asArray.
 (week collect: [:o | o start hour]) asArray.
 (EventCalendar fromString: text) dslString = text.
 [EventCalendar fromString: ''Smalltalk halt''] on: CalendarError do: [:error | error class]}'
    check: [:value :session | value = {#('Stand-up' 'Review'). #(9 10). true. CalendarError}].
  other browse: EventCalendar selector: #occurrencesFrom:to:.
  page := TutorialPage id: #datesCalendars title: 'Dates, times and calendars' topic: 'Applications'
    text: 'Date is a day without time: Date fromString: ''2026-12-17'', year:month:day:, today; addDays:,
addMonths: (clamped to the end of a shorter month), daysUntil:, dayOfWeek (1 is Monday), isoString.
Time is a time of day. DateTime is a local time with a fixed offset from UTC: fromString: accepts
''2026-12-17 10:00'' (local offset) or ISO 8601 with an explicit offset, and date, time, hour,
offset, asUTC and isoString give its parts. There are no named time zones nor daylight saving
rules. Duration comes from 90 minutes, 1 hour, 2 days or 1 week, and fromString: also reads
''1h30'' or ''45 min''; adding a Duration to a DateTime answers a new DateTime.

Never compare against the current date in tests: build the dates you need, as here. Date today and
DateTime now read the wall clock, which is virtual in the test harness.

EventCalendar holds events written as messages: event:at:for:, event:on: for a whole day,
event:from:to: for several days, each with a do: variant to add a recurrence (every: #day, #week,
#month or #year, interval:, onDays:, until:, count:, except:) and details (location:, notes:,
tags:, remind:). occurrencesFrom:to: and occurrencesOn: expand recurrences into sorted
CalendarOccurrence objects (whole days first). Edits through addEvent:, moveEvent:by: and friends
can be undone. dslString writes the calendar as Smalltalk text, and EventCalendar fromString:
reads it back without executing anything: only these messages on literals are accepted, anything
else signals CalendarError. asICalendar and fromICalendar: exchange the RFC 5545 format.

The Agenda application (AgendaTool) shows these calendars by month, week, day or agenda, together
with the due dates of tasks from the outlines; calendars are stored as .st files in ~/.st/agenda.'
    examples: {example. other}.
  page prerequisites: #(#numbers #outlines). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #sheetRecalc title: 'Formulas in Smalltalk and recalculation'
    source: '| sheet before |
sheet := Sheet named: ''sales''.
sheet at: ''A1'' put: ''month''; at: ''B1'' put: ''total''.
#(''jan'' ''feb'' ''mar'') doWithIndex: [:month :i |
  sheet at: {i + 1. 1} put: month. sheet at: {i + 1. 2} put: i * 100].
sheet formula: ''(B from: 2 to: 4) sum'' at: ''B5''.
before := sheet at: ''B5''.
sheet at: ''B2'' put: 1000.
sheet formula: ''B5 / 0'' at: ''C5''.
{before. sheet at: ''B5''. (sheet at: ''C5'') class}'
    check: [:value :session | value = {600. 1500. SheetFault}].
  example browse: Sheet selector: #formula:at:.
  other := TutorialExample id: #sheetRows title: 'Sheets from rows, names and objects'
    source: '| sheet table |
sheet := Sheet rows: #(#(1 2 10)).
sheet name: ''rate'' at: ''C1''.
sheet formula: ''A1 + B1'' at: ''A2''.
sheet formula: ''A2 * rate'' at: ''B2''.
sheet formula: ''B3 + 1'' at: ''B3''.
table := Sheet on: #(''a'' ''abc'') columns: {#size. #double -> ''_ size * 2''}.
{sheet asValues copyFrom: 1 to: 2. (sheet at: ''B3'') class. table asValues copyFrom: 2 to: 3}'
    check: [:value :session | value = {#(#(1 2 10) #(3 30 nil)). SheetFault. #(#('a' 1 2) #('abc' 3 6))}].
  other browse: Sheet class selector: #rows:.
  page := TutorialPage id: #spreadsheet title: 'The spreadsheet: cells that are objects' topic: 'Applications'
    text: 'A Sheet is a grid whose cells hold any object; a cell whose input starts with = holds a
formula, an ordinary Smalltalk expression evaluated with the cell as self. Inside a formula, A1 is
the value of a cell, A the whole column as a collection (A sum, A max, A select: [...]),
A from: 2 to: 5 part of a column, (A to: C) from: 1 to: 10 a rectangle, A here the cell of column A
on the same row, and a lowercase name declared by name:at: a named cell. Binary operators are
evaluated from left to right, as always in Smalltalk: in A1 + A2 * 10 the addition comes first.

From code: at:put: stores a value, formula:at: a formula, at: answers the computed value;
addresses are ''B5'', #B5 or {row. column}. Sheet rows: builds a sheet from arrays (a string
starting with = becomes a formula), Sheet on:columns: makes one row per object with computed
columns, asValues and asRows read it back. Recalculation is incremental: changing B2 recomputes
only the cells that depend on it. undo, redo, insertRows:at:, sortTop:left:bottom:right:by:descending:
and macro:do: complete the scripting protocol.

An error is a value, a SheetFault, shown in red and propagated to the cells that read it: #ERR for
an exception, #CYCLE for a circular reference, #NOM? for an unknown name, #SYNTAXE, #TEMPS when a
formula runs longer than its time limit. A sheet read from a file is not trusted: its formulas
only see names without authority until you grant full trust.

The Spreadsheet application (SheetTool, Tableur in the French menus; command sheet in the desktop
shell) edits sheets with a formula bar, copies formulas with relative references (Ctrl-D, Ctrl-R),
draws charts ((B from: 2 to: 9) chart is a value too) and reads and writes .sheet and CSV files.
aSheet open shows a sheet built by a script.'
    examples: {example. other}.
  page prerequisites: #(#basics #collections). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #deckBuild title: 'Build a deck of live slides'
    source: '| deck |
deck := Deck title: ''Live objects'' do: [:d |
  d titleSlide: ''Live objects'' subtitle: ''slides that compute''.
  d slide: ''Why'' do: [:s |
    s bullets: #(''formulas in Smalltalk'' ''cells are objects'') reveal: true.
    s text: ''Recalculation is **automatic**.''.
    s notes: ''show A here''].
  d section: ''Demo''.
  d slide: ''Demo'' layout: #twoColumns do: [:s |
    s left: (Sheet rows: #(#(1 2) #(''=A1 + B1''))).
    s right: [:c | c code: ''3 + 4'' live: true. c object: #(3 1 4 1 5) chart]]].
{deck size. (deck slides collect: [:s | s layout]) asArray.
 (deck at: 2) stepCount. (deck at: 2) notes}'
    check: [:value :session | value = #(4 #(#title #content #section #twoColumns) 2 'show A here')].
  example browse: Deck class selector: #title:do:.
  other := TutorialExample id: #deckText title: 'Write a deck as text and read it back safely'
    source: '| deck copy |
deck := Deck title: ''Plan'' do: [:d |
  d slide: ''Steps'' do: [:s | s bullets: #(''read'' ''try'')]].
copy := Deck fromString: deck dslString.
deck removeSlideAt: 1.
deck undo.
{copy dslString = deck dslString. copy isTrusted. deck isTrusted. deck size.
 (deck asMarkdown indexOfSubstring: ''- try'') > 0.
 [Deck fromString: ''Smalltalk halt''] on: DeckError do: [:error | error class]}'
    check: [:value :session | value = {true. false. true. 1. true. DeckError}].
  other browse: Deck selector: #dslString.
  page := TutorialPage id: #slides title: 'Slides: decks of live objects' topic: 'Applications'
    text: 'A Deck is a presentation built with messages. Deck title:do: creates it; titleSlide:subtitle:,
slide:do:, slide:layout:do: and section: add slides. Layouts are #title, #content (the default),
#twoColumns (left: and right:, each an object or a block that adds elements to the column),
#section and #object. Inside a slide, text: takes Markdown (headings, lists, bold, italic, code,
quotes), heading:, bullets: and bullets:reveal: (revealed one by one: each bullet is a
step), code:live: (evaluated when the slide is shown, result below), object: and notes:.

Slides show live objects: a sheet is recalculated, a chart drawn, an outline displayed; any other
object shows its printString. A class of yours can appear on a slide by answering true to
hasSlideView and a view to slideViewIn:.

dslString writes the canonical text and Deck fromString: reads it without executing anything:
only the construction messages on literals (and Sheet rows:, SheetChart values:kind:) are
applied, anything else signals DeckError. A deck read from text is not trusted: its live code is
not evaluated and its sheets compute without authority until you choose to trust it. Edits
(insertSlide:at:, removeSlideAt:, moveSlideAt:by:, edit:) can be undone; asMarkdown and asHtml
export. An outline becomes a deck by asDeck.

The Presentation application (DeckTool, initial X; command deck in the shells) lists the slides,
shows a preview and edits the text of the selected slide (Ctrl-E applies it). F5 presents full
screen from the start, F6 from the selected slide; n shows notes and a timer, b blacks the screen.
A presentation can be broadcast to other viewers through a replicated session.'
    examples: {example. other}.
  page prerequisites: #(#spreadsheet #outlines). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #i18nRegister title: 'Register interface texts and format them'
    source: '| greeting files |
I18n register: #''tutorial.greeting'' english: ''Hello {name}'' french: ''Bonjour {name}''.
I18n register: #''tutorial.files.one'' english: ''{count} file'' french: ''{count} fichier''.
I18n register: #''tutorial.files.other'' english: ''{count} files'' french: ''{count} fichiers''.
self onClose: [
  #(#''tutorial.greeting'' #''tutorial.files.one'' #''tutorial.files.other'')
    do: [:key | I18n catalog removeKey: key ifAbsent: []].
  #(''Bonjour {name}'' ''{count} fichier'' ''{count} fichiers'')
    do: [:text | I18n sources removeKey: text ifAbsent: []]].
greeting := I18n text: #''tutorial.greeting'' arguments: {#name -> ''Ada''}.
files := I18n text: #''tutorial.files'' count: 3.
{I18n locale. greeting. files}'
    check: [:value :session | (value copyFrom: 2 to: 3) = (value first = #fr
      ifTrue: [#('Bonjour Ada' '3 fichiers')] ifFalse: [#('Hello Ada' '3 files')])].
  example browse: I18n class selector: #text:arguments:.
  other := TutorialExample id: #i18nErrors title: 'Plurals, missing parameters and languages'
    source: '{I18n locale. I18n text: #''ui.items'' count: 1.
 [I18n text: #''ui.items.other''] on: TranslationError do: [:error | error messageText].
 [I18n locale: #de] on: TranslationError do: [:error | error messageText].
 I18n languages}'
    check: [:value :session | (value copyFrom: 3 to: 5) = #('missing translation parameter: count' 'unsupported UI language: de' #(#fr #en))
      and: [(value at: 2) = (value first = #fr ifTrue: ['1 élément'] ifFalse: ['1 item'])]].
  other browse: I18n class selector: #text:count:.
  page := TutorialPage id: #i18n title: 'Interface texts in English and French' topic: 'Applications'
    text: 'I18n translates the texts of the user interface: menus, buttons, titles, messages. It never
translates programs, selectors, data or documents. Each text has a stable key, a Symbol such as
#''files.saved''; I18n register:english:french: declares it (English is required and is the
fallback when the French text is missing) and I18n text: answers it in the current language.

Parameters are written {name} in the text and given as associations: I18n text: key arguments:
{#name -> ''Ada''}; a missing parameter signals TranslationError. Plurals use two keys with the
suffixes .one and .other, chosen by I18n text: key count: n, which also passes {count}. An unknown
key displays [missing: key] instead of failing, and is listed by I18n missingKeys.

I18n locale answers #fr (the default) or #en; I18n locale: changes it, tells the desktop to
retranslate its windows (onChange:), and savePreferences keeps the choice in a plain data file.
The desktop does this from the menu Interface / language. The examples do not switch language:
their checks accept the language you use.

In an application, keep stable action identifiers apart from their translated labels and ask
I18n for the label; a button can name its key with translationKey: when the same French word means
two things (Annuler is Cancel in a dialog but Undo for an edit). I18n ui: maps the historical
French labels of the kernel to their keys; do not use it for your own texts. The first example
removes its keys when the session closes, so that reruns start clean.'
    examples: {example. other}.
  page prerequisites: #(#applications). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #widgetsLayout title: 'Lay out views with constraints'
    source: '| column row save pressed |
column := Vertical new.
column add: (Label text: ''Title'') size: (Constraint fixed: 1).
row := Horizontal new gap: 1; yourself.
row add: (ListBox new items: #(''a'' ''b'')) size: (Constraint percent: 30).
row add: TextView new size: (Constraint fr: 1).
column add: row size: (Constraint fr: 1).
save := column add: (Button label: ''Save'').
column bounds: (Rect x: 0 y: 0 width: 40 height: 10).
pressed := OrderedCollection new.
column on: #pressed do: [:message | pressed add: message sender label. message stop].
save press.
{(column children collect: [:view | view bounds height]) asArray.
 (row children collect: [:view | view bounds width]) asArray.
 pressed asArray}'
    check: [:value :session | value = #(#(1 8 1) #(11 28) #('Save'))].
  example browse: Constraint class selector: #fr:.
  other := TutorialExample id: #widgetsDraw title: 'Draw views on an off-screen Screen'
    source: '| column box table screen changes |
column := Vertical new.
box := column add: (Checkbox label: ''Wrap lines'' value: false).
table := column add: (DataTable columns: #(''Name'' ''Size'')) size: (Constraint fr: 1).
table rows: #(#(''kernel'' 270) #(''tests'' 31)).
changes := OrderedCollection new.
column on: #changed do: [:message | changes add: message sender value].
box handleKey: 32.
screen := Screen width: 24 height: 4.
column bounds: screen bounds.
column drawOnScreen: screen.
{changes asArray. screen lines first. screen lines last}'
    check: [:value :session | value = #(#(true) '[x] Wrap lines' 'kernel 270')].
  other browse: Button selector: #press.
  page := TutorialPage id: #widgetsLayouts title: 'Widgets, layouts and view messages' topic: 'Applications'
    text: 'The windows of an application contain views. Containers place their children with
constraints, as in ratatui: Vertical and Horizontal take add:size: with Constraint fixed: n,
percent: p, fr: f (a share of what remains) or auto (the preferred size), bounded by min: and max:;
gap:, align: and justify: control spacing and alignment. Grid, Stack, ScrollView on:, Block
on:title: (a frame), Flow (wrapping rows), Adaptive (side by side or stacked depending on the
width), FormLayout, DockView, Accordion and SplitView cover other arrangements. Setting bounds:
on a container lays out the whole tree, which is how the first example measures it.

Components include Button label:do:, Checkbox, Switch, RadioSet, Select, Input (placeholder:,
validator:), TextArea, TextView, Label, RichLabel markup:, ProgressBar, DataTable columns:, Tree
roots:children:, ListBox, Tabs, Slider, NumberInput, ComboBox, DatePicker, Toolbar and
MarkdownViewer (which displays these tutorials).

Views talk by named messages that bubble up through their parents: emit: #name with: data on one
side, on: #pressed do: [:message | ...] on the other; message sender and message data describe
it, message stop ends its journey. A Button emits #pressed, a Checkbox or an Input #changed.
Keep application state in the application and let views report through messages.

Nothing here needs a running desktop: a Screen width:height: is an off-screen grid of cells,
drawOnScreen: renders a view into it and lines reads the text back, which is how the tests of the
widgets work. Inside a running application only its own process touches its views (sync:, post:,
see the applications page). Colors and attributes come from the theme, by styleKind and
styleState.'
    examples: {example. other}.
  page prerequisites: #(#applications). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #nativeSettings title: 'Read interface settings safely'
    source: '| settings |
settings := UiSettings fromString: ''variant nuit
scale 1.5
codeSize 99
not a setting
menus vertical''.
{settings variant. settings scale. settings codeSize. settings menus. settings theme.
 (UiSettings theme: #platine) = UiSettings new}'
    check: [:value :session | value = {#nuit. 3 / 2. 12. #vertical. #nuit. true}].
  example browse: UiSettings class selector: #fromString:.
  other := TutorialExample id: #nativeDecorations title: 'Decorations: what the native screen paints'
    source: '| column terminal screen |
column := Vertical new.
column add: (Button label: ''OK''); add: (Checkbox label: ''Active'' value: true).
column bounds: (Rect x: 0 y: 0 width: 20 height: 2).
terminal := Screen width: 20 height: 2.
column drawOnScreen: terminal.
screen := Screen width: 20 height: 2.
screen collectDecorations.
column drawOnScreen: screen.
{terminal isDecorating.
 (screen decorations collect: [:d | {d first. d last}]) asArray.
 PixelLook isValid: #check data: #(true #normal).
 PixelLook isValid: #check data: #(42 #normal)}'
    check: [:value :session | value = #(false #(#(#button #('OK' #normal #button)) #(#check #(true #normal))) true false)].
  other browse: PixelLook class selector: #isValid:data:.
  third := TutorialExample id: #nativePixels title: 'Draw in pixels with a text fallback'
    source: '| zone screen terminal pixels |
zone := PixelView draw: [:p |
  p clear: 16rFFFFFF.
  p fill: (Rect x: 4 y: 4 width: 10 height: 6) color: 16rC8102E.
  p frame: (Rect x: 0 y: 0 width: p width height: p height) color: 0].
zone alt: ''a red square''.
zone bounds: (Rect x: 0 y: 0 width: 10 height: 2).
screen := Screen width: 10 height: 2.
screen collectDecorations.
zone drawOn: (Canvas on: screen).
pixels := (screen decorations detect: [:d | d first == #pixels]) last.
terminal := Screen width: 20 height: 1.
zone bounds: terminal bounds.
zone drawOn: (Canvas on: terminal).
{(pixels at: 3) size. PixelLook isValid: #pixels data: pixels. terminal lines first}'
    check: [:value :session | value = #(3 true 'a red square')].
  third browse: PixelView class selector: #draw:.
  page := TutorialPage id: #nativeGui title: 'The native GUI: themes, decorations and pixels' topic: 'Applications'
    text: 'The desktop also runs in a window of its own, in pixels (st --gui=native, and always in the
web page), with the Monolithe theme. Applications do not change: the desktop still draws cells
into a Screen, and the native device paints the changed cells with vector fonts and the colors of
the theme.

What does not fit in cells is a decoration: buttons, check boxes, scroll bars, menus, window
frames, charts. A view notes it on its cells with c decorate: #button rect: r data: {...}, but only
when c isDecorating: a terminal screen collects nothing, so the console desktop pays nothing.
PixelLook paints each kind (PixelLook kinds lists them) over the cells. Decoration data may come
from an application running in another VM, so it is untrusted: PixelLook isValid:data: checks
it, and a new kind declares its encoding, its check and its drawing there.

PixelView draw: [:p | ...] records a small drawing program (fill:color:, frame:color:,
text:x:y:role:size:color:, draw:atX:y:) at the pixel size of its cells; the host replays it at the
real size. alt: or fallback: says what the terminal shows instead. ProseView shows proportional
text. There is no transparency and no rendering primitive: everything is drawn in Smalltalk and
cached.

The settings live in ~/.st/ui-settings, plain key value lines that are read, never evaluated:
variant (platine, nuit, gem), desk, scrollSide, menus, icons, scale, codeSize and motion. A bad
line or value is ignored and the default stays. UiSettings theme: #platine or #nuit applies a
preset; the Preferences application (PreferencesTool, category System, or a right click on the
desktop) edits them live. Tests never compare screenshots: they compare checksums of a simulated
display (DisplaySimulator).'
    examples: {example. other. third}.
  page prerequisites: #(#widgetsLayouts). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #odbStoneClients title: 'Two clients of one commit coordinator'
    source: '| stone writer reader before after |
stone := DbStone on: (self at: #databasePath).
self onClose: [stone isClosed ifFalse: [stone close]].
writer := ObjectDB connect: stone access.
reader := ObjectDB connect: stone access.
[writer transaction: [writer at: #count put: 1].
 reader begin. before := reader at: #count. reader abort.
 writer transaction: [writer at: #count put: 2].
 reader begin. after := reader at: #count. reader abort]
  ensure: [writer close. reader close. stone close].
{writer isRemote. before. after}'
    check: [:value :session | value = #(true 1 2)].
  example prepare: [:session | session prepareDatabase].
  example browse: DbStone class selector: #on:.
  page := TutorialPage id: #odbServer title: 'Object database server: stone, gems and clients' topic: 'Persistence'
    text: 'In file mode every process opens the database directory itself. In server mode, in the
style of GemStone, a commit coordinator (DbStone, the stone) is the only writer of the log;
clients connect to it and gems run code next to the data.

DbStone on: directory opens the database; stone access answers a facet for clients of the same
VM, and stone serviceFor: peer serves a remote node. ObjectDB connect: facet answers a database
that behaves like a file one (sessions, transactions, stubs, queries) but reads and writes no
file. A client sees the state of its last begin: in the example the reader sees 1, then 2 after a
new begin. A commit sends its frame in one round trip; the stone checks every previous version
and every class shape again and refuses a conflicting commit with CommitConflict, so use
transactionRetrying: for concurrent writers. Locks (readLock:, writeLock:), indexes and online
garbage collection are available too.

Gems are child VMs copied from a template already connected and warmed up: DbGemPool on: stone
size: 4 warm: ''[:db | ...]'', then pool run: ''[:db | ...]'' (a transaction, retried after a
conflict) or pool read:. A request is source text: quote it with quotedLiteral, never
printString. Make the container template (VmWorld makeTemplate) before any data of the session.
A standby (DbStandby) can follow the log and take over.

Close what you open: the clients, then the stone. The example uses a fresh tutorial directory and
the Database action of the persistence page still applies to it. Guide: docs/odb-serveur.md.'
    examples: {example}.
  page prerequisites: #(#database). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Button CalendarError Constraint Csv DbStone Deck DeckError Dictionary Duration EventCalendar
  Grammar GrammarDef I18n Json JsonError PixelLook PixelView Regex Sheet SheetFault String TutorialExample
  TutorialLibrary TutorialPage UiSettings"
