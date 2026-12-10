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
  Cache := nil.
  "par classe, une entrée {vues déclarées (sélecteur -> noms). sélecteurs triés de chaque vue (nom
   -> tableau). par liste de noms de vues d'un bord (Dictionary, clé comparée par =) : {sélecteurs
   permis (Set). mandataire compilé, #none ou nil}} ; tout se calcule au premier besoin (lire les
   pragmas demande d'analyser le source des méthodes). L'entrée de la classe et de ses
   sous-classes est jetée quand la classe change par les outils (ClassHistoryStore changed:,
   montage d'un composite) : vues, permis et mandataires compilés (qui transmettraient sinon un
   sélecteur retiré de la vue). View flush après une installation brute (primCompile:)."
  View class >> sharedVariables [ ^#(#Cache) ]
  View class >> entryOf: aClass [
    Cache isNil ifTrue: [Cache := IdentityDictionary new].
    ^Cache at: aClass ifAbsent: [Cache at: aClass put: (Array with: aClass computeDeclaredViews with: IdentityDictionary new with: Dictionary new)]
  ]
  View class >> declaredViewsOf: aClass [ ^(self entryOf: aClass) at: 1 ]
  View class >> selectorsOf: aClass view: aSymbol [
    | e |
    e := self entryOf: aClass.
    ^(e at: 2) at: aSymbol ifAbsent: [| r |
      r := OrderedCollection new.
      (e at: 1) keysAndValuesDo: [:s :v | (v includes: aSymbol) ifTrue: [r add: s]].
      (e at: 2) at: aSymbol put: (r asArray sort; yourself)]
  ]
  "{sélecteurs permis. mandataire compilé} d'un bord à ces vues et ces sélecteurs explicites (ou nil)
   pour les instances de aClass (un bloc : value…) ; partagé par les bords aux mêmes réglages : ne
   pas modifier"
  View class >> edgeEntryOf: aClass views: names extra: selectors [
    | d key |
    d := (self entryOf: aClass) at: 3.
    "clé : les noms des vues, puis | et les sélecteurs explicites triés (comparée par =)"
    key := selectors isNil
      ifTrue: [names]
      ifFalse: [names , #(#|) , (selectors asArray sort: [:a :b | a <= b])].
    ^d at: key ifAbsent: [| r |
      r := Set new.
      aClass == BlockClosure
        ifTrue: [r addAll: #(#value #value: #value:value: #value:value:value: #value:value:value:value: #valueWithArguments: #numArgs)]
        ifFalse: [names do: [:v | r addAll: (self selectorsOf: aClass view: v)]].
      selectors isNil ifFalse: [r addAll: selectors].
      d at: key copy put: (Array with: r with: nil)]
  ]
  View class >> permittedOf: aClass views: names extra: selectors [ ^(self edgeEntryOf: aClass views: names extra: selectors) at: 1 ]
  "les vues de aBehavior et de ses sous-classes se relisent"
  View class >> flush: aBehavior [
    | gone |
    Cache isNil ifTrue: [^self].
    gone := Cache keys select: [:c | c == aBehavior or: [c inheritsFrom: aBehavior]].
    gone do: [:c | Cache removeKey: c]
  ]
  View class >> flush [ Cache := nil ]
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
    "dans un processus d'un vat à table de symboles, le parseur rend des symboles du vat : comparés
     par leur texte, rendus en symboles globaux (le résultat va dans le cache partagé)"
    [(StParser parseMethod: src) pragmas do: [:p |
      p selector asString = 'view:' ifTrue: [| a |
        a := p arguments first.
        a isSymbol ifTrue: [names add: (Symbol globalNamed: a asString)].
        (a isArray and: [a allSatisfy: [:x | x isSymbol]]) ifTrue: [
          a do: [:x | names add: (Symbol globalNamed: x asString)]]]]]
      on: Error do: [:e | ^#()].
    ^names asArray
  ]
  "sélecteur -> noms des vues, pour la méthode que la recherche trouve (héritées comprises ; en cache)"
  declaredViews [ ^View declaredViewsOf: self ]
  "celles de la superclasse (en cache : chaque classe ne relit que ses propres méthodes), puis les
   siennes, qui les remplacent (une redéfinition sans pragma retire le sélecteur)"
  computeDeclaredViews [
    | d |
    d := IdentityDictionary new.
    self superclass isNil ifFalse: [(View declaredViewsOf: self superclass) keysAndValuesDo: [:s :v | d at: s put: v]].
    self selectorsAndMethodsDo: [:s :m |
      (s includes: $@) ifFalse: [| v |
        v := self viewsOfMethod: m.
        v isEmpty ifTrue: [d removeKey: s ifAbsent: [nil]] ifFalse: [d at: s put: v]]].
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
  "commentaire qui décrit les vues de la classe (Browser : définition de la classe), vide sans vue :
   vues : lecteur (ops solde) ; guichet (depose:), entre guillemets doubles"
  viewsComment [
    | names s |
    names := self viewNames.
    names isEmpty ifTrue: [^''].
    s := WriteStream on: String new.
    s nextPutAll: '"vues :'.
    names do: [:v |
      s space; nextPutAll: v; nextPutAll: ' ('.
      (self viewSelectors: v) do: [:sel | s nextPutAll: sel] separatedBy: [s space].
      s nextPut: $)] separatedBy: [s nextPutAll: ' ;'].
    s nextPut: $".
    ^s contents
  ]
  "sélecteurs triés de la vue (en cache : ne pas modifier le tableau rendu)"
  viewSelectors: aSymbol [ ^View selectorsOf: self view: aSymbol ]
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
"requires: Array Behavior BlockClosure BoxedFloat64 ByteArray Character Dictionary Error False
  Fraction IdentityDictionary LargeNegativeInteger LargePositiveInteger Object OrderedCollection Set
  SmallFloat64 SmallInteger StParser String Symbol True TyProtocol UndefinedObject WriteStream"
