"Unités du noyau (plan « sans globales, primitives explicites », étape 5). Chaque fichier du noyau est
 une unité qui déclare, dans un commentaire à sa fin, les noms libres dont elle a besoin :
     requires: Array Character Fs ...   (entre guillemets doubles, sur une ou plusieurs lignes)
 Ce qu'elle fournit se lit dans le fichier : les classes qu'elle définit. Ses noms libres sont les
 globales que désignent ses méthodes, ses Eval [ ], les valeurs initiales de ses variables de classe
 (littéraux du code compilé), plus la superclasse de chaque classe définie et chaque classe étendue,
 sans les noms qu'elle définit elle-même. Les recherches par nom (Smalltalk at: #Foo) n'en sont pas :
 c'est l'étape 7.
 tests/sunit/kernelunits.st vérifie que les requis déclarés sont exactement les noms libres : un
 nouvel usage du réseau, des fichiers ou d'un service se voit dans le diff du fichier.
 Le lien reste celui d'aujourd'hui (mêmes Associations, image identique) ; l'unité est la
 déclaration que le lieur des domaines prendra."
"Unités et lieur génériques (plan des domaines, étape 2). Une unité (Unit) est une description :
 un texte de définitions et d'extensions de classes (syntaxe GNU, analysé sans rien exécuter), ce
 qu'elle fournit (les classes qu'elle définit) et ce qu'elle requiert (requis déclarés par un
 commentaire requires:, sinon superclasses et classes étendues qu'elle ne définit pas). On
 l'instancie par un lien (UnitLinker) : requis déclarés vérifiés d'abord (tous les absents dans une
 seule LinkError), classes et méthodes compilées, tout ou rien (rétablissement à la première erreur).

   u := Unit named: 'geo' source: 'Object subclass: Pt [ … ]  Integer extend [ … ]'.
   u dryLink              à blanc : #() si le lien passerait, sinon les problèmes (rien n'est lié)
   inst := u link.        dans l'hôte (instanciation canonique : classes globales) ; UnitInstance
   inst reload: u2.       nouveau lien depuis l'instance : formes changées sur place, instances migrées
   inst unlink.           retrait : extensions rétablies, classes retirées des globales

 Spécialisations : VatModule (unité d'un vat) et ModuleLinker (lien dans un vat léger : table de
 symboles et vue du vat, classes privées, valeurs initiales dans un tour du vat), 88-vatmodule.st ;
 KernelUnit (un fichier du noyau, requis vérifiés par tests/sunit/kernelunits.st)."
"Assemblage (plan des domaines, étape 3) : la vérification commune à tout ce qui assemble des
 parties qui fournissent et requièrent — emplacements d'un composite (sélecteurs), unités liées
 ensemble (noms de classes). Rien n'est installé : on obtient les exports, les problèmes (conflits,
 requis non satisfaits, cycle) et l'ordre des dépendances.

   a := Assembly new.
   a part: #store provides: #(#add: #size) requires: #().
   a part: #log provides: #(#note:) requires: #(#size).
   a resolve: #size to: #store.                 un élément fourni par plusieurs : le choix
   a ambient: [:item | …].                      un requis satisfait hors de l'assemblage
   a computeExports; checkRequires; computeOrder.
   a exports.  a problems.  a order"
Object subclass: Assembly [
  | parts resolutions ambient exports problems order |
  Assembly class >> new [ ^self basicNew initAssembly ]
  initAssembly [
    parts := OrderedCollection new. resolutions := Dictionary new.
    ambient := [:item | false]. problems := OrderedCollection new
  ]
  part: aName provides: provided requires: required [ parts add: aName -> {provided. required} ]
  resolve: anItem to: aName [ resolutions at: anItem put: aName ]
  ambient: aBlock [ ambient := aBlock ]
  "exports donnés d'avance (élément -> partie), au lieu de computeExports"
  exports: aDictionary [ exports := aDictionary ]
  exports [ ^exports ]
  problems [ ^problems asArray ]
  order [ ^order ]
  partNames [ ^parts collect: [:a | a key] ]
  providesOf: aName [ ^((parts detect: [:a | a key = aName] ifNone: [^#()]) value) at: 1 ]
  "chaque élément fourni par une seule partie ; par plusieurs : celle de resolve:, sinon conflit"
  computeExports [
    | by |
    by := Dictionary new.
    parts do: [:a | (a value at: 1) do: [:s | (by at: s ifAbsentPut: [OrderedCollection new]) add: a key]].
    exports := Dictionary new.
    (by keys asArray sort: [:x :y | x <= y]) do: [:s | | who pick |
      who := by at: s.
      pick := who size = 1 ifTrue: [who first] ifFalse: [resolutions at: s ifAbsent: [nil]].
      (pick notNil and: [who includes: pick])
        ifTrue: [exports at: s put: pick]
        ifFalse: [problems add: 'conflict: ' , s printString , ' is provided by ' , (self joined: who)]]
  ]
  "chaque requis est exporté par l'assemblage ou satisfait hors de lui (ambient)"
  checkRequires [
    parts do: [:a |
      (a value at: 2) do: [:s |
        ((exports includesKey: s) or: [ambient value: s])
          ifFalse: [problems add: a key , ' requires ' , s printString]]]
  ]
  "ordre des dépendances (A requiert ce qu'exporte B : B d'abord ; sinon l'ordre des parties) ;
   un cycle est un problème (order reste nil)"
  computeOrder [
    | deps done out visit cycle |
    deps := Dictionary new.
    parts do: [:a | | d |
      d := OrderedCollection new.
      (a value at: 2) do: [:s | | from |
        from := exports at: s ifAbsent: [nil].
        (from notNil and: [from ~= a key and: [(d includes: from) not]]) ifTrue: [d add: from]].
      deps at: a key put: d].
    done := Dictionary new.
    out := OrderedCollection new.
    cycle := nil.
    visit := nil.
    visit := [:p :path |
      (done at: p ifAbsent: [nil]) == #doing ifTrue: [cycle isNil ifTrue: [cycle := path , {p}]].
      (done includesKey: p) ifFalse: [
        done at: p put: #doing.
        (deps at: p) do: [:d | visit value: d value: (path , {p})].
        done at: p put: #done.
        out add: p]].
    parts do: [:a | visit value: a key value: #()].
    cycle isNil ifFalse: [^problems add: 'initialization cycle: ' , (self joined: cycle)].
    order := out asArray
  ]
  joined: aCollection [ ^aCollection inject: '' into: [:acc :w | acc isEmpty ifTrue: [w asString] ifFalse: [acc , ', ' , w]] ]
]

Object subclass: Unit [
  | name source items |
  Unit class >> named: aString source: aSource [ ^self new setName: aString source: aSource ]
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
  isClassItem: it [ ^(it at: 1) == #class ]
  classItems [ ^self items select: [:it | (self isClassItem: it) and: [(it at: 2) = 0]] ]
  extensionItems [ ^self items select: [:it | (self isClassItem: it) and: [(it at: 2) ~= 0]] ]
  "noms (String) des classes définies par l'unité"
  provides [ ^(self classItems collect: [:it | (it at: 4) asString]) asArray ]
  "requis déclarés (Strings triées), nil si le texte n'a pas de commentaire requires:"
  declaredRequires [ ^self declared: '"requires:' ]
  "mots (Strings triées) du dernier commentaire qui commence par key, nil s'il n'y en a pas"
  declared: key [
    | i j s |
    s := self source.
    i := self lastIndexOf: key.
    i = 0 ifTrue: [^nil].
    j := i + key size.
    [j <= s size and: [(s at: j) ~= $"]] whileTrue: [j := j + 1].
    ^(s copyFrom: i + key size to: j - 1) substrings asSortedCollection asArray
  ]
  "requis de capacité (étape 4) : genres de primitives d'autorité (Capability kindNames) que le code
   de l'unité exerce, déclarés par un commentaire qui commence par capabilities: (comme requires:,
   par exemple capabilities: system worlds) ; #() sinon"
  declaredCapabilities [ ^((self declared: '"capabilities:') ifNil: [#()]) collect: [:k | k asSymbol] ]
  "requis qui sont des services (BindingInventory) : ce qui donne de l'autorité au code de l'unité"
  requiredServices [ ^(self requires select: [:n | (BindingInventory serviceNames includes: n)]) asArray ]
  "ce que l'unité peut atteindre hors de ses objets : genres de capacité et services nommés"
  authority [ ^{self declaredCapabilities. self requiredServices} ]
  lastIndexOf: aString [
    | i s |
    s := self source.
    i := s size - aString size + 1.
    [i >= 1] whileTrue: [
      (s at: i) = $" ifTrue: [((s copyFrom: i to: i + aString size - 1) = aString) ifTrue: [^i]].
      i := i - 1].
    ^0
  ]
  "superclasses et classes étendues que l'unité ne définit pas (Strings triées)"
  structuralRequires [
    | own names |
    own := self provides asSet.
    names := Set new.
    self items do: [:it | (self isClassItem: it) ifTrue: [
      (it at: 2) = 0
        ifTrue: [(it at: 3) isNil ifFalse: [names add: (it at: 3) asString]]
        ifFalse: [names add: (it at: 4) asString]]].
    ^(names reject: [:n | own includes: n]) asSortedCollection asArray
  ]
  requires [ ^self declaredRequires ifNil: [self structuralRequires] ]
  "lien dans l'hôte (canonique) ; UnitInstance, ou LinkError / CompileError"
  link [ ^(UnitLinker unit: self previous: nil) link ]
  "à blanc : #() si le lien passerait, sinon les messages des problèmes"
  dryLink [ ^(UnitLinker unit: self previous: nil) dryRun ]
  "assemblage de plusieurs unités (Assembly) : une classe définie par deux unités est un conflit,
   un requis doit être fourni par une autre unité ou être une globale de l'hôte ; liées dans l'ordre
   de leurs dépendances, tout ou rien (celles déjà liées sont retirées à la première erreur) ; rend
   les instances dans l'ordre du lien"
  Unit class >> assemble: units [
    | a |
    a := Assembly new.
    units do: [:u | a part: u name provides: u provides requires: u requires].
    a ambient: [:n | UnitLinker globals includesKey: (Symbol globalNamed: n)].
    a computeExports.
    a problems isEmpty ifTrue: [a checkRequires. a computeOrder].
    ^a
  ]
  Unit class >> linkAll: units [
    | a done |
    a := self assemble: units.
    a problems isEmpty ifFalse: [
      ^LinkError new line: 0; signal: 'link error: ' , (a joined: a problems)].
    done := OrderedCollection new.
    [a order do: [:n | done add: (units detect: [:u | u name = n]) link]]
      ifCurtailed: [done reverseDo: [:inst | inst unlink]].
    ^done asArray
  ]
  printOn: aStream [ aStream nextPutAll: 'a Unit ('; nextPutAll: name; nextPut: $) ]
]

"une unité liée : ses classes par nom (Associations nom -> classe) et ses extensions
 (#(comportement sélecteur méthode-d'avant)) ; domain : nil pour l'hôte"
Object subclass: UnitInstance [
  | unit domain classes extensions kinds capability symbols |
  UnitInstance class >> unit: aUnit domain: aDomain classes: anArray extensions: exts [
    ^self new setUnit: aUnit domain: aDomain classes: anArray extensions: exts
  ]
  setUnit: aUnit domain: aDomain classes: anArray extensions: exts [
    unit := aUnit. domain := aDomain. classes := anArray. extensions := exts
  ]
  unit [ ^unit ]
  domain [ ^domain ]
  isCanonical [ ^true ]
  grantedKinds: anArray [ kinds := anArray ]
  "table de symboles d'un module (préréglage module) : sélecteurs privés"
  moduleSymbols: aVatSymbols [ symbols := aVatSymbols ]
  moduleSymbols [ ^symbols ]
  "méthode compilée plus tard dans une classe d'un module (Browser, journal) : un module est son
   texte, la méthode y est ajoutée (extension de sa propre classe) et le module rechargé ; mêmes
   règles qu'au lien (vue, global par défaut, privé déclaré). CompiledMethod ou #(ligne message)"
  primCompile: aString in: aBehavior [
    | p nl src |
    p := [ModelEnvironment primParseMethod: aString] on: Error do: [:e | nil].
    (p isNil or: [p size ~= 2]) ifTrue: [^{1. 'cannot parse the method'}].
    nl := String with: (Character value: 10).
    src := unit source , nl , aBehavior instanceClass name , (aBehavior isMeta ifTrue: [' class'] ifFalse: ['']) ,
      ' extend [' , nl , aString , nl , ']' , nl.
    [domain reloadInstance: self with: (Unit named: unit name source: src)]
      on: Error do: [:e | | t pre |
        t := e messageText.
        pre := (e isKindOf: CompileError) ifTrue: ['line ' , e line printString , ': '] ifFalse: [''].
        (t startsWith: pre) ifTrue: [t := t copyFrom: pre size + 1 to: t size].
        ^{(e isKindOf: CompileError) ifTrue: [e line] ifFalse: [0]. t}].
    ^aBehavior ownMethodAt: (self symbolFor: (p at: 1))
  ]
  "le symbole de ce texte pour l'unité : privé si elle l'a déclaré, sinon le global"
  symbolFor: aString [ ^symbols isNil ifTrue: [Symbol globalNamed: aString] ifFalse: [symbols intern: aString] ]
  "genres de capacité accordés au lien (le manifeste de l'unité)"
  grantedKinds [ ^kinds ifNil: [#()] ]
  "une capacité qui ne permet que ces genres (prise sur la capacité de celui qui la demande : la
   racine dans l'hôte), à donner au code de confiance qui exécute l'unité hors de l'hôte
   (cap grant: [ … ]) ; nil si l'unité n'en déclare pas. Révoquée par unlink"
  capability [
    | base |
    capability isNil ifFalse: [^capability].
    self grantedKinds isEmpty ifTrue: [^nil].
    base := UnitLinker capabilities system.
    base isNil ifTrue: [^nil].
    ^capability := base attenuateTo: self grantedKinds
  ]
  classNames [ ^classes collect: [:a | a key] ]
  "noms des classes exportées (globales de l'hôte)"
  exports [ ^(self classNames select: [:n | (UnitLinker globals at: n ifAbsent: [nil]) == (self classNamed: n)]) asArray ]
  "protocole public d'une classe de l'unité (types) : ses sélecteurs moins les privés"
  protocolOf: aName [
    | c |
    c := self classNamed: aName.
    c isNil ifTrue: [^nil].
    ^TyProtocol selectors: (c selectors reject: [:s | s privateModule notNil]) asArray of: c
  ]
  "d'où vient la méthode aSymbol de aBehavior : une classe de l'unité, ou une extension (qui
   remplace une méthode d'avant ou non) ; nil si l'unité ne l'a pas définie"
  provenanceOf: aSymbol in: aBehavior [
    | e |
    (self includesClass: aBehavior instanceClass) ifTrue: [
      (aBehavior ownMethodAt: aSymbol) isNil ifTrue: [^nil].
      ^'module ' , unit name].
    e := self extensionBefore: aBehavior selector: aSymbol.
    e isNil ifTrue: [^nil].
    ^'module ' , unit name , ((e at: 3) isNil ifTrue: [' (extension)'] ifFalse: [' (remplace)'])
  ]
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
  "extension (comportement, sélecteur) : la méthode d'avant l'unité, ou nil"
  extensionBefore: aBehavior selector: aSymbol [
    extensions do: [:e | ((e at: 1) == aBehavior and: [(e at: 2) == aSymbol]) ifTrue: [^e]].
    ^nil
  ]
  "nouveau lien depuis cette instance ; rend l'instance (la même), ou signale LinkError"
  reload: aUnit [
    symbols isNil ifFalse: [^domain reloadInstance: self with: aUnit].
    ^(UnitLinker unit: aUnit previous: self) link
  ]
  "retire les extensions (la méthode d'avant revient)"
  removeExtensions [
    | mirror |
    mirror := UnitLinker mirror.
    extensions reverseDo: [:e | UnitLinker restore: e mirror: mirror].
    extensions := #()
  ]
  "retrait : extensions rétablies ; canonique, classes retirées des globales (leurs instances
   gardent leur classe)"
  unlink [
    | mirror g |
    capability isNil ifFalse: [capability revoke. capability := nil].
    self removeExtensions.
    self isCanonical ifTrue: [
      mirror := UnitLinker mirror.
      g := UnitLinker globals.
      classes do: [:a |
        (g at: a key ifAbsent: [nil]) == a value ifTrue: [g primRemoveKey: a key asString mirror: mirror]]].
    classes := #()
  ]
  updateUnit: aUnit classes: anArray extensions: exts [
    unit := aUnit. classes := anArray. extensions := exts
  ]
  printOn: aStream [ aStream nextPutAll: 'a UnitInstance ('; nextPutAll: unit name; nextPut: $) ]
]

"le lien d'une unité (canonique : dans l'hôte, classes globales) ; une instance par lien. Les
 sous-classes (ModuleLinker) redéfinissent les points d'accroche : bindings, outside:, isBound:,
 checkFree:, notePrivate:, noteBinding:, primCompile:in:, selectorFor:, ownsClass:,
 isSharedSelector:, compileInit:, outsideOf:, registerAdded, runInit:, publish, removeAdded,
 forgetAdded, newInstanceClasses:extensions:"
Object subclass: UnitLinker [
  | unit domain previous mirror classes inits exts added dry keep binds bindArray |
  UnitLinker class >> unit: aUnit previous: anInstance [ ^self new setUnit: aUnit domain: nil previous: anInstance ]
  "remet la méthode d'avant une extension (ou retire le sélecteur)"
  UnitLinker class >> restore: e mirror: aMirror [
    (e at: 3) isNil
      ifTrue: [(e at: 1) primRemoveSelector: (e at: 2) mirror: aMirror]
      ifFalse: [(e at: 1) primInstall: (e at: 3) selector: (e at: 2) mirror: aMirror]
  ]
  "les deux services du lieur canonique, nommés ici seulement : les globales de l'hôte et le miroir
   de structure"
  UnitLinker class >> globals [ ^Smalltalk ]
  UnitLinker class >> mirror [ ^StructureMirror system ]
  UnitLinker class >> capabilities [ ^Capability ]
  UnitLinker class >> compiler [ ^Compiler ]
  globals [ ^UnitLinker globals ]
  setUnit: aUnit domain: aDomain previous: anInstance [
    unit := aUnit. domain := aDomain. previous := anInstance.
    mirror := UnitLinker mirror
  ]
  isCanonical [ ^true ]
  fail: aString [ ^LinkError new line: 0; signal: 'link error: ' , aString ]

  "--- lien"
  link [
    "capacités d'abord : sans elles, même l'analyse du texte peut être refusée"
    self checkCapabilities.
    unit items.
    self checkRequires.
    previous isNil ifFalse: [
      [self build: true] ensure: [self forgetAdded].
      self reshape].
    exts := OrderedCollection new.
    [self build: false. self initialize. self publish]
      ifCurtailed: [self rollback].
    ^self finish
  ]
  "à blanc : tout compilé dans des classes de brouillon, rien n'est lié ; #() ou les problèmes"
  dryRun [
    ^[self checkCapabilities. unit items. self checkRequires. [self build: true] ensure: [self forgetAdded]. #()]
      on: Error do: [:e | e return: {e messageText}]
  ]
  "requis déclarés par l'unité : tous présents, sinon une seule LinkError qui les énumère"
  checkRequires [
    | missing |
    missing := (unit declaredRequires ifNil: [#()]) reject: [:n | self isBound: (Symbol globalNamed: n)].
    missing isEmpty ifTrue: [^self].
    ^self fail: 'missing requires: ' , (missing inject: '' into: [:acc :n | acc isEmpty ifTrue: [n] ifFalse: [acc , ' ' , n]])
  ]
  "requis de capacité : genres connus, tous accordés dans ce domaine ; sinon une seule LinkError
   qui énumère les refusés"
  checkCapabilities [
    | caps unknown refused |
    caps := unit declaredCapabilities.
    unknown := caps reject: [:k | UnitLinker capabilities kindNames includes: k].
    unknown isEmpty ifFalse: [^self fail: 'unknown capability kinds: ' , (self joined: unknown)].
    refused := (self linkKinds , (caps reject: [:k | self linkKinds includes: k])) reject: [:k | self grants: k].
    refused isEmpty ifFalse: [^self fail: 'capabilities not granted: ' , (self joined: refused)]
  ]
  joined: aCollection [ ^aCollection inject: '' into: [:acc :k | acc isEmpty ifTrue: [k asString] ifFalse: [acc , ' ' , k]] ]
  "les classes, leurs méthodes et les extensions ; à blanc (dry) : dans des classes de brouillon
   jamais liées, extensions comprises (rechargement : tout vérifié avant de changer une forme)"
  build: isDry [
    dry := isDry.
    classes := OrderedCollection new. inits := OrderedCollection new. added := OrderedCollection new.
    keep := IdentityDictionary new.
    binds := self bindings.
    unit classItems do: [:it | self defineClass: it].
    bindArray := binds isNil ifTrue: [nil] ifFalse: [binds asArray].
    unit classItems with: classes asArray do: [:it :a |
      (it at: 7) do: [:md | self compileMethod: md of: it in: a value name: a key]].
    unit extensionItems do: [:it | self extend: it].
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
        old isNil ifTrue: [self notePrivate: c]].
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
    old isNil ifTrue: [self noteBinding: n class: c]
  ]
  classVar: aSymbol of: aClass [
    | a |
    a := aClass instVarAt: 8.
    a isNil ifTrue: [^nil].
    ^a detect: [:x | x key == aSymbol] ifNone: [nil]
  ]
  "la classe nommée : celles de l'unité d'abord, puis le domaine (canonique : les globales)"
  resolve: aName [
    | n |
    n := Symbol globalNamed: aName.
    classes do: [:a | a key == n ifTrue: [^a value]].
    ^self outside: n
  ]
  compile: aSource in: aBehavior label: aString [
    | r |
    r := self primCompile: aSource in: aBehavior.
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
        (self isSharedSelector: (md at: 2)) ifTrue: [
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
    sel := self selectorFor: (md at: 2).
    before := aBehavior ownMethodAt: sel.
    entry := previous isNil ifTrue: [nil] ifFalse: [previous extensionBefore: aBehavior selector: sel].
    r := self compile: (md at: 3) in: aBehavior label: aString.
    "#(comportement sélecteur méthode-d'avant-l'unité méthode-d'avant-ce-lien)"
    exts add: {aBehavior. r selector. entry isNil ifTrue: [before] ifFalse: [entry at: 3]. before}
  ]
  "classes rechargées : méthodes que l'unité n'a plus retirées (le test de classe vrai reste)"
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
    | names specs changed outside inUnit |
    names := IdentityDictionary new.
    specs := OrderedCollection new.
    changed := IdentitySet new.
    unit classItems do: [:it | | old sup all |
      old := previous classNamed: (it at: 4).
      old isNil ifFalse: [
        sup := previous classNamed: (it at: 3).
        sup isNil ifTrue: [
          (unit classItems anySatisfy: [:x | (x at: 4) = (it at: 3)]) ifTrue: [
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
    inUnit := IdentitySet new.
    unit classItems do: [:it | (previous classNamed: (it at: 4)) ifNotNil: [:c | inUnit add: c]].
    outside := (Metaclass allInstances collect: [:m | m soleInstance]) select: [:k |
      (changed includes: k superclass) and: [(inUnit includes: k) not]].
    outside isEmpty ifFalse: [
      ^self fail: outside first superclass printString , ' has a subclass outside the module (' , outside first name , ')'].
    [Smalltalk withoutInterrupts: [Behavior primReshape: specs asArray mirror: mirror]]
      on: Error do: [:e | ^self fail: 'reload refused (a running method depends on the old shape)']
  ]
  namesOf: aClass [ ^(aClass allInstVarNames collect: [:v | v asString]) asArray ]
  "valeurs initiales des nouvelles variables de classe"
  initialize [
    self registerAdded.
    inits do: [:i | | m |
      m := i at: 4.
      self runInit: [(i at: 2) value: (m valueWithReceiver: (i at: 1)). nil] name: (i at: 2) key]
  ]
  rollback [
    exts isNil ifFalse: [exts reverseDo: [:e | UnitLinker restore: {e at: 1. e at: 2. e at: 4} mirror: mirror]].
    self removeAdded
  ]
  "l'instance (rechargement : la même, mise à jour) ; extensions que l'unité n'a plus retirées"
  finish [
    | newExts all |
    newExts := (exts collect: [:e | {e at: 1. e at: 2. e at: 3}]) asArray.
    previous isNil ifTrue: [^self newInstanceClasses: classes asArray extensions: newExts].
    previous extensions do: [:e |
      (newExts anySatisfy: [:x | (x at: 1) == (e at: 1) and: [(x at: 2) == (e at: 2)]])
        ifFalse: [UnitLinker restore: e mirror: mirror]].
    all := classes asOrderedCollection.
    previous classNames do: [:n | (all anySatisfy: [:a | a key == n]) ifFalse: [all add: n -> (previous classNamed: n)]].
    previous updateUnit: unit classes: all asArray extensions: newExts.
    ^previous
  ]

  "--- points d'accroche (canonique : dans l'hôte)"
  "un genre est accordé au code lié ici : dans l'hôte, toujours ; dans un processus d'un vat (code
   de l'hôte placé dans un vat), seulement sous un grant: qui le permet"
  grants: aKind [ ^UnitLinker capabilities isGranted: aKind ]
  "genres qu'exerce le lien lui-même : compiler et écrire les globales de l'hôte"
  linkKinds [ ^#(#compile #globals) ]
  bindings [ ^nil ]
  outside: n [ ^self globals at: n ifAbsent: [nil] ]
  isBound: n [ ^self globals includesKey: n ]
  checkFree: n [
    (self globals includesKey: n) ifTrue: [^self fail: n , ' is already a global'].
    added add: n
  ]
  notePrivate: aClass [ ]
  noteBinding: n class: aClass [ ]
  primCompile: aSource in: aBehavior [ ^aBehavior primCompile: aSource mirror: mirror ]
  selectorFor: aString [ ^Symbol globalNamed: aString ]
  ownsClass: aClass [ ^true ]
  isSharedSelector: aString [ ^false ]
  compileInit: i [ ^UnitLinker compiler compile: (i at: 3) for: (i at: 1) ]
  outsideOf: aName [ ^self globals at: (Symbol globalNamed: aName) ifAbsent: [nil] ]
  "les classes deviennent globales (leur code les nomme)"
  registerAdded [ added do: [:n | self globals at: n put: (self resolve: n)] ]
  runInit: aBlock name: aKey [
    [aBlock value] on: Error do: [:e | ^self fail: 'initial value of ' , aKey , ': ' , e messageText]
  ]
  publish [ ]
  removeAdded [
    added isNil ifTrue: [^self].
    added do: [:n | (self globals includesKey: n) ifTrue: [self globals primRemoveKey: n asString mirror: mirror]]
  ]
  "à blanc : les globales nil créées par la compilation des nouveaux noms sont retirées"
  forgetAdded [
    added do: [:n | ((self globals includesKey: n) and: [(self globals at: n) isNil]) ifTrue: [
      self globals primRemoveKey: n asString mirror: mirror]]
  ]
  newInstanceClasses: anArray extensions: exts [
    ^(UnitInstance unit: unit domain: domain classes: anArray extensions: exts) grantedKinds: unit declaredCapabilities
  ]
]

Unit subclass: KernelUnit [
  | problems |
  KernelUnit class >> named: aString [ ^self new setName: aString ]
  "les unités du noyau, dans l'ordre de chargement"
  KernelUnit class >> all [ ^World kernelFileNames asArray collect: [:f | self named: f] ]
  "chaque unité à son tour (une seule à la fois en mémoire : textes et éléments sont gros)"
  KernelUnit class >> allDo: aBlock [ World kernelFileNames do: [:f | aBlock value: (self named: f)] ]
  setName: aString [ name := aString ]
  "le texte, lu au premier besoin (les 143 textes ensemble pèsent plusieurs Mo)"
  source [ ^source ifNil: [source := World kernelSource: name] ]
  "éléments de premier niveau (ModelEnvironment primParse:, sans rien exécuter)"
  items [ ^items ifNil: [items := ModelEnvironment primParse: self source] ]
  "textes qui n'ont pas pu être compilés pendant le calcul des noms libres"
  problems [ ^problems isNil ifTrue: [#()] ifFalse: [problems asArray] ]
  isClassItem: it [ ^(it at: 1) ~~ #eval and: [(it at: 1) ~~ #doit] ]
  "noms libres (Strings triées)"
  freeNames [
    | names own |
    names := Set new.
    problems := OrderedCollection new.
    own := self provides asSet.
    self items do: [:it |
      (self isClassItem: it)
        ifTrue: [self noteClassItem: it into: names]
        ifFalse: [self noteDoit: (it at: 2) in: UndefinedObject into: names]].
    ^(names reject: [:n | own includes: n]) asSortedCollection asArray
  ]
  noteClassItem: it into: names [
    | cls |
    (it at: 2) = 0
      ifTrue: [(it at: 3) isNil ifFalse: [names add: (it at: 3) asString]]
      ifFalse: [names add: (it at: 4) asString].
    cls := Smalltalk at: (it at: 4) asSymbol ifAbsent: [nil].
    cls isNil ifTrue: [^problems add: name , ' : classe ' , (it at: 4) asString , ' absente'].
    (it at: 6) do: [:p | (p at: 2) isNil ifFalse: [
      self noteCompiled: 'zzUnitInit ^(' , (p at: 2) , ')' in: cls class into: names]].
    (it at: 7) do: [:m | (m at: 3) isNil ifFalse: [
      self noteMethod: (m at: 3) selector: (m at: 2) in: ((m at: 1) ifTrue: [cls class] ifFalse: [cls]) into: names]]
  ]
  "la méthode installée si c'est bien ce texte (une unité suivante a pu la redéfinir), sinon le texte compilé"
  noteMethod: aString selector: aSymbol in: aClass into: names [
    | live |
    live := aClass compiledMethodAt: aSymbol ifAbsent: [nil].
    (live notNil and: [live source = aString]) ifTrue: [^self noteCode: live into: names].
    self noteCompiled: aString in: aClass into: names
  ]
  "un Eval, une instruction isolée, une valeur initiale : compilés comme le corps d'une méthode"
  noteDoit: aString in: aClass into: names [
    self noteCompiled: 'zzUnitDoit ' , (String with: Character lf) , (self bodyOf: aString) in: aClass into: names
  ]
  "le corps d'un Eval [ … ] (le texte gardé par le parser comprend l'enveloppe)"
  bodyOf: aString [
    | t i j |
    t := aString trimSeparators.
    (t startsWith: 'Eval') ifFalse: [^t].
    i := t indexOf: $[.
    j := t size.
    [j > i and: [(t at: j) ~= $]]] whileTrue: [j := j - 1].
    ^(i = 0 or: [j <= i]) ifTrue: [t] ifFalse: [t copyFrom: i + 1 to: j - 1]
  ]
  noteCompiled: aString in: aClass into: names [
    | m |
    m := StCompiler compile: aString in: aClass install: false.
    m isCompileError ifTrue: [^problems add: name , ' : ' , m messageText , ' dans ' , aString printString].
    self noteCode: m into: names
  ]
  "globales désignées par les littéraux de aCode et de ses blocs (pas les variables de classe)"
  noteCode: aCode into: names [
    | lits |
    lits := aCode literals.
    lits isNil ifTrue: [^self].
    lits do: [:l |
      (l isKindOf: CompiledMethod)
        ifTrue: [self noteCode: l into: names]
        ifFalse: [((l isKindOf: Association) and: [l key isString and: [(StCompiler primGlobalAt: l key asString create: false) == l]])
          ifTrue: [names add: l key asString]]]
  ]
  "écart entre requis déclarés et noms libres : #(manquants enTrop)"
  discrepancy [
    | free declared |
    free := self freeNames.
    declared := self declaredRequires ifNil: [#()].
    ^Array with: (free reject: [:n | declared includes: n]) with: (declared reject: [:n | free includes: n])
  ]
  "le commentaire à écrire à la fin du fichier (lignes de 110 colonnes au plus)"
  requiresComment [
    | s col |
    s := WriteStream on: String new.
    s nextPutAll: '"requires:'.
    col := 10.
    self freeNames do: [:n |
      col + n size + 1 > 110 ifTrue: [s nl; nextPutAll: '  '. col := 2] ifFalse: [s space. col := col + 1].
      s nextPutAll: n.
      col := col + n size].
    s nextPut: $".
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'KernelUnit '; nextPutAll: name ]
]

"Recherche d'une classe par son nom pour la persistance et les échanges (étape 8) : le seul endroit
 où un nom lu dans une base objet devient une classe. Deux formes :
 - le nom canonique, 'Foo' : celui que les bases, images et messages existants gardent, inchangé ;
 - le nom qualifié par l'unité qui définit la classe, '85-files.st::Fs' : il ne désigne la classe que si
   elle vient bien de cette unité. C'est le nom qui servira hors de l'instance canonique du noyau
   (domaines liés autrement, plan des domaines) ; aujourd'hui il se lit partout où le nom se lit.
 Une classe privée d'un module lié (préréglage module, plan des domaines, étape 7) n'a pas de nom
 canonique : elle s'écrit 'unité::Classe' (persistentNameOf:) et se relit tant que le module est lié."
Object subclass: ClassRegistry [
  ClassRegistry class >> separator [ ^'::' ]
  "--- modules liés (Domain link: d'un domaine module) ; un nom d'unité par module"
  "modules liés, par domaine : une propriété du vat courant (l'hôte ou le vat léger)"
  "pendant le chargement du noyau, avant 88-vat.st (compilations du noyau), aucun module"
  ClassRegistry class >> modules [
    Vat isNil ifTrue: [^#()].
    ^(Vat current propertyAt: #linkedModules) ifNil: [#()]
  ]
  ClassRegistry class >> registerModule: anInstance [
    Vat current propertyAt: #linkedModules put: self modules , {anInstance}
  ]
  ClassRegistry class >> unregisterModule: anInstance [
    Vat current propertyAt: #linkedModules put: (self modules reject: [:m | m == anInstance])
  ]
  ClassRegistry class >> moduleNamed: aString [ ^self modules detect: [:m | m unit name = aString] ifNone: [nil] ]
  ClassRegistry class >> moduleOf: aClass [ ^self modules detect: [:m | m includesClass: aClass] ifNone: [nil] ]
  "classes privées des modules liés (pas des globales : le Browser les montre sous unité::Classe)"
  ClassRegistry class >> privateModuleClasses [
    | r |
    r := OrderedCollection new.
    self modules do: [:m | m classes do: [:c | (self canonicalClassNamed: c name) == c ifFalse: [r add: c]]].
    ^r asArray
  ]
  "le module dont aSymbol est un sélecteur privé, nil sinon (symbole global ou d'un vat)"
  ClassRegistry class >> moduleOfSymbol: aSymbol [
    ^self modules detect: [:m | m moduleSymbols notNil and: [m moduleSymbols privates anySatisfy: [:s | s == aSymbol]]]
      ifNone: [nil]
  ]
  "nom à écrire pour aClass : canonique si c'est la globale de son nom, qualifié par son module si
   elle est privée à un module lié, sinon son nom (comme avant)"
  ClassRegistry class >> persistentNameOf: aClass [
    | m |
    "les modules d'abord : sans module (le cas courant), pas de recherche dans les globales"
    m := self moduleOf: aClass.
    m isNil ifTrue: [^aClass name asString].
    (self canonicalClassNamed: aClass name) == aClass ifTrue: [^aClass name asString].
    ^m unit name , self separator , aClass name
  ]
  "la classe de ce nom (canonique ou qualifié), nil si aucune"
  ClassRegistry class >> classNamed: aString [
    | s i c |
    s := aString asString.
    i := s indexOfSubstring: self separator.
    i = 0 ifTrue: [^self canonicalClassNamed: s].
    c := self canonicalClassNamed: (s copyFrom: i + self separator size to: s size).
    (c notNil and: [(self unitOf: c) = (s copyFrom: 1 to: i - 1)]) ifTrue: [^c].
    "classe d'un module lié"
    c := self moduleNamed: (s copyFrom: 1 to: i - 1).
    c isNil ifFalse: [^c classNamed: (s copyFrom: i + self separator size to: s size)].
    ^nil
  ]
  ClassRegistry class >> canonicalClassNamed: aString [
    | c |
    c := Smalltalk at: aString asSymbol ifAbsent: [nil].
    ^(c notNil and: [c isClass]) ifTrue: [c] ifFalse: [nil]
  ]
  "unité (nom du fichier chargé, '85-files.st') qui a défini la classe, nil si inconnue (classe créée par
   le runtime ou par programme)"
  ClassRegistry class >> unitOf: aClass [ ^SystemOrganizer live unitOf: aClass name ]
  ClassRegistry class >> qualifiedNameOf: aClass [
    | u |
    u := self unitOf: aClass.
    ^u isNil ifTrue: [aClass name asString] ifFalse: [u , self separator , aClass name]
  ]
]

"noms hors du domaine : le nom persistant d'une classe (ClassRegistry persistentNameOf:), le module
 dont un symbole est un sélecteur privé (nil : symbole global ou d'un vat)"
Behavior extend [
  "le module lié dont c'est une classe (ou la métaclasse d'une classe), nil sinon"
  linkedModule [ ^ClassRegistry moduleOf: self instanceClass ]
  "provenance d'une méthode venue d'un module lié (Browser) ; privée : notée (un homonyme global
   peut exister) ; nil sinon"
  moduleProvenanceOf: aSymbol [
    | p m |
    ClassRegistry modules do: [:x | p isNil ifTrue: [p := x provenanceOf: aSymbol in: self]].
    m := aSymbol privateModule.
    m isNil ifTrue: [^p].
    ^(p ifNil: ['']) , (p isNil ifTrue: [''] ifFalse: [', ']) , 'privé de ' , m unit name
  ]
]
Symbol extend [
  privateModule [ ^(Symbol globalNamed: self) == self ifTrue: [nil] ifFalse: [ClassRegistry moduleOfSymbol: self] ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior BindingInventory Capability Character CompileError CompiledMethod
  Compiler Dictionary Error IdentityDictionary IdentitySet LinkError Metaclass ModelEnvironment Object
  OrderedCollection Set Smalltalk StCompiler String StructureMirror Symbol SystemOrganizer TyProtocol
  UndefinedObject Vat World WriteStream"
