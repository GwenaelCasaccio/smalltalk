"IR de bas niveau du JIT (épique #455, étapes 1 et 2 ; SysRtLir dans st/kernel/99-xsystemzruntime.st) :
 des LIR écrites à la main, données au runtime en octets (LispEnvironment lir:mode:), sont acceptées ou
 refusées par son vérificateur avec la raison et le mot fautif ; une LIR acceptée se désassemble, et le
 générateur en tire les instructions de la VM (pile, locaux, formes de l'arbre) ; des octets
 quelconques sont refusés par un message, jamais par une erreur."
Object subclass: LirBytes [
  | types labels code |
  LirBytes class >> new [ ^super new init ]
  init [ types := OrderedCollection new. labels := 0. code := OrderedCollection new ]
  "registre de type ty : 0 inconnu, 1 mot, 2 objet"
  reg: ty [ types add: ty. ^types size - 1 ]
  word [ ^self reg: 1 ]
  obj [ ^self reg: 2 ]
  label [ labels := labels + 1. ^labels - 1 ]
  r: k [ ^k * 4 ]
  imm: v [ ^v * 4 + 1 ]
  glob: aName [ ^(LispEnvironment runtime globalNamed: aName) address * 4 + 2 ]
  lab: k [ ^k * 4 + 3 ]
  fn: aName [ ^self imm: (LispEnvironment runtime functionNamed: aName) entry ]
  op: op d: d [ ^self op: op d: d args: #() ]
  op: op d: d args: anArray [ code add: op + (256 * anArray size); add: d; addAll: anArray ]
  place: k [ ^self op: 12 d: -1 args: {self lab: k} ]
  ret: w [ ^self op: 8 d: -1 args: {w} ]
  putWord: v on: s [ | w | w := v < 0 ifTrue: [v + (1 bitShift: 64)] ifFalse: [v]. 0 to: 7 do: [:k | s nextPut: ((w bitShift: -8 * k) bitAnd: 255)] ]
  bytes [ | s |
    s := WriteStream on: (ByteArray new: 64).
    self putWord: types size on: s. self putWord: labels on: s. self putWord: code size on: s.
    types do: [:t | s nextPut: t].
    (types size + 7 // 8 * 8 - types size) timesRepeat: [s nextPut: 0].
    code do: [:w | self putWord: w on: s].
    ^ByteArray withAll: s contents ]
  check [ ^LispEnvironment runtime lir: self bytes mode: 0 ]
  text [ ^LispEnvironment runtime lir: self bytes mode: 1 ]
  "instructions de la VM tirées par le générateur (étape 2) : opcodes, ou le refus"
  generated [ | t |
    t := LispEnvironment runtime lir: self bytes mode: 2.
    (t isNil or: [(t at: 1) isDigit not]) ifTrue: [^t].
    ^((t splitLines reject: [:l | l isEmpty]) collect: [:l | (l readStream upTo: $ ) asNumber]) asArray ]
  "lignes du générateur (opcode et opérande)"
  generatedLines [ ^((LispEnvironment runtime lir: self bytes mode: 2) splitLines reject: [:l | l isEmpty]) asArray ]
]

TestCase subclass: LirVerifierTest [
  "r0 := 5 ; r1 := r0 + 2 ; ret r1"
  simple [ | b r0 r1 |
    b := LirBytes new. r0 := b word. r1 := b word.
    b op: 1 d: r0 args: {b imm: 5}.
    b op: 16 d: r1 args: {b r: r0. b imm: 2}.
    b ret: (b r: r1).
    ^b ]
  testAcceptsAStraightProgram [ (self expect: self simple check) to equal: nil ]
  testDisassembles [
    (self expect: self simple text) to equal: 'lir 2 registres r0:m r1:m
  r0 = mov 5
  r1 = add r0, 2
  ret r1
' ]
  testRefusesAReadBeforeAnyWrite [ | b r0 r1 |
    b := LirBytes new. r0 := b word. r1 := b word.
    b op: 16 d: r1 args: {b r: r0. b imm: 1}.
    b ret: (b r: r1).
    (self expect: b check) to equal: 'registre lu avant d''être écrit (mot 0)' ]
  "écrit sur un seul des deux chemins"
  testRefusesARegisterWrittenOnOnePathOnly [ | b r0 l |
    b := LirBytes new. r0 := b word. l := b label.
    b op: 10 d: -1 args: {b imm: 1. b lab: l}.
    b op: 1 d: r0 args: {b imm: 1}.
    b place: l.
    b ret: (b r: r0).
    (self expect: b check) to equal: 'registre lu avant d''être écrit (mot 10)' ]
  testAcceptsARegisterWrittenOnBothPaths [ | b r0 l e |
    b := LirBytes new. r0 := b word. l := b label. e := b label.
    b op: 11 d: -1 args: {b imm: 1. b lab: l}.
    b op: 1 d: r0 args: {b imm: 1}.
    b op: 9 d: -1 args: {b lab: e}.
    b place: l.
    b op: 1 d: r0 args: {b imm: 2}.
    b place: e.
    b ret: (b r: r0).
    (self expect: b check) to equal: nil ]
  "une boucle : le registre écrit avant elle reste écrit à son début"
  testAcceptsALoop [ | b i head exit c |
    b := LirBytes new. i := b word. c := b word. head := b label. exit := b label.
    b op: 1 d: i args: {b imm: 0}.
    b place: head.
    b op: 31 d: c args: {b r: i. b imm: 10}.
    b op: 11 d: -1 args: {b r: c. b lab: exit}.
    b op: 16 d: i args: {b r: i. b imm: 1}.
    b op: 9 d: -1 args: {b lab: head}.
    b place: exit.
    b ret: (b r: i).
    (self expect: b check) to equal: nil.
    (self expect: (b text includesSubstring: 'L0:
  r1 = lt r0, 10
  brf r1, L1')) to equal: true ]
  testRefusesAJumpToAnAbsentLabel [ | b l |
    b := LirBytes new. l := b label.
    b op: 9 d: -1 args: {b lab: l}.
    (self expect: b check) to equal: 'saut vers une étiquette absente (mot 0)' ]
  testRefusesAnEndWithoutReturn [ | b r0 |
    b := LirBytes new. r0 := b word.
    b op: 1 d: r0 args: {b imm: 1}.
    (self expect: b check) to equal: 'fin sans retour ni saut (mot 0)' ]
  testRefusesALabelPlacedTwice [ | b l |
    b := LirBytes new. l := b label.
    b place: l. b place: l. b ret: (b imm: 0).
    (self expect: b check) to equal: 'étiquette placée deux fois (mot 3)' ]
  testRefusesMalformedInstructions [ | b r0 |
    b := LirBytes new. r0 := b word.
    b op: 99 d: r0 args: {b imm: 1}. b ret: (b imm: 0).
    (self expect: b check) to equal: 'opcode inconnu (mot 0)'.
    b := LirBytes new. r0 := b word.
    b op: 16 d: r0 args: {b imm: 1}. b ret: (b imm: 0).
    (self expect: b check) to equal: 'nombre d''opérandes (mot 0)'.
    b := LirBytes new. r0 := b word.
    b op: 16 d: -1 args: {b imm: 1. b imm: 2}. b ret: (b imm: 0).
    (self expect: b check) to equal: 'destination attendue (mot 0)'.
    b := LirBytes new. r0 := b word.
    b op: 16 d: 7 args: {b imm: 1. b imm: 2}. b ret: (b imm: 0).
    (self expect: b check) to equal: 'destination hors des bornes (mot 0)'.
    b := LirBytes new. r0 := b word.
    b op: 16 d: r0 args: {b r: 5. b imm: 2}. b ret: (b imm: 0).
    (self expect: b check) to equal: 'registre hors des bornes (mot 0)'.
    b := LirBytes new.
    b op: 9 d: -1 args: {b imm: 0}.
    (self expect: b check) to equal: 'étiquette attendue (mot 0)' ]
  testGlobalsMustBeKnown [ | b r0 |
    b := LirBytes new. r0 := b word.
    b op: 1 d: r0 args: {b glob: 'ip-pc'}. b ret: (b r: r0).
    (self expect: b check) to equal: nil.
    (self expect: (b text includesSubstring: 'r0 = mov @ip-pc')) to equal: true.
    b := LirBytes new. r0 := b word.
    b op: 1 d: r0 args: {8 * 4 + 2}. b ret: (b r: r0).
    (self expect: b check) to equal: 'globale inconnue (mot 0)'.
    b := LirBytes new.
    b op: 6 d: -1 args: {b glob: 'ip-pc'. b imm: 3}. b ret: (b imm: 0).
    (self expect: b check) to equal: nil ]
  testCallsNameAKnownFunctionWithItsArity [ | b r |
    b := LirBytes new.
    b op: 7 d: -1 args: {b fn: 'gc-check!'}. b ret: (b imm: 0).
    (self expect: b check) to equal: nil.
    (self expect: (b text includesSubstring: 'call gc-check!')) to equal: true.
    b := LirBytes new.
    b op: 7 d: -1 args: {b fn: 'gc-check!'. b imm: 1}. b ret: (b imm: 0).
    (self expect: b check) to equal: 'appel d''une autre arité (mot 0)'.
    b := LirBytes new.
    b op: 7 d: -1 args: {b fn: 'heap-verify'}. b ret: (b imm: 0).
    (self expect: b check) to equal: 'fonction inconnue (mot 0)'.
    b := LirBytes new. r := b word.
    b op: 7 d: r args: {b fn: 'oop-class'. b imm: 3}. b ret: (b r: r).
    (self expect: b check) to equal: nil.
    (self expect: (b text includesSubstring: '= call oop-class')) to equal: true ]
  "un registre objet ne reste pas vivant à travers un appel qui peut collecter"
  testObjectRegistersDoNotLiveAcrossASafepoint [ | b c |
    b := LirBytes new. c := b obj.
    b op: 1 d: c args: {b glob: 'ip-ctx'}.
    b op: 7 d: -1 args: {b fn: 'gc-check!'}.
    b ret: (b r: c).
    (self expect: b check) to equal: 'registre objet vivant à travers un point sûr (mot 3)'.
    "relu après l'appel"
    b := LirBytes new. c := b obj.
    b op: 1 d: c args: {b glob: 'ip-ctx'}.
    b op: 7 d: -1 args: {b fn: 'gc-check!'}.
    b op: 1 d: c args: {b glob: 'ip-ctx'}.
    b ret: (b r: c).
    (self expect: b check) to equal: nil.
    "un appel qui ne collecte pas"
    b := LirBytes new. c := b obj.
    b op: 1 d: c args: {b glob: 'ip-ctx'}.
    b op: 7 d: -1 args: {b fn: 'ctx-touch!'. b r: c}.
    b ret: (b r: c).
    (self expect: b check) to equal: nil.
    "fenêtre d'interruption"
    b := LirBytes new. c := b obj.
    b op: 1 d: c args: {b glob: 'ip-ctx'}.
    b op: 13 d: -1. b op: 14 d: -1.
    b ret: (b r: c).
    (self expect: b check) to equal: 'registre objet vivant à travers un point sûr (mot 3)' ]
  "un registre mot ne reçoit ni un objet ni une adresse dérivée d'un objet"
  testWordRegistersDoNotHoldObjects [ | b w |
    b := LirBytes new. w := b word.
    b op: 1 d: w args: {b glob: 'ip-ctx'}. b ret: (b r: w).
    (self expect: b check) to equal: 'objet copié dans un registre mot (mot 0)'.
    b := LirBytes new. w := b word.
    b op: 16 d: w args: {b glob: 'ip-ctx'. b imm: 8}. b ret: (b r: w).
    (self expect: b check) to equal: 'adresse d''un objet dans un registre mot (mot 0)'.
    b := LirBytes new. w := b word.
    b op: 21 d: w args: {b glob: 'ip-ctx'. b imm: 7}. b ret: (b r: w).
    (self expect: b check) to equal: nil.
    b := LirBytes new. w := b word.
    b op: 27 d: w args: {b glob: 'ip-ctx'. b glob: 'st-nil'}. b ret: (b r: w).
    (self expect: b check) to equal: nil.
    "registres de type inconnu : aucune règle"
    b := LirBytes new. w := b reg: 0.
    b op: 1 d: w args: {b glob: 'ip-ctx'}.
    b op: 7 d: -1 args: {b fn: 'gc-check!'}.
    b ret: (b r: w).
    (self expect: b check) to equal: nil ]
  "la destination d'une opération avec dépassement n'est pas écrite sur le chemin du dépassement"
  testOverflowTargetDoesNotSeeTheDestination [ | b x s l |
    b := LirBytes new. x := b word. s := b word. l := b label.
    b op: 1 d: x args: {b imm: 7}.
    b op: 35 d: s args: {b r: x. b imm: 1. b lab: l}.
    b ret: (b r: s).
    b place: l.
    b ret: (b r: s).
    (self expect: b check) to equal: 'registre lu avant d''être écrit (mot 14)'.
    b := LirBytes new. x := b word. s := b word. l := b label.
    b op: 1 d: x args: {b imm: 7}.
    b op: 35 d: s args: {b r: x. b imm: 1. b lab: l}.
    b ret: (b r: s).
    b place: l.
    b ret: (b r: x).
    (self expect: b check) to equal: nil.
    (self expect: (b text includesSubstring: 'r1 = addo r0, 1, L0')) to equal: true ]
  testLargeConstantsAndUnknownTypesAreNamed [ | b k |
    b := LirBytes new. k := b word.
    b op: 38 d: k args: {SmallInteger maxVal}. b ret: (b r: k).
    (self expect: b check) to equal: nil.
    (self expect: (b text includesSubstring: 'r0 = konst ', SmallInteger maxVal printString)) to equal: true ]
  testRefusesForgedBytes [
    (self expect: (LispEnvironment runtime lir: #[1 2 3] mode: 0)) to equal: 'forme des octets'.
    (self expect: (LispEnvironment runtime lir: (ByteArray new: 24) mode: 0)) to equal: 'code vide (mot 0)'.
    "tailles démesurées"
    (self expect: (LispEnvironment runtime lir: #[255 255 255 255 255 255 255 127 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0] mode: 0)) to equal: 'forme des octets'.
    "type de registre inconnu"
    (self expect: (LispEnvironment runtime lir: #[1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 9 0 0 0 0 0 0 0] mode: 0)) to equal: 'forme des octets'.
    (self expect: [LispEnvironment runtime lir: #[1 2 3] mode: 3]) to raise: Error ]
  "octets pris au hasard : un refus ou une acceptation, rien d'autre"
  testRandomBytesAreRefusedCleanly [ | rnd base |
    rnd := TypeRandom seed: 455.
    base := self simple bytes.
    1 to: 300 do: [:k | | forged r |
      forged := base copy.
      1 to: 3 do: [:j | forged at: (rnd between: 25 and: forged size) put: (rnd between: 0 and: 255)].
      r := LispEnvironment runtime lir: forged mode: 1.
      (self expect: (r isNil or: [r isString])) to equal: true] ]
]

TestCase subclass: LirGeneratorTest [
  "opcodes de la VM : 2 Push, 3 Pop, 4 Dup, 22 Add, 24 Mul, 28 AddOvf, 44 Jump, 45 JmpIfTrue,
   46 JmpIfFalse, 47 Alloc, 49 LoadLocal, 50 StoreLocal, 51 Load, 74 Call, 75 Ret"
  testTemporariesStayOnTheStack [ | b r0 r1 |
    b := LirBytes new. r0 := b word. r1 := b word.
    b op: 18 d: r0 args: {b imm: 2. b imm: 3}.
    b op: 16 d: r1 args: {b r: r0. b imm: 1}.
    b ret: (b r: r1).
    (self expect: b generatedLines) to equal: #('2 2' '2 3' '24' '2 1' '22' '75 1') ]
  "un registre lu deux fois est rangé dans un local"
  testARegisterReadTwiceGoesToALocal [ | b r0 r1 |
    b := LirBytes new. r0 := b word. r1 := b word.
    b op: 16 d: r0 args: {b imm: 1. b imm: 2}.
    b op: 16 d: r1 args: {b r: r0. b r: r0}.
    b ret: (b r: r1).
    (self expect: b generatedLines) to equal: #('47 1' '2 1' '2 2' '22' '50 0' '49 0' '49 0' '22' '75 1') ]
  "une valeur écrite sur deux chemins traverse la jonction sur la pile"
  testAValueCrossesAJoinOnTheStack [ | b r0 r1 l0 l1 |
    b := LirBytes new. r0 := b word. r1 := b word. l0 := b label. l1 := b label.
    b op: 1 d: r0 args: {b glob: 'ip-pc'}.
    b op: 11 d: -1 args: {b r: r0. b lab: l0}.
    b op: 1 d: r1 args: {b imm: 5}.
    b op: 9 d: -1 args: {b lab: l1}.
    b place: l0.
    b op: 1 d: r1 args: {b imm: 7}.
    b place: l1.
    b ret: (b r: r1).
    (self expect: b generated) to equal: #(2 51 46 2 44 2 75).
    (self expect: (b generatedLines copyFrom: 3 to: 6)) to equal: #('46 5' '2 5' '44 6' '2 7') ]
  "un saut sur un registre lu aussi après la jonction le garde : Dup, saut, Pop (and en valeur)"
  testABranchOnAValueStillNeededDuplicatesIt [ | b r0 l0 |
    b := LirBytes new. r0 := b word. l0 := b label.
    b op: 1 d: r0 args: {b glob: 'ip-pc'}.
    b op: 11 d: -1 args: {b r: r0. b lab: l0}.
    b op: 1 d: r0 args: {b imm: 3}.
    b place: l0.
    b ret: (b r: r0).
    (self expect: b generated) to equal: #(2 51 4 46 3 2 75) ]
  "addo, saut vers la jonction et étiquette du dépassement : AddOvf, JmpIfFalse, Pop"
  testOverflowTakesTheShortForm [ | b r0 l0 l1 |
    b := LirBytes new. r0 := b word. l0 := b label. l1 := b label.
    b op: 35 d: r0 args: {b glob: 'ip-pc'. b imm: 1. b lab: l0}.
    b op: 9 d: -1 args: {b lab: l1}.
    b place: l0.
    b op: 1 d: r0 args: {b imm: 0}.
    b place: l1.
    b ret: (b r: r0).
    (self expect: b generated) to equal: #(2 51 2 28 46 3 2 75) ]
  "sinon : le résultat est pris dans un local, le dépassement saute à son étiquette"
  testOverflowIntoALocal [ | b r0 r1 l0 |
    b := LirBytes new. r0 := b word. r1 := b word. l0 := b label.
    b op: 35 d: r0 args: {b imm: 1. b imm: 2. b lab: l0}.
    b op: 16 d: r1 args: {b r: r0. b r: r0}.
    b ret: (b r: r1).
    b place: l0.
    b ret: (b imm: 0).
    (self expect: b generatedLines) to equal: #('47 1' '2 1' '2 2' '28' '46 7' '3' '44 12' '50 0' '49 0' '49 0' '22' '75 1' '2 0' '75 1') ]
  testDeadCodeIsNotWritten [ | b l0 |
    b := LirBytes new. l0 := b label.
    b ret: (b imm: 1).
    b place: l0.
    b ret: (b imm: 2).
    (self expect: b generatedLines) to equal: #('2 1' '75 1') ]
  testCallsAndLoops [ | b r0 l0 l1 |
    b := LirBytes new. r0 := b word. l0 := b label. l1 := b label.
    b place: l0.
    b op: 7 d: -1 args: {b fn: 'gc-check!'}.
    b op: 1 d: r0 args: {b glob: 'ip-pc'}.
    b op: 11 d: -1 args: {b r: r0. b lab: l1}.
    b op: 9 d: -1 args: {b lab: l0}.
    b place: l1.
    b ret: (b imm: 0).
    (self expect: b generated) to equal: #(74 3 2 51 46 44 2 75).
    (self expect: (b generatedLines at: 1)) to equal: '74 0'.
    (self expect: (b generatedLines at: 6)) to equal: '44 0' ]
  "une LIR refusée par le vérificateur n'est pas générée"
  testOnlyVerifiedLirIsGenerated [ | b r0 |
    b := LirBytes new. r0 := b word.
    b ret: (b r: r0).
    (self expect: (b generated startsWith: 'registre lu')) to equal: true ]
]
