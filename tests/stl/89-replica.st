"Plan Croquet, étape 0 : mesure du déterminisme. Deux conteneurs copiés du même modèle reçoivent
 les mêmes demandes ; on compare leurs résultats et l'empreinte de leur mémoire (VmWorld digest,
 op MEM_DIGEST). Les écarts attendus aujourd'hui sont notés : l'horloge virtuelle d'un enfant
 compte le temps de ses voisins (Clock), d'où l'heure et les Delay (mémoire non comparée) ; le GC note ses durées à
 l'horloge propre de la VM et ne travaille qu'une fois par période d'inactivité (collectes égales).
 Chaque demande part vers un enfant au repos (garé : #waiting), comme une réplique ne voit un
 message qu'à l'Idle : après sa réponse, un enfant finit encore son travail (processus forkés,
 boucle de service) ; une demande arrivée pendant ce travail tombe ailleurs dans son exécution,
 selon le partage de la file avec son voisin (« processus » sous ST_GC_STEP : mémoire différente)."
Eval [
  | pair d settle |
  VmWorld makeTemplate.
  settle := [:w | [w state == #waiting] whileFalse: [(Delay forMilliseconds: 1) wait]].
  pair := [:label :srcs1 :srcs2 | | w1 w2 r1 r2 ask |
    w1 := VmWorld fromTemplate. w2 := VmWorld fromTemplate.
    ask := [:w :s | settle value: w. w evaluate: s].
    r1 := srcs1 collect: [:s | ask value: w1 value: s]. r2 := srcs2 collect: [:s | ask value: w2 value: s].
    settle value: w1. settle value: w2.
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
  "Delay : au réveil d'un enfant garé sur une échéance, son horloge saute à l'heure de l'arbre ; l'égalité
   des mémoires dépend alors du rythme des voisins (charge, variante) : seuls les résultats sont comparés"
  [| w1 w2 r1 r2 src |
    src := '(Delay forMilliseconds: 5) wait. 1'.
    w1 := VmWorld fromTemplate. w2 := VmWorld fromTemplate.
    settle value: w1. r1 := w1 evaluate: src. settle value: w2. r2 := w2 evaluate: src.
    Transcript showCr: 'Delay : résultats ' , ((r1 = r2) ifTrue: ['égaux'] ifFalse: ['différents']).
    w1 kill. w2 kill] value.
  '--- empreinte' displayNl.
  d := VmWorld memoryDigest.
  {d isInteger. d > 0. d <= SmallInteger maxVal} printNl.
  "elle change avec la mémoire"
  (Array new: 100) yourself.
  (VmWorld memoryDigest = d) printNl
]
