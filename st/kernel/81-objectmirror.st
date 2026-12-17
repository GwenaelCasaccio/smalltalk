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
  "anObject est-il un mandataire ? (sans lui envoyer de message)"
  LiveObjectMirror class >> isProxy: anObject [ ^(self on: anObject) isProxy ]
  setReflectee: anObject [ reflectee := anObject ]
  beReadOnly [ readOnly := true ]
  isReadOnly [ ^readOnly == true ]
  checkWritable [ readOnly == true ifTrue: [^MirrorError new signal: 'read-only mirror on ' , self className] ]
  reflectee [ ^reflectee ]
  "--- lecture sans message au réfléchi (un mandataire n'est jamais déclenché par son miroir) : les
   primitives de basicClass, basicSize, basicAt: et instVarAt: avec l'objet en argument"
  primClassOf: anObject [ <primitive: #objectClass> ^nil ]
  primBasicSizeOf: anObject [ <primitive: #objectBasicSize> ^0 ]
  primInstSizeOf: anObject [ <primitive: #objectInstSize> ^0 ]
  primIsReadOnly: anObject [ <primitive: #objectIsReadOnlyObject> ^false ]
  primBasicAt: i of: anObject [ <primitive: #objectBasicAt> ^IndexOutOfRange new signal: 'bad index ' , i printString ]
  primInstVarAt: i of: anObject [
    <primitive: #objectInstVarAt>
    "index valide : un mandataire (ses champs ne se lisent que par son gestionnaire)"
    (i isInteger and: [i between: 1 and: self fieldNames size])
      ifTrue: [^MirrorError new signal: 'the fields of ' , self className , ' are read through its handler'].
    ^IndexOutOfRange new signal: 'bad instance variable index'
  ]
  "nombre de champs nommés du réfléchi, lu dans sa classe (format pointeurs : champs fixes ; une
   classe a les champs de sa métaclasse, plus que ses noms)"
  fieldCount [ | c | c := self objectClass. ^(c instVarAt: 3) = 0 ifTrue: [c instVarAt: 4] ifFalse: [0] ]
  "le réfléchi est-il un mandataire ? (81-proxy.st)"
  isProxy [ ^false ]
  proxyHandler [ ^nil ]
  proxyTarget [ ^nil ]
  objectClass [ ^self primClassOf: reflectee ]
  "noms des variables d'instance (héritées comprises, dans l'ordre des cases)"
  fieldNames [ ^names ifNil: [names := (self primClassOf: reflectee) allInstVarNames asArray] ]
  indexOfField: aName [
    | i |
    i := self fieldNames indexOf: aName asString.
    i = 0 ifTrue: [^MirrorError signal: 'no field ' , aName asString , ' in ' , self className].
    ^i
  ]
  fieldNamed: aName [ ^self primInstVarAt: (self indexOfField: aName) of: reflectee ]
  fieldNamed: aName put: aValue [ self checkWritable. self checkNotProxy. reflectee instVarAt: (self indexOfField: aName) put: aValue. ^aValue ]
  fieldAt: i [ ^self primInstVarAt: i of: reflectee ]
  fieldAt: i put: aValue [ self checkWritable. self checkNotProxy. reflectee instVarAt: i put: aValue. ^aValue ]
  "partie indexée (Array, OrderedCollection…) ; 0 pour un objet sans partie indexée"
  indexedSize [ ^self primBasicSizeOf: reflectee ]
  indexedAt: i [ ^self primBasicAt: i of: reflectee ]
  indexedAt: i put: aValue [ self checkWritable. self checkNotProxy. ^reflectee basicAt: i put: aValue ]
  "un mandataire n'est pas modifié par un miroir (l'écriture partirait vers son gestionnaire)"
  checkNotProxy [ self isProxy ifTrue: [^MirrorError new signal: 'a mirror does not write into a proxy'] ]
  printOn: aStream [
    aStream nextPutAll: 'a mirror on '.
    self isProxy ifTrue: [aStream nextPutAll: 'a Proxy'] ifFalse: [aStream print: reflectee]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Behavior Error IndexOutOfRange ModificationForbidden NotFound Object"
