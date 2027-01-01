"Research track #104 (epic #93), first prototype: performance contracts checked on the optimized
 version of a method. A method declares <expect: #noAllocation> or <expect: #noSend> (or an Array of
 properties). PerfContract checks the contract on the IR SSA of the version the optimizer linked for
 the method, after the passes (its SsaMethod); a version linked without its IR on its translation; a
 method with no version on its own IR after the passes; a primitive is not checked. A witness is an instruction that breaks a property:
   noAllocation: NEW (an object that escapes: one that does not is replaced by slots), MAKEBLOCK (a
                 closure created), SEND and SUPERSEND (a call that stays: the callee may allocate);
   noSend:       SEND and SUPERSEND.
 The contract holds under the guards of the version: a guard that fails leaves the version
 (deoptimization), and the contract says nothing about the original code. A class test (ISCLASS) is
 not a guard: its failing side is code of the version. A witness found only on such sides makes the
 status #holdsOnProfiledPath (it breaks only for classes the profile never saw).
 The prototype stays outside the kernel until the track is validated
 (docs/journal/recherche/piste-104-contrats-performance.md)."
Object subclass: PerfWitness [
  | property kind selector detail method line path |
  PerfWitness class >> property: p kind: k selector: s method: m line: l [ ^self new setProperty: p kind: k selector: s method: m line: l ]
  setProperty: p kind: k selector: s method: m line: l [ property := p. kind := k. selector := s. method := m. line := l. path := #() ]
  property [ ^property ]
  kind [ ^kind ]
  selector [ ^selector ]
  method [ ^method ]
  line [ ^line ]
  detail [ ^detail ]
  detail: aString [ detail := aString ]
  "class tests that failed on the way to the witness (#() : on the profiled path)"
  path [ ^path ]
  path: anArray [ path := anArray ]
  isOnProfiledPath [ ^path isEmpty ]
  printOn: aStream [
    aStream nextPutAll: property; nextPutAll: ' broken: '; nextPutAll: kind.
    selector notNil ifTrue: [aStream nextPutAll: ' #'; nextPutAll: selector].
    method notNil ifTrue: [aStream nextPutAll: ' in '; nextPutAll: (PerfContract nameOf: method)].
    (line notNil and: [line > 0]) ifTrue: [aStream nextPutAll: ' line '; print: line].
    detail notNil ifTrue: [aStream nextPutAll: ' ('; nextPutAll: detail; nextPutAll: ')'].
    path isEmpty ifFalse: [
      aStream nextPutAll: ' [only when a class test fails:'.
      path do: [:c | aStream nextPutAll: ' not '; nextPutAll: c].
      aStream nextPutAll: ']']
  ]
]

Object subclass: PerfReport [
  | method properties status witnesses guards reason source |
  PerfReport class >> method: m properties: p [ ^self new setMethod: m properties: p ]
  setMethod: m properties: p [ method := m. properties := p. witnesses := OrderedCollection new. guards := OrderedCollection new. status := #unverified ]
  method [ ^method ]
  properties [ ^properties ]
  "#holds #holdsOnProfiledPath #broken #unverified #suspended"
  status [ ^status ]
  status: aSymbol [ status := aSymbol ]
  reason [ ^reason ]
  reason: aString [ reason := aString ]
  "#linked (the IR of the linked version), #translated (a version linked without its IR: its translation
   after the passes) or #method (no version: the method's own IR after the passes)"
  source [ ^source ]
  source: aSymbol [ source := aSymbol ]
  witnesses [ ^witnesses ]
  guards [ ^guards ]
  holds [ ^status == #holds ]
  isBroken [ ^status == #broken ]
  conclude [
    witnesses isEmpty ifTrue: [^status := #holds].
    (witnesses anySatisfy: [:w | w isOnProfiledPath]) ifTrue: [^status := #broken].
    status := #holdsOnProfiledPath
  ]
  printOn: aStream [
    aStream nextPutAll: (PerfContract nameOf: method); nextPutAll: ' expects'.
    properties do: [:p | aStream nextPutAll: ' '; nextPutAll: p].
    aStream nextPutAll: ': '; nextPutAll: status.
    source notNil ifTrue: [aStream nextPutAll: ' ('; nextPutAll: (source == #linked
      ifTrue: ['linked version']
      ifFalse: [source == #translated ifTrue: ['linked version, lowered without the IR: checked on its translation'] ifFalse: ['IR of the method, no version linked']]); nextPutAll: ')'].
    reason notNil ifTrue: [aStream nextPutAll: ' ('; nextPutAll: reason; nextPutAll: ')'].
    guards isEmpty ifFalse: [
      aStream nextPutAll: ', under guards:'.
      guards asSet asSortedCollection do: [:g | aStream nextPutAll: ' '; nextPutAll: g]].
    witnesses do: [:w | aStream nextPutAll: (String with: Character lf) , '  '; print: w]
  ]
]

Object subclass: PerfContract [
  "method -> {version checked on. report} (re-checking)"
  Watched := nil.
  PerfContract class >> sharedVariables [ ^#(#Watched) ]
  PerfContract class >> knownProperties [ ^#(#noAllocation #noSend) ]
  PerfContract class >> nameOf: m [
    (m isKindOf: CompiledMethod) ifFalse: [^m printString].
    m selector isNil ifTrue: [^'a block'].
    ^(m methodClass isNil ifTrue: ['?'] ifFalse: [m methodClass name]) , '>>' , m selector
  ]
  "properties aMethod declares by <expect: …> in its source"
  PerfContract class >> propertiesOf: aMethod [
    | src r |
    src := aMethod sourceString.
    (src isNil or: [(src indexOf: $<) = 0]) ifTrue: [^#()].
    r := OrderedCollection new.
    [(StParser parseMethod: src) pragmas do: [:p |
      p selector == #expect: ifTrue: [| a |
        a := p arguments first.
        (a isKindOf: Array) ifTrue: [r addAll: a] ifFalse: [r add: a]]]] on: Error do: [:e | ^#()].
    ^r asArray
  ]
  "the report of aMethod's declared contract (nil: no contract)"
  PerfContract class >> check: aMethod [
    | p |
    p := self propertiesOf: aMethod.
    p isEmpty ifTrue: [^nil].
    ^self check: aMethod properties: p
  ]
  PerfContract class >> check: aMethod properties: anArray [
    | report v map ssa |
    report := PerfReport method: aMethod properties: anArray.
    (anArray allSatisfy: [:x | self knownProperties includes: x]) ifFalse: [^report reason: 'unknown property'; yourself].
    "a primitive is not Smalltalk code: the contract would only see its fallback"
    aMethod primitive ~= 0 ifTrue: [^report reason: 'primitive method: the primitive itself is not checked'; yourself].
    v := aMethod optimizedVersion.
    map := v isNil ifTrue: [nil] ifFalse: [Deoptimizer mapOf: v].
    ssa := map isNil ifTrue: [nil] ifFalse: [map ssaMethod].
    ssa notNil
      ifTrue: [report source: #linked]
      ifFalse: [
        "a version linked without its IR (refused at lowering): its translation, as the lowering
         would make it; none linked: the method's own IR"
        ssa := [self methodIr: (v ifNil: [aMethod])] on: Error do: [:e |
          ^report reason: (v isNil ifTrue: ['no IR: '] ifFalse: ['linked version without IR, and none can be made: ']) , e messageText; yourself].
        report source: (v isNil ifTrue: [#method] ifFalse: [#translated])].
    self scan: ssa for: anArray into: report.
    report conclude.
    ^report
  ]
  "the IR of aMethod itself, verified, after the passes (as Optimizer class >> intLowered: makes it)"
  PerfContract class >> methodIr: aMethod [
    | ssa |
    ssa := SsaTranslator translate: aMethod.
    ssa setDependencies: #().
    ssa verify.
    ^SsaOptimizer optimize: ssa
  ]
  "optimize aMethod now (its profile must exist), then check the contract (declared, or anArray) on
   the version just made"
  PerfContract class >> optimizeAndCheck: aMethod [ ^self optimizeAndCheck: aMethod properties: (self propertiesOf: aMethod) ]
  PerfContract class >> optimizeAndCheck: aMethod properties: anArray [
    Optimizer forget: aMethod.
    Optimizer optimize: aMethod.
    ^self check: aMethod properties: anArray
  ]
  "--- re-checking: a contract is checked on one version; when the optimizer links another, or a
   deoptimization unlinks it, the next recheck says so (nothing is added on the hot path: the
   version linked is compared when asked)"
  PerfContract class >> watched [ ^Watched ifNil: [Watched := IdentityDictionary new] ]
  PerfContract class >> unwatchAll [ Watched := nil ]
  "check aMethod's declared contract now and remember the version it was checked on"
  PerfContract class >> watch: aMethod [
    | r |
    r := self check: aMethod.
    self watched at: aMethod put: (Array with: aMethod optimizedVersion with: r).
    ^r
  ]
  "the watched methods whose linked version changed since their last check, each re-checked: a
   method with no version left is #suspended (the contract was proved on a version that no longer
   runs); returns the new reports"
  PerfContract class >> recheck [
    | changed |
    changed := OrderedCollection new.
    self watched keys do: [:m | | e v r |
      e := self watched at: m.
      v := m optimizedVersion.
      v == (e at: 1) ifFalse: [
        r := (v isNil and: [(e at: 1) notNil])
          ifTrue: [(PerfReport method: m properties: (e at: 2) properties) status: #suspended; reason: 'the version it was checked on was unlinked (deoptimization or change)'; yourself]
          ifFalse: [self check: m].
        self watched at: m put: (Array with: v with: r).
        changed add: r]].
    ^changed asArray
  ]
  "--- scan"
  PerfContract class >> scan: ssa for: props into: report [
    | lits noAlloc noSend paths defs |
    lits := ssa literals.
    noAlloc := props includes: #noAllocation.
    noSend := props includes: #noSend.
    defs := self definitionsIn: ssa.
    paths := self failedTestsOf: ssa definitions: defs.
    ssa blocks doWithIndex: [:b :k |
      b instrs do: [:i | | op a w |
        op := i op.
        a := i args.
        w := nil.
        op = 7 ifTrue: [report guards add: (self nameOfLiteral: (lits at: (a at: 2) + 1))].
        op = 8 ifTrue: [report guards add: 'SmallInteger'].
        ((op = 5 or: [op = 40]) and: [noAlloc or: [noSend]]) ifTrue: [
          w := self witness: (noSend ifTrue: [#noSend] ifFalse: [#noAllocation]) kind: (op = 40 ifTrue: ['super send'] ifFalse: ['send'])
            selector: (lits at: (a at: 1) + 1) state: (a at: a size) ssa: ssa.
          (#(#+ #- #* #< #<= #> #>= #=) includes: w selector) ifTrue: [
            w detail: 'arithmetic not turned into an integer operation: an operand is not known to be a SmallInteger; ' , w detail]].
        (op = 48 and: [noAlloc]) ifTrue: [
          w := self witness: #noAllocation kind: 'allocation' selector: (lits at: (a at: 1) + 1) state: (a at: 4) ssa: ssa.
          w detail: 'a ' , (self nameOfLiteral: (lits at: (a at: 2) + 1)) , ' that escapes (stored, passed to a send, or returned)'].
        (op = 41 and: [noAlloc]) ifTrue: [
          w := PerfWitness property: #noAllocation kind: 'closure created' selector: nil method: ssa method line: nil.
          w detail: 'a block passed to a send that was not inlined'].
        w notNil ifTrue: [w path: (paths at: k). report witnesses add: w]]]
  ]
  PerfContract class >> nameOfLiteral: x [
    (x isKindOf: Behavior) ifTrue: [^x name].
    ^x printString
  ]
  "instruction that defines each value (Dictionary value -> SsaInstr)"
  PerfContract class >> definitionsIn: ssa [
    | d |
    d := Dictionary new.
    ssa blocks do: [:b | b instrs do: [:i | i value notNil ifTrue: [d at: i value put: i]]].
    ^d
  ]
  "for each block (1-based), the class tests (ISCLASS) whose failing side dominates it: names of the
   classes tested"
  PerfContract class >> failedTestsOf: ssa definitions: defs [
    | blocks n preds dom changed falseSide out |
    blocks := ssa blocks.
    n := blocks size.
    preds := (1 to: n) collect: [:k | OrderedCollection new].
    blocks doWithIndex: [:b :k | b successors do: [:s | (preds at: s + 1) add: k]].
    "dominators as sets (small IRs: the plain iterative algorithm)"
    dom := (1 to: n) collect: [:k | k = 1 ifTrue: [Set with: 1] ifFalse: [nil]].
    changed := true.
    [changed] whileTrue: [
      changed := false.
      2 to: n do: [:k | | new |
        new := nil.
        (preds at: k) do: [:p | (dom at: p) notNil ifTrue: [
          new := new isNil ifTrue: [Set withAll: (dom at: p)] ifFalse: [new select: [:x | (dom at: p) includes: x]]]].
        new notNil ifTrue: [
          new add: k.
          ((dom at: k) notNil and: [(dom at: k) size = new size]) ifFalse: [dom at: k put: new. changed := true]]]].
    "failing side of each class test: the false successor of a BRANCH on an ISCLASS, if it has no
     other predecessor"
    falseSide := Dictionary new.
    blocks doWithIndex: [:b :k | | t c |
      t := b terminator.
      (t op = 31 and: [(c := defs at: (t args at: 1) ifAbsent: [nil]) notNil and: [c op = 6]]) ifTrue: [| f |
        f := (t args at: 3) + 1.
        (preds at: f) size = 1 ifTrue: [falseSide at: f put: (self nameOfLiteral: (ssa literals at: (c args at: 2) + 1))]]].
    out := Array new: n.
    1 to: n do: [:k |
      out at: k put: ((dom at: k) isNil
        ifTrue: [#()]
        ifFalse: [((dom at: k) asSortedCollection select: [:f | falseSide includesKey: f]) asArray collect: [:f | falseSide at: f]])].
    ^out
  ]
  "the witness of an instruction whose deoptimization state is d: its innermost frame (method, pc,
   line); a frame other than the method's own is code inlined into the version"
  PerfContract class >> witness: prop kind: kind selector: sel state: d ssa: ssa [
    | frames f m pc w |
    frames := (d isNil or: [d < 0 or: [d >= ssa deopts size]]) ifTrue: [#()] ifFalse: [ssa deopts at: d + 1].
    frames isEmpty ifTrue: [^PerfWitness property: prop kind: kind selector: sel method: ssa method line: nil].
    f := frames last.
    m := f at: 1.
    pc := f at: 2.
    w := PerfWitness property: prop kind: kind selector: sel method: m line: ((m isKindOf: CompiledMethod) ifTrue: [m lineAt: pc] ifFalse: [nil]).
    frames size > 1 ifTrue: [w detail: 'inlined from ' , (self nameOf: m) , ' into ' , (self nameOf: (frames first at: 1)) , ', ' , (self explainSite: m pc: pc)].
    w detail isNil ifTrue: [w detail: (self explainSite: m pc: pc)].
    ^w
  ]
  "why a send that stays at pc of m was not inlined, from the site's profile"
  PerfContract class >> explainSite: m pc: pc [
    | prof site |
    (m isKindOf: CompiledMethod) ifFalse: [^'unknown site'].
    prof := m sendProfile.
    prof isNil ifTrue: [^'no send profile for this method'].
    site := prof detect: [:s | (s at: 1) = pc] ifNone: [nil].
    site isNil ifTrue: [^'site not reached while profiling'].
    (site at: 3) == true ifTrue: [^'megamorphic site'].
    (site at: 2) isEmpty ifTrue: [^'no class recorded at the site (only the inline fast path ran, or never reached)'].
    (site at: 2) size > 1 ifTrue: [^'polymorphic site:' , ((site at: 2) inject: '' into: [:acc :c | acc , ' ' , c name])].
    ^'monomorphic site (' , (site at: 2) first name , '), callee not inlined'
  ]
]

"profiles of the sends kept for the translations that follow (otherwise only while the optimizer runs)"
Eval [ Optimizer profileSends ]
Object subclass: PcPoint [
  | x y |
  PcPoint class >> x: ax y: ay [ ^self basicNew setX: ax y: ay ]
  setX: ax y: ay [ x := ax. y := ay ]
  x [ ^x ] y [ ^y ]
]
PcPoint subclass: PcPoint1 [ x [ ^x + 1 ] ]
PcPoint subclass: PcPoint2 [ x [ ^x + 2 ] ]
PcPoint subclass: PcPoint3 [ x [ ^x + 3 ] ]
PcPoint subclass: PcPoint4 [ x [ ^x + 4 ] ]
PcPoint subclass: PcPoint5 [ x [ ^x + 5 ] ]
Object subclass: PcBench [
  | last |
  "an object replaced by slots, integer arithmetic promoted: nothing allocated, nothing sent"
  pts: n [
    <expect: #(#noAllocation #noSend)>
    | s |
    s := 0.
    1 to: n do: [:i | s := s + (PcPoint x: i y: 1) x].
    ^s
  ]
  "mutation of pts: the object escapes (kept in an instance variable)"
  keep: n [
    <expect: #noAllocation>
    1 to: n do: [:i | last := PcPoint x: i y: 0].
    ^last x
  ]
  "mutation: an indexed allocation (new: is not inlined as an allocation)"
  arr: n [
    <expect: #noAllocation>
    | s |
    s := 0.
    1 to: n do: [:i | s := s + (Array new: 2) size].
    ^s
  ]
  "mutation: a send that cannot be inlined (its callee uses thisContext)"
  probed: n [
    <expect: #noAllocation>
    | s |
    s := 0.
    1 to: n do: [:i | s := s + (PcPoint x: i y: 1) x + self probe].
    ^s
  ]
  probe [ ^thisContext pc - thisContext pc ]
  "the classes of the elements decide: with PcPoints only, x is inlined"
  sumX: a [
    <expect: #noAllocation>
    | s |
    s := 0.
    a do: [:p | s := s + p x].
    ^s
  ]
]

TestCase subclass: PerfContractTest [
  PerfContractTest class >> defaultTimeoutMs [ ^120000 ]
  tearDown [
    PerfContract unwatchAll.
    PcBench selectors do: [:s | Optimizer mirror linkOptimized: nil for: PcBench >> s dependencies: #()]
  ]
  "warmed up to its translation (skipped if the method JIT is off), then optimized and checked"
  check: sel warm: aBlock [
    | m n |
    m := PcBench >> sel.
    n := 0.
    [m sendProfile isNil and: [n < 30000]] whileTrue: [aBlock value. n := n + 1].
    m sendProfile isNil ifTrue: [^self skip: 'method JIT off'].
    5 timesRepeat: aBlock.
    ^PerfContract optimizeAndCheck: m
  ]
  testDeclaredProperties [
    (self expect: (PerfContract propertiesOf: PcBench >> #pts:)) to equal: #(#noAllocation #noSend).
    (self expect: (PerfContract propertiesOf: PcBench >> #keep:)) to equal: #(#noAllocation).
    (self expect: (PerfContract propertiesOf: PcBench >> #probe)) to equal: #().
    (self expect: (PerfContract check: PcBench >> #probe)) to beNil
  ]
  testUnknownPropertyIsUnverified [
    | r |
    r := PerfContract check: PcBench >> #probe properties: #(#fast).
    (self expect: r status) to equal: #unverified.
    (self expect: r reason) to equal: 'unknown property'
  ]
  "a primitive is not checked: only its fallback would be seen"
  testPrimitiveIsUnverified [
    | r |
    r := PerfContract check: String >> #hash properties: #(#noAllocation).
    (self expect: r status) to equal: #unverified.
    (self expect: (r reason includesSubstring: 'primitive')) to beTrue
  ]
  testHoldsOnTheLinkedVersion [
    | b r |
    b := PcBench new.
    r := self check: #pts: warm: [b pts: 5].
    (self expect: r source) to equal: #linked.
    (self expect: r status) to equal: #holds.
    (self expect: r witnesses isEmpty) to beTrue.
    (self expect: (r guards includes: 'SmallInteger')) to beTrue.
    (self expect: (b pts: 300)) to equal: 45150
  ]
  "the object escapes: the allocation is named, with its method, line and reason"
  testEscapingObjectIsAWitness [
    | b r w |
    b := PcBench new.
    r := self check: #keep: warm: [b keep: 5].
    (self expect: r status) to equal: #broken.
    w := r witnesses detect: [:x | x kind = 'allocation'] ifNone: [nil].
    (self expect: w notNil) to beTrue.
    (self expect: w selector) to equal: #basicNew.
    (self expect: w method) to equal: PcPoint class >> #x:y:.
    (self expect: w isOnProfiledPath) to beTrue.
    (self expect: (w detail includesSubstring: 'escapes')) to beTrue.
    (self expect: (w detail includesSubstring: 'PcPoint')) to beTrue
  ]
  testIndexedAllocationIsAWitness [
    | b r w |
    b := PcBench new.
    r := self check: #arr: warm: [b arr: 5].
    (self expect: r status) to equal: #broken.
    w := r witnesses detect: [:x | x selector == #basicNew: and: [x isOnProfiledPath]] ifNone: [nil].
    (self expect: w notNil) to beTrue.
    (self expect: (w detail includesSubstring: 'inlined from Class>>inlinedNewSized:')) to beTrue
  ]
  "the send that stays is named, at its line in the source of the method"
  testSendNotInlinedIsAWitness [
    | b r w |
    b := PcBench new.
    r := self check: #probed: warm: [b probed: 5].
    (self expect: r status) to equal: #broken.
    w := r witnesses detect: [:x | x selector == #probe] ifNone: [nil].
    (self expect: w notNil) to beTrue.
    (self expect: w method) to equal: PcBench >> #probed:.
    (self expect: w line) to equal: 5.
    (self expect: (w detail includesSubstring: 'monomorphic site (PcBench), callee not inlined')) to beTrue
  ]
  "noSend is stricter than noAllocation: pts: has neither"
  testNoSendOnTheLinkedVersion [
    | b r |
    b := PcBench new.
    r := self check: #pts: warm: [b pts: 5].
    (self expect: r properties) to equal: #(#noAllocation #noSend).
    (self expect: r holds) to beTrue.
    r := PerfContract check: PcBench >> #pts: properties: #(#noSend).
    (self expect: r holds) to beTrue
  ]
  "a re-check sees the version change: unlinked (deoptimization) is #suspended, a new version is
   checked again; with other classes in the profile, the explanation names them"
  testRecheckFollowsTheVersion [
    | b m r points mixed changed |
    b := PcBench new.
    m := PcBench >> #sumX:.
    points := (1 to: 10) asArray collect: [:i | PcPoint x: i y: 0].
    mixed := {PcPoint. PcPoint1. PcPoint2. PcPoint3. PcPoint4. PcPoint5} collect: [:c | c x: 1 y: 0].
    r := self check: #sumX: warm: [b sumX: points].
    (self expect: r source) to equal: #linked.
    (self expect: r isBroken) to beFalse.
    PerfContract watch: m.
    (self expect: PerfContract recheck) to equal: #().
    Optimizer mirror linkOptimized: nil for: m dependencies: #().
    changed := PerfContract recheck.
    (self expect: changed size) to equal: 1.
    (self expect: changed first status) to equal: #suspended.
    (self expect: PerfContract recheck) to equal: #().
    "other classes reach the site: optimized again, the send stays, and the reason names it"
    100 timesRepeat: [b sumX: mixed].
    Optimizer forget: m.
    Optimizer optimize: m.
    changed := PerfContract recheck.
    (self expect: changed size) to equal: 1.
    (self expect: changed first status) to equal: #broken.
    (self expect: (changed first witnesses anySatisfy: [:w | w selector == #x and: [w detail includesSubstring: 'morphic site']])) to beTrue
  ]

  "--- kernel methods, contracts declared here (the kernel is left unchanged by the prototype); each is
   checked on its linked version, or on its own IR after the passes"
  kernelCases [
    | a oc d |
    a := (1 to: 64) asArray. oc := OrderedCollection withAll: a.
    d := Dictionary new. 1 to: 20 do: [:i | d at: i put: i].
    ^{
      {SequenceableCollection >> #first. [a first]. #notBroken}.
      {SequenceableCollection >> #last. [a last]. #notBroken}.
      {SequenceableCollection >> #isEmpty. [a isEmpty]. #notBroken}.
      "OrderedCollection>>size inlined: last - first + 1 on instance variables, not known to be SmallIntegers"
      {Collection >> #notEmpty. [oc notEmpty]. #broken}.
      {OrderedCollection >> #first. [oc first]. #notBroken}.
      {SequenceableCollection >> #indexOf:. [a indexOf: 40]. #broken}.
      {Magnitude >> #between:and:. [5 between: 1 and: 9]. #broken}.
      {Integer >> #gcd:. [12 gcd: 18]. #broken}.
      {Integer >> #factorial. [20 factorial]. #broken}.
      {Dictionary >> #at:. [d at: 7]. #broken}.
      "value: sent to the block argument: never inlined"
      {OrderedCollection >> #do:. [oc do: [:x | x]]. #broken}.
      "the new collection is returned"
      {SequenceableCollection >> #reverse. [a reverse]. #broken}}
  ]
  testKernelMethods [
    | checked |
    checked := OrderedCollection new.
    self kernelCases do: [:c | | m blk r n ours |
      m := c at: 1. blk := c at: 2.
      n := 0.
      "warmed up to its profile; a method translated before profiling was on (JIT at threshold 1)
       never gets one, and a version may already be linked (optimizer at threshold 1): it is then
       checked as it is, and the expected status (which depends on the classes profiled) is not
       asserted"
      [m sendProfile isNil and: [m optimizedVersion isNil and: [n < 30000]]] whileTrue: [blk value. n := n + 1].
      5 timesRepeat: blk.
      ours := m sendProfile notNil and: [m optimizedVersion isNil].
      r := ours
        ifTrue: [PerfContract optimizeAndCheck: m properties: #(#noAllocation)]
        ifFalse: [PerfContract check: m properties: #(#noAllocation)].
      checked add: r.
      (self expect: (#(#holds #holdsOnProfiledPath #broken) includes: r status) -> r printString) to equal: true -> r printString.
      ours ifTrue: [
        (c at: 3) == #broken
          ifTrue: [(self expect: r status -> m) to equal: #broken -> m]
          ifFalse: [(self expect: r isBroken -> r printString) to equal: false -> r printString]].
      r witnesses do: [:w |
        (self expect: (w method isKindOf: CompiledMethod)) to beTrue.
        (self expect: w detail notNil) to beTrue]].
    (self expect: checked size) to equal: 12
  ]

  "the report reads as a sentence per witness"
  testReportText [
    | b r s |
    b := PcBench new.
    r := self check: #probed: warm: [b probed: 5].
    s := r printString.
    (self expect: (s includesSubstring: 'PcBench>>probed: expects noAllocation: broken (linked version)')) to beTrue.
    (self expect: (s includesSubstring: 'noAllocation broken: send #probe in PcBench>>probed: line 5')) to beTrue
  ]
]
