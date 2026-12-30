"Objet du noyau compilé (épique #299, étape 7 : st/boot/kernel.stobj). Chaque fichier du noyau est
 analysé et chacun de ses éléments recompilé par le compilateur Smalltalk (84-st*), sans rien
 installer ni exécuter, dans l'ordre du chargement ; le texte obtenu est lu au démarrage par le
 chargeur du runtime (SysRtKernel), à la place de la compilation des sources.

 Format (une ligne par élément) :
   stobj 1
   file NOM TAILLE HACHAGE               (taille et hachage du source, String>>hash : un fichier
                                         changé se voit, l'objet n'est pas pris)
   doit / eval                           suivi d'une méthode
   class define|extend|classExtend NOM SUPER|- LIGNE CATÉGORIE|-
   ivars NOM…                            (variables d'instance ajoutées)
   method i|c                            suivi d'une méthode (côté instance ou classe)
   cvar NOM                              suivi de la méthode de sa valeur initiale
   endclass
   composite TEXTE-HEX                   (Composite defineFromSource:)
 Méthode :
   cm NARGS NTEMPS PILE PRIMITIVE SÉLECTEUR|. CLASSE 0|1 NLITTÉRAUX   (. : bloc ; 1 : la métaclasse)
   src - | src at DÉBUT FIN | src x HEX    (intervalle du source du fichier, ramené à la marge)
   lines N… / temps NOM|-… / code HEX
   un littéral par ligne, puis end
 Littéraux : int N, large HEX (signe compris), float BITS-HEX, char N, str HEX, sym NOM | symx HEX,
   bytes HEX, nil, true, false, array N (puis N littéraux), global NOM, cvar CLASSE NOM,
   block (puis une méthode)."

Object subclass: KernelObject [
  | out source fresh |
  KernelObject class >> version [ <constant> ^1 ]
  "texte de l'objet pour tout le noyau, réparti dans defaultJobs VM enfants (96 s d'un seul tenant :
   chaque fichier est recompilé par le compilateur Smalltalk)"
  KernelObject class >> text [ ^self textOfFiles: World kernelFileNames jobs: self defaultJobs ]
  KernelObject class >> defaultJobs [ ^4 ]
  KernelObject class >> textOfFiles: names [ ^self textOfFiles: names jobs: 1 ]
  "les fichiers sont indépendants (chacun compilé contre le noyau chargé, rien n'est installé) : n
   parts de taille voisine, chacune faite dans une copie du système (VmWorld new, comme TypeCheckRun),
   puis les sections remises dans l'ordre du chargement : même texte qu'en un seul tenant"
  KernelObject class >> textOfFiles: names jobs: n [
    | s sections head size at |
    sections := Dictionary new.
    n <= 1
      ifTrue: [names do: [:f | sections at: f put: (self textOfFile: f)]]
      ifFalse: [
        (self evaluateParts: (self names: names parts: n)) do: [:part |
          1 to: part size by: 2 do: [:i | sections at: (part at: i) put: (part at: i + 1)]]].
    "the text is built at its exact size: a growing stream would hold its buffer, a doubled buffer and
     the copy made by contents at once, three times the object (more than the harness heap allows)"
    head := 'stobj ' , self version printString , (String with: Character nl).
    size := head size.
    names do: [:f | size := size + (sections at: f) size].
    s := String new: size.
    s primReplaceFrom: 1 to: head size with: head startingAt: 1.
    at := head size.
    names do: [:f | | t |
      t := sections at: f.
      s primReplaceFrom: at + 1 to: at + t size with: t startingAt: 1.
      at := at + t size].
    ^s
  ]
  "sections des fichiers nommés (nom, texte, nom, texte…, que Wire copie), pour une part faite dans une
   VM enfant"
  KernelObject class >> sectionsOf: names [
    | r |
    r := OrderedCollection new.
    names do: [:f | r add: f; add: (self textOfFile: f)].
    ^r asArray
  ]
  "noms en n parts de taille de source voisine (le plus gros d'abord dans la part la moins chargée) ;
   parts vides omises"
  KernelObject class >> names: names parts: n [ ^self names: names parts: n weights: [:f | ((World kernelSource: f) ifNil: ['']) size] ]
  "la même chose, poids de chaque nom donné par aBlock (SysRuntime class>>objectTextJobs: : taille du
   source de chaque module)"
  KernelObject class >> names: names parts: n weights: aBlock [
    | loads parts sized |
    loads := Array new: n withAll: 0.
    parts := (1 to: n) collect: [:i | OrderedCollection new].
    sized := (names asArray collect: [:f | (aBlock value: f) -> f])
      sort: [:a :b | a key > b key or: [a key = b key and: [a value <= b value]]]; yourself.
    sized do: [:a | | best |
      best := 1.
      2 to: n do: [:j | (loads at: j) < (loads at: best) ifTrue: [best := j]].
      loads at: best put: (loads at: best) + a key + 1.
      (parts at: best) add: a value].
    ^(parts reject: [:p | p isEmpty]) collect: [:p | p asArray]
  ]
  KernelObject class >> literalOf: names [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: '#('.
    names do: [:n | s print: n; space].
    s nextPut: $).
    ^s contents
  ]
  "chaque part dans sa copie du système ; valeurs dans l'ordre des parts"
  KernelObject class >> evaluateParts: parts [ ^self evaluate: 'KernelObject sectionsOf: ' parts: parts ]
  "la même chose pour une autre expression : aPrefix suivi du littéral des noms de la part
   (SysRuntime class>>objectTextJobs:)"
  KernelObject class >> evaluate: aPrefix parts: parts [
    | worlds results sem |
    "toutes les copies d'abord, depuis ce processus : une copie reprend là où elle est faite"
    worlds := parts collect: [:p | VmWorld new].
    results := Array new: parts size.
    sem := Semaphore new.
    [(1 to: parts size) do: [:i |
       [results at: i put: ([(worlds at: i) evaluate: aPrefix , (self literalOf: (parts at: i))] on: Error do: [:e | e]).
        sem signal] fork].
     parts size timesRepeat: [sem wait]]
      ensure: [worlds do: [:w | w kill]].
    results do: [:r | (r isKindOf: Exception) ifTrue: [^self error: 'kernel object: ' , (r messageText ifNil: [r class name])]].
    ^results
  ]
  "do-it compilé ici pour un conteneur démarré à vide (VmWorld, demande o : son noyau n'a pas
   forcément de compilateur, étape 7b) : la méthode au format de l'objet ; ses noms libres sont des
   globales de l'enfant (liaisons fraîches de KernelObjectCompiler : rien n'est créé ni refusé ici) ;
   StCompileError si le texte ne compile pas"
  KernelObject class >> doItObjectOf: aString [
    | node c m |
    node := [StParser parseDoIt: aString] on: StParseError do: [:e | ^StCompileError line: e line message: e messageText].
    c := KernelObjectCompiler new.
    m := c compileDoItTemporaries: node temporaries statements: node statements in: UndefinedObject.
    m isNil ifTrue: [^StCompileError line: c errorLine message: c errorMessage].
    m instVarAt: 9 put: aString.
    ^self new methodText: m fresh: c freshBindings
  ]
  methodText: m fresh: aCollection [
    fresh := aCollection.
    out := WriteStream on: (String new: 4096).
    self method: m source: nil.
    ^out contents
  ]
  "section d'un fichier (sans l'en-tête)"
  KernelObject class >> textOfFile: aName [ ^self new fileText: aName source: (World kernelSource: aName) ]

  fileText: aName source: aString [
    | tree |
    out := WriteStream on: (String new: 65536).
    source := aString.
    out nextPutAll: 'file '; nextPutAll: aName; space; print: aString size; space; print: aString hash; nl.
    tree := StParser parseProgram: aString.
    tree items do: [:it | self item: it].
    ^out contents
  ]
  item: it [
    ((it isKindOf: StClassNode) and: [it isDefinition and: [it superclassName == #Composite]]) ifTrue: [
      out nextPutAll: 'composite '; nextPutAll: (self hex: (it sourceIn: source)); nl.
      ^self].
    (it isKindOf: StDoItNode) ifTrue: [
      out nextPutAll: 'doit'; nl.
      ^self doItTemporaries: #() statements: {it expression} source: (it expression sourceIn: source) near: it expression].
    (it isKindOf: StEvalNode) ifTrue: [| t i |
      self grammarsOf: it.
      t := it sourceIn: source.
      i := t isNil ifTrue: [0] ifFalse: [t indexOf: $[].
      out nextPutAll: 'eval'; nl.
      ^(i = 0 or: [t last ~= $]])
        ifTrue: [self doItTemporaries: it temporaries statements: it statements source: nil near: nil]
        ifFalse: [self doItTemporaries: it temporaries statements: it statements source: (t copyFrom: i + 1 to: t size - 1) near: nil]].
    (it isKindOf: StClassNode) ifTrue: [^self classItem: it].
    self error: 'élément inconnu : ' , it class name
  ]
  "méthodes générées des grammaires que le do-it compile (instruction « Grammaire compileGrammar ») :
   écrites avant lui comme une extension de la classe, avec leur source ; au démarrage,
   GrammarCompiler>>compile trouve chacune en place avec la même source et ne la recompile pas (#406 :
   les grammaires du noyau compilées à chaque démarrage sans image faisaient plus de la moitié de ses
   instructions)"
  grammarsOf: anEvalNode [
    anEvalNode statements do: [:st | | binding g |
      ((st isKindOf: StMessageNode) and: [st selector == #compileGrammar and: [st receiver isKindOf: StVariableNode]]) ifTrue: [
        binding := StCompiler primGlobalAt: st receiver name asSymbol create: false.
        g := binding isNil ifTrue: [nil] ifFalse: [binding value].
        ((g isKindOf: Class) and: [(g inheritsFrom: Grammar) and: [g definesGrammar]]) ifTrue: [
          out nextPutAll: 'class extend '; nextPutAll: g name; nextPutAll: ' - 0 -'; nl.
          (GrammarCompiler new setTarget: g def: g grammarTree; sources) do: [:p | | side cm |
            side := (p at: 1) == #class.
            cm := StCompiler compile: (p at: 2) in: (side ifTrue: [g class] ifFalse: [g]) install: false.
            cm isCompileError ifTrue: [^self error: g name , ' : ' , cm messageText].
            cm instVarAt: 9 put: (p at: 2).
            out nextPutAll: 'method '; nextPutAll: (side ifTrue: ['c'] ifFalse: ['i']); nl.
            self method: cm source: nil].
          out nextPutAll: 'endclass'; nl]]]
  ]
  classItem: n [
    | cls binding |
    out nextPutAll: 'class '; nextPutAll: n kind; space; nextPutAll: n name; space;
      nextPutAll: (n kind == #define ifTrue: [n superclassName] ifFalse: ['-']); space; print: n line; space;
      nextPutAll: ((n kind == #define and: [n categoryPragma notNil]) ifTrue: [self hex: n categoryPragma] ifFalse: ['-']); nl.
    binding := StCompiler primGlobalAt: n name create: false.
    binding isNil ifTrue: [^self error: 'kernel object: unknown class ' , n name].
    cls := binding value.
    n items do: [:it |
      (it isKindOf: StInstanceVariablesNode) ifTrue: [
        out nextPutAll: 'ivars'.
        it names do: [:v | out space; nextPutAll: v].
        out nl]].
    n items do: [:it |
      it isMethod ifTrue: [| side target c cm |
        side := n kind == #classExtend or: [it classSide].
        target := side ifTrue: [cls class] ifFalse: [cls].
        c := StCompiler new.
        (self scopeFor: target) ifNotNil: [:sc | c scope: sc].
        cm := c compileMethod: it in: target install: false.
        cm isNil ifTrue: [^self error: n name , ' : ' , c errorMessage].
        out nextPutAll: 'method '; nextPutAll: (side ifTrue: ['c'] ifFalse: ['i']); nl.
        self method: cm source: (self rangeOf: cm source near: it)].
      (it isKindOf: StClassVariableNode) ifTrue: [
        out nextPutAll: 'cvar '; nextPutAll: it name; nl.
        self doItTemporaries: #() statements: {it value} source: nil near: nil]].
    out nextPutAll: 'endclass'; nl
  ]
  "variables d'instance (toutes, héritées comprises) que l'objet donnera à aClass : celles de la
   classe vivante, sauf pour une classe de sa chaîne rechargée au démarrage depuis une source qui en
   déclare d'autres (StLoader reloadedShapeOf: ; une variable retirée reste dans la classe vivante)"
  ivarsOf: aClass [
    | own |
    aClass isNil ifTrue: [^#()].
    own := StLoader reloadedShapeOf: aClass name.
    own isNil ifTrue: [own := aClass instVarNames].
    ^(self ivarsOf: aClass superclass) , (own collect: [:v | v asSymbol]) asArray
  ]
  "portée du compilateur (StCompiler>>scope:) quand la forme que l'objet donnera à aClass n'est pas
   celle de la classe vivante : les indices des variables sont ceux du démarrage suivant ; nil sinon
   (côté classe, classe par composition : portée déjà réglée par le compilateur)"
  scopeFor: aClass [
    | want have |
    aClass class == Metaclass ifTrue: [^nil].
    (StCompiler new isComponentClass: aClass) ifTrue: [^nil].
    want := self ivarsOf: aClass.
    have := aClass allInstVarNames.
    (want size = have size and: [(1 to: want size) allSatisfy: [:i | (want at: i) asString = (have at: i) asString]]) ifTrue: [^nil].
    ^{want. nil. nil. false}
  ]
  "intervalle [début, fin) du texte d'une méthode dans le source du fichier, ramené à la marge
   comme le fait StParser>>sliceFrom:to: ; nil si le texte n'en vient pas"
  rangeOf: aString near: aNode [
    | i |
    aString isNil ifTrue: [^nil].
    (aNode notNil and: [aNode start notNil and: [aNode stop notNil and: [self slice: aNode start to: aNode stop equals: aString]]])
      ifTrue: [^aNode start -> aNode stop].
    i := source indexOfSubstring: aString.
    i = 0 ifTrue: [^nil].
    ^(self slice: i - 1 to: i - 1 + aString size equals: aString) ifTrue: [i - 1 -> (i - 1 + aString size)] ifFalse: [nil]
  ]
  "vrai si source[from, to) = aString, les lignes suivantes perdant jusqu'à col blancs de tête (col :
   blancs de tête de la ligne de from) : même règle que StParser>>sliceFrom:to: et que le chargeur
   (SysRtKernel) ; octet par octet, sans construire la tranche"
  slice: from to: to equals: aString [
    | col k i j n c size |
    k := from.
    [k > 0 and: [(source basicAt: k) ~= 10]] whileTrue: [k := k - 1].
    col := 0.
    [k + col < from and: [(source basicAt: k + col + 1) = 32 or: [(source basicAt: k + col + 1) = 9]]] whileTrue: [col := col + 1].
    size := aString basicSize.
    i := from.
    j := 0.
    [i < to] whileTrue: [
      c := source basicAt: i + 1.
      j := j + 1.
      (j > size or: [(aString basicAt: j) ~= c]) ifTrue: [^false].
      i := i + 1.
      (c = 10 and: [col > 0]) ifTrue: [
        n := 0.
        [n < col and: [i < to and: [(source basicAt: i + 1) = 32 or: [(source basicAt: i + 1) = 9]]]]
          whileTrue: [i := i + 1. n := n + 1]]].
    ^j = size
  ]
  doItTemporaries: temps statements: stmts source: aString near: aNode [
    | c m |
    c := StCompiler new.
    m := c compileDoItTemporaries: temps statements: stmts in: UndefinedObject.
    m isNil ifTrue: [^self error: c errorMessage].
    aString isNil ifFalse: [m instVarAt: 9 put: aString].
    self method: m source: (self rangeOf: aString near: aNode)
  ]
  method: m source: range [
    | cls src |
    cls := m instVarAt: 7.
    out nextPutAll: 'cm '; print: (m instVarAt: 1); space; print: (m instVarAt: 2); space; print: (m instVarAt: 3);
      space; print: (m instVarAt: 8); space;
      nextPutAll: ((m instVarAt: 6) isNil ifTrue: ['.'] ifFalse: [self symbolText: (m instVarAt: 6)]); space.
    cls class == Metaclass
      ifTrue: [out nextPutAll: cls instanceClass name; nextPutAll: ' 1']
      ifFalse: [out nextPutAll: cls name; nextPutAll: ' 0'].
    out space; print: (m instVarAt: 4) size; nl.
    src := m instVarAt: 9.
    out nextPutAll: 'src '.
    src isNil
      ifTrue: [out nextPutAll: '-']
      ifFalse: [
        "a method of a component keeps its own text: a composite recompiles it while the object is
         loaded, also when its file has changed (no file text then)"
        (range notNil and: [(cls class ~~ Metaclass and: [cls inheritsFrom: Component]) not])
          ifTrue: [out nextPutAll: 'at '; print: range key; space; print: range value]
          ifFalse: [out nextPutAll: 'x '; nextPutAll: (self hex: src)]].
    out nl.
    out nextPutAll: 'lines'.
    (m instVarAt: 10) do: [:x | out space; print: x].
    out nl; nextPutAll: 'temps'.
    (m instVarAt: 11) do: [:x | out space; nextPutAll: (x isNil ifTrue: ['-'] ifFalse: [x])].
    out nl; nextPutAll: 'code '; nextPutAll: (self hex: (m instVarAt: 5)); nl.
    (m instVarAt: 4) do: [:x | self literal: x in: cls].
    out nextPutAll: 'end'; nl
  ]
  literal: x in: aClass [
    x isNil ifTrue: [^out nextPutAll: 'nil'; nl].
    x == true ifTrue: [^out nextPutAll: 'true'; nl].
    x == false ifTrue: [^out nextPutAll: 'false'; nl].
    x class == SmallInteger ifTrue: [^out nextPutAll: 'int '; print: x; nl].
    x isInteger ifTrue: [^out nextPutAll: 'large '; nextPutAll: (x printString: 16); nl].
    x isFloat ifTrue: [^out nextPutAll: 'float '; nextPutAll: ((ImageWords bitsOf: x) printString: 16); nl].
    x class == Character ifTrue: [^out nextPutAll: 'char '; print: x value; nl].
    x class == Symbol ifTrue: [^out nextPutAll: ((self plainSymbol: x) ifTrue: ['sym '] ifFalse: ['symx ']); nextPutAll: (self symbolText: x); nl].
    x class == String ifTrue: [^out nextPutAll: 'str '; nextPutAll: (self hex: x); nl].
    x class == ByteArray ifTrue: [^out nextPutAll: 'bytes '; nextPutAll: (self hex: x); nl].
    x class == Array ifTrue: [
      out nextPutAll: 'array '; print: x size; nl.
      ^x do: [:y | self literal: y in: aClass]].
    x class == CompiledMethod ifTrue: [
      out nextPutAll: 'block'; nl.
      ^self method: x source: (self rangeOf: (x instVarAt: 9) near: nil)].
    x class == Association ifTrue: [^self binding: x in: aClass].
    self error: 'littéral inattendu : ' , x class name
  ]
  "une liaison : globale (par son nom) ou variable de classe (classe qui la définit)"
  binding: a in: aClass [
    | g c |
    (fresh notNil and: [fresh anySatisfy: [:e | e == a]]) ifTrue: [^out nextPutAll: 'global '; nextPutAll: a key; nl].
    g := StCompiler primGlobalAt: a key create: false.
    g == a ifTrue: [^out nextPutAll: 'global '; nextPutAll: a key; nl].
    c := aClass class == Metaclass ifTrue: [aClass instanceClass] ifFalse: [aClass].
    [c notNil] whileTrue: [| d |
      d := c instVarAt: 8.
      (d notNil and: [d anySatisfy: [:e | e == a]]) ifTrue: [^out nextPutAll: 'cvar '; nextPutAll: c name; space; nextPutAll: a key; nl].
      c := c superclass].
    self error: 'liaison inconnue : ' , a key printString , ' dans ' , aClass name
  ]
  plainSymbol: x [
    | n i v |
    n := x basicSize.
    n = 0 ifTrue: [^false].
    i := 1.
    [i <= n] whileTrue: [v := x basicAt: i. (v > 32 and: [v < 127]) ifFalse: [^false]. i := i + 1].
    ^true
  ]
  symbolText: x [ ^(self plainSymbol: x) ifTrue: [x asString] ifFalse: [self hex: x] ]
  hex: aString [
    | n r d |
    n := aString size.
    r := String new: n * 2.
    d := #[48 49 50 51 52 53 54 55 56 57 97 98 99 100 101 102].
    1 to: n do: [:i | | b |
      b := aString basicAt: i.
      r basicAt: 2 * i - 1 put: (d at: b // 16 + 1).
      r basicAt: 2 * i put: (d at: b \\ 16 + 1)].
    ^r
  ]
]

"compilateur d'un do-it pour un autre système (KernelObject class>>doItObjectOf:) : chaque nom libre
 reçoit une liaison fraîche, la même pour un même nom, écrite « global NOM » et résolue par l'enfant"
StCompiler subclass: KernelObjectCompiler [
  | fresh |
  globalAssociation: aSymbol [
    | a |
    a := self classVarAt: aSymbol.
    a isNil ifFalse: [^a].
    fresh isNil ifTrue: [fresh := OrderedCollection new].
    a := fresh detect: [:e | e key == aSymbol] ifNone: [nil].
    a isNil ifTrue: [a := Association key: aSymbol value: nil. fresh add: a].
    ^a
  ]
  freshBindings [ ^fresh isNil ifTrue: [#()] ifFalse: [fresh] ]
]

"requires: Array Association ByteArray Character Class CompiledMethod Component Dictionary Error Exception Grammar GrammarCompiler
  ImageWords Metaclass Object OrderedCollection Semaphore SmallInteger StClassNode StClassVariableNode StCompileError
  StCompiler StDoItNode StEvalNode StInstanceVariablesNode StLoader StMessageNode StParseError StParser StVariableNode
  String Symbol UndefinedObject VmWorld World WriteStream"
