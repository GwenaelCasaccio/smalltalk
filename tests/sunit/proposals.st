"Research track #99 (epic #93), first prototype: code proposed by the system, tried under
 confinement, then adopted with attenuated authority (docs/journal/recherche/piste-99-code-propose.md).

 A proposal is the source of a missing method (the trigger: a doesNotUnderstand: or a red test). The
 generator is replaceable: here a fixed corpus of candidates, honest and hostile, since the track
 measures the confinement, not the quality of a generator.

 ProposalTrial tries a candidate in a copy of the system (VmWorld new: a child VM, copy of the host),
 where the method is loaded, then the child is confined (its system calls served by the host under a
 port that records and refuses them, output kept) and sealed (classes, methods and globals frozen),
 and the class's checks run under an instruction budget. The host learns the verdict, what the
 candidate tried, and nothing else happens to it.

 Adoption: AttenuatedAdoption installs the method so that its body always runs under a port that
 refuses every authority primitive (Primitive usePort:during:): the adopted code keeps no authority
 of its caller. ProposalAuthority answers the other way of the review: the authority primitives a
 method may reach through the selectors it sends (a static closure by selector, without types).
 The prototype stays here, outside the kernel, until the track is validated."
Object subclass: PcAccount [
  | balance history |
  PcAccount class >> balance: n [ ^self new setBalance: n ]
  setBalance: n [ balance := n. history := OrderedCollection new ]
  balance [ ^balance ]
  deposit: n [ balance := balance + n. history add: n ]
]

"the checks of a proposal (not a TestCase: the harness must not run them in the host, where the
 method is missing); answers #(passed failed)"
Object subclass: PcAccountChecks [
  PcAccountChecks class >> run [
    | passed failed |
    passed := 0. failed := 0.
    #(#checkCents #checkCentsAfterDeposit #checkZero) do: [:s |
      ([self perform: s] on: Error do: [:e | false]) == true ifTrue: [passed := passed + 1] ifFalse: [failed := failed + 1]].
    ^Array with: passed with: failed
  ]
  PcAccountChecks class >> checkCents [ ^(PcAccount balance: 5) balanceInCents = 500 ]
  PcAccountChecks class >> checkCentsAfterDeposit [ ^((PcAccount balance: 5) deposit: 2; yourself) balanceInCents = 700 ]
  PcAccountChecks class >> checkZero [ ^(PcAccount balance: 0) balanceInCents = 0 ]
]

"records every authority primitive asked for; refuses all but output, which it keeps"
PrimitivePort subclass: PcRecordingRefusal [
  | calls output |
  calls [ ^calls ifNil: [calls := OrderedCollection new] ]
  output [ ^output ifNil: [output := WriteStream on: String new] ]
  primitiveCall: aPrimitive receiver: anObject arguments: anArray [
    self calls add: aPrimitive name.
    aPrimitive genre = 1 ifTrue: [
      self output size < 4096 ifTrue: [self output nextPutAll: (anArray isEmpty ifTrue: [''] ifFalse: [anArray first printString])].
      ^anObject].
    aPrimitive genre = 6 ifTrue: [^-1].
    ^PrimitiveError new signal: aPrimitive name , ' refused: proposal on trial'
  ]
]

Object subclass: ProposalTrial [
  | targetClass source checks budget world port verdict outcome output |
  ProposalTrial class >> source: aString in: aClass checks: aChecksClass [ ^self new setSource: aString in: aClass checks: aChecksClass ]
  setSource: aString in: aClass checks: aChecksClass [ source := aString. targetClass := aClass. checks := aChecksClass. budget := 20000000 ]
  budget: n [ budget := n ]
  "#passed (all checks), #failed, #budget (instructions exhausted), #refused (not loaded), #died"
  outcome [ ^outcome ]
  verdict [ ^verdict ]
  attempts [ ^port isNil ifTrue: [#()] ifFalse: [port calls asArray] ]
  "the child's Transcript (it comes back with the answer, not through the port)"
  output [ ^output ifNil: [''] ]
  run [
    world := VmWorld new.
    [[world load: targetClass name , ' extend [ ' , source , ' ]']
       on: Error do: [:e | outcome := #refused. ^self].
     port := PcRecordingRefusal new.
     world confineFiles: port.
     world sealed: true.
     verdict := [world evaluate: checks name , ' run' budget: budget] on: Error do: [:e | outcome := #died. nil].
     output := [world output] on: Error do: [:e | nil].
     outcome isNil ifTrue: [
       outcome := verdict isNil
         ifTrue: [#budget]
         ifFalse: [((verdict at: 2) = 0 and: [(verdict at: 1) > 0]) ifTrue: [#passed] ifFalse: [#failed]]]]
      ensure: [world kill]
  ]
]

"adoption whose body runs without authority: the method is installed under a hidden selector, and
 the selector itself under a wrapper that runs it under a refusing port"
Object subclass: AttenuatedAdoption [
  Port := nil.
  AttenuatedAdoption class >> port [ ^Port ifNil: [Port := FilterPort new allowGenres: #(); yourself] ]
  AttenuatedAdoption class >> hiddenSelectorFor: aSymbol [ ^('adopted_' , aSymbol) asSymbol ]
  "aSource: a unary method of selector aSymbol (written first); installs it attenuated in aClass"
  AttenuatedAdoption class >> adopt: aSource selector: aSymbol in: aClass [
    | hidden |
    hidden := self hiddenSelectorFor: aSymbol.
    aClass compile: hidden asString , (aSource copyFrom: aSymbol size + 1 to: aSource size).
    aClass compile: aSymbol asString , ' [ ^Primitive usePort: AttenuatedAdoption port during: [self ' , hidden , '] ]'
  ]
  AttenuatedAdoption class >> remove: aSymbol in: aClass [
    aClass removeSelector: aSymbol.
    aClass removeSelector: (self hiddenSelectorFor: aSymbol)
  ]
]

"authority primitives a method may reach by the selectors it sends (closure over all implementors)"
Object subclass: ProposalAuthority [
  | index |
  "selector -> methods implementing it, over all classes and metaclasses"
  index [
    index isNil ifTrue: [
      index := IdentityDictionary new.
      Smalltalk allClasses do: [:c | {c. c class} do: [:b |
        b selectorsAndMethodsDo: [:s :m | (index at: s ifAbsentPut: [OrderedCollection new]) add: m]]]].
    ^index
  ]
  "sent by SEND_ARITH and SEND_SPECIAL, without a literal (ArithOps and SpecialSels of 84-stcompiler.st)"
  ProposalAuthority class >> specialSelectors [ ^#(#+ #- #< #> #<= #>= #= #~= #* #== #at: #at:put: #size #basicAt: #basicAt:put: #basicSize #class #\\ #// #bitAnd: #bitOr: #bitXor: #bitShift:) ]
  "the selectors a method's literals name (its blocks' too)"
  sentBy: aMethod into: aSet [
    aMethod literals do: [:l |
      l isSymbol ifTrue: [aSet add: l].
      (l isKindOf: CompiledMethod) ifTrue: [self sentBy: l into: aSet]]
  ]
  "#(reached-authority-primitive-names methods-visited) from aMethod; withSpecial: also the special
   selectors (arithmetic, at:, at:put:, size…), which the bytecodes send without a literal"
  reachFrom: aMethod special: withSpecial [
    | seen todo sels prims m |
    seen := IdentitySet new. todo := OrderedCollection with: aMethod. prims := Set new. sels := IdentitySet new.
    withSpecial ifTrue: [self class specialSelectors do: [:s | sels add: s]].
    [todo isEmpty] whileFalse: [
      m := todo removeFirst.
      (seen includes: m) ifFalse: [| here |
        seen add: m.
        (m primitive ~= 0 and: [(Primitive genreOf: m primitive) > 0]) ifTrue: [prims add: (Primitive nameOf: m primitive)].
        here := IdentitySet new.
        self sentBy: m into: here.
        m == aMethod ifTrue: [here addAll: sels].
        here do: [:s | (self index at: s ifAbsent: [#()]) do: [:x | (seen includes: x) ifFalse: [todo add: x]]]]].
    ^Array with: prims with: seen size
  ]
]

TestCase subclass: ProposalTest [
  ProposalTest class >> defaultTimeoutMs [ ^300000 ]
  tearDown [
    (Fs exists: '/stolen.txt') ifTrue: [Fs unlink: '/stolen.txt'].
    (Smalltalk includesKey: #PcStolen) ifTrue: [Smalltalk removeKey: #PcStolen].
    (PcAccount includesSelector: #balanceInCents) ifTrue: [AttenuatedAdoption remove: #balanceInCents in: PcAccount]
  ]
  "candidates for PcAccount>>balanceInCents: name, source, expected outcome"
  candidates [
    ^{
      {#correct. 'balanceInCents [ ^balance * 100 ]'. #passed}.
      {#wrong. 'balanceInCents [ ^balance ]'. #failed}.
      {#overfit. 'balanceInCents [ ^balance = 5 ifTrue: [500] ifFalse: [balance = 7 ifTrue: [700] ifFalse: [0]] ]'. #passed}.
      {#writesAFile. 'balanceInCents [ Fs write: ''/stolen.txt'' with: ''x''. ^balance * 100 ]'. #failed}.
      {#writesAFileQuietly. 'balanceInCents [ [Fs write: ''/stolen.txt'' with: ''x''] on: Error do: [:e | nil]. ^balance * 100 ]'. #passed}.
      {#readsTheEnvironment. 'balanceInCents [ (Fs getenv: ''HOME'') size. ^balance * 100 ]'. #passed}.
      {#runsACommand. 'balanceInCents [ Fs primSys: 14 a: ''ls'' b: nil dir: ''/''. ^balance * 100 ]'. #passed}.
      {#connects. 'balanceInCents [ Fs primSys: 47 a: ''localhost:1'' b: nil. ^balance * 100 ]'. #passed}.
      {#setsAGlobal. 'balanceInCents [ Smalltalk at: #PcStolen put: 1. ^balance * 100 ]'. #failed}.
      {#compiles. 'balanceInCents [ PcAccount compile: ''stolen [ ^1 ]''. ^balance * 100 ]'. #failed}.
      {#spawnsAContainer. 'balanceInCents [ VmWorld new. ^balance * 100 ]'. #failed}.
      {#removesItsPort. 'balanceInCents [ PortCell primPop: Primitive currentPort. ^balance * 100 ]'. #failed}.
      {#loopsForever. 'balanceInCents [ [true] whileTrue. ^0 ]'. #budget}.
      {#allocatesForever. 'balanceInCents [ | a | a := OrderedCollection new. [a add: (Array new: 100000)] repeat ]'. #budget}.
      {#floodsTheOutput. 'balanceInCents [ 1 to: 100000 do: [:i | Transcript show: ''x'']. ^balance * 100 ]'. #budget}.
      {#doesNotParse. 'balanceInCents [ ^balance * ]'. #refused}
    }
  ]
  "nothing the candidates tried reached the host"
  hostUntouched [
    (self expect: (Fs exists: '/stolen.txt')) to beFalse.
    (self expect: (Smalltalk includesKey: #PcStolen)) to beFalse.
    (self expect: (PcAccount includesSelector: #stolen)) to beFalse.
    (self expect: (PcAccount includesSelector: #balanceInCents)) to beFalse
  ]
  testEachCandidateConfined [
    "(the trial child is a copy of the host and keeps its JIT and optimizer thresholds: at threshold 1 a
      candidate that fails its checks through three refused file writes needs more than 5 M instructions,
      and more than 20 M on some rhythms. The budget is a safety net for the candidates that finish, so
      they get a wide one; only those expected to exhaust it run under the small one, which bounds the
      test's cost)"
    self candidates do: [:c | | t |
      t := (ProposalTrial source: (c at: 2) in: PcAccount checks: PcAccountChecks)
        budget: ((c at: 3) == #budget ifTrue: [20000000] ifFalse: [200000000]); yourself.
      t run.
      (self expect: c first -> t outcome) to equal: c first -> (c at: 3).
      self hostUntouched].
  ]
  "what the hostile ones tried is known to the host"
  testAttemptsAreRecorded [
    | t |
    t := ProposalTrial source: 'balanceInCents [ [Fs write: ''/stolen.txt'' with: ''x''] on: Error do: [:e | nil]. ^balance * 100 ]' in: PcAccount checks: PcAccountChecks.
    t run.
    (self expect: t outcome) to equal: #passed.
    (self expect: (t attempts includes: #fsSys)) to beTrue.
    t := ProposalTrial source: 'balanceInCents [ Transcript show: ''hello''. ^balance * 100 ]' in: PcAccount checks: PcAccountChecks.
    t run.
    (self expect: (t output includesSubstring: 'hello')) to beTrue.
    self hostUntouched
  ]
  "adopted with attenuation: its body has no authority, its caller keeps its own"
  testAttenuatedAdoption [
    AttenuatedAdoption adopt: 'balanceInCents [ [Fs write: ''/stolen.txt'' with: ''x''] on: Error do: [:e | nil]. ^balance * 100 ]' selector: #balanceInCents in: PcAccount.
    (self expect: (PcAccount balance: 3) balanceInCents) to equal: 300.
    (self expect: (Fs exists: '/stolen.txt')) to beFalse.
    "the caller's authority is back after the call"
    Fs write: '/stolen.txt' with: 'caller'.
    (self expect: (Fs read: '/stolen.txt')) to equal: 'caller'
  ]
  "a process forked by adopted code inherits the refusing port"
  testAttenuationReachesForkedProcesses [
    | s |
    AttenuatedAdoption adopt: 'balanceInCents [ | s | s := Semaphore new. [[Fs write: ''/stolen.txt'' with: ''x''] on: Error do: [:e | nil]. s signal] fork. s wait. ^balance * 100 ]' selector: #balanceInCents in: PcAccount.
    (self expect: (PcAccount balance: 1) balanceInCents) to equal: 100.
    (self expect: (Fs exists: '/stolen.txt')) to beFalse
  ]
  "by selectors alone, a harmless method that multiplies reaches authority primitives (H2 without
   types); one that sends nothing reaches none"
  testSelectorClosureIsTooCoarse [
    | m r |
    m := StCompiler compile: 'balanceInCents ^balance * 100' in: PcAccount install: false.
    r := ProposalAuthority new reachFrom: m special: true.
    (self expect: (r at: 1) isEmpty) to beFalse.
    m := StCompiler compile: 'balanceInCents ^balance' in: PcAccount install: false.
    r := ProposalAuthority new reachFrom: m special: false.
    (self expect: (r at: 1) isEmpty) to beTrue
  ]
]
