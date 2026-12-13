"Plan Croquet, étape 0 : mesure du déterminisme. Deux conteneurs copiés du même modèle reçoivent
 les mêmes demandes ; on compare leurs résultats et l'empreinte de leur mémoire (VmWorld digest,
 op MEM_DIGEST). Les écarts attendus aujourd'hui sont notés : l'horloge virtuelle d'un enfant
 compte le temps de ses voisins (Clock), d'où l'heure et les Delay ; le GC note ses durées à
 l'horloge propre de la VM et ne travaille qu'une fois par période d'inactivité (collectes égales)."
Eval [
  | pair d |
  VmWorld makeTemplate.
  pair := [:label :srcs1 :srcs2 | | w1 w2 r1 r2 |
    w1 := VmWorld fromTemplate. w2 := VmWorld fromTemplate.
    r1 := srcs1 collect: [:s | w1 evaluate: s]. r2 := srcs2 collect: [:s | w2 evaluate: s].
    Transcript showCr: label , ' : résultats ' , ((r1 = r2) ifTrue: ['égaux'] ifFalse: ['différents']) ,
      ', mémoire ' , ((w1 digest = w2 digest) ifTrue: ['égale'] ifFalse: ['différente']).
    w1 kill. w2 kill].
  '--- mêmes demandes' displayNl.
  pair value: 'copies du modèle' value: #() value: #().
  pair value: 'calcul' value: #('3 + 4') value: #('3 + 4').
  pair value: 'allocations' value: #('((1 to: 3000) collect: [:i | i printString]) size') value: #('((1 to: 3000) collect: [:i | i printString]) size').
  pair value: 'identityHash' value: #('Object new identityHash') value: #('Object new identityHash').
  pair value: 'flottants' value: #('(2 sqrt sin * 1.0e300) printString') value: #('(2 sqrt sin * 1.0e300) printString').
  pair value: 'processus' value: #('| s n | s := Semaphore new. n := 0. 1 to: 5 do: [:i | [n := n * 10 + i. s signal] fork]. 5 timesRepeat: [s wait]. n')
    value: #('| s n | s := Semaphore new. n := 0. 1 to: 5 do: [:i | [n := n * 10 + i. s signal] fork]. 5 timesRepeat: [s wait]. n').
  pair value: 'classe et méthode' value: #('Object subclass: #RpZz instanceVariableNames: ''a'' classVariableNames: '''' package: ''x''. RpZz compile: ''a [ ^a ]''. RpZz new a')
    value: #('Object subclass: #RpZz instanceVariableNames: ''a'' classVariableNames: '''' package: ''x''. RpZz compile: ''a [ ^a ]''. RpZz new a').
  pair value: 'collecte' value: #('Smalltalk gc. 1') value: #('Smalltalk gc. 1').
  pair value: 'long calcul (collectes mineures)' value: #('(1 to: 100000) inject: 0 into: [:a :i | a + i printString size]') value: #('(1 to: 100000) inject: 0 into: [:a :i | a + i printString size]').
  '--- demandes différentes' displayNl.
  pair value: 'un caractère' value: #('3 + 4') value: #('3 + 5').
  '--- écarts connus (horloge des enfants)' displayNl.
  pair value: 'horloge' value: #('Delay millisecondClock') value: #('Delay millisecondClock').
  pair value: 'Delay' value: #('(Delay forMilliseconds: 5) wait. 1') value: #('(Delay forMilliseconds: 5) wait. 1').
  '--- empreinte' displayNl.
  d := VmWorld memoryDigest.
  {d isInteger. d > 0. d <= SmallInteger maxVal} printNl.
  "elle change avec la mémoire"
  (Array new: 100) yourself.
  (VmWorld memoryDigest = d) printNl
]
