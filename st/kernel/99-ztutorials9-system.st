"System, concurrency and language pages of the Assistant: data parallelism, nodes, replicated sessions, proxies, edges and views, composites, domains and units, memory, system Smalltalk and image snapshots. English path; each source is the one rendered, opened and tested."

"handler of the proxies tutorial: unary messages forwarded, string answers in upper case"
ProxyHandler subclass: TutorialUpcaseHandler [
  proxy: p target: t send: sel [
    | answer |
    answer := super proxy: p target: t send: sel.
    ^(answer isKindOf: String) ifTrue: [answer asUppercase] ifFalse: [answer]
  ]
]

"account of the edges tutorial: two views declared by pragmas"
Object subclass: TutorialAccount [
  | balance history |
  balance [ <view: #reader> ^balance ifNil: [0] ]
  history [ <view: #reader> ^history ifNil: [history := OrderedCollection new] ]
  deposit: amount [ <view: #teller> balance := self balance + amount. self history add: amount. ^amount ]
]

"components and composite of the composites tutorial"
Component subclass: TutorialTicks [
  | count |
  tick [ count := self ticks + 1. ^count ]
  ticks [ ^count ifNil: [0] ]
]
Component subclass: TutorialNoteLog [
  | items count |
  note: aString [ items isNil ifTrue: [items := OrderedCollection new]. items add: aString. count := items size. ^aString ]
  notes [ ^items isNil ifTrue: [#()] ifFalse: [items asArray] ]
  noted [ ^count ifNil: [0] ]
]
Composite subclass: TutorialTally [
  | label |
  <slot: #counter is: #TutorialTicks>
  <slot: #log is: #TutorialNoteLog>
  label: aString [ label := aString ]
  record: aString [ counter tick. ^log note: aString ]
  summary [ ^label , ': ' , counter ticks printString , ' ticks, ' , log noted printString , ' notes' ]
]
"a composite definition takes no category pragma when the kernel object is remade: classified here"
Eval [ SystemOrganization classify: 'TutorialTally' under: 'Bureau-Tutoriels' ]

Eval [
  | example other third page prepare |
  prepare := [:session | | workers |
    workers := Workers new: 2.
    session onClose: [workers kill].
    session at: #workers put: workers].
  example := TutorialExample id: #parallelCollect title: 'Map and reduce a collection on several VMs'
    source: '| workers |
workers := self at: #workers.
{workers collect: [:x | x * x] over: (1 to: 8).
 workers inject: 0 into: [:a :b | a + b] over: (1 to: 100).
 workers map: [:word | word size] reduce: [:a :b | a + b] over: #(''one'' ''three'' ''five'')}'
    check: [:value :session | value = #(#(1 4 9 16 25 36 49 64) 5050 12)].
  example prepare: prepare.
  example needs: #(#containers).
  example browse: Workers selector: #collect:over:.
  other := TutorialExample id: #parallelClosed title: 'Blocks must be closed; errors stop the operation'
    source: '| workers offset |
workers := self at: #workers.
offset := 10.
{[:x | x + offset] isClosed.
 [workers collect: [:x | x + offset] over: #(1 2)] on: ParallelError do: [:error | #notClosed].
 workers collect: ''[:x | x + 10]'' over: #(1 2).
 [workers collect: [:x | 10 // x] over: #(5 0)] on: ParallelError do: [:error | #remoteError].
 workers collect: [:x | x negated] over: #(1 2)}'
    check: [:value :session | value = #(false #notClosed #(11 12) #remoteError #(-1 -2))].
  other prepare: prepare.
  other needs: #(#containers).
  other browse: BlockClosure selector: #isClosed.
  third := TutorialExample id: #sharedBuffer title: 'Share bytes and atomic words without copying'
    source: '| workers buffer id |
workers := self at: #workers.
buffer := SharedBuffer new: 64.
[id := workers share: buffer.
 workers do: [:pair | (SharedBuffer handle: pair first) addAt: 1 delta: pair last]
   over: {{id. 1}. {id. 2}. {id. 3}. {id. 4}}.
 buffer bytesAt: 9 put: ''hello''.
 {buffer wordAt: 1. buffer bytesAt: 9 size: 5.
  buffer compareAt: 1 expect: 10 put: 0. buffer wordAt: 1.
  [buffer byteAt: 65] on: SharedBufferError do: [:error | #outOfBounds]}]
  ensure: [buffer release]'
    check: [:value :session | value = #(10 'hello' 10 0 #outOfBounds)].
  third prepare: prepare.
  third needs: #(#containers).
  third browse: SharedBuffer selector: #compareAt:expect:put:.
  page := TutorialPage id: #parallelism title: 'Data parallelism: Workers and shared buffers' topic: 'Concurrency'
    text: 'The Smalltalk processes of one VM share a single thread. To use several cores, split the
work between isolated VMs: each one is a copy of the container template, which shares the kernel
read-only, and values travel between them by Wire. Results always come back in the order of the
collection, and in the test harness the same VMs run in the deterministic queue.

parallelCollect:, parallelDo:, parallelInject:into: and parallelMap:reduce: on any sequenceable
collection use Workers default, a shared group of four VMs (Workers defaultSize: changes it,
Workers reset destroys it). Workers new: n makes a group of your own, with collect:over:,
do:over:, inject:into:over: and map:reduce:over:; kill destroys it. A VM is created at its first
use. The reduction blocks must be associative: each chunk is reduced in its VM, then the partial
results are combined in order.

A block sent to another VM is recompiled there from its source text, so it must be closed: it may
use only its arguments and kernel globals. self, super, thisContext, instance variables, variables
of the enclosing method and ^ are refused before anything is sent, with a ParallelError;
isClosed and sourceText show what would be sent, and a block can also be passed as text. Elements
and results must be Wire values (nil, booleans, numbers, characters, strings, symbols and arrays
of them): your own classes do not exist in the template. The first error stops the operation,
destroys the VMs of the group (they are remade at the next use) and is signalled here.

A SharedBuffer is a byte array that several VMs read and write without copying it, like a
SharedArrayBuffer. It holds only bytes and 64-bit integers. bytesAt:size:, bytesAt:put:, byteAt:
and byteAt:put: use 1-based byte indexes; word k covers bytes 8k-7 to 8k, and wordAt:put:,
addAt:delta:, compareAt:expect:put: and swapAt:with: are atomic (all but wordAt:put: answer the old
value). Byte accesses have no ordering between VMs: synchronize through the atomic words.
A VM can use only the buffers it created or was given (giveTo: for one VM, share: for a group);
the id alone grants nothing, and release drops your access. Every error is a SharedBufferError.
Workers replicated: n records a log that replay re-executes identically; the Multicore application
shows the thread pool and the load of each VM.'
    examples: {example. other. third}.
  page prerequisites: #(#containers #processes). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #nodeService title: 'Two nodes on a simulated network'
    source: '| alpha beta peer items answer |
alpha := Node named: ''tutorial-alpha''.
beta := Node named: ''tutorial-beta''.
[items := OrderedCollection new.
 beta service: items.
 peer := SimNetwork new connect: alpha to: beta.
 answer := {peer remoteName.
  (peer root add: 3) wait.
  (peer root add: 4) wait.
  peer root size wait.
  items asArray.
  [peer root frobnicate wait] on: BrokenPromise do: [:error | #broken]}.
 peer close.
 answer , {peer isAlive. peer downReason}]
  ensure: [alpha close. beta close]'
    check: [:value :session | value = #('tutorial-beta' 3 4 2 #(3 4) #broken false #local)].
  example browse: SimNetwork selector: #connect:to:.
  other := TutorialExample id: #nodeFailure title: 'A silent peer is declared down'
    source: '| alpha beta network peer tries |
alpha := Node named: ''tutorial-alpha''.
beta := Node named: ''tutorial-beta''.
[beta service: OrderedCollection new.
 alpha heartbeatMs: 100; timeoutMs: 500.
 beta heartbeatMs: 100; timeoutMs: 500.
 network := SimNetwork new.
 peer := network connect: alpha to: beta.
 network partition: alpha from: beta.
 tries := 0.
 [peer isAlive and: [tries < 100]] whileTrue: [(Delay forMilliseconds: 50) wait. tries := tries + 1].
 {peer isAlive. peer downReason. peer root isBroken}]
  ensure: [alpha close. beta close]'
    check: [:value :session | value = #(false #timeout true)].
  other browse: SimNetwork selector: #partition:from:.
  page := TutorialPage id: #distribution title: 'Distribution: nodes, remote VMs and supervisors' topic: 'Concurrency'
    text: 'Several st processes or web pages can control VMs on each other, like Erlang nodes. Messages are
those of vats: FarRef, promises, pipelining and remote errors, carried by TCP, TLS or the relay of
the web page. Unlike Erlang, a peer has no total access to the other node: a node offers each peer
one object, its service, and the peer gets only that object and what it answers.

A Node is created by Node named:, offers an object or a block [:peer | anObject] with service:,
listens with listenOn: and connects with connect: ''host:port'' (TLS and certificate pinning are
options). The NodePeer answered gives root, a FarRef to the service of the other side, remoteName,
isAlive, downReason (#closed, #timeout or #local), whenDown: and close. A shared secret: makes the
handshake refuse strangers without sending the secret. Heartbeats run every heartbeatMs:
milliseconds; with nothing received for timeoutMs:, the peer is considered dead and its references
are broken. Every remote send answers a promise: wait for it outside a turn, or continue with then:.

With NodeService as the service, a peer can spawn sealed, bounded VMs on the node (root spawn, or
spawnWith: to send classes), name objects (register:as:, whereis:, globalWhereis:), watch them with
VmMonitor, link their deaths with VmLink, and restart them with a Supervisor (#oneForOne,
#oneForAll or #restForOne, maximum restart intensity). Make the container template
(VmWorld makeTemplate) when the node starts, before loading any secret or data.

To test without a network, SimNetwork connects two nodes of the same VM: connect:to: does the
handshake on both sides, delay:between:and: adds latency, partition:from: holds messages and
heal:with: releases them, reset:with: closes both ends at once, and log lists what was sent.
Messages are never lost or reordered: CapTP relies on an ordered stream. The Nodes, Node map,
Supervisors and CapTP tracer applications of the desktop show live nodes, links and faults.'
    examples: {example. other}.
  page prerequisites: #(#promises #containers). TutorialLibrary register: page
]

Eval [
  | example page |
  example := TutorialExample id: #replicatedSum title: 'Two participants share one replicated model'
    source: '| reflector first second results |
reflector := Reflector new.
reflector listenAddress: ''127.0.0.1:47990'' options: ''''.
[first := ReplicatedSession join: ''tutorial'' at: ''localhost:47990''.
 first load: ''Object subclass: TutorialSum [
  | total |
  replicaInput: n [ total := (total ifNil: [0]) + n. Replica publish: total ]
]''.
 first model: ''TutorialSum''.
 first submit: 5.
 results := OrderedCollection new.
 results add: (first nextOutputTimeoutMs: 5000).
 second := ReplicatedSession join: ''tutorial'' at: ''localhost:47990''.
 results add: (second waitReadyMs: 20000).
 second submit: 10.
 results add: (first nextOutputTimeoutMs: 5000); add: (second nextOutputTimeoutMs: 5000).
 first eval: ''3 + 4''.
 results add: (second nextOutputTimeoutMs: 5000).
 results add: (Smalltalk includesKey: #TutorialSum).
 results asArray]
  ensure: [first isNil ifFalse: [first close]. second isNil ifFalse: [second close]. reflector close]'
    check: [:value :session | value = #(5 true 15 15 #(#result '7') false)].
  example prepare: [:session | VmWorld template isNil ifTrue: [VmWorld makeTemplate]].
  example needs: #(#containers).
  example browse: ReplicatedSession selector: #submit:.
  page := TutorialPage id: #replicatedSessions title: 'Replicated sessions: shared objects without a server' topic: 'Concurrency'
    text: 'In a replicated session, in the style of Croquet, every participant runs its own copy, a replica,
of the same model. A reflector only numbers and timestamps the inputs of everyone and sends them
back to everyone in the same order. A replica is deterministic (same starting memory, same inputs
at the same times, bit-identical arithmetic), so all replicas stay identical; the reflector keeps
no state and understands nothing of it.

Reflector new listenOn: port starts a reflector (the web page uses the one of the relay).
ReplicatedSession join: ''room'' at: ''host:port'' joins a room; the first participant creates the
replica from the container template, later ones take a snapshot of the replica of the oldest
participant, then apply the stream. load: sends class definitions, model: names the model class
(first participant only), submit: sends an input to every replica, eval: evaluates text in the
replica for everyone. The model receives replicaInput: and answers through Replica publish:;
nextOutputTimeoutMs: and outputs read what was published here (outputs answers each publication
only once). In the example the model class exists only in the replicas, never in the host.

Inside a replica, Replica now, Replica random and Replica seq replace the clock, randomness and
sequence of the host: a replica receives only the stream, nothing of the host. A room written
''room#secret'' is encrypted end to end; the reflector sees only numbers, times and opaque bytes.
Participants compare digests of their replicas every 600 inputs, and one that diverges takes a
new snapshot. savedData keeps a session, resume:at:data: restarts it, and startRecording: with
SessionReplay replays it to any input (time travel).

For your own applications, subclass SharedModel and connect views with SharedModelView. The
desktop menu Join a shared session shares a Workspace, an outline, a chat, an editor screen, a
deck or a calendar; the Session monitor, Time travel and Reflector applications observe them.'
    examples: {example}.
  page prerequisites: #(#containers). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #proxyForward title: 'A proxy forwards every message to its target'
    source: '| items proxy |
items := OrderedCollection new.
proxy := Proxy on: items.
proxy add: 3; add: 4.
{proxy size. proxy class. proxy == items. proxy = items.
 LiveObjectMirror isProxy: proxy. LiveObjectMirror isProxy: items}'
    check: [:value :session | value = {2. OrderedCollection. false. true. true. false}].
  example browse: Proxy class selector: #on:.
  other := TutorialExample id: #proxyPatterns title: 'Ready-made handlers: access control, read-only, trace'
    source: '| items guarded frozen traced |
items := OrderedCollection with: 3 with: 4.
guarded := Proxy on: items allowing: #(#size #first).
frozen := Proxy readOnly: items.
traced := Proxy target: items handler: TraceHandler new.
traced size. traced first. traced size.
{guarded first.
 [guarded add: 5] on: ProxyAccessDenied do: [:error | #denied].
 [frozen add: 5] on: ModificationForbidden do: [:error | #forbidden].
 items size.
 (Proxy handlerOf: traced) countOf: #size}'
    check: [:value :session | value = #(3 #denied #forbidden 2 2)].
  other browse: Proxy class selector: #on:allowing:.
  third := TutorialExample id: #proxyHandler title: 'Write a handler; load an object lazily'
    source: '| shout loads lazy |
shout := Proxy target: ''hello'' handler: TutorialUpcaseHandler new.
loads := 0.
lazy := Proxy lazy: [loads := loads + 1. Array with: 10 with: 20].
{shout reversed. shout size. loads. lazy last. lazy size. loads}'
    check: [:value :session | value = #('OLLEH' 5 0 20 2 1)].
  third browse: TutorialUpcaseHandler selector: #proxy:target:send:.
  page := TutorialPage id: #proxies title: 'Proxies: objects that stand in for others' topic: 'System'
    text: 'A Proxy stands in for another object, its target, and hands every message it receives to its
handler, a ProxyHandler. Proxies implement membranes, objects loaded on demand (the object
database), references to other vats and nodes, spies for tests and read-only views.
Proxy on: anObject forwards everything; Proxy target:handler: takes your own handler. A proxy has
no superclass and no methods, so it reserves no name: even class and printString are messages that
its handler decides (by default, forwarded).

A handler receives proxy:target:send: and its variants with:, with:with:, with:with:with: and
withArguments:, according to the number of arguments; call super for what you do not change, as
TutorialUpcaseHandler does. Identity is not transparent, as in JavaScript: proxy == target is
false and identityHash is that of the proxy, while = and hash are forwarded. When the target
answers itself, the caller receives the proxy, so the target does not escape. A proxy passed to a
primitive is unwrapped unless its handler refuses (allowsUnwrapping), and inlined ifTrue: sends
mustBeBoolean to a proxy.

Ready-made patterns: Proxy on:allowing: (other selectors raise ProxyAccessDenied), Proxy readOnly:
(the message runs on a copy; a change raises ModificationForbidden and the target stays intact),
TraceHandler (log, countOf:, timeOf:), VersionHandler (versions, revertTo:), and Proxy lazy:, whose
first message evaluates the loader block (identityHash does not load). MethodProxy wraps a single
method instead: install, uninstall, or during: around a block.

To recognize a proxy without sending it a message, use LiveObjectMirror isProxy:; tools read
proxies through mirrors and never trigger them. For a reference with its own protocol of several
messages, write a ProxyCore subclass instead of a handler. Wire asks the handler what crosses
(wireFormOf:target:); remote references refuse to be copied.'
    examples: {example. other. third}.
  page prerequisites: #(#reflection). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #edgeViews title: 'Hand out an object through a view'
    source: '| account reader teller |
account := TutorialAccount new.
account deposit: 5.
reader := (Edge on: account view: #reader) proxy.
teller := (Edge on: account views: #(#reader #teller)) proxy.
teller deposit: 7.
{reader balance.
 [reader deposit: 1] on: NotAllowed do: [:error | #notAllowed].
 Edge kindOf: reader. Edge kindOf: account.
 Edge kindOf: reader history.
 [reader history size] on: NotAllowed do: [:error | #opaque].
 TutorialAccount viewNames}'
    check: [:value :session | value = #(12 #notAllowed #wrapped #direct #wrapped #opaque #(#reader #teller))].
  example browse: Edge class selector: #on:view:.
  other := TutorialExample id: #edgeRevoke title: 'Allow a few selectors, then revoke'
    source: '| account edge proxy before |
account := TutorialAccount new.
account deposit: 5.
edge := Edge on: account allowing: #(#balance).
proxy := edge proxy.
before := {proxy balance. [proxy history] on: NotAllowed do: [:error | #notAllowed]}.
edge revoke.
before , {[proxy balance] on: RevokedReference do: [:error | #revoked].
 account balance}'
    check: [:value :session | value = #(5 #notAllowed #revoked 5)].
  other browse: Edge selector: #revoke.
  page := TutorialPage id: #edges title: 'Edges and views: revocable membranes' topic: 'System'
    text: 'An edge is the rule a reference follows when it leaves a domain or an object. The wrapped edge,
built by Edge, gives a proxy (a MembraneRef) instead of the object: what it allows is checked on
every message, it is transitive (what crosses, in either direction, is wrapped in turn) and it is
revocable. The other edges are eventual references (LightRef, FarRef: promises) and Wire copies.

A view is a named protocol of a class, declared with a pragma on its methods: <view: #reader> or
<view: #(#teller #manager)>. viewNames lists the views of a class and viewNamed: describes one.
Views are inherited: a subclass that redefines a method without the pragma removes it from the
view. Edge on: anObject view: #reader (or views:) lets through only the selectors of those views;
an object that leaves (an answer, a field) is wrapped with its own views of the same names, and an
object of a class without such a view is opaque: it can be passed back and compared, but it
receives no message. otherwise: #refuse refuses such objects instead, and allowing:for: allows
selectors for a class without pragmas. A refused message raises NotAllowed.

Edge on: anObject allowing: selectors is the shortcut for one class; Edge on: anObject allows
everything (still revocable). revoke cuts the edge: every proxy of it then raises
RevokedReference. check: can verify or correct arguments. Edge kindOf: answers #direct, #wrapped
or #eventual without sending the object anything, and Edge describe: says it in words.

Whether an instance is copied or wrapped is declared by its class (edgeCrossing: #value, #copy or
#wrap). A proxy crosses only by reference: Wire, the data registry and the object database refuse
it. Edges protect against code of a lightweight vat or a module; in the host, reflection can go
around them. To give state away, prefer answering a copy (^items asArray) to the object itself.'
    examples: {example. other}.
  page prerequisites: #(#capabilities #proxies). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #compositeTally title: 'A class built from components'
    source: '| tally |
tally := TutorialTally new.
tally label: ''demo''.
tally record: ''a''; record: ''b''; tick.
{tally ticks. tally notes. tally noted. tally summary. TutorialTally superclass}'
    check: [:value :session | value = {3. #('a' 'b'). 2. 'demo: 3 ticks, 2 notes'. Composite}].
  example browse: TutorialTally selector: #record:.
  other := TutorialExample id: #compositeLayout title: 'Read the layout of a composite'
    source: '| layout |
layout := TutorialTally layout.
{layout fieldNames collect: [:each | each asString].
 layout originOf: #tick.
 TutorialTicks provides asSortedCollection asArray.
 [TutorialTicks new] on: CompositeError do: [:error | #notInstantiable]}'
    check: [:value :session | value = {#('label' 'counter.count' 'log.items' 'log.count'). {#counter. TutorialTicks. #tick}. #(#tick #ticks). #notInstantiable}].
  other browse: Composite class selector: #layout.
  page := TutorialPage id: #composites title: 'Composite classes: composition instead of inheritance' topic: 'Language'
    text: 'A composite is a class made of components placed in named slots, instead of inheriting. Each
component keeps its state to itself; the composite chooses what it exposes and makes its
components work together. A component is a direct subclass of Component written like any class;
it cannot be instantiated. provides lists the selectors it offers, requires (on the class side)
those the composite must understand.

Declare a composite with Composite subclass: and pragmas, as TutorialTally in the Browser:
<slot: #counter is: #TutorialTicks>, <resolve: #sel with: #slot>, <alias: #new for: #old from:
#slot>, <hide: #sel>. Composite build: does the same with messages, and Composite named:fields:
components: mounts a composite from an array of slot -> component associations. Mounting
flattens everything: the composite is an ordinary subclass of Composite, its fields are its own
then those of each slot, named slot.field (counter.count, log.count: the two count fields do not
clash), and calling a component costs an ordinary send.

Each component method sees only the fields of its component, and a method of the composite only
the fields of the composite. In a component, self is the composite (sends are late bound, through
the public selector) and local is the component itself. In a composite method, a slot name is a
receiver: counter tick calls the method of that slot, exported or not. Every component method is
also installed under a private selector, tick@counter. A selector offered by two slots is a
conflict refused at mounting until it is resolved or excluded; a CompositeError lists every
problem at once and nothing changes.

new initializes the components in the order of their dependencies. A composite is not
subclassed: reuse it as a component. replace:with: swaps a component for all instances (calling
migrateFrom: when defined), removeSlot: removes one, and replaceComponent:with: changes it for a
single instance. layout describes the result: slots, fieldNames, exports and originOf:.'
    examples: {example. other}.
  page prerequisites: #(#objects). TutorialLibrary register: page
]

Eval [
  | example other third page |
  example := TutorialExample id: #unitLink title: 'Link a unit, all or nothing'
    source: '| unit broken instance area |
unit := Unit named: ''tutorial-geo'' source: ''Object subclass: TutorialSquare [
  | side |
  TutorialSquare class >> side: n [ ^self new setSide: n ]
  setSide: n [ side := n ]
  area [ ^side * side ]
]
"requires: Object"''.
broken := Unit named: ''tutorial-broken'' source: ''Object subclass: TutorialBroken [ m [ ^TutorialMissing ] ]
"requires: Object TutorialMissing"''.
instance := unit link.
[area := ((Smalltalk at: #TutorialSquare) side: 3) area] ensure: [instance unlink].
{unit provides. unit declaredRequires. area.
 Smalltalk includesKey: #TutorialSquare.
 broken dryLink isEmpty.
 [broken link] on: LinkError do: [:error | #missingRequires]}'
    check: [:value :session | value = #(#('TutorialSquare') #('Object') 9 false false #missingRequires)].
  example browse: Unit selector: #link.
  other := TutorialExample id: #domainModule title: 'A module domain keeps a class private'
    source: '| domain |
domain := Domain spawn: (DomainSpec module name: ''tutorial-shapes''; yourself).
[domain link: (Unit named: ''tutorial-shapes'' source: ''Object subclass: TutorialSquareArea [
  area: n [ ^n * n ]
]
Object subclass: TutorialShapes [
  TutorialShapes class >> area: n [ ^TutorialSquareArea new area: n ]
]
"requires: Object"
"private: TutorialSquareArea"'').
 {(Smalltalk at: #TutorialShapes) area: 4.
  Smalltalk includesKey: #TutorialSquareArea.
  domain preset}]
  ensure: [domain stop]'
    check: [:value :session | value = #(16 false #module) and: [(Smalltalk includesKey: #TutorialShapes) not]].
  other browse: Domain class selector: #spawn:.
  third := TutorialExample id: #domainLightVat title: 'One protocol for every kind of domain'
    source: '| domain |
domain := Domain spawn: (DomainSpec lightVat name: ''tutorial-calc''; maxMemory: 1000000; yourself).
[{(domain evaluate: ''3 + 4'') wait.
  (domain run: [6 * 7]) wait.
  domain supports: #blocks.
  domain supports: #seal.
  DomainSpec presets}]
  ensure: [domain stop]'
    check: [:value :session | value = #(7 42 true false #(#host #hostCode #module #lightVat #vat #container))].
  third browse: DomainSpec class selector: #lightVat.
  page := TutorialPage id: #domains title: 'Domains and units: where code lives, what it can reach' topic: 'Modules'
    text: 'The system has several ways to isolate code: lightweight vats, containers, membranes, modules,
composites. They reduce to four notions. A unit is what you assemble: it says what it provides and
what it requires. A domain is where objects live. An edge is the rule a reference follows when it
leaves a domain. A binding is what a name designates in a domain. Everything a unit can reach
comes from its requirements, and the domain where it is linked satisfies them.

Unit named:source: describes a unit from class definitions and extensions. provides lists what it
defines, declaredRequires the names of its "requires:" comment (mandatory), dryLink the problems
a link would meet without linking anything. link answers a UnitInstance or raises a LinkError that
lists every missing name: all or nothing. reload: installs a new version keeping class identity
and migrating instances, and unlink removes classes and restores extended methods. Unit linkAll:
links several units in dependency order. Every kernel file is such a unit: it ends with its
"requires:" comment, checked by the tests.

A domain is described by a DomainSpec: memory (shared heap or a separate VM), edge (direct,
wrapped, eventual or copy), names (host or own symbol table), authority, failure, turns and
priority. The presets are those of today: host, hostCode, module, lightVat, vat and container.
Domain spawn: aSpec creates one; evaluate: answers a promise whatever the preset, run: evaluates a
block of the caller (shared memory only), link: links a unit, and state, report and stop follow
its life. supports: asks for what exists only on one side (#blocks, #seal, #suspend...). Limits
have one set of names (maxMemory:, maxProcesses:, maxMs:, lispQuota:...); one that makes no sense
for the preset raises a DomainError.

The module preset links units into the host, each with its own symbol table: a class declared in
"private:" is not a global, and a private selector cannot be sent from outside. It is
encapsulation, not a security boundary: module code runs with host authority. "capabilities:"
declares the kinds of authority a unit exercises. Domain all lists the live domains; the Domains
application of the desktop shows them by preset.'
    examples: {example. other. third}.
  page prerequisites: #(#modules #capabilities). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #memoryStats title: 'Read the statistics of the garbage collector'
    source: '| stats report |
stats := Smalltalk gcStats.
report := Smalltalk memoryReport.
{(stats at: #heapBytes) > 0.
 (stats at: #heapMaxBytes) >= (stats at: #heapBytes).
 (stats at: #minorCollections) >= 0.
 (report at: #liveBytes) > 0.
 (report at: #lispUsed) > 0}'
    check: [:value :session | value = #(true true true true true)].
  example browse: SystemDictionary selector: #gcStats.
  other := TutorialExample id: #memoryWeak title: 'Weak references and finalization'
    source: '| kept strong weak registry log action |
kept := Array with: 1 with: 2.
strong := WeakRef on: kept.
weak := [WeakRef on: (Array new: 5)] value.
log := OrderedCollection new.
action := [log add: #finalized].
registry := WeakRegistry new.
[registry add: (Array new: 3) action: action. nil] value.
Smalltalk gc. Smalltalk gc.
registry finalize.
{strong value == kept. weak value. weak isAlive. log asArray. registry size}'
    check: [:value :session | value = #(true nil false #(#finalized) 0)].
  other browse: WeakRef class selector: #on:.
  page := TutorialPage id: #memory title: 'Memory: the garbage collector, weak references, low space' topic: 'System'
    text: 'Objects are reclaimed by a generational garbage collector: new objects are allocated in a young
area and copied by frequent minor collections; survivors move to an old heap that is marked and
swept incrementally, in small steps taken on allocation, so pauses stay short. The old heap
reserves its maximum size but grows only as needed (towards four times what is live); st --heap
and --heap-max set the start and the maximum, in bytes. Only touched pages cost real memory.

Smalltalk gc collects everything that is dead, in preemptible slices; Smalltalk gcAtOnce does it
in one block, and Smalltalk compact also compacts the old heap. You rarely need them: they are for
measuring and for tests. Smalltalk gcStats answers a Dictionary: #collections, #minorCollections,
#liveBytes, #heapBytes, #heapMaxBytes, #heapOccupancy, the longest pauses in virtual instructions
(#maxPauseInstructions...) and more; Smalltalk resetGcPauses restarts the pause maxima.
Smalltalk memoryReport adds the memory outside objects: the runtime (#lispUsed) and the code of
the VM (#codeInstructions).

A WeakRef holds an object without keeping it alive: value answers nil once it is collected, and
release frees the cell. A WeakRegistry runs an action after an object dies (WeakRegistry default
has its own finalization process; finalize runs the actions of the dead now). The action must not
hold the object (nor be created in a block whose stack holds it), and a value left on the stack
of a running context keeps an object alive until it is overwritten: create such objects in a
separate method or block that does not answer them, and collect twice in tests.

Allocation never runs a full collection inside a primitive: when space runs out, basicNew,
basicNew: and shallowCopy collect in their fallback code, then signal an ordinary error that a
program can handle. As the heap fills up (75 % and 90 % of the maximum, a runaway collector, the
emergency reserve), the runtime raises a low-space alert. LowSpaceWatcher, started with the REPL
and the desktop, first releases rebuildable caches, then calls the handlers registered with
LowSpaceWatcher when: [:level :percent | ...] (remove: unregisters), and from level 2 interrupts
the process that allocated most with a resumable LowSpaceError. A lightweight vat pays for the
collector work its allocations cause (gcInstructions, maxGcInstructions:); a container does not
grow and dies when it is full, while the host continues.'
    examples: {example. other}.
  page prerequisites: #(#reflection). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #sysEvaluate title: 'Compile and run a body of system Smalltalk'
    source: '{SysCompiler evaluate: ''^3 + 4''.
 SysCompiler evaluate: ''| total | total := 0. 1 to: 10 do: [:i | total := total + i]. ^total''.
 SysCompiler evaluate: ''^(16rFFFF bitAnd: 255) << 2''.
 Lisp call: ''max'' with: #(3 9)}'
    check: [:value :session | value = #(7 55 1020 9)].
  example browse: SysCompiler class selector: #evaluate:.
  other := TutorialExample id: #sysAnalyze title: 'What the dialect accepts and refuses'
    source: '| program |
program := SysAnalyzer analyze: ''SysModule subclass: SysTutorial [
  SysTutorial class >> double: x [ ^x * 2 ]
  SysTutorial class >> quadruple: x [ ^self double: (self double: x) ]
]''.
{(program functions collect: [:each | each selector]) asSortedCollection asArray.
 [SysAnalyzer analyze: ''SysModule subclass: SysTutorial [ SysTutorial class >> show: x [ ^x printString ] ]'']
   on: SysDialectError do: [:error | #dynamicSend].
 [SysCompiler evaluate: ''^nil''] on: SysDialectError do: [:error | #noNil]}'
    check: [:value :session | value = #(#(#double: #quadruple:) #dynamicSend #noNil)].
  other browse: SysAnalyzer class selector: #analyze:.
  page := TutorialPage id: #systemSmalltalk title: 'System Smalltalk: the language of the runtime' topic: 'System'
    text: 'The runtime under the objects (interpreter, garbage collector, primitives, JIT of methods, image
loader) is written in system Smalltalk: the syntax of Smalltalk without objects or dynamic sends,
compiled directly into instructions of the VM. Its modules are the SysRt classes, SysRtGc,
SysRtInterp, SysRtPrims and others, which the Browser shows like any class.

A module is a subclass of SysModule; its functions are class methods and its globals class
variables. A call is resolved statically: SysTutorial double: x, or self double: x in the same
module. There is one kind of value, the 64-bit word: integers, characters (their code), true and
false (1 and 0), the address of a literal string. Blocks exist only inline, as arguments of
ifTrue:, and:, whileTrue:, to:do:, timesRepeat: and caseOf:otherwise:. Arithmetic overflow is an
error of the VM (ifOverflow: gives a fallback); Memory at:, u8At: and their put: forms read and
write memory, and a SysStruct declares a structure of words. nil, cascades, super, thisContext,
floats and sends to unknown functions are refused.

SysAnalyzer analyze: checks a source against the dialect and answers a SysProgram (modules,
structures, functions), or raises a SysDialectError with the reason, line and column of the first
refused construct. SysTypeChecker problemsOf: adds machine types and the rules of the collector:
an object kept in a variable across a safe point, where it may move, is refused.
SysCompiler evaluate: compiles the body of a method of the dialect, runs it and answers its word;
it costs a compilation (about 13 million instructions). For a single call to an existing runtime
function, Lisp call: ''name'' with: arguments (0 to 4 small integers) is far cheaper: runtime
functions keep the Lisp names under which they are linked, such as max. Debugging functions such as
heap-verify are not for ordinary code: they allocate runtime memory that is never given back.

Changing the runtime of a running system goes through RuntimeUpdate (validated in two child VMs
before being applied); runtime invariants fold facts until they are broken. Read
docs/smalltalk-systeme.md before writing runtime code: these rules protect the whole system.'
    examples: {example. other}.
  page prerequisites: #(#reflection). TutorialLibrary register: page
]

Eval [
  | example other page |
  example := TutorialExample id: #imageStore title: 'Keep images in a content-addressed snapshot store'
    source: '| directory builder store first second |
directory := self at: #directory.
builder := ImageBuilder minimal.
builder defineClass: ''Shape'' superclass: (builder rootNamed: ''cls-object'') ivars: #(''w'' ''h'').
Fs write: directory , ''/v1.stimage'' with: builder contents.
store := ImageSnapshotStore on: directory , ''/store''.
first := (store addFile: directory , ''/v1.stimage'' parent: nil name: ''first'' description: ''one class'') first.
store tag: first id as: ''stable''.
builder defineClass: ''Circle'' superclass: (builder rootNamed: ''cls-object'') ivars: #(''r'').
Fs write: directory , ''/v2.stimage'' with: builder contents.
second := (store addFile: directory , ''/v2.stimage'' parent: first id name: ''second'' description: ''two classes'') first.
{(ImageVerifier on: (ImageHeap read: directory , ''/v2.stimage'')) check.
 (store resolve: ''stable'') = first id.
 second parent = first id.
 (store diff: first id with: second id) last.
 store treeLines size}'
    check: [:value :session | value = #(true true true '+ Circle' 2)].
  example prepare: [:session | session prepareDirectory].
  example browse: ImageSnapshotStore selector: #addFile:parent:name:description:.
  other := TutorialExample id: #imageContract title: 'Which images this runtime can start'
    source: '| current |
current := ImageContract current version.
{current > 0.
 ImageMigrationChain policyFor: current current: current.
 ImageMigrationChain policyFor: current - 1 current: current.
 ImageMigrationChain policyFor: current - 2 current: current}'
    check: [:value :session | value = #(true #direct #migrate #refuse)].
  other browse: ImageMigrationChain class selector: #policyFor:current:.
  page := TutorialPage id: #imageSnapshots title: 'Saved images, migration and snapshots' topic: 'Persistence'
    text: 'A saved image (.stimage) contains the object graph of a system: classes, methods, data and
suspended processes, but nothing of the runtime, which is rebuilt when the image is imported.
Every tool is written in Smalltalk and works on the bytes of an image without starting it. From
the command line: st app.st image save app.stimage writes the system after loading app.st;
image info and image verify (ImageVerifier) read an image; image start imports one and evaluates
--eval text; image migrate -o writes a migrated copy. ImageCommand capture: runs the same
commands from Smalltalk.

Each image carries the text of its contract, the layout of objects, opcodes and primitives agreed
between runtime and image. An image of the current contract is imported as is, one of the
previous contract is migrated on the fly (bytecodes and primitives renumbered by name), and an
older one is refused: image migrate takes it through the full chain. A changelog, in the style of
Liquibase, describes application migrations step by step: rename class, add ivar, add method,
recompile, rehash collections, simulate or defer code. Classes that change shape declare
shapeMigrations, as in the class history page.

A snapshot store keeps immutable images as a tree with metadata readable without starting them.
Images are cut into 4 KiB pages stored once under their SHA-256, and the system is written with
every object at the place it had in the parent snapshot, so close snapshots share almost all
their pages. In the example, a tiny image made by ImageBuilder (as the tests do) stands for a
real one: addFile:parent:name:description: stores it, tag:as: names it, resolve: finds a
snapshot by tag, name or id prefix, diff:with: lists changed classes and metadata, treeLines
draws the tree. For the running system: snapshotSystemNamed:description:, or st image snapshot,
list, open, diff, tag, export, import, delete and prune with --store or $ST_IMAGE_STORE. Nothing
is ever removed automatically; every page is checked against its hash when read.'
    examples: {example. other}.
  page prerequisites: #(#classHistory #files). TutorialLibrary register: page
]

"Supervisors: starting the system on Linux and macOS, then restart strategies, intensity and
 supervisors of remote VMs, step by step"
Eval [
  | prepare waitFor one strategies intensity remote page |
  prepare := [:session | VmWorld template isNil ifTrue: [VmWorld makeTemplate]].
  waitFor := 'waitFor := [:condition | | tries |
  tries := 0.
  [condition value or: [tries >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. tries := tries + 1].
  condition value].
'.
  one := TutorialExample id: #supervisorOneForOne title: 'Step 1: a supervisor restarts a VM that dies'
    source: '| waitFor sup counter cache answer |
' , waitFor , 'sup := Supervisor strategy: #oneForOne maxRestarts: 3 inMs: 10000.
sup child: #counter start: [VmWorld fromTemplate].
sup child: #cache start: [VmWorld fromTemplate].
sup start.
[counter := sup childAt: #counter.
 cache := sup childAt: #cache.
 counter kill.
 answer := {waitFor value: [(sup childAt: #counter) notNil and: [(sup childAt: #counter) ~~ counter]].
   (sup childAt: #counter) isAlive.
   (sup childAt: #cache) == cache.
   sup restartCount}]
  ensure: [sup stop].
answer , {sup state. cache isAlive}'
    check: [:value :session | value = #(true true true 1 #stopped false)].
  one prepare: prepare.
  one needs: #(#containers).
  one browse: Supervisor selector: #child:died:generation:.
  strategies := TutorialExample id: #supervisorStrategies title: 'Step 2: one for one, one for all, rest for one'
    source: '| waitFor |
' , waitFor , '#(#oneForOne #oneForAll #restForOne) collect: [:strategy | | sup old |
  sup := Supervisor strategy: strategy maxRestarts: 5 inMs: 10000.
  #(#a #b #c) do: [:id | sup child: id start: [VmWorld fromTemplate]].
  sup start.
  [old := sup children collect: [:id | sup childAt: id].
   (sup childAt: #b) kill.
   waitFor value: [(sup childAt: #b) notNil and: [(sup childAt: #b) ~~ (old at: 2)]].
   waitFor value: [sup children allSatisfy: [:id | (sup childAt: id) notNil]].
   "true: the same VM as before; false: a restarted one"
   (1 to: 3) collect: [:i | (sup childAt: (sup children at: i)) == (old at: i)]]
    ensure: [sup stop]]'
    check: [:value :session | value = #(#(true false true) #(false false false) #(true false false))].
  strategies prepare: prepare.
  strategies needs: #(#containers).
  strategies browse: Supervisor selector: #start.
  intensity := TutorialExample id: #supervisorIntensity title: 'Step 3: too many restarts stop the supervisor'
    source: '| waitFor sup reasons starts |
' , waitFor , 'reasons := OrderedCollection new.
starts := 0.
sup := Supervisor strategy: #oneForOne maxRestarts: 2 inMs: 10000.
sup child: #ok start: [VmWorld fromTemplate].
sup child: #broken start: [starts := starts + 1. Error signal: ''cannot start''].
sup whenDead: [:reason | reasons add: reason].
sup start.
waitFor value: [reasons notEmpty].
{reasons asArray. starts. sup state. sup childAt: #ok.
 (sup history collect: [:event | event last]) asArray}'
    check: [:value :session | value = #(#(#shutdown) 3 #stopped nil #(#restarted #restarted #shutdown))].
  intensity prepare: prepare.
  intensity needs: #(#containers).
  intensity browse: Supervisor selector: #noteRestart.
  remote := TutorialExample id: #supervisorRemote title: 'Step 4: supervise VMs spawned on another node'
    source: '| waitFor alpha beta peer sup first answer |
' , waitFor , 'alpha := Node named: ''tutorial-alpha''.
beta := Node named: ''tutorial-beta''.
[beta service: [:client | NodeService new maxVms: 4; yourself].
 peer := SimNetwork new connect: alpha to: beta.
 sup := Supervisor strategy: #oneForOne maxRestarts: 3 inMs: 10000.
 sup child: #worker start: [peer root spawn].
 sup start.
 waitFor value: [(sup childAt: #worker) notNil].
 first := sup childAt: #worker.
 answer := {(first evaluate: ''20 + 1'') wait}.
 first kill.
 waitFor value: [(sup childAt: #worker) notNil and: [(sup childAt: #worker) ~~ first]].
 answer := answer , {((sup childAt: #worker) evaluate: ''20 + 2'') wait. sup restartCount}.
 sup stop]
  ensure: [alpha close. beta close].
answer'
    check: [:value :session | value = #(21 22 1)].
  remote prepare: prepare.
  remote needs: #(#containers).
  remote browse: NodeService selector: #spawn.
  page := TutorialPage id: #supervisors title: 'Supervisors: VMs that restart by themselves' topic: 'Concurrency'
    text: 'A Supervisor, as in Erlang/OTP, starts child VMs and restarts them when they die, so that a
service survives the crash of one of its parts. Each child is a block that answers a VM: a local
container (VmWorld fromTemplate), a VM spawned on another node (peer root spawn, a promise), or
another Supervisor, which builds trees. A VmMonitor watches each child; everything happens in turns
of the vat, so a callback must never wait.

## Starting the system

Build st once, then the display helper for the native desktop (or use --gui for the desktop in the
terminal, which needs no helper).

On Linux, the helper loads GTK 4 at run time: install its runtime library (libgtk-4-1 on Debian and
Ubuntu, gtk4 on Fedora and Arch), no headers needed.

```
cargo build --release --bin st
make -C ffi st-display
./target/release/st --gui=native
```

On macOS, the helper uses Cocoa: nothing to install besides Xcode command-line tools (Command is
Ctrl in the desktop).

```
cargo build --release --bin st
make -C ffi st-display
./target/release/st --gui=native
```

Open this page in the Assistant (Help menu, Tutorials entry, or Shift-F1) and run the examples in order; the
Supervisors application (category Containers) shows the tree of live supervisors, their children,
restarts and deaths while they run.

To supervise VMs on another machine (Linux or macOS alike), start a second st with a REPL and make
it a node that lends VMs. Make the container template first, before any secret or data, then set a
secret and listen:

```
./target/release/st -i
st> VmWorld makeTemplate.
st> beta := (Node named: ''beta'') secret: ''change-me''; yourself.
st> beta service: [:peer | NodeService new maxVms: 4; timeLimitMs: 60000; yourself].
st> beta listenOn: 7000.
```

On the first machine, in a Workspace, connect with the same secret and replace the simulated peer
of step 4 by the real one: peer := ((Node named: ''alpha'') secret: ''change-me''; yourself) connect:
''other-host:7000''. Open port 7000 in the firewall of the second machine, or use
listenOn:host:options: with ''tls cert=… key=…'' outside a trusted network.

## Step by step

- Step 1, one child dies: kill one VM; the supervisor sees its death through its monitor and starts
  a new VM in its place, the other child keeps running. childAt: answers the current VM of a child,
  restartCount the restarts so far, stop ends the children (in reverse order) and the supervisor.
- Step 2, strategies: #oneForOne restarts only the dead child, #oneForAll stops and restarts every
  child, #restForOne the dead child and those declared after it. Choose #oneForAll when the
  children depend on each other, #restForOne when each depends on the ones before it.
- Step 3, intensity: maxRestarts: n inMs: ms bounds the restarts in a sliding window. A child that
  fails at once (its block raises an error) counts as a death; past the limit the supervisor stops
  its children and dies with #shutdown, which whenDead: reports and its own supervisor sees. history
  lists the last events {clock. child. reason. action}.
- Step 4, remote VMs: with a NodeService as the service of a node, peer root spawn starts a sealed,
  bounded VM there; the supervisor waits for the promise, then watches that VM across the network.
  If the peer itself goes down, the monitor reports #nodedown and the child is restarted like any
  other.

Each child has a restart mode: #permanent (the default, always restarted), #transient (not after a
#normal end) or #temporary (never restarted): child:start:restart:. A running supervisor also
accepts addChild:start:restart:, restartChild: and terminateChild:.'
    examples: {one. strategies. intensity. remote}.
  page prerequisites: #(#distribution #containers). TutorialLibrary register: page
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BlockClosure Component Composite Domain DomainSpec Edge ImageMigrationChain
  ImageSnapshotStore NodeService Object OrderedCollection Proxy ProxyHandler ReplicatedSession SharedBuffer
  SimNetwork Smalltalk String Supervisor SysAnalyzer SysCompiler SystemDictionary SystemOrganization TutorialExample
  TutorialLibrary TutorialPage Unit VmWorld WeakRef Workers"
