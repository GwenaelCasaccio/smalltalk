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
  WriteStream class >> on: aString [ ^self basicNew setBuffer: aString ]
  WriteStream class >> with: aString [ ^(self on: aString) nextPutAll: aString; yourself ]
  setBuffer: aString [ buffer := String new: (aString size max: 16). size := 0 ]
  nextPut: c [
    size = buffer size ifTrue: [
      | nb |
      nb := String new: buffer size * 2.
      nb primReplaceFrom: 1 to: size with: buffer startingAt: 1.
      buffer := nb].
    size := size + 1.
    buffer at: size put: c.
    ^c
  ]
  nextPutAll: aCollection [
    | n nb |
    (aCollection isString) ifFalse: [aCollection do: [:c | self nextPut: c]. ^aCollection].
    n := aCollection size.
    size + n > buffer size ifTrue: [
      nb := String new: (buffer size * 2 max: size + n).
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
  do: aBlock [ [self atEnd] whileFalse: [aBlock value: self next] ]
  reset [ pos := 0 ]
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
  display: x [ self show: x displayString ]
  displayNl: x [ self showCr: x displayString ]
  print: x [ self show: x printString ]
  printNl: x [ self showCr: x printString ]
]

Object subclass: SystemDictionary [
  at: key put: value [ <primitive: 80> ^self error: 'bad key' ]
  at: key [ <primitive: 81> ^self error: 'key not found' ]
  at: key ifAbsent: aBlock [ ^(self includesKey: key) ifTrue: [self at: key] ifFalse: [aBlock value] ]
  includesKey: key [ <primitive: 82> ^false ]
  gc [ <primitive: 93> ^self ]
  "collecte complète puis compactage de l'ancien tas (place libre d'un seul tenant)"
  compact [ <primitive: 266> ^self ]
  primGcStats [ <primitive: 265> ^nil ]
  "statistiques du ramasse-miettes : nombre de collectes (toutes), durées (µs : total, plus longue,
   dernière), octets copiés ou marqués au total, octets vivants (ou recopiés) à la dernière, taille et
   place libre du tas ; collectes mineures (nombre, durée totale, plus longue), octets promus dans
   l'ancien tas, taille de l'eden ; cycles incrémentaux de l'ancien tas finis, plus longue remarque ;
   compactages, plus grand bloc libre d'un seul tenant"
  gcStats [
    | a d |
    a := self primGcStats.
    d := Dictionary new.
    #(#collections #totalMicroseconds #maxMicroseconds #lastMicroseconds #copiedBytes #liveBytes #heapBytes #freeBytes
      #minorCollections #minorMicroseconds #minorMaxMicroseconds #promotedBytes #edenBytes #cycles #remarkMaxMicroseconds
      #compactions #largestFreeBytes)
      doWithIndex: [:k :i | d at: k put: (a at: i)].
    ^d
  ]
  printOn: aStream [ aStream nextPutAll: 'Smalltalk' ]
]

Eval [
  Smalltalk := SystemDictionary basicNew.
  Transcript := TextCollector basicNew
]
