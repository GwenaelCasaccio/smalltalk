"Coût des traductions du JIT des méthodes (épique #455, étape 0) : 250 méthodes neuves de cinq
 formes (boucle arithmétique, envois et cascade, blocs et itérateurs, variables d'instance et
 comparaisons, retour non local), chacune activée deux fois au seuil 1 (--st-jit 1) : instructions
 de la VM par traduction (activations comprises, comptées à part au seuil 0) et taille du code ajouté."
Object subclass: JcGen [ | a b c | ]
Object subclass: JcCost [
  JcCost class >> source: i [ | k |
    k := i \\ 5.
    k = 0 ifTrue: [^'m', i printString, ': n [ | s | s := 0. 1 to: n do: [:j | s := s + (j * ', i printString, ') - (j // 3)]. ^s ]'].
    k = 1 ifTrue: [^'m', i printString, ': n [ | o | o := OrderedCollection new. o add: n; add: n + 1; add: ', i printString, '. ^o size + (o inject: 0 into: [:x :y | x + y]) ]'].
    k = 2 ifTrue: [^'m', i printString, ': n [ ^((1 to: n) select: [:j | j odd]) collect: [:j | j * ', i printString, '] ]'].
    k = 3 ifTrue: [^'m', i printString, ': n [ a := n. b := n + ', i printString, '. c := a < b. ^c ifTrue: [a max: b] ifFalse: [b] ]'].
    ^'m', i printString, ': n [ #(1 2 3) do: [:j | j = n ifTrue: [^j + ', i printString, ']]. ^nil ]' ]
  JcCost class >> run: count [ | g r |
    g := JcGen new. r := 0.
    1 to: count do: [:i | | sel |
      sel := ('m', i printString, ':') asSymbol.
      r := r + ((g perform: sel with: 2) isNil ifTrue: [0] ifFalse: [1]).
      r := r + ((g perform: sel with: 3) isNil ifTrue: [0] ifFalse: [1])].
    ^r ]
  JcCost class >> measure: count [ | rt c0 f0 i0 i1 s0 s1 t0 t1 n |
    rt := LispEnvironment runtime.
    1 to: count do: [:i | JcGen compile: (self source: i)].
    self run: 3. self run: 3.
    c0 := (rt globalNamed: 'stjit-compiled') value. f0 := (rt globalNamed: 'stjit-failures') value.
    s0 := Fs sys: 63 a: '' b: nil.
    i0 := Fs sys: 74 a: '' b: nil. t0 := Delay millisecondClock.
    self run: count.
    t1 := Delay millisecondClock. i1 := Fs sys: 74 a: '' b: nil.
    s1 := Fs sys: 63 a: '' b: nil.
    n := (rt globalNamed: 'stjit-compiled') value - c0.
    Transcript showCr: 'traductions : ', n printString,
      ', refus : ', ((rt globalNamed: 'stjit-failures') value - f0) printString.
    Transcript showCr: 'instructions : ', (i1 - i0) printString, ', code ajouté : ', (s1 - s0) printString, ' instructions, temps : ', (t1 - t0) printString, ' ms' ]
]
Eval [ JcCost measure: 250 ]
