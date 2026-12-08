"Modules instanciés (plan des vats légers, étape 6).

 Un module = un texte de définitions et d'extensions de classes (syntaxe GNU : Object subclass:
 Point [ … ], Object extend [ … ]), analysé sans rien exécuter. Depuis l'hôte :

   m := VatModule named: 'Geometry' source: '…'.
   inst := vat instantiate: m.          vat léger : vraies classes neuves, sans globale
   inst := Vat local instantiate: m.    instanciation canonique : classes globales de l'hôte
   inst reload: m2.                     rechargement : nouveau link, puis migration des instances

 - superclasses et noms libres résolus dans la vue du vat (canonique : les globales) ; les classes
   du module se voient entre elles ; sélecteurs et littéraux pris dans la table de symboles du vat :
   une méthode dont le sélecteur n'est pas importé est privée au vat (l'hôte ne peut pas l'envoyer) ;
 - variables de classe propres à chaque instanciation, valeurs initiales évaluées dans un tour du vat ;
 - extension d'une classe partagée (Object extend [ … ]) : seulement sous un sélecteur privé du vat
   (invisible ailleurs, retirée quand le vat s'arrête) ; une classe privée du vat s'étend librement ;
   canonique : comme un extend ordinaire (la méthode remplacée revient si l'extension disparaît) ;
 - pas de <primitive:> dans un vat, ni Eval ;
 - link tout ou rien : à la première erreur (LinkError, CompileError), rien n'est lié ;
 - rechargement (ModuleInstance>>reload:) : tout est d'abord compilé à blanc dans des classes de
   brouillon ; puis les classes existantes changent de forme sur place (prim 186 : même identité,
   instances migrées par nom, refusé si une méthode en cours dépend de l'ancienne forme), leurs
   méthodes sont recompilées et celles que le module n'a plus retirées ; les variables de classe
   gardent leur valeur ; les nouvelles classes sont liées. Refusé : une classe dont la forme change
   et qui a une sous-classe hors du module, une nouvelle superclasse définie par le module lui-même ;
 - classes privées non persistantes : la base objet et le registre de données les refusent
   (isPrivateToVat), Wire ne les copie pas ; entre vats leurs instances passent en référence."
Object subclass: VatModule [
  | name source items |
  VatModule class >> named: aString source: aSource [ ^self new setName: aString source: aSource ]
  setName: aString source: aSource [ name := aString. source := aSource ]
  name [ ^name ]
  source [ ^source ]
  "éléments analysés (#(#class genre super nom ivars cvars méthodes catégorie), genre 0 définition,
   1 extend, 2 extend côté classe) ; LinkError pour une erreur de syntaxe ou un Eval"
  items [
    | r |
    items isNil ifFalse: [^items].
    r := ModelEnvironment primParse: source.
    (r size = 3 and: [(r at: 1) == #error]) ifTrue: [
      ^LinkError new line: (r at: 2); signal: 'module ' , name , ': ' , (r at: 3)].
    r do: [:it |
      ((it at: 1) == #class and: [(it at: 2) between: 0 and: 2]) ifFalse: [
        ^LinkError new line: 0; signal: 'module ' , name , ': only class definitions and extensions (no Eval)']].
    ^items := r
  ]
  classItems [ ^self items select: [:it | (it at: 2) = 0] ]
  extensionItems [ ^self items reject: [:it | (it at: 2) = 0] ]
  printOn: aStream [ aStream nextPutAll: 'a VatModule ('; nextPutAll: name; nextPut: $) ]
]

"une instanciation d'un module : ses classes par nom (Associations nom -> classe) et ses extensions
 (#(comportement sélecteur méthode-d'avant))"
Object subclass: ModuleInstance [
  | module vat classes extensions |
  ModuleInstance class >> module: aModule vat: aVat classes: anArray extensions: exts [
    ^self new setModule: aModule vat: aVat classes: anArray extensions: exts
  ]
  setModule: aModule vat: aVat classes: anArray extensions: exts [
    module := aModule. vat := aVat. classes := anArray. extensions := exts
  ]
  module [ ^module ]
  vat [ ^vat ]
  isCanonical [ ^vat isLight not ]
  classNames [ ^classes collect: [:a | a key] ]
  classNamed: aName [
    | n |
    n := Symbol globalNamed: aName.
    ^(classes detect: [:a | a key == n] ifNone: [^nil]) value
  ]
  classes [ ^classes collect: [:a | a value] ]
  includesClass: aClass [ ^classes anySatisfy: [:a | a value == aClass or: [a value class == aClass]] ]
  extensions [ ^extensions ]
  extensionNames [
    ^extensions collect: [:e | (e at: 1) name , '>>' , (e at: 2) asString]
  ]
  "extension (comportement, sélecteur) : la méthode d'avant le module, ou nil"
  extensionBefore: aBehavior selector: aSymbol [
    extensions do: [:e | ((e at: 1) == aBehavior and: [(e at: 2) == aSymbol]) ifTrue: [^e]].
    ^nil
  ]
  "nouveau link du module (depuis l'hôte) ; rend l'instance, ou signale LinkError"
  reload: aModule [ ^vat reload: self with: aModule ]
  "retire les extensions (la méthode d'avant revient)"
  removeExtensions [
    | mirror |
    mirror := StructureMirror system.
    extensions reverseDo: [:e | ModuleLinker restore: e mirror: mirror].
    extensions := #()
  ]
  updateModule: aModule classes: anArray extensions: exts [
    module := aModule. classes := anArray. extensions := exts
  ]
  printOn: aStream [
    aStream nextPutAll: 'a ModuleInstance ('; nextPutAll: module name; nextPutAll: ' dans '; print: vat; nextPut: $)
  ]
]

"le link d'un module dans un vat (ou dans l'hôte, canonique) ; une instance par link"
Object subclass: ModuleLinker [
  | vat module previous mirror syms binds bindArray classes inits exts added dry keep |
  ModuleLinker class >> vat: aVat module: aModule previous: anInstance [
    ^self new setVat: aVat module: aModule previous: anInstance
  ]
  "remet la méthode d'avant une extension (ou retire le sélecteur)"
  ModuleLinker class >> restore: e mirror: aMirror [
    (e at: 3) isNil
      ifTrue: [(e at: 1) primRemoveSelector: (e at: 2) mirror: aMirror]
      ifFalse: [(e at: 1) primInstall: (e at: 3) selector: (e at: 2) mirror: aMirror]
  ]
  setVat: aVat module: aModule previous: anInstance [
    vat := aVat. module := aModule. previous := anInstance.
    mirror := StructureMirror system.
    vat isLight ifTrue: [syms := vat symbols]
  ]
  isCanonical [ ^syms isNil ]
  fail: aString [ ^LinkError new line: 0; signal: 'link error: ' , aString ]

  "--- link"
  link [
    module items.
    previous isNil ifFalse: [
      [self build: true] ensure: [self forgetAdded].
      self reshape].
    exts := OrderedCollection new.
    [self build: false. self initialize. self publish]
      ifCurtailed: [self rollback].
    ^self finish
  ]
  "les classes, leurs méthodes et les extensions ; à blanc (dry) : dans des classes de brouillon
   jamais liées, extensions comprises (rechargement : tout vérifié avant de changer une forme)"
  build: isDry [
    dry := isDry.
    classes := OrderedCollection new. inits := OrderedCollection new. added := OrderedCollection new.
    keep := IdentityDictionary new.
    binds := syms isNil ifTrue: [nil] ifFalse: [vat view bindings asOrderedCollection].
    module classItems do: [:it | self defineClass: it].
    bindArray := binds isNil ifTrue: [nil] ifFalse: [binds asArray].
    module classItems with: classes asArray do: [:it :a |
      (it at: 7) do: [:md | self compileMethod: md of: it in: a value name: a key]].
    module extensionItems do: [:it | self extend: it].
    inits := inits collect: [:i | i , {self compileInit: i}].
    dry ifFalse: [self dropStaleMethods]
  ]
  defineClass: it [
    | n old sup c cvars |
    n := Symbol globalNamed: (it at: 4).
    (classes anySatisfy: [:a | a key == n]) ifTrue: [^self fail: n , ' is defined twice in the module'].
    old := previous isNil ifTrue: [nil] ifFalse: [previous classNamed: n].
    old isNil ifTrue: [self checkFree: n].
    sup := (it at: 3) isNil ifTrue: [nil] ifFalse: [self resolve: (it at: 3)].
    (sup isKindOf: Behavior) ifFalse: [^self fail: 'superclass of ' , n , ' is not a class of the view'].
    (old notNil and: [dry not])
      ifTrue: [c := old]
      ifFalse: [
        c := sup primPrivateSubclass: n mirror: mirror.
        (it at: 5) isEmpty ifFalse: [
          c primAddInstVarNames: ((it at: 5) inject: '' into: [:acc :v | acc , v , ' ']) mirror: mirror].
        (self isCanonical or: [old notNil]) ifFalse: [c class primCompile: 'isPrivateToVat [ ^true ]' mirror: mirror]].
    "variables de classe : une variable qui existait garde son Association (donc sa valeur)"
    cvars := (it at: 6) collect: [:p | | key a |
      key := Symbol globalNamed: (p at: 1).
      a := (old isNil or: [dry]) ifTrue: [nil] ifFalse: [self classVar: key of: old].
      a isNil ifTrue: [
        a := Association key: key value: nil.
        (p at: 2) isNil ifFalse: [inits add: {c. a. p at: 2}]].
      a].
    (cvars notEmpty or: [old notNil and: [dry not]]) ifTrue: [c primClassVariables: cvars asArray mirror: mirror].
    classes add: n -> c.
    (old isNil and: [binds notNil]) ifTrue: [binds add: (Association key: n value: c)]
  ]
  classVar: aSymbol of: aClass [
    | a |
    a := aClass instVarAt: 8.
    a isNil ifTrue: [^nil].
    ^a detect: [:x | x key == aSymbol] ifNone: [nil]
  ]
  checkFree: n [
    self isCanonical
      ifTrue: [(Smalltalk includesKey: n) ifTrue: [^self fail: n , ' is already a global']]
      ifFalse: [(binds anySatisfy: [:a | a key == n]) ifTrue: [^self fail: n , ' is already in the view']].
    added add: n
  ]
  "la classe nommée : celles du module d'abord, puis la vue (canonique : les globales)"
  resolve: aName [
    | n |
    n := Symbol globalNamed: aName.
    classes do: [:a | a key == n ifTrue: [^a value]].
    ^self outside: n
  ]
  outside: n [
    syms isNil ifTrue: [^Smalltalk at: n ifAbsent: [nil]].
    binds do: [:a | a key == n ifTrue: [^a value]].
    ^nil
  ]
  compile: aSource in: aBehavior label: aString [
    | r |
    r := syms isNil
      ifTrue: [aBehavior primCompile: aSource mirror: mirror]
      ifFalse: [aBehavior primCompile: aSource view: bindArray symbols: syms mirror: mirror].
    (r isKindOf: CompiledMethod) ifTrue: [(keep at: aBehavior ifAbsentPut: [IdentitySet new]) add: r selector. ^r].
    ^((r at: 2) startsWith: 'link error: ')
      ifTrue: [LinkError new line: (r at: 1); signal: aString , ': ' , (r at: 2)]
      ifFalse: [CompileError new line: (r at: 1); signal: aString , ': ' , (r at: 2)]
  ]
  compileMethod: md of: it in: aClass name: n [
    | b |
    b := ((md at: 1) or: [(it at: 2) = 2]) ifTrue: [aClass class] ifFalse: [aClass].
    ^self compile: (md at: 3) in: b label: n , (b isMeta ifTrue: [' class>>'] ifFalse: ['>>']) , (md at: 2)
  ]
  "une classe privée de ce vat (d'un de ses modules) : s'étend librement"
  ownsClass: aClass [
    self isCanonical ifTrue: [^true].
    ^vat modules anySatisfy: [:m | m includesClass: aClass]
  ]
  extend: it [
    | n target own |
    n := Symbol globalNamed: (it at: 4).
    target := self resolve: (it at: 4).
    (target isKindOf: Behavior) ifFalse: [^self fail: n , ' (extend) is not a class of the view'].
    own := classes anySatisfy: [:a | a value == target].
    (it at: 7) do: [:md | | b label |
      b := ((md at: 1) or: [(it at: 2) = 2]) ifTrue: [target class] ifFalse: [target].
      label := n , (b isMeta ifTrue: [' class>>'] ifFalse: ['>>']) , (md at: 2).
      (own or: [self ownsClass: target]) ifFalse: [
        (syms isImported: (syms intern: (md at: 2))) ifTrue: [
          ^self fail: label , ': a shared class is only extended under a private selector']].
      own
        ifTrue: [self compile: (md at: 3) in: b label: label]
        ifFalse: [dry ifTrue: [self dryExtend: md in: b label: label] ifFalse: [self install: md in: b label: label]]]
  ]
  "compilée à blanc dans une sous-classe de brouillon de la cible (si elle en admet une)"
  dryExtend: md in: aBehavior label: aString [
    | base s |
    base := aBehavior isMeta ifTrue: [aBehavior soleInstance] ifFalse: [aBehavior].
    s := [base primPrivateSubclass: #ModuleScratch mirror: mirror] on: Error do: [:e | e return: nil].
    s isNil ifTrue: [^self].
    self compile: (md at: 3) in: (aBehavior isMeta ifTrue: [s class] ifFalse: [s]) label: aString
  ]
  install: md in: aBehavior label: aString [
    | sel before entry r |
    sel := syms isNil ifTrue: [Symbol globalNamed: (md at: 2)] ifFalse: [syms intern: (md at: 2)].
    before := aBehavior ownMethodAt: sel.
    entry := previous isNil ifTrue: [nil] ifFalse: [previous extensionBefore: aBehavior selector: sel].
    r := self compile: (md at: 3) in: aBehavior label: aString.
    "#(comportement sélecteur méthode-d'avant-le-module méthode-d'avant-ce-link)"
    exts add: {aBehavior. r selector. entry isNil ifTrue: [before] ifFalse: [entry at: 3]. before}
  ]
  compileInit: i [
    ^syms isNil
      ifTrue: [Compiler compile: (i at: 3) for: (i at: 1)]
      ifFalse: [Compiler compile: (i at: 3) for: (i at: 1) view: bindArray symbols: syms]
  ]
  "classes rechargées : méthodes que le module n'a plus retirées (le test de classe vrai reste)"
  dropStaleMethods [
    previous isNil ifTrue: [^self].
    classes do: [:a |
      (previous classNamed: a key) isNil ifFalse: [
        {a value. a value class} do: [:b | | k |
          k := keep at: b ifAbsent: [IdentitySet new].
          b selectors asArray do: [:sel |
            ((k includes: sel) or: [b isMeta and: [sel == #isPrivateToVat]]) ifFalse: [
              (exts anySatisfy: [:e | (e at: 1) == b and: [(e at: 2) == sel]]) ifFalse: [
                b primRemoveSelector: sel mirror: mirror]]]]]]
  ]
  "rechargement : forme des classes existantes changée sur place (même identité)"
  reshape [
    | names specs changed outside inModule |
    names := IdentityDictionary new.
    specs := OrderedCollection new.
    changed := IdentitySet new.
    module classItems do: [:it | | old sup all |
      old := previous classNamed: (it at: 4).
      old isNil ifFalse: [
        sup := previous classNamed: (it at: 3).
        sup isNil ifTrue: [
          (module classItems anySatisfy: [:x | (x at: 4) = (it at: 3)]) ifTrue: [
            ^self fail: (it at: 4) , ': new superclass ' , (it at: 3) , ' is new in the module (reload it in two steps)'].
          sup := self outsideOf: (it at: 3)].
        all := (names at: sup ifAbsent: [self namesOf: sup]) , ((it at: 5) collect: [:v | v asString]) asArray.
        names at: old put: all.
        (sup ~~ old superclass or: [all ~= (self namesOf: old)]) ifTrue: [ | oldAll |
          oldAll := self namesOf: old.
          changed add: old.
          specs add: {old.
            all collect: [:v | v asSymbol].
            all collect: [:v | (oldAll indexOf: v) - 1].
            sup ~~ old superclass ifTrue: [sup] ifFalse: [nil]}]]].
    specs isEmpty ifTrue: [^self].
    inModule := IdentitySet new.
    module classItems do: [:it | (previous classNamed: (it at: 4)) ifNotNil: [:c | inModule add: c]].
    outside := (Metaclass allInstances collect: [:m | m soleInstance]) select: [:k |
      (changed includes: k superclass) and: [(inModule includes: k) not]].
    outside isEmpty ifFalse: [
      ^self fail: outside first superclass printString , ' has a subclass outside the module (' , outside first name , ')'].
    [Smalltalk withoutInterrupts: [Behavior primReshape: specs asArray mirror: mirror]]
      on: Error do: [:e | ^self fail: 'reload refused (a running method depends on the old shape)']
  ]
  namesOf: aClass [ ^(aClass allInstVarNames collect: [:v | v asString]) asArray ]
  outsideOf: aName [
    | n |
    n := Symbol globalNamed: aName.
    syms isNil ifTrue: [^Smalltalk at: n ifAbsent: [nil]].
    vat view bindings do: [:a | a key == n ifTrue: [^a value]].
    ^nil
  ]
  "à blanc, canonique : les globales nil créées par la compilation des nouveaux noms sont retirées"
  forgetAdded [
    self isCanonical ifFalse: [^self].
    added do: [:n | ((Smalltalk includesKey: n) and: [(Smalltalk at: n) isNil]) ifTrue: [
      Smalltalk primRemoveKey: n asString mirror: mirror]]
  ]
  "valeurs initiales des nouvelles variables de classe (vat : dans un de ses tours) ; canonique :
   les classes sont déjà globales (leur code les nomme)"
  initialize [
    self isCanonical ifTrue: [added do: [:n | Smalltalk at: n put: (self resolve: n)]].
    inits do: [:i | | m |
      m := i at: 4.
      self isCanonical
        ifTrue: [[(i at: 2) value: (m valueWithReceiver: (i at: 1))] on: Error do: [:e |
          ^self fail: 'initial value of ' , (i at: 2) key , ': ' , e messageText]]
        ifFalse: [[(vat turn: [(i at: 2) value: (m valueWithReceiver: (i at: 1)). nil]) wait]
          on: BrokenPromise do: [:e |
            ^self fail: 'initial value of ' , (i at: 2) key , ': ' , e messageText]]]
  ]
  publish [ self isCanonical ifFalse: [vat view extendBindings: bindArray] ]
  rollback [
    exts isNil ifFalse: [exts reverseDo: [:e | ModuleLinker restore: {e at: 1. e at: 2. e at: 4} mirror: mirror]].
    self isCanonical ifTrue: [
      added do: [:n | (Smalltalk includesKey: n) ifTrue: [Smalltalk primRemoveKey: n asString mirror: mirror]]]
  ]
  "l'instance (rechargement : la même, mise à jour) ; extensions que le module n'a plus retirées"
  finish [
    | newExts all |
    newExts := (exts collect: [:e | {e at: 1. e at: 2. e at: 3}]) asArray.
    previous isNil ifTrue: [
      ^ModuleInstance module: module vat: vat classes: classes asArray extensions: newExts].
    previous extensions do: [:e |
      (newExts anySatisfy: [:x | (x at: 1) == (e at: 1) and: [(x at: 2) == (e at: 2)]])
        ifFalse: [ModuleLinker restore: e mirror: mirror]].
    all := classes asOrderedCollection.
    previous classNames do: [:n | (all anySatisfy: [:a | a key == n]) ifFalse: [all add: n -> (previous classNamed: n)]].
    previous updateModule: module classes: all asArray extensions: newExts.
    ^previous
  ]
]

Vat extend [
  "les modules instanciés dans ce vat"
  modules [ ^(self propertyAt: #modules) ifNil: [self propertyAt: #modules put: OrderedCollection new] ]
  "instancie aModule dans ce vat (canonique pour Vat local ; voir 88-vatmodule.st) ; rend la
   ModuleInstance ou signale LinkError"
  instantiate: aModule [
    | inst |
    Processor activeProcess vat isNil ifFalse: [^VatError signal: 'instantiate: is for the host'].
    inst := (ModuleLinker vat: self module: aModule previous: nil) link.
    self modules add: inst.
    self noteModuleCleanup.
    ^inst
  ]
  "nouveau link d'une instanciation de ce vat avec aModule"
  reload: anInstance with: aModule [
    Processor activeProcess vat isNil ifFalse: [^VatError signal: 'reload: is for the host'].
    (self modules anySatisfy: [:m | m == anInstance]) ifFalse: [^VatError signal: 'not a module of this vat'].
    (ModuleLinker vat: self module: aModule previous: anInstance) link.
    ^anInstance
  ]
  "un vat léger qui s'arrête retire les extensions de ses modules"
  noteModuleCleanup [
    (self isLight and: [(self propertyAt: #moduleCleanup) isNil]) ifFalse: [^self].
    self propertyAt: #moduleCleanup put: true.
    self whenStopped: [self modules do: [:m | m removeExtensions]]
  ]
]

VatView extend [
  "les liaisons, complétées par les classes d'un module instancié (Vat>>instantiate:)"
  extendBindings: anArray [ bindings := anArray ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior BrokenPromise CompileError CompiledMethod Compiler Error
  IdentityDictionary IdentitySet LinkError Metaclass ModelEnvironment Object OrderedCollection Processor
  Smalltalk StructureMirror Symbol Vat VatError VatView"
