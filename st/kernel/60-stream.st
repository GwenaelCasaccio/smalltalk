"Noyau : flux, Transcript, Smalltalk"

Object subclass: Stream [
  nextPut: c [ ^self subclassResponsibility ]
  nextPutAll: aCollection [ aCollection do: [:c | self nextPut: c]. ^aCollection ]
  "un caractère quelconque, en UTF-8 (nextPut: écrit un octet)"
  nextPutCharacter: aCharacter [ self nextPutAll: aCharacter asUtf8String. ^aCharacter ]
  print: x [ x printOn: self ]
  display: x [ self nextPutAll: x displayString ]
  << x [ self nextPutAll: x displayString ]
  space [ self nextPut: (Character value: 32) ]
  tab [ self nextPut: (Character value: 9) ]
  nl [ self nextPut: (Character value: 10) ]
  cr [ self nl ]
  space: n [ n timesRepeat: [self space] ]
  tab: n [ n timesRepeat: [self tab] ]
]

Stream subclass: WriteStream [
  | buffer size |
  "sur une chaîne : contents est une String ; sur toute autre collection : un Array"
  WriteStream class >> on: aString [ ^self basicNew setBuffer: aString ]
  WriteStream class >> with: aString [ ^(self on: aString) nextPutAll: aString; yourself ]
  setBuffer: aString [ buffer := (aString isString ifTrue: [String] ifFalse: [Array]) new: (aString size max: 16). size := 0 ]
  nextPut: c [
    size = buffer size ifTrue: [
      | nb |
      nb := buffer class new: buffer size * 2.
      nb primReplaceFrom: 1 to: size with: buffer startingAt: 1.
      buffer := nb].
    size := size + 1.
    buffer at: size put: c.
    ^c
  ]
  nextPutAll: aCollection [
    | n nb |
    "copie en bloc : chaîne dans une chaîne (le cas courant, un seul test) ; sinon élément par élément"
    (aCollection isString and: [buffer isString]) ifFalse: [aCollection do: [:c | self nextPut: c]. ^aCollection].
    n := aCollection size.
    size + n > buffer size ifTrue: [
      nb := buffer class new: (buffer size * 2 max: size + n).
      nb primReplaceFrom: 1 to: size with: buffer startingAt: 1.
      buffer := nb].
    n > 0 ifTrue: [buffer primReplaceFrom: size + 1 to: size + n with: aCollection startingAt: 1].
    size := size + n.
    ^aCollection
  ]
  contents [ ^buffer copyFrom: 1 to: size ]
  isEmpty [ ^size = 0 ]
  size [ ^size ]
  reset [ size := 0 ]
]

Stream subclass: ReadStream [
  | coll pos |
  ReadStream class >> on: aCollection [ ^self basicNew setColl: aCollection ]
  setColl: c [ coll := c. pos := 0 ]
  atEnd [ ^pos >= coll size ]
  next [ self atEnd ifTrue: [^nil]. pos := pos + 1. ^coll at: pos ]
  peek [ self atEnd ifTrue: [^nil]. ^coll at: pos + 1 ]
  skip: n [ pos := pos + n ]
  upToEnd [ | r | r := coll copyFrom: pos + 1 to: coll size. pos := coll size. ^r ]
  "les n éléments suivants (moins à la fin)"
  next: n [ | r | r := coll copyFrom: pos + 1 to: (pos + (n max: 0) min: coll size). pos := pos + r size. ^r ]
  "les éléments jusqu'au premier égal à anObject, exclu (il est passé) ; tout le reste s'il n'y en a pas"
  upTo: anObject [
    | start |
    start := pos + 1.
    [self atEnd] whileFalse: [self next = anObject ifTrue: [^coll copyFrom: start to: pos - 1]].
    ^coll copyFrom: start to: pos
  ]
  "passe jusqu'après le premier élément égal à anObject ; faux s'il n'y en a pas (le flux est au bout)"
  skipTo: anObject [ [self atEnd] whileFalse: [self next = anObject ifTrue: [^true]]. ^false ]
  "passe l'élément suivant s'il est égal à anObject"
  peekFor: anObject [ (self atEnd not and: [self peek = anObject]) ifTrue: [pos := pos + 1. ^true]. ^false ]
  position [ ^pos ]
  position: n [ pos := (n max: 0) min: coll size ]
  collection [ ^coll ]
  do: aBlock [ [self atEnd] whileFalse: [aBlock value: self next] ]
  reset [ pos := 0 ]
]

SequenceableCollection extend [ readStream [ ^ReadStream on: self ] ]

ArrayedCollection class extend [
  "String streamContents: [:s | s nextPutAll: 'a'; print: 3] → 'a3' (Array streamContents: → un Array)"
  streamContents: aBlock [ ^self new: 16 streamContents: aBlock ]
  new: n streamContents: aBlock [ | s | s := WriteStream on: (self new: n). aBlock value: s. ^s contents ]
]

Stream subclass: TextCollector [
  "redirect : flux qui reçoit la sortie à la place du terminal, propre à chaque processus
   (variable #transcript de son environnement, héritée par les processus qu'il crée ; voir
   redirectTo:during:)"
  redirect [
    Processor isNil ifTrue: [^nil].
    ^Processor activeProcess environment at: #transcript ifAbsent: [nil]
  ]
  nextPut: c [ | r | r := self redirect. r isNil ifTrue: [self primPutChar: c value] ifFalse: [r nextPut: c] ]
  nextPutAll: aString [ self show: aString ]
  show: aString [
    | r |
    r := self redirect.
    r isNil
      ifTrue: [self primPutString: aString displayString]
      ifFalse: [r nextPutAll: aString displayString]
  ]
  showCr: aString [ self show: aString. self nl ]
  "envoie au terminal ce qui a été écrit (sans effet quand la sortie est redirigée)"
  flush [ self redirect isNil ifTrue: [Terminal flush] ]
  display: x [ self show: x displayString ]
  displayNl: x [ self showCr: x displayString ]
  print: x [ self show: x printString ]
  printNl: x [ self showCr: x printString ]
]

Object subclass: SystemDictionary [
  at: key put: value [ <primitive: #systemDictionaryAtPut> ^self error: 'bad key' ]
  at: key [ <primitive: #systemDictionaryAt> ^self error: 'key not found' ]
  at: key ifAbsent: aBlock [ ^(self includesKey: key) ifTrue: [self at: key] ifFalse: [aBlock value] ]
  includesKey: key [ <primitive: #systemDictionaryIncludesKey> ^false ]
  "collecte complète par tranches bornées (prim 349) : le processus peut être préempté entre deux ;
   tout ce qui était mort à l'appel est libéré au retour (cycle neuf, nursery vidée d'abord)"
  gc [
    | t |
    t := nil.
    [t == true] whileFalse: [t := self primGcStep: t].
    ^self
  ]
  "plus longues pauses (gcStats, #…MaxInstructions, #rememberedMax) remises à zéro : mesurer un
   programme sans le démarrage (chargement du noyau, compactage de l'image)"
  resetGcPauses [ self primGcStep: -5 ]
  "collecte, compactage, puis l'ancien tas devient le segment commun des copies de cette VM (ni
   marqué ni balayé : ses morts ne sont plus rendus jusqu'au compactage suivant) ; pour le modèle
   d'une famille de copies (VmWorld cloneOf:), pas pour un système qui continue à travailler"
  shareHeap [ self primGcStep: -6 ]
  "cycle incrémental en cours (s'il y en a un) fini par tranches, sans collecte de plus"
  finishGcCycle [ [(self primGcStep: -2) == true] whileFalse ]
  "collecte complète d'un seul bloc (prim 93)"
  gcAtOnce [ <primitive: #systemDictionaryGcAtOnce> ^self ]
  primGcStep: aCycleOrNil [ <primitive: #systemDictionaryGcStep> ^true ]
  "repli des primitives d'allocation (basicNew, basicNew:, shallowCopy), qui ne font que du travail
   borné du GC : si la dernière a échoué faute de place, collecte complète par tranches (préemptible)
   et #retry (le repli refait l'essai ; deux fois de suite au plus, puis une fois après un compactage
   de l'ancien tas) ; #exhausted : toujours pas de place, essais épuisés ; nil : échec pour une autre
   raison"
  allocationFallback [
    | r |
    r := self primGcStep: -3.
    r == true ifTrue: [self gc. ^#retry].
    "dernier essai : ancien tas morcelé à son maximum (aucun bloc assez grand pour un gros objet)"
    r == 2 ifTrue: [self compact. ^#retry].
    ^r isNil ifTrue: [#exhausted] ifFalse: [nil]
  ]
  "collecte complète puis compactage de l'ancien tas (place libre d'un seul tenant)"
  compact [ <primitive: #systemDictionaryCompact> ^self ]
  primGcStats [ <primitive: #systemDictionaryGcStats> ^nil ]
  "compteur des changements de la structure du code (sélecteur ajouté ou retiré, classe créée,
   retirée ou déplacée ; pas le remplacement d'une méthode) : un index des classes se refait quand il
   a bougé ; nil si elle est refusée (vat léger)"
  classGeneration [ <primitive: #systemDictionaryClassGeneration> ^nil ]
  "statistiques du ramasse-miettes : nombre de collectes (toutes), durées (µs : total, plus longue,
   dernière), octets copiés ou marqués au total, octets vivants (ou recopiés) à la dernière, taille et
   place libre du tas ; collectes mineures (nombre, durée totale, plus longue), octets promus dans
   l'ancien tas, taille de l'eden ; cycles incrémentaux de l'ancien tas finis, plus longue remarque ;
   compactages, plus grand bloc libre d'un seul tenant ; travail du GC fait par l'allocation
   (instructions virtuelles, comme Process>>gcInstructions), octets des morts rendus par le dernier
   cycle de l'ancien tas ; taille maximale de l'ancien tas (#heapBytes : sa taille actuelle, qui
   grandit vers un objectif souple) et nombre de fois où il a grandi ; occupé de l'ancien tas après le
   dernier cycle, en % de sa taille maximale, et niveau de l'alerte de mémoire basse (0, 1 : 75 %,
   2 : 90 %, 3 : GC emballé, 4 : réserve de secours entamée ; LowSpaceWatcher) ; réserve de secours
   gardée (0 : entamée, ou tas fixe) ; plus longues pauses, en instructions virtuelles (déterministes
   dans les harnais) : chemin lent de l'allocation (ce que voit le processus qui alloue), collecte
   mineure, remarque (fin du marquage), pas du cycle, collecte complète, compactage, tranche de
   Smalltalk gc ; plus grand ensemble mémorisé parcouru par une collecte mineure (entrées) ; octets
   des gros objets morts jeunes rendus par les collectes mineures; largest free block of the old space
   alone (#largestFreeBytes also counts the room left in the eden)"
  gcStats [
    | a d |
    a := self primGcStats.
    d := Dictionary new.
    #(#collections #totalMicroseconds #maxMicroseconds #lastMicroseconds #copiedBytes #liveBytes #heapBytes #freeBytes
      #minorCollections #minorMicroseconds #minorMaxMicroseconds #promotedBytes #edenBytes #cycles #remarkMaxMicroseconds
      #compactions #largestFreeBytes #gcInstructions #lastCycleFreedBytes #heapMaxBytes #heapGrowths
      #heapOccupancy #lowSpaceLevel #lowSpaceSpareBytes
      #maxPauseInstructions #minorMaxInstructions #remarkMaxInstructions #stepMaxInstructions
      #fullMaxInstructions #compactMaxInstructions #sliceMaxInstructions #rememberedMax #youngBigFreedBytes
      #oldLargestFreeBytes)
      doWithIndex: [:k :i | i <= a size ifTrue: [d at: k put: (a at: i)]].
    ^d
  ]
  printOn: aStream [ aStream nextPutAll: 'Smalltalk' ]
]

Eval [
  Smalltalk := SystemDictionary basicNew.
  Transcript := TextCollector basicNew
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array ArrayedCollection Character Dictionary Object Processor SequenceableCollection Smalltalk
  String Terminal Transcript"
