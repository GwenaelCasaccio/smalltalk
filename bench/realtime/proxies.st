"Coût d'un envoi transmis par un mandataire (épique #259) : instructions de la VM et temps réel
 par envoi, direct, par doesNotUnderstand: (mandataire sans superclasse, étape 0) et par Proxy
 (classe interceptante, gestionnaire qui transmet : étape 1), après chauffe (JIT des méthodes). ./target/release/st bench/realtime/proxies.st"
Object subclass: PbProxy [
  | target |
  PbProxy class >> on: t [ ^self basicNew setTarget: t ]
  setTarget: t [ target := t ]
  doesNotUnderstand: aMessage [ ^target perform: aMessage selector withArguments: aMessage arguments ]
]
Eval [ PbProxy instVarAt: 1 put: nil ]
Object subclass: PbBench [
  loop: x n: n [ | s | s := 0. 1 to: n do: [:i | s := s + x size]. ^s ]
  loop1: x n: n [ | s | s := 0. 1 to: n do: [:i | s := s + (x at: 2)]. ^s ]
  measure: aBlock n: n [
    | i0 t0 |
    aBlock value.
    i0 := Fs primSys: 74 a: '' b: ''.
    t0 := Delay millisecondClock.
    aBlock value.
    ^{((Fs primSys: 74 a: '' b: '') - i0) // n. ((Delay millisecondClock - t0) * 1000000 // n)}
  ]
]
Eval [
  | b t p q n r |
  b := PbBench new. t := #(1 2 3). p := PbProxy on: t. q := Proxy on: t. n := 200000.
  r := OrderedCollection new.
  r add: 'size direct' -> (b measure: [b loop: t n: n] n: n).
  r add: 'size doesNotUnderstand:' -> (b measure: [b loop: p n: n] n: n).
  r add: 'size Proxy' -> (b measure: [b loop: q n: n] n: n).
  r add: 'at: direct' -> (b measure: [b loop1: t n: n] n: n).
  r add: 'at: doesNotUnderstand:' -> (b measure: [b loop1: p n: n] n: n).
  r add: 'at: Proxy' -> (b measure: [b loop1: q n: n] n: n).
  r do: [:a | Transcript showCr: a key , ' : ' , (a value at: 1) printString , ' instructions, ' , (a value at: 2) printString , ' ns par tour']
]
