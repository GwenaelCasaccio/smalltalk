"Miroirs d'objets : lecture et écriture de l'état d'un objet par une API réflexive (champs nommés,
 partie indexée), création d'une instance sans initialisation. Servent à la (dé)sérialisation des
 graphes d'objets entre conteneurs (registre de données) : le code qui les utilise ne touche aux
 objets que par eux. Fichier du noyau réduit des conteneurs (pas de dépendance aux autres miroirs).
 Contient aussi les primitives de réflexion sur l'état (déplacées de 82-reflect.st)."

Object extend [
  instVarAt: i [ <primitive: #objectInstVarAt> ^IndexOutOfRange new signal: 'bad instance variable index' ]
  instVarAt: i put: v [
    <primitive: #objectInstVarAtPut>
    self isReadOnlyObject ifTrue: [^ModificationForbidden new signal].
    "index valide : champ que le runtime lit à sa place (classe, contexte, closure, caractère, processus)"
    (i isInteger and: [i between: 1 and: self instSize])
      ifTrue: [^ModificationForbidden new signal: 'runtime field ' , i printString , ' of ' , self class name , ' (read-only)'].
    ^IndexOutOfRange new signal: 'bad instance variable index'
  ]
  "nombre de variables d'instance nommées"
  instSize [ <primitive: #objectInstSize> ^0 ]
  "variable d'instance par son nom (héritées comprises) ; NotFound pour un nom inconnu"
  instVarIndexFor: aName [
    | i |
    i := self class allInstVarNames indexOf: aName asString.
    i = 0 ifTrue: [^NotFound new signal: 'no instance variable named ' , aName asString , ' in ' , self class name].
    ^i
  ]
  instVarNamed: aName [ ^self instVarAt: (self instVarIndexFor: aName) ]
  instVarNamed: aName put: aValue [ ^self instVarAt: (self instVarIndexFor: aName) put: aValue ]
]

Behavior extend [
  "noms de toutes les variables d'instance (héritées comprises)"
  allInstVarNames [ | a | a := self instVarAt: 7. ^a isNil ifTrue: [#()] ifFalse: [a collect: [:s | s asString]] ]
]

Error subclass: MirrorError [ ]

"miroir d'objet (abstrait) ; ObjectMirror on: x donne le miroir d'un objet du système vivant"
Object subclass: ObjectMirror [
  ObjectMirror class >> on: anObject [ ^LiveObjectMirror on: anObject ]
  "nouvelle instance de aClass, sans initialisation (basicNew), et son miroir"
  ObjectMirror class >> newInstanceOf: aClass [ ^self on: aClass basicNew ]
  ObjectMirror class >> newInstanceOf: aClass size: n [ ^self on: (aClass basicNew: n) ]
  reflectee [ ^self subclassResponsibility ]
  objectClass [ ^self subclassResponsibility ]
  className [ ^self objectClass name asString ]
  fieldNames [ ^self subclassResponsibility ]
  hasField: aName [ ^self fieldNames includes: aName asString ]
  fieldNamed: aName [ ^self subclassResponsibility ]
  fieldNamed: aName put: aValue [ ^self subclassResponsibility ]
  "par numéro de champ (rang dans fieldNames) : pour qui a résolu les noms une fois pour toutes"
  fieldAt: i [ ^self subclassResponsibility ]
  fieldAt: i put: aValue [ ^self subclassResponsibility ]
  indexedSize [ ^self subclassResponsibility ]
  indexedAt: i [ ^self subclassResponsibility ]
  indexedAt: i put: aValue [ ^self subclassResponsibility ]
]

ObjectMirror subclass: LiveObjectMirror [
  | reflectee names readOnly |
  LiveObjectMirror class >> on: anObject [ ^self new setReflectee: anObject ]
  "miroir qui lit seulement (outil en lecture seule : inspecteur placé dans un vat…) ; une écriture
   signale MirrorError"
  LiveObjectMirror class >> readOnlyOn: anObject [ ^(self on: anObject) beReadOnly ]
  setReflectee: anObject [ reflectee := anObject ]
  beReadOnly [ readOnly := true ]
  isReadOnly [ ^readOnly == true ]
  checkWritable [ readOnly == true ifTrue: [^MirrorError new signal: 'read-only mirror on ' , self className] ]
  reflectee [ ^reflectee ]
  objectClass [ ^reflectee basicClass ]
  "noms des variables d'instance (héritées comprises, dans l'ordre des cases)"
  fieldNames [ ^names ifNil: [names := reflectee basicClass allInstVarNames asArray] ]
  indexOfField: aName [
    | i |
    i := self fieldNames indexOf: aName asString.
    i = 0 ifTrue: [^MirrorError signal: 'no field ' , aName asString , ' in ' , self className].
    ^i
  ]
  fieldNamed: aName [ ^reflectee instVarAt: (self indexOfField: aName) ]
  fieldNamed: aName put: aValue [ self checkWritable. reflectee instVarAt: (self indexOfField: aName) put: aValue. ^aValue ]
  fieldAt: i [ ^reflectee instVarAt: i ]
  fieldAt: i put: aValue [ self checkWritable. reflectee instVarAt: i put: aValue. ^aValue ]
  "partie indexée (Array, OrderedCollection…) ; 0 pour un objet sans partie indexée"
  indexedSize [ ^reflectee basicSize ]
  indexedAt: i [ ^reflectee basicAt: i ]
  indexedAt: i put: aValue [ self checkWritable. ^reflectee basicAt: i put: aValue ]
  printOn: aStream [ aStream nextPutAll: 'a mirror on '; print: reflectee ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Behavior Error IndexOutOfRange ModificationForbidden NotFound Object"
