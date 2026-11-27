"Modules instanciés dans un vat léger (plan des vats légers, étape 6).

 Un module = un texte de définitions de classes (syntaxe GNU : Object subclass: Point [ … ]), analysé
 sans rien exécuter. L'instancier dans un vat crée de vraies classes neuves, sans globale :

   m := VatModule named: 'Geometry' source: '…'.
   inst := vat instantiate: m.          depuis l'hôte (il faut la racine des miroirs de structure)
   vat evaluate: '(Point x: 1 y: 2) printString'.

 - superclasses et noms libres des méthodes résolus dans la vue du vat (les classes du module se
   voient entre elles) ; sélecteurs et littéraux pris dans sa table de symboles : une méthode dont
   le sélecteur n'est pas importé est privée au vat (l'hôte ne peut pas l'envoyer) ;
 - variables de classe propres à chaque instanciation, valeurs initiales évaluées dans un tour du vat ;
 - pas de <primitive:>, ni Eval, ni extend d'une classe existante ;
 - link tout ou rien : à la première erreur (LinkError), rien n'est lié dans la vue ;
 - classes privées non persistantes : la base objet et le registre de données les refusent
   (isPrivateToVat), Wire ne les copie pas ; entre vats leurs instances passent en référence."
Object subclass: VatModule [
  | name source items |
  VatModule class >> named: aString source: aSource [ ^self new setName: aString source: aSource ]
  setName: aString source: aSource [ name := aString. source := aSource ]
  name [ ^name ]
  source [ ^source ]
  "les définitions de classes du module (éléments analysés : #(#class genre super nom ivars cvars
   méthodes catégorie)) ; LinkError pour une erreur de syntaxe ou un élément qui n'en est pas une"
  classItems [
    | r |
    items isNil ifFalse: [^items].
    r := ModelEnvironment primParse: source.
    (r size = 3 and: [(r at: 1) == #error]) ifTrue: [
      ^LinkError new line: (r at: 2); signal: 'module ' , name , ': ' , (r at: 3)].
    r do: [:it |
      ((it at: 1) == #class and: [(it at: 2) = 0]) ifFalse: [
        ^LinkError new line: 0; signal: 'module ' , name , ': only class definitions (no Eval, no extend)']].
    ^items := r
  ]
  printOn: aStream [ aStream nextPutAll: 'a VatModule ('; nextPutAll: name; nextPut: $) ]
]

"une instanciation d'un module dans un vat : ses classes privées, par nom"
Object subclass: ModuleInstance [
  | module vat classes |
  ModuleInstance class >> module: aModule vat: aVat classes: anArray [ ^self new setModule: aModule vat: aVat classes: anArray ]
  setModule: aModule vat: aVat classes: anArray [ module := aModule. vat := aVat. classes := anArray ]
  module [ ^module ]
  vat [ ^vat ]
  classNames [ ^classes collect: [:a | a key] ]
  classNamed: aName [
    | n |
    n := Symbol globalNamed: aName.
    ^(classes detect: [:a | a key == n] ifNone: [^nil]) value
  ]
  classes [ ^classes collect: [:a | a value] ]
  printOn: aStream [
    aStream nextPutAll: 'a ModuleInstance ('; nextPutAll: module name; nextPutAll: ' dans '; print: vat; nextPut: $)
  ]
]

Vat extend [
  "les modules instanciés dans ce vat"
  modules [ ^(self propertyAt: #modules) ifNil: [self propertyAt: #modules put: OrderedCollection new] ]
  "instancie aModule dans ce vat (voir 88-vatmodule.st) ; rend la ModuleInstance ou signale LinkError"
  instantiate: aModule [
    | mirror binds created inits inst |
    Processor activeProcess vat isNil ifFalse: [^VatError signal: 'instantiate: is for the host'].
    self isLight ifFalse: [^VatError signal: 'instantiate: is for light vats'].
    mirror := StructureMirror system.
    binds := self view bindings asOrderedCollection.
    created := OrderedCollection new.
    inits := OrderedCollection new.
    "1. les classes, dans l'ordre du texte (une superclasse avant ses sous-classes)"
    aModule classItems do: [:it | | n sup c cvars |
      n := Symbol globalNamed: (it at: 4).
      (binds anySatisfy: [:a | a key == n]) ifTrue: [
        ^LinkError new line: 0; signal: 'link error: ' , n , ' is already in the view'].
      sup := (it at: 3) isNil ifTrue: [nil] ifFalse: [self binding: (it at: 3) in: binds].
      (sup isKindOf: Behavior) ifFalse: [
        ^LinkError new line: 0; signal: 'link error: superclass of ' , n , ' is not a class of the view'].
      c := sup primPrivateSubclass: n mirror: mirror.
      (it at: 5) isEmpty ifFalse: [
        c primAddInstVarNames: ((it at: 5) inject: '' into: [:acc :v | acc , v , ' ']) mirror: mirror].
      c class primCompile: 'isPrivateToVat [ ^true ]' mirror: mirror.
      cvars := (it at: 6) collect: [:p | Association key: (Symbol globalNamed: (p at: 1)) value: nil].
      cvars isEmpty ifFalse: [c primClassVariables: cvars asArray mirror: mirror].
      cvars with: (it at: 6) do: [:a :p | (p at: 2) isNil ifFalse: [inits add: {c. a. p at: 2}]].
      binds add: (Association key: n value: c).
      created add: (Association key: n value: c)].
    binds := binds asArray.
    "2. les méthodes, contre la vue complétée et la table de symboles du vat"
    aModule classItems with: created do: [:it :a |
      (it at: 7) do: [:md | | target r |
        target := (md at: 1) ifTrue: [a value class] ifFalse: [a value].
        r := target primCompile: (md at: 3) view: binds symbols: symbols mirror: mirror.
        (r isKindOf: CompiledMethod) ifFalse: [
          ^((r at: 2) startsWith: 'link error: ')
            ifTrue: [LinkError new line: (r at: 1); signal: a key , '>>' , (md at: 2) , ': ' , (r at: 2)]
            ifFalse: [CompileError new line: (r at: 1); signal: a key , '>>' , (md at: 2) , ': ' , (r at: 2)]]]].
    "3. valeurs initiales des variables de classe, dans un tour du vat"
    inits do: [:i | | m |
      m := Compiler compile: (i at: 3) for: (i at: 1) view: binds symbols: symbols.
      [(self turn: [(i at: 2) value: (m valueWithReceiver: (i at: 1)). nil]) wait]
        on: BrokenPromise do: [:e |
          ^LinkError new line: 0; signal: 'link error: initial value of ' , (i at: 2) key , ': ' , e messageText]].
    "4. liées dans la vue"
    self view extendBindings: binds.
    inst := ModuleInstance module: aModule vat: self classes: created asArray.
    self modules add: inst.
    ^inst
  ]
  binding: aName in: bindings [
    | n |
    n := Symbol globalNamed: aName.
    bindings do: [:a | a key == n ifTrue: [^a value]].
    ^nil
  ]
]

VatView extend [
  "les liaisons, complétées par les classes d'un module instancié (Vat>>instantiate:)"
  extendBindings: anArray [ bindings := anArray ]
]
