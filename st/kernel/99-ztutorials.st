"Parcours anglais ; chaque source ci-dessous est rendue, ouverte et testée sans copie."
Object subclass: TutorialCounter [
  | count |
  value [ ^count ifNil: [0] ]
  increment [ count := self value + 1. ^count ]
  incrementBy: amount [ count := self value + amount. ^count ]
]

Application subclass: TutorialNotes [
  | editor |
  TutorialNotes class >> appName [ ^'Tutorial notes' ]
  TutorialNotes class >> defineActions: a [
    super defineActions: a.
    (a name: #greet label: 'Say hello' do: [:app | app greet]) category: 'Example'
  ]
  TutorialNotes class >> defineKeys: k [ super defineKeys: k. k bind: 'Ctrl-G' to: #greet ]
  start [ super start. editor := TextView new. self open: editor title: self appName ]
  editor [ ^editor ]
  greet [ editor text: 'Hello, Smalltalk!' ]
]

TutorialSession extend [
  NextDirectory := 0.
  prepareVat [
    | vat |
    vat := Vat light: 'Tutorial'.
    self onClose: [vat stop].
    self at: #vat put: vat
  ]
  "un répertoire neuf, propre à la session, sous tutorial-data ; supprimé à la fermeture"
  prepareDirectory [
    | parent path status |
    parent := Platform current tutorialDataPath.
    parent isNil ifTrue: [^TutorialError signal: 'Tutorial data directory unavailable'].
    mkdir parents: parent.
    [NextDirectory := NextDirectory + 1.
     path := parent , '/example-' , NextDirectory printString.
     status := Fs sys: 7 a: path b: nil.
     status = -17] whileTrue.
    status < 0 ifTrue: [^FileError code: status negated path: path].
    self onClose: [(Fs exists: path) ifTrue: [rm tree: path]].
    self at: #directory put: path
  ]
  "un conteneur (VM à part) propre à la session, tué à la fermeture"
  prepareWorld [
    | world |
    world := VmWorld new.
    self onClose: [world kill].
    self at: #world put: world
  ]
  prepareDatabase [ self prepareDirectory. self at: #databasePath put: (self at: #directory) ]
]

Platform extend [
  tutorialDataPath [
    | path |
    path := self uiPreferencesPath.
    ^path isNil ifTrue: [nil] ifFalse: [(Fs dirname: path) , '/tutorial-data']
  ]
]

Eval [
  | example other third page |
  example := TutorialExample id: #precedence title: 'Messages and precedence'
    source: '{3 + 4 * 5. 3 + (4 * 5). ''hello'' size}'
    check: [:value :session | value = #(35 23 5)].
  example browse: SmallInteger selector: #+.
  other := TutorialExample id: #blocks title: 'Blocks, local variables and iteration'
    source: '| total |
total := 0.
1 to: 5 do: [:each | total := total + each].
total'
    check: [:value :session | value = 15].
  other browse: SmallInteger selector: #to:do:.
  third := TutorialExample id: #conditions title: 'Conditions are messages'
    source: '(7 > 3) ifTrue: [''yes''] ifFalse: [''no'']'
    check: [:value :session | value = 'yes'].
  third browse: True selector: #ifTrue:ifFalse:.
  page := TutorialPage id: #basics title: 'Messages, blocks and control flow' topic: 'Language'
    text: 'Everything is an object. A message asks an object to do something: receiver message.
Unary messages run first, binary messages next (left to right), keyword messages last.
Use parentheses when that is not the order you want. A period separates expressions;
the last expression supplies the result. Single quotes delimit strings, #name is a symbol.

A block is code between square brackets. Arguments begin with a colon; local variables go
between vertical bars. Send value to run a block. Booleans choose blocks with ifTrue:ifFalse:.
Select the whole multi-line example before Do it or Print it in a Workspace.
Try changing the upper bound from 5 to 10: the sum becomes 55.'
    examples: {example. other. third}.
  page prerequisites: #(#welcome). TutorialLibrary register: page.

  example := TutorialExample id: #pipeline title: 'Transform, filter and reduce'
    source: '| squares |
squares := (1 to: 6) collect: [:each | each * each].
(squares select: [:each | each even]) inject: 0 into: [:sum :each | sum + each]'
    check: [:value :session | value = 56].
  example browse: Collection selector: #collect:.
  other := TutorialExample id: #dictionary title: 'Look up objects by key'
    source: '| colors |
colors := Dictionary new.
colors at: #sky put: ''blue''.
{colors at: #sky. colors at: #grass ifAbsent: [''unknown'']}'
    check: [:value :session | value = #('blue' 'unknown')].
  other browse: Dictionary selector: #at:ifAbsent:.
  page := TutorialPage id: #collections title: 'Collections: choosing a type and the common protocol' topic: 'Collections'
    text: 'Arrays have fixed size; OrderedCollection grows. Smalltalk indexes start at 1.
Use do: for effects, collect: to transform, select: to filter, inject:into: to reduce.
The first example adds the even squares 4, 16 and 36. Inspect intermediate collections
in a Workspace by selecting just their expressions and choosing Inspect it.

A Dictionary maps keys to values. Symbols make convenient fixed keys; strings are useful for
external data. at:ifAbsent: makes the missing-key behavior explicit. Prefer local variables
while experimenting so your tutorial does not change session globals.

## Choose a collection
- Array: fixed-size slots holding any objects; ByteArray: fixed-size binary bytes.
- String: UTF-8 text; Symbol: an interned, immutable name.
- Interval: a computed numeric range, with a nonzero step.
- OrderedCollection: a growing sequence; SortedCollection: a sequence kept in sorted order.
- Dictionary: key-value lookup; Set: unique values, with no iteration-order guarantee.
- IdentityDictionary and IdentitySet: compare keys or members by == instead of =.
- PList and PVector: immutable sequences, with cheap prepend or indexed updates respectively.
- PMap and PSet: immutable hashed lookup and membership.
- PSortedMap and PSortedSet: immutable ordered lookup, membership and inclusive ranges.

Search a class name or Collections in the Assistant for its own step-by-step page and examples.
Collection, SequenceableCollection, ArrayedCollection and PCollection supply abstract protocols;
create the concrete types above rather than instances of those base classes.

## Shared messages, different results
size, isEmpty, includes:, do:, detect:ifNone:, anySatisfy: and allSatisfy: work across collections.
Do not assume collect: and select: preserve the receiver class: Array collect: returns Array,
but Array select: and Set collect:/select: return OrderedCollection. PMap collect: preserves
its keys. The individual pages describe these differences.

Mutable collections change in place. Persistent collections return versions through copyWith:,
copyAt:put: and related messages: keep the returned value. Persistent does not mean automatically
stored in a database, and shared mutable elements are not frozen by these operations.'
    examples: {example. other}.
  page prerequisites: #(#basics). TutorialLibrary register: page.

  example := TutorialExample id: #counter title: 'State, messages and cascades'
    source: '| counter |
counter := TutorialCounter new.
counter increment; incrementBy: 4.
counter'
    check: [:value :session | value class == TutorialCounter and: [value value = 5]].
  example browse: TutorialCounter selector: #incrementBy:.
  page := TutorialPage id: #objects title: 'Classes, objects and methods' topic: 'Language'
    text: 'A class describes the state and behavior of its instances. TutorialCounter is a small
teaching class in the image. Browse this example to read its actual implementation:
the count instance variable is private state, value supplies the initial zero, and incrementBy:
updates it. A caret returns a value from a method.

The semicolon is a cascade: each following message goes to the same original receiver.
Here increment and incrementBy: both go to counter. Inspect the result to see count = 5;
evaluate self increment in the Inspector and inspect the field again. Each new example session
starts independently. Reset closes only tools created for the example.'
    examples: {example}.
  page prerequisites: #(#basics). TutorialLibrary register: page.

  example := TutorialExample id: #debugSteps title: 'Step through a calculation'
    source: '| first second |
first := 6.
second := first * 7.
second'
    check: [:value :session | value = 42].
  example browse: TutorialCounter selector: #value.
  other := TutorialExample id: #errors title: 'Handle an expected error'
    source: '[1 / 0] on: ZeroDivide do: [:error | #divisionByZero]'
    check: [:value :session | value == #divisionByZero].
  other browse: ZeroDivide selector: nil.
  page := TutorialPage id: #tools title: 'Workspace, Browser, Inspector and Debugger' topic: 'Tools'
    text: 'Open Workspace copies the exact tested source without executing it. Select all of a
multi-line example, then use Ctrl-D (Do it), Ctrl-P (Print it), or Ctrl-O / Alt-I (Inspect it).
This Workspace has a dedicated tutorial receiver named self and does not save tutorial drafts.

Browse navigates the real class browser to a class and method. Inspect runs the example,
checks its expected result, and opens the real Inspector. Debug opens a Workspace and starts
its normal Debug it command, paused at the first line. Use F7 to step in, F5 to continue,
or Escape to abandon; inspect variables as they change. F1 lists the active tool shortcuts.

Errors are objects too. on:do: handles a chosen exception class; do not hide unrelated errors.
The second example handles ZeroDivide and produces the symbol #divisionByZero.'
    examples: {example. other}.
  page prerequisites: #(#objects). TutorialLibrary register: page.

  example := TutorialExample id: #vatSum title: 'Ask a lightweight vat to calculate'
    source: '((self at: #vat) evaluate: ''(1 to: 10) inject: 0 into: [:sum :each | sum + each]'') wait'
    check: [:value :session | value = 55].
  example prepare: [:session | session prepareVat].
  example browse: Vat selector: #evaluate:.
  example tools: #(#vats #browseVat).
  page := TutorialPage id: #vats title: 'Vats, turns and promises' topic: 'Concurrency'
    text: 'A vat owns objects and processes one message at a time in a turn. A lightweight vat
shares the VM heap but has its own queue, name view and selector table. Use it for trusted code;
it is not a memory or time sandbox. Untrusted code belongs in a separate VmWorld.

Preparation creates a tutorial vat and registers stop for cleanup. self at: #vat retrieves it.
evaluate: compiles against its view and returns a Promise. wait is allowed here, outside a turn.
Never wait inside a turn: use then: and catch: to continue asynchronously instead.

The Vats action opens the existing vat tool after running the example. Vat browser shows its
view, shared classes and modules. Shared classes are read-only there. Closing/resetting the
session stops its own vat, not other vats.'
    examples: {example}.
  page prerequisites: #(#collections #tools). TutorialLibrary register: page.

  example := TutorialExample id: #continuation title: 'Compose a promise with a continuation'
    source: '| promise |
promise := (self at: #vat) evaluate: ''21''.
(promise then: [:answer | answer * 2]) wait'
    check: [:value :session | value = 42].
  example prepare: [:session | session prepareVat].
  example browse: Promise selector: #then:.
  example tools: #(#vats #browseVat).
  other := TutorialExample id: #brokenPromise title: 'Observe a failed remote turn'
    source: '[((self at: #vat) evaluate: ''1 / 0'') wait]
  on: BrokenPromise do: [:error | #broken]'
    check: [:value :session | value == #broken].
  other prepare: [:session | session prepareVat].
  other browse: BrokenPromise selector: nil.
  other tools: #(#vats #browseVat).
  page := TutorialPage id: #promises title: 'Promise continuations and failures' topic: 'Concurrency'
    text: 'then: schedules a continuation in a later turn, even if a promise is already resolved.
Its result is another promise. Compose work instead of blocking the vat. wait at the outermost
Workspace boundary is convenient for learning, but it is forbidden while executing a turn.

A failed turn breaks its promise. catch: handles failures asynchronously; this host-side
example uses wait and handles BrokenPromise. A broken response does not itself destroy the vat.
Do not treat Promise, FarRef or LightRef as ordinary local objects: an unknown message may be
forwarded. Use their documented protocol and keep local arithmetic inside a continuation.'
    examples: {example. other}.
  page prerequisites: #(#vats). TutorialLibrary register: page.

  example := TutorialExample id: #moduleCounter title: 'Instantiate a private module'
    source: '| module vat |
vat := self at: #vat.
module := VatModule named: ''TutorialModule'' source:
  ''Object subclass: LearningCounter [
    | count |
    next [ count := (count ifNil: [0]) + 1. ^count ]
  ]''.
(vat modules detect: [:each | each module name = module name]
  ifNone: [vat instantiate: module]).
(vat evaluate: ''| counter | counter := LearningCounter new. {counter next. counter next}'') wait'
    check: [:value :session | value = #(1 2) and: [(Smalltalk includesKey: #LearningCounter) not]].
  example prepare: [:session | session prepareVat].
  example browse: VatModule selector: #items.
  example tools: #(#vats #browseVat).
  other := TutorialExample id: #moduleReload title: 'Reload code while preserving a private class'
    source: '| vat module instance before |
vat := self at: #vat.
module := VatModule named: ''TutorialReload'' source:
  ''Object subclass: LearningAnswer [ answer [ ^40 ] ]''.
instance := vat modules detect: [:each | each module name = module name]
  ifNone: [vat instantiate: module].
instance reload: module.
before := instance classNamed: #LearningAnswer.
instance reload: (VatModule named: ''TutorialReload'' source:
  ''Object subclass: LearningAnswer [ answer [ ^42 ] ]'').
{before == (instance classNamed: #LearningAnswer). (vat evaluate: ''LearningAnswer new answer'') wait}'
    check: [:value :session | value = #(true 42)].
  other prepare: [:session | session prepareVat].
  other browse: ModuleInstance selector: #reload:.
  other tools: #(#vats #browseVat).
  page := TutorialPage id: #modules title: 'Modules, private classes and reload' topic: 'Modules'
    text: 'VatModule contains class definitions and extensions, not an Eval script.
Instantiation links its names against the vat view and creates private classes without host
globals. Selectors can be private too: ask the vat to evaluate code using those names.
The first example sends next twice and returns a copied array #(1 2). It looks for the named
module before instantiating it, so rerunning an example does not try to create the classes twice.

Vat browser lets you explore and edit the actual module classes. Reload first compiles the new
module, then updates classes while preserving identity and migrating instance fields by name.
An invalid link fails without partially installing the module.

Important persistence boundary: classes private to a lightweight vat cannot be stored in
ObjectDB or copied as registered data. Vat local instantiate: performs a canonical host
installation instead (global classes, potentially persistent); do not use that just to try code.
Our examples deliberately stay private and are removed when the tutorial vat stops.'
    examples: {example. other}.
  page prerequisites: #(#objects #vats). TutorialLibrary register: page.

  example := TutorialExample id: #databaseRoundTrip title: 'Commit objects and read them back'
    source: '| db reader |
db := ObjectDB open: (self at: #databasePath).
[db transaction: [db at: #person put: #(''Ada'' 42)]] ensure: [db close].
reader := ObjectDB read: (self at: #databasePath).
[{(reader at: #person) at: 1. (reader at: #person) at: 2}]
  ensure: [reader close]'
    check: [:value :session | value = #('Ada' 42)].
  example prepare: [:session | session prepareDatabase].
  example browse: ObjectDB selector: #transaction:.
  example tools: #(#database).
  other := TutorialExample id: #rollback title: 'A failed transaction restores the previous state'
    source: '| db answer |
db := ObjectDB open: (self at: #databasePath).
[db transaction: [db at: #count put: 1].
 [db transaction: [db at: #count put: 2. self error: ''cancel this transaction'']]
   on: Error do: [:error | error messageText = ''cancel this transaction''
     ifFalse: [error pass]].
 answer := db at: #count] ensure: [db close].
answer'
    check: [:value :session | value = 1].
  other prepare: [:session | session prepareDatabase].
  other browse: ObjectDB selector: #transaction:.
  other tools: #(#database).
  page := TutorialPage id: #database title: 'Object database: commits, readers and rollback' topic: 'Persistence'
    text: 'ObjectDB stores an object graph in a directory. The tutorial creates a fresh, exclusive
directory below your Smalltalk preferences; it never opens or changes an existing user database.
Reset removes only that owned example directory, after closing its database tools.

Every write to a persistent object belongs inside transaction: in the same process as its
database session. The root is conveniently used as a dictionary of named objects. A successful
transaction commits durably; a failed transaction rolls back. The second example proves it.

ObjectDB read: creates a read-only snapshot. Always close it: an open reader retains its loaded
objects. References are loaded lazily; do not send arbitrary messages to a DbStub while trying
to inspect its identity. Do not pass persistent objects between process sessions; reopen a view.

The Database action runs the example and opens the real database tool on this directory.
Explore the root, inspect values and use its verification command. The reader is closed before
reset. For conflicting concurrent writers use transactionRetrying: and handle CommitConflict.
Persist canonical host classes, not the private module classes from the previous tutorial.'
    examples: {example. other}.
  page prerequisites: #(#collections #tools #modules). TutorialLibrary register: page.

  example := TutorialExample id: #notes title: 'Launch a real desktop application'
    source: '| app desktop |
desktop := Desktop current ifNil: [Desktop on: (Screen width: 80 height: 24)].
app := TutorialNotes launchIn: desktop.
self onClose: [app sync: [app quit]].
app sync: [app greet].
app'
    check: [:value :session | value sync: [value editor text = 'Hello, Smalltalk!']].
  example browse: TutorialNotes selector: #start.
  page := TutorialPage id: #applications title: 'Build a desktop application' topic: 'Applications'
    text: 'TutorialNotes is a real Application subclass in the image, intentionally absent from
the launcher. Browse its start, defineActions: and defineKeys: methods. start creates a
TextView and opens an application-owned window. The greet action is exposed in its menu;
Ctrl-G is declared once in its keymap. F1 derives shortcut help from these same actions.

Run this example to open Tutorial notes, then use Ctrl-G, type in the editor and try its menus.
In automated tests a private off-screen desktop supplies the same API. Closing/resetting the
session quits this tutorial-owned application without touching your other windows.

Each running application owns a process. Only that process may change its views. Use post:
for asynchronous work, sync: when a caller needs the result, and ToolJob for long calculations.
The compositor must never wait for an application. Keep stable action IDs separate from
translated labels and use I18n for your own interface text.'
    examples: {example}.
  page prerequisites: #(#objects #tools). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Application Array BrokenPromise Collection Dictionary FileError Fs ModuleInstance Object ObjectDB
  Platform Promise SmallInteger Smalltalk TextView True TutorialError TutorialExample TutorialLibrary
  TutorialPage TutorialSession Vat VatModule VmWorld ZeroDivide mkdir rm"
