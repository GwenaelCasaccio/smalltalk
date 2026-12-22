"Pilote de notre fuzzer (src/fuzz.rs, tests/fuzz.rs ; la VM en mode fuzz, feature fuzz) : la VM
 demande chaque entrée à l'hôte par l'op FUZZ_NEXT (88) et lui rend le constat de la précédente ;
 une cible est un bloc qui reçoit l'entrée (String d'octets) et rend nil, ou le texte d'un constat
 (oracle violé) ; une Error que la cible ne rattrape pas est aussi un constat ; une erreur fatale
 du runtime ou une boucle sans fin sont vues par l'hôte. Hors du mode fuzz, l'op rend -ENOSYS :
 run: ne fait rien.
   Fuzz seeds: {…}.            entrées de départ (encodées par le vrai code)
   Fuzz run: [:in | … nil]     tourne jusqu'à la fin de la campagne
 La couverture des bytecodes Smalltalk est posée par run: (st/59-fuzz.lisp)."
Object subclass: Fuzz [
  Fuzz class >> seeds: aCollection [ aCollection do: [:s | Fs sys: 88 a: s asString b: 'seed'] ]
  Fuzz class >> run: aBlock [
    | verdict input spec n |
    verdict := ''.
    spec := (LispEnvironment runtime call: 'fuzz-st-cov-on!') printString , ' 65536'.
    [n := Fs sys: 88 a: verdict b: spec.
     n >= 0] whileTrue: [
      input := Fs primFetch.
      spec := ''.
      verdict := [(aBlock value: input) ifNil: ['']]
        on: Error do: [:e | 'erreur ' , e class name , ' : ' , (e messageText ifNil: [''])]]
  ]
  "tous les n tours : le tas est-il cohérent ? (nil, ou le texte d'un constat)"
  Fuzz class >> heapCheck [
    | r |
    r := LispEnvironment runtime call: 'heap-verify'.
    ^r = 0 ifTrue: [nil] ifFalse: ['heap-verify : ' , r printString]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Error Fs LispEnvironment Object"
