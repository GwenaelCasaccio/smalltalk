"Methods translated by the method JIT at their next activation on request (#631,
 Optimizer translateSoon:, the optimizer control {CompiledMethod. 1}): a driver's hot path, entered a
 few times per interrupt, no longer waits thousands of interrupts for the threshold. A method still
 counting is translated at its next call; a translated one and another request change nothing."
Object subclass: SoonSample [
  hot: n [ | s | s := 0. 1 to: n do: [:i | s := s + i]. ^s ]
  cold: n [ ^n + 1 ]
]

TestCase subclass: TranslateSoonTest [
  "the method JIT's state of a method: a count (SmallInteger > 1), nil before its first call, or a
   translation (an integer below -1)"
  state: m [ ^m instVarAt: 12 ]
  isTranslated: m [ | j | j := self state: m. ^j isInteger and: [j < -1] ]
  testTranslatedAtTheNextCall [
    | m |
    m := SoonSample >> #hot:.
    (self isTranslated: m) ifTrue: [^self].
    SoonSample new hot: 1.
    "a threshold of 0 (no method JIT): no count, nothing changes"
    ((self state: m) isInteger and: [(self state: m) > 1]) ifFalse: [^self].
    Optimizer translateSoon: {m}.
    (self expect: (self state: m)) to equal: 1.
    (self expect: (SoonSample new hot: 10)) to equal: 55.
    (self expect: (SoonSample new hot: 100)) to equal: 5050.
    (self expect: (self isTranslated: m)) to beTrue
  ]
  testUntouchedMethodsKeepCounting [
    | m before |
    m := SoonSample >> #cold:.
    SoonSample new cold: 1.
    before := self state: m.
    Optimizer translateSoon: {SoonSample >> #hot:}.
    (self expect: (self state: m)) to equal: before
  ]
  testTranslatedTwiceIsHarmless [
    | m |
    m := SoonSample >> #hot:.
    Optimizer translateSoon: {m}.
    SoonSample new hot: 3. SoonSample new hot: 3.
    Optimizer translateSoon: {m}.
    (self expect: (SoonSample new hot: 4)) to equal: 10
  ]
  testOtherRequestsChangeNothing [
    | m before |
    m := SoonSample >> #cold:.
    SoonSample new cold: 1.
    before := self state: m.
    (self expect: (Optimizer control: {m. 2})) to beNil.
    (self expect: (Optimizer control: {3. 1})) to beNil.
    (self expect: (self state: m)) to equal: before
  ]
]
