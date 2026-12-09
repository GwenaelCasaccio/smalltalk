"Plus longues pauses du GC par scénario (plan « mémoire », étape 8), en instructions virtuelles
 (Smalltalk gcStats, #…MaxInstructions) : ce que voit le processus qui alloue. Les maxima ne se
 remettent pas à zéro : un scénario par lancement, choisi par GCPAUSE (ne touche à aucun fichier) :
   for s in small old big bigint deep mutate; do GCPAUSE=$s ./target/release/st bench/realtime/gcpauses.st; done
 small : objets courts ; old : 40 Mo de vivants anciens, puis des objets courts (cycles sur un gros
 tas) ; big : gros objets qui meurent jeunes ; bigint : multiplications de grands entiers ; deep :
 allocation au fond d'une récursion de 20 000 appels (contextes anciens mémorisés) ; mutate : un gros
 graphe ancien modifié pendant le marquage (remarque)"
Object subclass: GcPauseBench [
  GcPauseBench class >> small [ 1 to: 3000000 do: [:i | Array new: 4] ]
  GcPauseBench class >> old [ | keep |
    keep := (1 to: 400000) collect: [:i | Array new: 10].
    1 to: 6000000 do: [:i | Array new: 4].
    ^keep size ]
  GcPauseBench class >> big [ 1 to: 3000 do: [:i | Array new: 50000] ]
  GcPauseBench class >> bigint [ | x |
    x := (2 raisedTo: 20000) - 1.
    1 to: 200 do: [:i | x * x] ]
  GcPauseBench class >> deep: n [
    n = 0 ifTrue: [1 to: 2000000 do: [:i | Array new: 4]. ^0].
    ^(self deep: n - 1) + 1 ]
  GcPauseBench class >> mutate [ | keep r |
    keep := (1 to: 200000) collect: [:i | Array new: 10].
    r := 0.
    1 to: 6000000 do: [:i | r := r + 1 \\ 200000. (keep at: r + 1) at: 1 put: (Array new: 2)].
    ^keep size ]
  GcPauseBench class >> run: name [ | t s |
    Smalltalk resetGcPauses.
    t := Delay millisecondClock.
    [
      name = 'small' ifTrue: [self small].
      name = 'old' ifTrue: [self old].
      name = 'big' ifTrue: [self big].
      name = 'bigint' ifTrue: [self bigint].
      name = 'deep' ifTrue: [self deep: 20000].
      name = 'mutate' ifTrue: [self mutate]] value.
    t := Delay millisecondClock - t.
    s := Smalltalk gcStats.
    Transcript showCr: name , ' ' , t printString , ' ms ; pauses (instructions) : chemin lent '
      , (s at: #maxPauseInstructions) printString , ' mineure ' , (s at: #minorMaxInstructions) printString
      , ' remarque ' , (s at: #remarkMaxInstructions) printString , ' pas ' , (s at: #stepMaxInstructions) printString
      , ' complète ' , (s at: #fullMaxInstructions) printString , ' compactage ' , (s at: #compactMaxInstructions) printString
      , ' tranche ' , (s at: #sliceMaxInstructions) printString , ' ; mémorisés ' , (s at: #rememberedMax) printString
      , ' ; mineures ' , (s at: #minorCollections) printString , ' cycles ' , (s at: #cycles) printString
      , ' ; GC total ' , (s at: #gcInstructions) printString , ' complètes ' , (s at: #collections) printString , ' tas ' , ((s at: #heapBytes) // 1048576) printString , ' Mo' ]
]
Eval [ GcPauseBench run: (Fs getenv: 'GCPAUSE') ]
