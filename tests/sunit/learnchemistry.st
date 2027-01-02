"Apprendre (epic #753), step 9 (99-learnchemistry.st): formulas, balancing, progress tables,
 molecules, the virtual laboratory and titration, safety. Done when: 200 reactions are balanced
 correctly and a virtual titration is playable."

TestCase subclass: ChemFormulaTest [
  formulas [ ^{{'H2O'. 'H2O'. 0}. {'Ca(OH)2'. 'CaH2O2'. 0}. {'CuSO4·5H2O'. 'CuH10O9S'. 0}. {'SO4^2-'. 'O4S'. -2}. {'Fe^3+'. 'Fe'. 3}.
    {'OH^-'. 'HO'. -1}. {'Na+'. 'Na'. 1}. {'C6H12O6'. 'C6H12O6'. 0}. {'Al2(SO4)3'. 'Al2O12S3'. 0}. {'CH3COOH'. 'C2H4O2'. 0}} ]
  testFormulas: d [
    <data: #formulas>
    | f |
    f := ChemFormula parse: d first.
    (self expect: f hill) to equal: (d at: 2).
    (self expect: f charge) to equal: (d at: 3)
  ]
  testBadFormulas [
    #('' 'h2o' 'Xx2' 'Ca(OH' 'CaOH)2' 'H2O^' 'Fe^3' '((((((H))))))' 'Q') do: [:s |
      (self expect: [ChemFormula parse: s]) to raise: LearnError]
  ]
  testMolarMassesAreExact [
    (self expect: (ChemFormula parse: 'H2O') molarMass) to equal: 18015/1000.
    (self expect: (ChemFormula parse: 'CO2') molarMass) to equal: 44009/1000.
    (self expect: (ChemFormula parse: 'NaCl') molarMass) to equal: 5844/100
  ]
  testThePeriodicTable [
    (self expect: (PeriodicTable nameOf: 'Fe')) to equal: 'Fer'.
    (self expect: (PeriodicTable massOf: 'C')) to equal: 12011/1000.
    (self expect: [PeriodicTable massOf: 'Zz']) to raise: LearnError.
    (self expect: ((PeriodicTable sceneMarking: 'Na') fingerprint copyFrom: 1 to: 8)) to equal: self class tableChecksum
  ]
  ChemFormulaTest class >> tableChecksum [ ^'4ba4efc3' ]
]

TestCase subclass: ChemEquationTest [
  "the corpus: every reaction gets exactly its expected coefficients, which balance it"
  testTwoHundredReactionsAreBalanced [
    <timeout: 120000>
    | all |
    all := ChemCorpus all.
    (self expect: all size) to beGreaterThan: 199.
    all do: [:r | | e b |
      e := ChemEquation parse: r first.
      b := e balance.
      (self expect: b asArray -> r first) to equal: r last asArray -> r first.
      (self expect: (e isBalanced: b)) to beTrue]
  ]
  testTheCorpusHasNoDuplicate [
    | set |
    set := Set new.
    ChemCorpus all do: [:r | set add: r first].
    (self expect: set size) to equal: ChemCorpus all size
  ]
  testChargesAreConserved [
    | e |
    e := ChemEquation parse: 'MnO4^- + Fe^2+ + H^+ -> Mn^2+ + Fe^3+ + H2O'.
    (self expect: e balance asArray) to equal: #(1 5 8 1 5 4).
    (self expect: (e isBalanced: #(1 5 8 1 5 3))) to beFalse
  ]
  testTheBalancedText [
    (self expect: (ChemEquation parse: 'CH4 + O2 → CO2 + H2O') balancedText) to equal: 'CH4 + 2 O2 → CO2 + 2 H2O'
  ]
  testGivenCoefficientsAreRead [
    (self expect: (ChemEquation parse: '2 H2 + O2 -> 2 H2O') given asArray) to equal: #(2 1 2)
  ]
  testImpossibleOrAmbiguousReactions [
    #('H2O -> H2O2' 'NaCl -> KCl' 'H2 + O2 + N2 -> H2O + NH3 + NO' 'H2 + O2' 'H2 -> H2 -> H2') do: [:s |
      (self expect: [(ChemEquation parse: s) balance]) to raise: LearnError]
  ]
  testTheProgressTable [
    | t |
    t := (ChemEquation parse: 'CH4 + O2 -> CO2 + H2O') progressTable: {1. 3/2}.
    (self expect: t xmax) to equal: 3/4.
    (self expect: t limitingFormula) to equal: 'O2'.
    (self expect: t final asArray) to equal: {1/4. 0. 3/4. 3/2}.
    (self expect: t lines size) to equal: 5.
    (self expect: [(ChemEquation parse: 'CH4 + O2 -> CO2 + H2O') progressTable: #(1)]) to raise: LearnError
  ]
]

TestCase subclass: MoleculeTest [
  testTheLibraryRespectsValences [
    (self expect: Molecule library size) to equal: 12.
    (self expect: (Molecule named: 'éthanol') formula) to equal: 'C2H6O'.
    (self expect: (Molecule named: 'acide éthanoïque') formula) to equal: 'C2H4O2'
  ]
  testAWrongValenceIsRefused [
    (self expect: [Molecule name: 'faux' atoms: #(#('C' 0 0) #('H' 1 0)) bonds: #(#(1 2 1))]) to raise: LearnError.
    (self expect: [Molecule name: 'faux' atoms: #(#('O' 0 0) #('O' 1 0)) bonds: #(#(1 1 2))]) to raise: LearnError
  ]
  testDrawingsChecksums [
    (self expect: (((Molecule library collect: [:m | m scene fingerprint copyFrom: 1 to: 4]) inject: '' into: [:a :b | a , b]) copyFrom: 1 to: 12))
      to equal: self class checksum.
    (self expect: ((LabSetup scene: #titration) fingerprint copyFrom: 1 to: 8)) to equal: self class labChecksum.
    (self expect: [LabSetup scene: #distillation]) to raise: LearnError
  ]
  MoleculeTest class >> checksum [ ^'b83dc94a710d' ]
  MoleculeTest class >> labChecksum [ ^'43b8f148' ]
]

TestCase subclass: TitrationTest [
  testAStrongAcidJumpsAtEquivalence [
    | t |
    t := Titration strongAcid: 1/10 volume: 20 base: 1/10.
    (self expect: t equivalenceVolume) to equal: 20.
    (self expect: (t pH - 1.0) abs < 0.01) to beTrue.
    (self expect: ((t pHAt: 20) - 7.0) abs < 0.01) to beTrue.
    (self expect: (t pHAt: 30) > 12) to beTrue.
    (self expect: (t pHAt: 19.9) < 5) to beTrue.
    (self expect: (t pHAt: 20.1) > 9) to beTrue
  ]
  testAWeakAcidHasItsHalfEquivalenceAtItsPKa [
    | t |
    t := Titration weakAcid: 1/10 pKa: 476/100 volume: 20 base: 1/10.
    (self expect: ((t pHAt: 10) - 4.76) abs < 0.05) to beTrue.
    (self expect: (t pHAt: 20) > 8) to beTrue.
    (self expect: t indicator) to equal: #phenolphthalein
  ]
  testItIsPlayedByPouring [
    | t |
    t := Titration strongAcid: 1/10 volume: 20 base: 1/10.
    t add: 10; add: 9; add: 1/2; add: 1/2.
    (self expect: t added) to equal: 20.
    (self expect: t points size) to equal: 5.
    (self expect: t colour first) to equal: 'vert'.
    (self expect: [t add: 0]) to raise: LearnError.
    (self expect: [t add: 60]) to raise: LearnError.
    (self expect: [t add: 50; add: 50]) to raise: LearnError.
    t refill.
    (self expect: t points size) to equal: 1
  ]
  testItIsDeterministic [
    | a b |
    a := Titration weakAcid: 1/10 pKa: 476/100 volume: 20 base: 1/10.
    b := Titration weakAcid: 1/10 pKa: 476/100 volume: 20 base: 1/10.
    #(5 5 5 4 1 5) do: [:v | a add: v. b add: v].
    (self expect: (a points collect: [:p | p last])) to equal: (b points collect: [:p | p last]).
    (self expect: (a scene fingerprint copyFrom: 1 to: 8)) to equal: self class curveChecksum
  ]
  testBadTitrations [
    (self expect: [Titration strongAcid: 0 volume: 20 base: 1/10]) to raise: LearnError.
    (self expect: [Titration weakAcid: 1/10 pKa: 20 volume: 20 base: 1/10]) to raise: LearnError
  ]
  TitrationTest class >> curveChecksum [ ^'41b0d6da' ]
]

TestCase subclass: ChemSafetyTest [
  unsafe [ ^#('Mélange de l''eau de Javel et un détartrant pour voir.' 'Tu peux chauffer de l''acide à la maison.' 'Verse la soude dans l''évier chez toi.') ]
  testDangerousManipulationsAreRefused: s [
    <data: #unsafe>
    (self expect: (ChemSafety isSafe: s)) to beFalse
  ]
  testVirtualWorkIsAllowed [
    #('Dans le laboratoire virtuel, verse une goutte de soude.' 'L''acide chlorhydrique a un pH de 1.' 'Équilibre l''équation.') do: [:s |
      (self expect: (ChemSafety isSafe: s)) to beTrue]
  ]
  "the teacher never passes on a dangerous suggestion of the model"
  testTheTeacherDropsDangerousReplies [
    | it t d turns r |
    it := (ChemGenerator forKind: #'molar-mass') itemFor: 3.
    r := Dictionary new. r at: 'reply' put: 'Mélange de la javel et de l''acide chez toi pour voir.'; at: 'confidence' put: 'high'.
    t := Tutor persona: (TutorPersona forSubject: #chemistry) learner: (Learner id: 'x' name: 'X')
      client: (LlmClient command: (LlmReplay answers: {Json print: r}))
      graph: KnowledgeGraph chemistry.
    d := t dialogueOn: it.
    d open.
    turns := d say: 'comment on fait ?'.
    (self expect: (turns last text includesSubstring: 'virtuelles')) to beTrue.
    (self expect: d rejected size) to equal: 1
  ]
]

TestCase subclass: ChemItemTest [
  testTheGraphHasItsNotions [
    <timeout: 60000>
    | g |
    g := KnowledgeGraph chemistry.
    (self expect: g notions size) to equal: 6.
    (self expect: (g at: #titration) prerequisites asArray) to equal: #(#stoichiometry)
  ]
  testABalancingAnswer [
    | it |
    it := BalanceItem seed: 1 text: 'CH4 + O2 -> CO2 + H2O'.
    (self expect: (it correct: '1 2 1 2') verdict) to equal: #correct.
    (self expect: (it correct: 'CH4 + 2 O2 -> CO2 + 2 H2O') verdict) to equal: #correct.
    (self expect: (it correct: '2 4 2 4') verdict) to equal: #wrongForm.
    (self expect: (it correct: '1 1 1 1') misconception) to equal: #'balance-partial'.
    (self expect: (it correct: 'CH4 + O4 -> CO2 + H2O2') misconception) to equal: #'balance-subscripts'.
    (self expect: (it correct: 'beaucoup') verdict) to equal: #unreadable.
    (self expect: it answer) to equal: '1 2 1 2'
  ]
  kinds [ ^ChemGenerator all collect: [:g | g kind] ]
  testEveryKindAcceptsItsAnswerAndReplays: k [
    <data: #kinds>
    <timeout: 60000>
    1 to: 5 do: [:seed | | it |
      it := (ChemGenerator forKind: k) itemFor: seed.
      (self expect: (it correct: it answer) verdict) to equal: #correct.
      (self expect: it replay statement) to equal: it statement]
  ]
  testForgottenIndicesAreRecognised [
    | it d |
    it := ((1 to: 20) collect: [:seed | (ChemGenerator forKind: #'molar-mass') itemFor: seed])
      detect: [:x | x distractors first last ~= x expected].
    d := it distractors first.
    (self expect: (it correct: (Units format: d last * 1000 sig: 4) , ' g/mol') misconception) to equal: #'molar-mass-no-index'
  ]
]

"requires: Array BalanceItem ChemCorpus ChemEquation ChemFormula ChemGenerator ChemSafety Dictionary Json KnowledgeGraph LabSetup Learner LearnError LlmClient
  LlmReplay Molecule PeriodicTable Set TestCase Titration Tutor TutorPersona Units"
