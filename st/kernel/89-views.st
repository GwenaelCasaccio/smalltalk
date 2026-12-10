"Vues et traversée des bords (plan des bords et des vues, étape 1).

 Vue : un protocole nommé d'une classe, déclaré sur ses méthodes par un pragma.

   solde [ <view: #lecteur> ^solde ]
   depose: n [ <view: #(#guichet #gerant)> ... ]
   Compte viewNamed: #lecteur      une View (Compte@lecteur) : selectors, includes:, protocol
   Compte viewNames                #(#gerant #guichet #lecteur)

 Les vues s'héritent : un sélecteur est dans une vue si la méthode trouvée par la recherche pour ce
 sélecteur porte le pragma (une sous-classe qui redéfinit une méthode sans pragma la retire de la
 vue). Les sélecteurs privés des composites (sel@emplacement) n'y sont jamais. Une vue inconnue :
 ViewError. Le protocole d'une vue est un TyProtocol (vérificateur de types).

 Traversée : ce que devient une instance qui passe un bord, déclaré par sa classe
 (Behavior>>edgeCrossing) :
   #value   elle passe telle quelle (immuable : nil, booléens, entiers, caractères, symboles,
            flottants, grands entiers)
   #copy    une copie ; chacun de ses champs traverse à son tour (String, ByteArray, Array,
            Fraction : une copie d'octets n'a rien à faire traverser)
   #wrap    enveloppée par le bord (défaut)"

Error subclass: ViewError [ ]

Object subclass: View [
  | owner name selectors set |
  View class >> of: aClass named: aSymbol [
    | sels |
    sels := aClass viewSelectors: aSymbol.
    sels isEmpty ifTrue: [^ViewError new signal: 'no view ' , aSymbol printString , ' in ' , aClass name].
    ^self new setOwner: aClass name: aSymbol selectors: sels
  ]
  setOwner: aClass name: aSymbol selectors: sels [ owner := aClass. name := aSymbol. selectors := sels. set := sels asSet ]
  owner [ ^owner ]
  name [ ^name ]
  "sélecteurs de la vue, triés"
  selectors [ ^selectors ]
  includes: aSelector [ ^set includes: aSelector ]
  "la vue comme protocole structurel (types)"
  protocol [ ^TyProtocol selectors: selectors of: owner ]
  printOn: aStream [ aStream nextPutAll: owner name; nextPut: $@; nextPutAll: name ]
]

Behavior extend [
  "vues déclarées par le pragma <view: #nom> (ou <view: #(#a #b)>) d'une méthode"
  viewsOfMethod: aMethod [
    | src names |
    src := aMethod source.
    (src isNil or: [(src includesSubstring: '<view:') not]) ifTrue: [^#()].
    names := OrderedCollection new.
    [(StParser parseMethod: src) pragmas do: [:p |
      p selector == #view: ifTrue: [| a |
        a := p arguments first.
        a isSymbol ifTrue: [names add: a].
        (a isArray and: [a allSatisfy: [:x | x isSymbol]]) ifTrue: [names addAll: a]]]]
      on: Error do: [:e | ^#()].
    ^names asArray
  ]
  "sélecteur -> noms des vues, pour la méthode que la recherche trouve (héritées comprises)"
  declaredViews [
    | d chain |
    d := IdentityDictionary new.
    chain := OrderedCollection new.
    self withAllSuperclassesDo: [:c | chain addFirst: c].
    chain do: [:c |
      c selectorsAndMethodsDo: [:s :m |
        (s includes: $@) ifFalse: [| v |
          v := c viewsOfMethod: m.
          v isEmpty ifTrue: [d removeKey: s ifAbsent: [nil]] ifFalse: [d at: s put: v]]]].
    ^d
  ]
  withAllSuperclassesDo: aBlock [
    | c |
    c := self.
    [c notNil] whileTrue: [aBlock value: c. c := c superclass]
  ]
  viewNames [
    | s |
    s := Set new.
    self declaredViews do: [:v | s addAll: v].
    ^s asArray sort; yourself
  ]
  viewSelectors: aSymbol [
    | r |
    r := OrderedCollection new.
    self declaredViews keysAndValuesDo: [:s :v | (v includes: aSymbol) ifTrue: [r add: s]].
    ^r asArray sort; yourself
  ]
  hasView: aSymbol [ ^(self viewSelectors: aSymbol) notEmpty ]
  viewNamed: aSymbol [ ^View of: self named: aSymbol ]
  "ce que devient une instance qui traverse un bord : #value, #copy ou #wrap"
  edgeCrossing [ ^#wrap ]
]

UndefinedObject class extend [ edgeCrossing [ ^#value ] ]
True class extend [ edgeCrossing [ ^#value ] ]
False class extend [ edgeCrossing [ ^#value ] ]
SmallInteger class extend [ edgeCrossing [ ^#value ] ]
Character class extend [ edgeCrossing [ ^#value ] ]
Symbol class extend [ edgeCrossing [ ^#value ] ]
SmallFloat64 class extend [ edgeCrossing [ ^#value ] ]
BoxedFloat64 class extend [ edgeCrossing [ ^#value ] ]
LargePositiveInteger class extend [ edgeCrossing [ ^#value ] ]
LargeNegativeInteger class extend [ edgeCrossing [ ^#value ] ]
String class extend [ edgeCrossing [ ^#copy ] ]
ByteArray class extend [ edgeCrossing [ ^#copy ] ]
Array class extend [ edgeCrossing [ ^#copy ] ]
Fraction class extend [ edgeCrossing [ ^#copy ] ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior BoxedFloat64 ByteArray Character Error False Fraction IdentityDictionary
  LargeNegativeInteger LargePositiveInteger Object OrderedCollection Set SmallFloat64 SmallInteger
  StParser String Symbol True TyProtocol UndefinedObject"
