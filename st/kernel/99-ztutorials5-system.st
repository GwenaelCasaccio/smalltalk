"Système : conteneurs, capacités et miroirs, réflexion, profileur ; parcours anglais, sources uniques exécutées par les tests des tutoriels."
Eval [
  | example other page |
  example := TutorialExample id: #worldEvaluate title: 'Evaluate code in a separate VM'
    source: '| world |
world := self at: #world.
{world evaluate: ''3 + 4''.
 world evaluate: ''Smalltalk at: #TutorialAnswer put: 42''.
 world evaluate: ''Smalltalk at: #TutorialAnswer''.
 Smalltalk includesKey: #TutorialAnswer}'
    check: [:value :session | value = #(7 42 42 false)].
  example prepare: [:session | session prepareWorld].
  example browse: VmWorld selector: #evaluate:.
  other := TutorialExample id: #worldFarRef title: 'Keep objects remote, observe remote errors'
    source: '| world items |
world := self at: #world.
items := (world root evaluate: ''OrderedCollection new'') wait.
items add: 5.
items add: 6.
{items size wait.
 FarRef isFarRef: items.
 [world evaluate: ''1 / 0''] on: WorldError do: [:error | #remoteError].
 world isAlive}'
    check: [:value :session | value = #(2 true #remoteError true)].
  other prepare: [:session | session prepareWorld].
  other browse: FarRef class selector: #isFarRef:.
  page := TutorialPage id: #containers title: 'Containers: a VM per world' topic: 'System'
    text: 'A container, VmWorld new, is a complete VM of its own: its heap, globals, processes and
quotas are separate, and it can die (heap full, time limit, kill) without affecting the host.
This is the boundary for untrusted code; lightweight vats share the heap and are only for
trusted code. A container costs a VM: about 30 ms to create and tens of megabytes.

evaluate: compiles and runs text in the child and answers a copy of the result. The first example
defines a global there: the host never sees it. A failure in the child signals a WorldError here,
and the container stays alive. Values are copied: nil, booleans, numbers, characters, symbols,
strings, byte arrays and arrays.

To keep objects in the child, talk to it with messages: root answers a FarRef, a remote reference to
its bootstrap object, and root evaluate: ''OrderedCollection new'' answers a Promise of another
FarRef. In the second example the collection stays in the child: add: and size are remote sends
answering promises; wait gives a value outside a turn, then: continues inside one, and a message
sent to a reply that has not arrived yet is pipelined without waiting. A remote error breaks the
promise with the class, message and stack of the other side. The child gets no authority from the host unless you offer it an object (offer:) or a
membrane that can be revoked. The Containers application (C in the desktop menu) lists running
containers with their priority, memory and link, and opens a Browser on a container.'
    examples: {example. other}.
  page prerequisites: #(#vats). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #capabilityView title: 'A lightweight vat names only its view'
    source: '| vat |
vat := self at: #vat.
{[(vat evaluate: ''Fs cwd'') wait] on: Error do: [:error | error class name].
 (vat evaluate: ''3 + 4'') wait}'
    check: [:value :session | value = #(#LinkError 7)].
  example prepare: [:session | session prepareVat].
  example browse: Vat selector: #evaluate:.
  other := TutorialExample id: #capabilityGrant title: 'Grant, then revoke, a capability'
    source: '| vat files done results run |
vat := self at: #vat.
files := Capability system attenuateTo: #system.
results := OrderedCollection new.
run := [:block | done := Semaphore new.
  (vat newProcess: [results add: block value. done signal]) resume.
  done wait].
run value: [Fs exists: ''/''].
run value: [files grant: [Fs exists: ''/'']].
files revoke.
run value: [files grant: [Fs exists: ''/'']].
results asArray'
    check: [:value :session | value = #(false true false)].
  other prepare: [:session | session prepareVat].
  other browse: Capability selector: #grant:.
  third := TutorialExample id: #capabilityMirror title: 'Read an object through a read-only mirror'
    source: '| counter mirror |
counter := TutorialCounter new.
counter incrementBy: 5.
mirror := LiveObjectMirror readOnlyOn: counter.
{mirror fieldNames. mirror fieldNamed: #count.
 [mirror fieldNamed: #count put: 9] on: MirrorError do: [:error | #refused].
 counter value}'
    check: [:value :session | value = {#('count'). 5. #refused. 5}].
  third browse: LiveObjectMirror selector: #fieldNamed:put:.
  page := TutorialPage id: #capabilities title: 'Capabilities and mirrors' topic: 'System'
    text: 'Authority is something you hold, not something you are. Code running in a lightweight vat
can name only what its view contains: in the first example Fs is not in the view, so compiling
text that uses it fails with a LinkError, while arithmetic works.

Processes of a vat also lose the primitives of authority (files, globals, compilation,
processes, the terminal). A Capability gives a kind of them back to host code running under
grant:, even inside a vat process. Only the runtime creates capabilities; Capability system is
the root held by the kernel, attenuateTo: can only narrow it, and revoke cuts it and everything
derived from it. The second example runs three blocks in a vat process: the plain file call is
refused, the granted one is allowed, and after revoke the same grant is refused again. Code
compiled for a vat never benefits from a grant, and processes created during a grant do not
inherit it. Capability isGranted: #system asks whether a primitive of that kind would be allowed.

Tools reach objects through mirrors, which hold exactly the authority they need.
LiveObjectMirror readOnlyOn: lets an Inspector placed in a vat read fields while refusing writes
with a MirrorError; ProcessMirror and ContextMirror do the same for processes and frames.
The Isolation application (Isolation des applications) shows which desktop applications run in a
vat and which paths they were granted.'
    examples: {example. other. third}.
  page prerequisites: #(#vats). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #reflectAsk title: 'Ask objects and classes about themselves'
    source: '{3 class. 3 class superclass. 3 respondsTo: #printString:.
 3 perform: #+ with: 4. 3 perform: #between:and: with: 1 with: 5.
 TutorialCounter includesSelector: #increment.
 TutorialCounter canUnderstand: #printString.
 TutorialCounter selectors asSortedArray}'
    check: [:value :session | value = {SmallInteger. Integer. true. 7. true. true. true. #(#increment #incrementBy: #value)}].
  example browse: Object selector: #perform:with:.
  other := TutorialExample id: #reflectMethods title: 'Read state, methods and implementors'
    source: '| counter method |
counter := TutorialCounter new.
counter incrementBy: 3.
method := TutorialCounter compiledMethodAt: #increment.
{counter instVarAt: 1. TutorialCounter instVarNames.
 method selector. method methodClass. method numArgs.
 ((Smalltalk implementorsOf: #incrementBy:) collect: [:each | each methodClass]) asArray}'
    check: [:value :session | value = {3. #('count'). #increment. TutorialCounter. 0. {TutorialCounter}}].
  other browse: Behavior selector: #compiledMethodAt:.
  third := TutorialExample id: #reflectBecome title: 'Swap identities with become:'
    source: '| list array holder |
list := OrderedCollection with: 1.
array := Array with: 2.
holder := Array with: list.
list become: array.
{list class. array class. holder first class}'
    check: [:value :session | value = {Array. OrderedCollection. Array}].
  third browse: Object selector: #become:.
  page := TutorialPage id: #reflection title: 'Reflection: objects that describe themselves' topic: 'System'
    text: 'Every object answers class, and every class is itself an object with a superclass, method
dictionaries and instance variable names. respondsTo: asks an object whether it understands a
message; canUnderstand: and includesSelector: ask a class, the latter only about its own methods.
perform: sends a message chosen at run time; perform:with:with: and perform:withArguments: pass
arguments. Use it for dispatch tables, not to hide ordinary sends.

compiledMethodAt: answers the CompiledMethod: selector, methodClass, numArgs and source.
thisContext is the running context itself: thisContext sender method selector names the caller;
the Debugger is built on these contexts. Code compiled for a vat cannot see it.
Smalltalk implementorsOf: and sendersOf: search the whole image; the Browser builds its senders and
implementors lists the same way. instVarAt: and instVarNamed: read a field by index or by name,
bypassing encapsulation: keep them for tools, and prefer a mirror when the reader should not be
able to write.

become: swaps the identities of two objects everywhere: every reference to one now reaches the
other, as holder shows. becomeForward: makes every reference to the receiver point to the argument
instead; the argument takes over the receiver''s identityHash unless it is shared (a symbol or
literal, nil, a class), so identity sets keep working. Both are tools for proxies, schema migration and debugging; the runtime makes them fast,
but they are global operations, and the runtime freezes some structural objects that cannot change
this way. Methods and classes can also be changed while the system runs: compile in the Browser.'
    examples: {example. other. third}.
  page prerequisites: #(#objects). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #profileCalls title: 'Count calls exactly and see where time goes'
    source: '| profile |
profile := Profiler spyOn: [10 timesRepeat: [TutorialCounter new increment]].
{profile callsTo: ''TutorialCounter>>increment''.
 profile callsTo: ''TutorialCounter>>value''.
 profile total > 0}'
    check: [:value :session | value = #(10 10 true)].
  example browse: Profiler class selector: #spyOn:.
  page := TutorialPage id: #profiler title: 'Profiling: where does the time go?' topic: 'Tools'
    text: 'Profiler spyOn: aBlock runs the block and answers a ProfileResult. Costs are sampled every
10,000 VM instructions; call counts and the costs of primitives and garbage collections are exact.
callsTo: answers the exact number of activations of a function, named like TutorialCounter>>value; total
counts the attributed instructions, and reportString prints the hottest functions and the call
tree. Inspect the result to explore it.

In a Workspace, select code and use Profile it: the Profile window lists functions with their own
and cumulated cost and their calls, shows the source with a cost per line, and t toggles the call
tree. w writes the callgrind format and k opens it in KCachegrind. In a shell, profile run: [ … ]
then profile show.

Measure before optimizing, on a realistic input, and compare instruction counts rather than wall
time: they are deterministic. Sampling misses very short functions; rely on the exact counts for
them.'
    examples: {example}.
  page prerequisites: #(#tools). TutorialLibrary register: page
]

"classe d'exemple du tutoriel de l'historique des classes : deux anciennes formes déclarées"
Object subclass: TutorialPerson [
  | name birthYear |
  TutorialPerson class >> shapeMigrations [
    ^{ShapeMigration from: #('nom' 'age') to: #('name' 'age') do: [:old :new | new at: 'name' put: (old at: 'nom')].
      ShapeMigration from: #('name' 'age') to: #('name' 'birthYear') do: [:old :new |
        new at: 'birthYear' put: 2026 - (old at: 'age')]}
  ]
  name [ ^name ]
  birthYear [ ^birthYear ]
]

Eval [
  | example other page |
  example := TutorialExample id: #shapeMigrate title: 'Migrate values saved under an old shape'
    source: '| migrator |
migrator := ShapeMigrator for: TutorialPerson.
{migrator migrate: #(''Ada'' 36) names: #(''nom'' ''age'') hash: nil.
 migrator canMigrate: #(''nickname'') hash: nil}'
    check: [:value :session | value = #(#('Ada' 1990) false)].
  example browse: TutorialPerson class selector: #shapeMigrations.
  other := TutorialExample id: #classVersions title: 'Record versions of a class and read its lineage'
    source: '| history session first again |
history := ClassHistory new.
session := ImageSession id: ''tutorial'' parent: nil seq: 0.
first := history recordIfChanged: TutorialPerson session: session.
again := history recordIfChanged: TutorialPerson session: session.
{first = again. (history lineageOf: TutorialPerson in: session) size.
 first fieldNames. first isLive}'
    check: [:value :session | value = #(true 1 #('name' 'birthYear') true)].
  other browse: ClassHistory selector: #recordIfChanged:session:.
  page := TutorialPage id: #classHistory title: 'Class history and shape migrations' topic: 'System'
    text: 'Every class has a fingerprint, classHash, made of its shape (shapeHash: the fields of its
instances, inherited ones included) and of its code. A ClassVersion keeps what a class was for one
fingerprint: fields, definition and complete source. A ClassHistory records the versions a class
goes through as an event log per ImageSession, one per launch of the VM, linked to the previous
launch that wrote the same changes file, so two VMs never mix their lineages. The REPL and the
desktop keep the history of your classes in ~/.st/history: every compilation, class definition and
removed method is noted. A revert is just one more event.

Saved data outlive shapes. A class declares how to read its old shapes with shapeMigrations:
ShapeMigration from: the old list of field names (or the fingerprint a serializer noted) to: the
next one, do: [:old :new | ...]. Fields with the same name are copied first, then the block fills
the others. ShapeMigrator finds the shortest path to the current shape and answers the values in
the order of the current fields, or nil when there is no path. The object database applies it when
it loads an object of an outdated shape (the object is rewritten only when it is modified;
db upgrade rewrites everything), and the data registry of vats and containers applies it when a
peer declares a class differently, instead of refusing the data with shape mismatch.

In the Browser, Alt-V shows the versions of the selected class (▸ marks the live class, F and C
mark a changed shape or code) and its migrations; Enter shows what a revert would change and the
menu Versions reverts through the Deployer, all or nothing. In a shell: history class: Foo,
history diff: Foo, history restore: Foo to: ''1a2b'' (a key prefix), history previous: Foo,
history migrations: Foo. The guide is docs/history.md.'
    examples: {example. other}.
  page prerequisites: #(#reflection). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Capability ClassHistory FarRef Integer LiveObjectMirror Object OrderedCollection
  Profiler ShapeMigration SmallInteger TutorialCounter TutorialExample TutorialLibrary TutorialPage Vat
  VmWorld"
