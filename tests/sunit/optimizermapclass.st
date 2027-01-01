"The runtime recognizes a linked version by the class of its deoptimization map (opt-map-class), taken
 from the first linked version whose last literal is a table of five pointer fields. An SsaMethod
 trampoline linked first (its last literal is a symbol or a block) used to set it to the wrong class,
 and no lowered version was translated to native code for the rest of the VM's life. Kept in its own
 file: the suite's VM must not have linked a version before this test."
Object subclass: SsaMapClassSample [
  sumTo: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
]

TestCase subclass: OptimizerMapClassTest [
  testTrampolineLinkedFirstKeepsLoweredVersionsTranslated [
    <timeout: 120000>
    | b m ssa low j expected |
    b := SsaMapClassSample new.
    m := SsaMapClassSample >> #sumTo:.
    expected := b sumTo: 10.
    ssa := SsaTranslator translate: m.
    ssa setDependencies: #().
    ssa verify.
    [ssa link. (self expect: (b sumTo: 10)) to equal: expected] ensure: [ssa unlink].
    low := ssa lowered.
    [Optimizer mirror linkOptimized: low for: m dependencies: #().
     j := low instVarAt: 12.
     (self expect: (j isInteger and: [j < -1])) to beTrue.
     (self expect: (b sumTo: 10)) to equal: expected]
      ensure: [Optimizer mirror linkOptimized: nil for: m dependencies: #()]
  ]
]
