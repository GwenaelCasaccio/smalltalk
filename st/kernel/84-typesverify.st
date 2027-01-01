"Typage structurel graduel, étape 5 : le vérificateur. TypeChecker parcourt l'arbre d'une méthode
 (StParser) et signale des problèmes (TypeProblem : ligne, message) sans rien changer au code :
 - types des arguments, du résultat et des temporaires écrits dans les pragmas de la méthode
   (<args: #('T' …) returns: 'R'>, <return: 'R' args: #(…)>, <arg: #x type: 'T'>, <returns: 'R'>,
   <var: #t type: 'T'>), sinon ceux que l'environnement déclare pour cette méthode, sinon any ;
   pragmas des blocs (<arg: #x type: 'T'>, <var: …>, <returns: …>) ;
 - variables d'instance typées par l'environnement (<ivar: #a type: 'T'> du corps de la classe,
   ou de la méthode de classe classTypes, voir TypeEnvironment loadAnnotationsOf:) ;
 - temporaire sans type écrit (code non annoté) : suivi de ses affectations (la dernière vaut
   jusqu'à la suivante, union après une branche ; élargi : SmallInteger → Integer, True/False →
   Boolean ; any avant la première) ; temporaire typé (<var:>) : chaque affectation vérifiée ;
 - envois : message compris par chaque membre du type du receveur (une union qui contient nil :
   « message envoyé à une valeur peut-être nil »), arguments assignables, résultat déclaré ;
   blocs : value… vérifiés contre leur type, un bloc littéral passé là où un type de bloc est
   attendu prend ses types d'arguments ;
 - formes inlinées : ifTrue:… (receveur Boolean, résultat = union des branches, | nil pour une
   seule branche), and:/or:, whileTrue:…, to:do: (variable Integer), ifNil:/ifNotNil: (argument
   sans nil) ;
 - rétrécissement : isNil, notNil, == nil, ~~ nil, isKindOf: Classe, isString…, and:, or:, not,
   dans les branches, et après une branche qui sort toujours (^… ou never) pour la suite ;
 - retours (^) vérifiés contre le type du résultat ; fin de méthode sans ^ : self.
 any n'est jamais vérifié : du code sans annotation ne donne que les erreurs sûres (message non
 compris par un littéral, un self connu…)."

Object subclass: TypeProblem [
  | line message method methodClass selector |
  "classe (ou métaclasse) et sélecteur de la méthode vérifiée (checkClass:)"
  methodClass [ ^methodClass ]
  selector [ ^selector ]
  methodClass: aBehavior selector: aSymbol [ methodClass := aBehavior. selector := aSymbol ]
  shellString [ ^self printString ]
  displayString [ ^self printString ]
  TypeProblem class >> line: n message: aString [ ^self new setLine: n message: aString ]
  setLine: n message: aString [ line := n. message := aString ]
  line [ ^line ]
  message [ ^message ]
  method [ ^method ]
  method: aString [ method := aString ]
  printOn: aStream [
    method isNil ifFalse: [aStream nextPutAll: method; nextPutAll: ' '].
    aStream nextPutAll: 'ligne '; print: (line ifNil: [0]); nextPutAll: ' : '; nextPutAll: message
  ]
  "genre du problème, d'après son message : #notUnderstood (message non compris), #maybeNil
   (envoi à une valeur peut-être nil), #argument (argument d'un envoi ou d'un bloc), #assignment,
   #result (résultat d'une méthode ou d'un bloc), #condition (condition, to:do:), #annotation
   (type écrit invalide ou inconnu, pragma mal placé), #syntax, #strict, #init (le nil, épique
   #280 : variable déclarée que les constructeurs n'affectent pas)"
  kind [
    | m |
    m := message ifNil: [''].
    (m startsWith: 'syntaxe') ifTrue: [^#syntax].
    (m includesSubstring: 'peut-être nil') ifTrue: [^#maybeNil].
    (m includesSubstring: ' ne comprend pas #') ifTrue: [^#notUnderstood].
    ((m startsWith: 'argument ') or: [(m startsWith: 'bloc à ') or: [(m includesSubstring: ' appelé avec ')]]) ifTrue: [^#argument].
    ((m startsWith: 'résultat ') or: [(m startsWith: 'bloc : résultat') or: [m startsWith: 'la méthode rend self']]) ifTrue: [^#result].
    ((m startsWith: 'condition ') or: [m startsWith: 'to:do:']) ifTrue: [^#condition].
    (m startsWith: 'strict : ') ifTrue: [^#strict].
    (m startsWith: 'initialisation : ') ifTrue: [^#init].
    ((m startsWith: 'type ') or: [(m startsWith: 'pas de temporaire') or: [m startsWith: 'pas d''argument']]) ifTrue: [^#annotation].
    (m includesSubstring: ' := ') ifTrue: [^#assignment].
    ^#other
  ]
]

"variable visible : nom, type déclaré (nil : à inférer), genre (#arg #temp #ivar)"
Object subclass: TyBinding [
  | name declared kind fixed fixedLine |
  TyBinding class >> name: aString type: aType kind: aSymbol [ ^self new setName: aString type: aType kind: aSymbol ]
  setName: aString type: aType kind: aSymbol [ name := aString. declared := aType. kind := aSymbol ]
  name [ ^name ]
  declared [ ^declared ]
  declared: aType [ declared := aType ]
  kind [ ^kind ]
  type [ ^declared ifNil: [TyType any] ]
  "temporaire sans type écrit : type fixé par sa première affectation non nil, et sa ligne"
  fixed [ ^fixed ]
  fixed: aType line: n [ fixed := aType. fixedLine := n ]
  fixedLine [ ^fixedLine ]
]

"Inférence du résultat d'une méthode compilée par ses bytecodes (sans relire sa source) : une passe
 sur une pile de types (self, littéraux, nil/true/false, classes globales, temporaires = union de ce
 qu'on y range, envois typés par l'environnement : signature déclarée ou résultat lui-même inféré),
 piles réunies aux sauts, types des retours relevés ; any dès qu'on ne sait pas. Opcodes de
 st/20-bytecode.lisp (StBytecodes)."
Object subclass: TyBytecodeInferrer [
  | env ctx selfType code lits stack temps states returns ivarWrites homeReturns ivarClass ivarDecls |
  TyBytecodeInferrer class >> resultOf: aMethod in: aClass env: anEnv [ ^self new setEnv: anEnv class: aClass; infer: aMethod ]
  "écritures des variables d'instance par la méthode et ses blocs : rang (à partir de 0) → union des
   types écrits, ajoutés à aDictionary"
  TyBytecodeInferrer class >> ivarWritesOf: aMethod in: aClass env: anEnv into: aDictionary [
    ^self new setEnv: anEnv class: aClass; ivarWrites: aDictionary; infer: aMethod
  ]
  ivarWrites: aDictionary [ ivarWrites := aDictionary ]
  "valeurs des retours non locaux (RETURN_HOME) des blocs de la méthode, partagées avec l'analyse
   des blocs"
  homeReturns: aCollection [ homeReturns := aCollection ]
  "vrai si le bloc (ou un bloc qu'il crée) peut contenir un retour non local (opcode 27 parmi ses
   octets : un opérande égal compte aussi)"
  TyBytecodeInferrer class >> mayReturnHome: aBlock [
    ((aBlock instVarAt: 5) includes: 27) ifTrue: [^true].
    ^aBlock literals anySatisfy: [:l | (l isKindOf: CompiledMethod) and: [self mayReturnHome: l]]
  ]
  setEnv: anEnv class: aClass [
    env := anEnv.
    selfType := TyRef name: aClass instanceClass name asString args: #().
    aClass isMeta ifTrue: [selfType := TyMeta of: selfType].
    ctx := TyContext selfType: selfType params: #().
    ivarClass := aClass isMeta ifTrue: [nil] ifFalse: [aClass]
  ]
  ivarClass [ ^ivarClass ]
  "type écrit (classTypes) de la variable d'instance de rang x (à partir de 0), nil sinon ; un type
   qui nomme un paramètre de la classe vaut any ici (non lié)"
  declaredIvar: x [
    | names t |
    ivarClass isNil ifTrue: [^nil].
    ivarDecls isNil ifTrue: [ivarDecls := Dictionary new].
    ^ivarDecls at: x ifAbsentPut: [
      names := ivarClass allInstVarNames.
      t := x < names size ifTrue: [env declaredIvarType: (names at: x + 1) asString in: ivarClass] ifFalse: [nil].
      (t notNil and: [(env unknownNamesIn: t in: ctx) notEmpty]) ifTrue: [t := nil].
      t]
  ]
  push: t [ stack addLast: t ]
  pop [ ^stack isEmpty ifTrue: [TyType any] ifFalse: [stack removeLast] ]
  top [ ^stack isEmpty ifTrue: [TyType any] ifFalse: [stack last] ]
  litType: v [
    v isNil ifTrue: [^TyType nilType].
    (v == true or: [v == false]) ifTrue: [^TyType named: 'Boolean'].
    v isInteger ifTrue: [^TyType named: 'Integer'].
    v isSymbol ifTrue: [^TyType named: 'Symbol'].
    v isString ifTrue: [^TyType named: 'String'].
    v isCharacter ifTrue: [^TyType named: 'Character'].
    v class == Array ifTrue: [^TyType named: 'Array'].
    ^TyType any
  ]
  globalType: assoc [
    | v |
    v := assoc value.
    (v isKindOf: Behavior) ifFalse: [^TyType any].
    v isMeta ifTrue: [^TyType any].
    (env classInfo: v name asString) isNil ifTrue: [^TyType any].
    ^TyMeta of: (TyRef name: v name asString args: #())
  ]
  send: sel argc: n [
    | args r s |
    args := (1 to: n) collect: [:i | self pop].
    r := self pop.
    s := env sigFor: sel on: r in: ctx.
    s isNil ifTrue: [^TyType any].
    "générique : paramètres liés par les types des arguments (empilés dans l'ordre)"
    s isGeneric ifTrue: [| b |
      b := Dictionary new.
      args := args reverse.
      1 to: (n min: s args size) do: [:i | env infer: (args at: i) against: (s args at: i) params: s paramNames into: b].
      s := env instantiate: s with: b].
    ^s result
  ]
  "pile à l'entrée du pc (réunion des sauts qui y mènent)"
  merge: aStack at: target [
    | old |
    old := states at: target ifAbsent: [nil].
    old isNil ifTrue: [^states at: target put: aStack copy].
    old size = aStack size ifFalse: [^states at: target put: ((1 to: aStack size) collect: [:i | TyType any]) asOrderedCollection].
    1 to: old size do: [:i | old at: i put: (TyType union: {old at: i. aStack at: i})]
  ]
  "longueur d'un bytecode (opcode et opérandes : aucun, un octet, deux octets)"
  lengthOf: op [
    "table littérale (un accès au lieu d'une suite de comparaisons) ; au-delà : 3 octets"
    op < 36 ifTrue: [^#(1 1 1 1 2 2 2 2 3 2 2 2 3 1 1 3 3 1 1 1 3 3 3 2 1 1 3 1 3 3 3 3 3 3 3 3) at: op + 1].
    ^3
  ]
  "DUP PUSH_NIL SEND_ARITH == then a jump (op at the pc after p1, p2, p3, the previous instructions):
   an inlined ifNil:/ifNotNil: (#659, StCompiler>>genIfNil:); the duplicate left on the stack is not
   nil on one edge and nil on the other"
  isNilDupJump: op after: p1 and: p2 and: p3 [
    ^(op = 21 or: [op = 22]) and: [p3 notNil and: [(code at: p3) = 14 and: [(code at: p2) = 1
      and: [(code at: p1) = 26 and: [(lits at: (code at: p1 + 1) + 1) == #==]]]]]
  ]
  infer: m [
    | pc op x y n live t home p1 p2 p3 nilDup |
    "méthode (pas un bloc analysé pour elle) : ses retours comprennent ceux des blocs"
    home := homeReturns isNil.
    home ifTrue: [homeReturns := OrderedCollection new].
    code := m instVarAt: 5. lits := m literals.
    stack := OrderedCollection new. states := Dictionary new. returns := OrderedCollection new.
    temps := Dictionary new.
    1 to: m numArgs do: [:i | temps at: i - 1 put: TyType any].
    pc := 1. live := true. n := code size.
    [pc <= n] whileTrue: [
      (states includesKey: pc - 1) ifTrue: [
        live ifTrue: [self merge: stack at: pc - 1].
        stack := (states at: pc - 1) copy. live := true].
      op := code at: pc.
      x := pc < n ifTrue: [code at: pc + 1] ifFalse: [0].
      y := pc + 1 < n ifTrue: [code at: pc + 2] ifFalse: [0].
      nilDup := self isNilDupJump: op after: p1 and: p2 and: p3.
      live ifTrue: [
        op = 0 ifTrue: [self push: TyType selfType].
        op = 1 ifTrue: [self push: TyType nilType].
        (op = 2 or: [op = 3]) ifTrue: [self push: (TyType named: 'Boolean')].
        op = 4 ifTrue: [self push: (self litType: (lits at: x + 1))].
        op = 5 ifTrue: [self push: (temps at: x ifAbsent: [TyType any])].
        op = 6 ifTrue: [self push: ((self declaredIvar: x) ifNil: [TyType any])].
        op = 7 ifTrue: [self push: (self globalType: (lits at: x + 1))].
        op = 8 ifTrue: [self push: TyType any].
        op = 9 ifTrue: [| old |
          old := temps at: x ifAbsent: [nil].
          temps at: x put: (old isNil ifTrue: [self top] ifFalse: [TyType union: {old. self top}])].
        (op = 10 and: [ivarWrites notNil]) ifTrue: [| old |
          old := ivarWrites at: x ifAbsent: [nil].
          ivarWrites at: x put: (old isNil ifTrue: [self top] ifFalse: [TyType union: {old. self top}])].
        op = 23 ifTrue: [| b |
          b := lits at: x + 1.
          ((b isKindOf: CompiledMethod) and: [ivarWrites notNil or: [TyBytecodeInferrer mayReturnHome: b]]) ifTrue: [
            TyBytecodeInferrer new setEnv: env class: (TypeEnvironment classNamed: selfType);
              ivarWrites: ivarWrites; homeReturns: homeReturns; infer: b]].
        op = 27 ifTrue: [homeReturns add: self top].
        op = 13 ifTrue: [self pop].
        op = 14 ifTrue: [self push: self top].
        (op = 15 or: [op = 28]) ifTrue: [self push: (self send: (lits at: x + 1) argc: y)].
        op = 16 ifTrue: [y timesRepeat: [self pop]. self pop. self push: TyType any].
        (op = 17 or: [op = 19]) ifTrue: [returns add: self pop. live := false].
        op = 18 ifTrue: [returns add: TyType selfType. live := false].
        op = 20 ifTrue: [self merge: stack at: x + (y * 256). live := false].
        (op = 21 or: [op = 22]) ifTrue: [
          self pop.
          nilDup
            ifTrue: [| v taken |
              v := self pop.
              taken := stack copy.
              "JUMP_FALSE: taken when the value is not nil"
              taken addLast: (op = 21 ifTrue: [v withoutNil] ifFalse: [TyType nilType]).
              self push: (op = 21 ifTrue: [TyType nilType] ifFalse: [v withoutNil]).
              self merge: taken at: x + (y * 256)]
            ifFalse: [self merge: stack at: x + (y * 256)]].
        op = 23 ifTrue: [self push: (TyType named: 'BlockClosure')].
        (op = 24 or: [op = 25]) ifTrue: [^TyType any].
        op = 26 ifTrue: [self push: (self send: (lits at: x + 1) argc: 1)]].
      p3 := p2. p2 := p1. p1 := pc.
      pc := pc + (self lengthOf: op)].
    live ifTrue: [returns add: TyType selfType].
    home ifTrue: [returns addAll: homeReturns].
    returns isEmpty ifTrue: [^TyType never].
    t := TyType union: returns asArray.
    ^TypeChecker new setEnv: env; widen: t
  ]
]

TypeEnvironment extend [
  "copie indépendante (les déclarations d'un fichier vérifié ne touchent pas l'environnement)"
  fork [
    | e |
    e := TypeEnvironment new useLiveClasses: live; yourself.
    classes keysAndValuesDo: [:k :info | e installInfo: info copyInfo].
    self strictPackages do: [:p | e strictPackages add: p].
    self initStrictPackages do: [:p | e initStrictPackages add: p].
    protocols keysAndValuesDo: [:k :p | e installProtocol: p].
    ^e
  ]
  installInfo: info [ classes at: info name put: info ]
  installProtocol: p [ protocols at: p name put: p ]
  "pragmas de typage des méthodes d'une classe vivante (les deux côtés) : signatures déclarées ;
   pragmas de classe dans la méthode de classe classTypes (<ivar:type:>, <typeParams:>) ; une fois
   par classe (forgetAnnotationsOf: pour relire)"
  loadAnnotationsOf: aClass [
    | done |
    done := self annotated.
    (done includes: aClass name) ifTrue: [^self].
    done add: aClass name.
    "lu à la première rencontre de la classe, quel que soit l'ordre : le cache des vérifications
     n'a rien à oublier"
    loadingAnnotations := (loadingAnnotations ifNil: [0]) + 1.
    [{aClass. aClass class} do: [:side |
      side selectorsAndMethodsDo: [:sel :m | | src |
        src := m source.
        (src notNil and: [TypeChecker mayHaveTypes: src]) ifTrue: [
          [| s |
            s := TypeChecker sigOf: (StParser new parseMethod: src).
            s isNil ifFalse: [
              self declareSig: s in: aClass name meta: side isMeta.
              (self annotationSigs at: aClass name asString ifAbsentPut: [OrderedCollection new]) add: {side isMeta. s selector}]]
            on: Error do: [:e | nil]]]].
     (aClass class includesSelector: #classTypes) ifTrue: [
       [TypeChecker declareClassPragmas: (StParser new parseMethod: (aClass class sourceCodeAt: #classTypes)) pragmas in: aClass name env: self]
         on: Error do: [:e | nil]]]
      ensure: [loadingAnnotations := loadingAnnotations - 1]
  ]
  "oublie ce qui a été lu des pragmas de la classe (relu au prochain loadAnnotationsOf:) : les
   signatures relevées sont retirées (une déclaration à part reste)"
  forgetAnnotationsOf: aClass [
    | info |
    self annotated remove: aClass name ifAbsent: [nil].
    info := classes at: aClass name asString ifAbsent: [nil].
    (self annotationSigs removeKey: aClass name asString ifAbsent: [#()]) do: [:p |
      info isNil ifFalse: [(info sigs: (p at: 1)) removeKey: (p at: 2) ifAbsent: [nil]]].
    loadingAnnotations := (loadingAnnotations ifNil: [0]) + 1.
    [Standard == self ifTrue: [TypeDeclarations all do: [:d | d redeclare: aClass name asString in: self]]]
      ensure: [loadingAnnotations := loadingAnnotations - 1].
    "vérifications gardées qui ont pu lire ses signatures (sélecteurs de la classe) ou ses variables
     d'instance (méthodes de la classe et de ses sous-classes : son nom) ; classTypes (paramètres de
     type, superclasse écrite) peut toucher tout appelant"
    (aClass class includesSelector: #classTypes)
      ifTrue: [self noteChange: #all]
      ifFalse: [self noteChange: (aClass selectors asArray , aClass class selectors asArray , {aClass name asSymbol})].
    "l'index des sélecteurs se tient à jour seul (syncIndex) ; les résultats gardés dépendent des
     méthodes"
    inferred := nil.
    implementors := nil
  ]
  annotated [ ^annotated ifNil: [annotated := Set new] ]
  "--- inférence du résultat des méthodes sans signature (méthode -> {méthode compilée. type}) ;
   oubliée avec les annotations (une méthode a changé)"
  "base de faits (84-typeszfacts.st) : arguments, variables d'instance et résultats inférés entre
   les méthodes ; nil : aucune (par défaut). Seulement une base complète."
  typeFacts [
    "tenue à jour à la lecture (épique #258, étape 3) : une méthode compilée depuis le calcul fait
     refaire ses faits et ceux qui en dépendent (TypeFacts>>refresh) ; pendant ce calcul, la base
     telle qu'elle est"
    (typeFacts isNil or: [refreshingFacts == true]) ifTrue: [^typeFacts].
    typeFacts isStale ifTrue: [| n |
      refreshingFacts := true.
      n := [typeFacts refresh] ensure: [refreshingFacts := false].
      n > 0 ifTrue: [inferred := nil. self noteChange: #all]].
    ^typeFacts
  ]
  "une base en mode proposition (TypeFacts>>beOptimistic) ne donne pas des faits : refusée"
  typeFacts: aTypeFacts [
    (aTypeFacts notNil and: [aTypeFacts isOptimistic]) ifTrue: [^self error: 'base de faits en mode proposition : pas des faits'].
    typeFacts := (aTypeFacts notNil and: [aTypeFacts isComplete]) ifTrue: [aTypeFacts] ifFalse: [nil].
    self noteChange: #all
  ]
  inferred [ ^inferred ifNil: [inferred := IdentityDictionary new] ]
  inferring [ ^inferring ifNil: [inferring := OrderedCollection new] ]
  inferEnabled [ ^inferOff ~~ true ]
  inferEnabled: aBoolean [ inferOff := aBoolean not. inferred := nil. implementors := nil. self noteChange: #all ]
  "résultat de sel pour un receveur de la classe vivante c (classe ou métaclasse) : union de la
   méthode trouvée en remontant et de ses redéfinitions dans les sous-classes (subclasses : self
   d'une classe abstraite, compris par ses sous-classes) ; nil si rien n'est trouvé"
  inferredResultOf: sel class: c subclasses: allowSubclasses [
    | impls t |
    impls := self implementationsOf: sel class: c subclasses: allowSubclasses.
    impls isNil ifTrue: [^nil].
    "mégamorphe (isNil, printString… sur Object) : any, sans analyser des dizaines de méthodes"
    impls size > 4 ifTrue: [^TyType any].
    t := TyType never.
    1 to: impls size do: [:i | | r |
      r := self inferredResultOf: sel in: (impls at: i).
      r isAny ifTrue: [^TyType any].
      t := TyType union: {t. r}].
    ^t
  ]
  "classes qui définissent sel pour un receveur de classe c : celle trouvée en remontant (sauf
   subclasses sans elle) et les sous-classes qui la redéfinissent ; nil si aucune ; gardé"
  implementationsOf: sel class: c subclasses: allowSubclasses [
    | key impls definer |
    key := c printString , '>>' , sel , (allowSubclasses ifTrue: [' +'] ifFalse: ['']).
    ^self implementors at: key ifAbsentPut: [
      impls := OrderedCollection new.
      definer := c whichClassIncludesSelector: sel.
      (definer isNil and: [allowSubclasses not])
        ifTrue: [nil]
        ifFalse: [
          definer isNil ifFalse: [impls add: definer].
          (self definersOf: sel) do: [:k | (k ~~ c and: [k inheritsFrom: c]) ifTrue: [impls add: k]].
          impls isEmpty ifTrue: [nil] ifFalse: [impls asArray]]]
  ]
  implementors [ ^implementors ifNil: [implementors := Dictionary new] ]
  "le code a changé : implémentations et résultats gardés oubliés (index relu)"
  forgetDerived [ self syncIndex. implementors := nil. inferred := nil ]
  "classes (et métaclasses) qui comprennent tous les sélecteurs sels ; nil si trop (plus de 64 :
   le receveur reste inconnu) ; gardé"
  classesUnderstandingAll: sels [
    | key r |
    key := ((sels asArray collect: [:s | s asString]) sortedCopyBy: [:a :b | a <= b]) inject: '' into: [:a :s | a , s , ' '].
    ^self implementors at: 'all: ' , key ifAbsentPut: [
      | best cost seen all |
      "seules les classes qui définissent un des sélecteurs, et leurs sous-classes, peuvent le
       comprendre : on part du sélecteur dont les définisseurs couvrent le moins de classes et on
       ne demande canUnderstand: qu'à elles, en profondeur, jusqu'à 65 trouvées (avant : à toutes
       les classes et métaclasses du système, triées, pour chaque ensemble de sélecteurs) ;
       résultat dans l'ordre des classes (rankOf:before:)"
      sels do: [:s | | d k |
        d := self definersOf: s.
        k := d inject: 0 into: [:a :x | a + (self subtreeSize: x)].
        (best isNil or: [k < cost]) ifTrue: [best := d. cost := k]].
      r := OrderedCollection new.
      seen := IdentitySet new.
      "un tableau : chaque classe parcourue les teste tous"
      all := sels asArray.
      best isNil ifFalse: [
        best do: [:k | r size <= 64 ifTrue: [self collect: k understanding: all into: r seen: seen]]].
      r size > 64
        ifTrue: [nil]
        ifFalse: [(r asArray sort: [:a :b | self rankOf: a before: b]) yourself]]
  ]
  "k et ses sous-classes (des deux côtés : celles d'une métaclasse sont des métaclasses) qui
   comprennent tous les sélecteurs, ajoutées à r ; arrêt au-delà de 64"
  collect: k understanding: sels into: r seen: seen [
    (r size > 64 or: [seen includes: k]) ifTrue: [^self].
    seen add: k.
    (sels allSatisfy: [:s | k canUnderstand: s]) ifTrue: [r add: k].
    (self subclassesOf: k) do: [:x | self collect: x understanding: sels into: r seen: seen]
  ]
  "nombre de classes du sous-arbre de k (k compris)"
  subtreeSize: k [
    | n |
    self syncIndex.
    subtreeSizes isNil ifTrue: [subtreeSizes := IdentityDictionary new].
    ^subtreeSizes at: k ifAbsent: [
      n := 1.
      (self subclassesOf: k) do: [:x | n := n + (self subtreeSize: x)].
      subtreeSizes at: k put: n]
  ]
  "sous-classes directes (index tenu avec celui des sélecteurs)"
  subclassesOf: k [
    self syncIndex.
    ^subclassIndex at: k ifAbsent: [#()]
  ]
  "classes (et métaclasses) qui définissent sel, dans l'ordre des classes (rankOf:before:)"
  definersOf: sel [
    self syncIndex.
    ^selectorIndex at: sel ifAbsent: [#()]
  ]
  "ordre des classes : par nom, la classe avant sa métaclasse (celui de Smalltalk allClasses)"
  rankOf: a before: b [
    | na nb |
    na := a instanceClass name.
    nb := b instanceClass name.
    ^na = nb ifTrue: [a isMeta not or: [b isMeta]] ifFalse: [na <= nb]
  ]
  "--- index des sélecteurs (sélecteur -> définisseurs) et des sous-classes directes : construit une
   fois pour tout le système (≈ 0,6 s), puis tenu à jour à chaque changement de la structure du code
   (Smalltalk classGeneration : sélecteur ajouté ou retiré, classe créée, retirée, déplacée), d'où
   qu'il vienne (Browser, fichier chargé, Deployer, Lisp) ; seules les classes dont la table des
   méthodes ou la superclasse a changé sont relues (indexStamps : côté -> {table. nombre de méthodes.
   superclasse}). Les résultats qui en dépendent (implementors, inferred, subtreeSizes)
   sont alors oubliés."
  syncIndex [
    | g |
    g := Smalltalk classGeneration.
    "nil : compteur refusé (vat léger, sans les classes du système non plus) ; l'index reste tel quel"
    (selectorIndex notNil and: [g isNil or: [g = indexGeneration]]) ifTrue: [^self].
    "la génération lue avant la relecture : un changement pendant celle-ci la fera refaire"
    selectorIndex isNil ifTrue: [self buildIndex] ifFalse: [self updateIndex].
    indexGeneration := g
  ]
  buildIndex [
    selectorIndex := IdentityDictionary new.
    subclassIndex := IdentityDictionary new.
    indexStamps := IdentityDictionary new.
    subtreeSizes := nil.
    "dans l'ordre des classes : les listes sont déjà triées"
    Smalltalk allClasses do: [:c |
      {c. c class} do: [:side |
        side selectorsAndMethodsDo: [:x :m | (selectorIndex at: x ifAbsentPut: [OrderedCollection new]) add: side].
        side superclass isNil ifFalse: [(subclassIndex at: side superclass ifAbsentPut: [OrderedCollection new]) add: side].
        self stamp: side]]
  ]
  updateIndex [
    | known changed sides |
    known := 0.
    changed := false.
    sides := indexStamps size.
    Smalltalk primAllClasses do: [:c |
      self refreshSide: c known: [known := known + 1] changed: [changed := true].
      self refreshSide: c class known: [known := known + 1] changed: [changed := true]].
    "des côtés indexés n'ont pas été revus : classes retirées (ou remplacées sous leur nom)"
    known < sides ifTrue: [| seen |
      seen := IdentitySet new.
      Smalltalk primAllClasses do: [:c | seen add: c; add: c class].
      (indexStamps keys reject: [:k | seen includes: k]) do: [:k | self unindexSide: k].
      self noteChange: #all.
      changed := true].
    changed ifTrue: [implementors := nil. inferred := nil. subtreeSizes := nil]
  ]
  refreshSide: side known: knownBlock changed: changedBlock [
    | stamp |
    stamp := indexStamps at: side ifAbsent: [nil].
    stamp isNil ifFalse: [knownBlock value].
    (self stampOf: side matches: stamp) ifTrue: [^self].
    self noteStructureOf: side stamp: stamp.
    self unindexSide: side.
    self indexSide: side.
    changedBlock value
  ]
  "table des méthodes (champ 2 de la classe : remplacée quand un sélecteur est retiré ou qu'elle
   grandit) et nombre de méthodes (champ 9 : change à chaque ajout) ; le remplacement d'une méthode
   ne change ni l'un ni l'autre, ni les définisseurs"
  stampOf: side matches: stamp [
    ^stamp notNil and: [(stamp at: 1) == (side instVarAt: 2) and: [(stamp at: 2) = (side instVarAt: 9)
      and: [(stamp at: 3) == side superclass]]]
  ]
  stamp: side [ indexStamps at: side put: {side instVarAt: 2. side instVarAt: 9. side superclass} ]
  indexSide: side [
    side selectorsAndMethodsDo: [:x :m | self add: side to: (selectorIndex at: x ifAbsentPut: [OrderedCollection new])].
    side superclass isNil ifFalse: [self add: side to: (subclassIndex at: side superclass ifAbsentPut: [OrderedCollection new])].
    self stamp: side
  ]
  "retire side de l'index d'après son ancienne table : les sélecteurs d'alors (une table n'est que
   remplacée quand un sélecteur est retiré ; sinon elle a pu en gagner, absents des listes)"
  unindexSide: side [
    | stamp t l |
    stamp := indexStamps removeKey: side ifAbsent: [^self].
    t := stamp at: 1.
    t isNil ifFalse: [
      1 to: t size by: 2 do: [:i | | x |
        x := t at: i.
        x isNil ifFalse: [
          l := selectorIndex at: x ifAbsent: [nil].
          l isNil ifFalse: [
            l remove: side ifAbsent: [nil].
            l isEmpty ifTrue: [selectorIndex removeKey: x]]]]].
    (stamp at: 3) isNil ifFalse: [
      l := subclassIndex at: (stamp at: 3) ifAbsent: [nil].
      l isNil ifFalse: [l remove: side ifAbsent: [nil]]]
  ]
  "à sa place dans l'ordre des classes"
  add: side to: aList [
    | i |
    i := aList size.
    [i > 0 and: [(self rankOf: (aList at: i) before: side) not]] whileTrue: [i := i - 1].
    ^aList add: side beforeIndex: i + 1
  ]
  "résultat inféré de la méthode sel de la classe k (qui la définit) : gardé tant que la méthode est
   la même ; pour une primitive, le résultat déclaré sur k (PrimitiveTypes), sinon any ; any sans
   source ou dans un cycle (inférence en cours, profondeur)"
  inferredResultOf: sel in: k [
    | m e r rec perClass |
    m := k compiledMethodAt: sel.
    "méthode -> {méthode compilée. type. dépendances. clés} (classe -> sélecteur -> entrée : sans
     chaîne construite à chaque appel)"
    perClass := self inferred at: k ifAbsent: [nil].
    e := perClass isNil ifTrue: [nil] ifFalse: [perClass at: sel ifAbsent: [nil]].
    (e notNil and: [(e at: 1) == m]) ifTrue: [self noteInferred: e. ^e at: 2].
    ((self inferring anySatisfy: [:x | x == m]) or: [self inferring size >= 8]) ifTrue: [self noteDep: m. ^TyType any].
    m primitive > 0
      ifTrue: [rec := {self declaredResultOf: sel in: k. #()}]
      ifFalse: [
        self inferring addLast: m.
        "par les bytecodes (rapide) ; TypeChecker inferResultOf:in:env: relirait la source ; dépendances
         relevées pour le cache des vérifications"
        rec := self recordDuring: [
          (stats notNil and: [self inferring size = 1])
            ifTrue: [stats time: #inference during: [[TyBytecodeInferrer resultOf: m in: k env: self] ensure: [self inferring removeLast]]]
            ifFalse: [[TyBytecodeInferrer resultOf: m in: k env: self] ensure: [self inferring removeLast]]]].
    r := rec at: 1.
    self typeFacts isNil ifFalse: [r := self factResultOf: m base: r].
    e := {m. r. (rec at: 2) asArray}.
    (self inferred at: k ifAbsentPut: [IdentityDictionary new]) at: sel put: e.
    self noteInferred: e.
    ^r
  ]

  "résultat de la base de faits (arguments vus aux sites d'appel) ; nil seulement si l'inférence par
   méthode en voit un (le nil des variables d'instance et des temporaires reste dans la base :
   possibleNils) ; any ou rien : celui de l'inférence par méthode"
  factResultOf: m base: r [
    | t |
    t := self typeFacts resultOf: m.
    (t isNil or: [t isAny or: [t isNever or: [t isSelfType]]]) ifTrue: [^r].
    t := t withoutNil.
    t isNever ifTrue: [^r].
    ^r includesNil ifTrue: [TyType union: {t. TyType nilType}] ifFalse: [t]
  ]
  "type inféré d'un argument (i) d'une méthode vérifiée, sans nil ; nil sans base ou s'il n'y en a pas"
  factArgType: i selector: sel class: c [
    | m t |
    self typeFacts isNil ifTrue: [^nil].
    m := c compiledMethodAt: sel ifAbsent: [nil].
    m isNil ifTrue: [^nil].
    t := (typeFacts argTypesOf: m) ifNil: [^nil] ifNotNil: [:a | a at: i ifAbsent: [^nil]].
    t := t withoutNil.
    (t isNever or: [t isAny]) ifTrue: [^nil].
    ^t
  ]
  "type inféré d'une variable d'instance (nom) de la classe c, sans nil"
  factIvarType: aString class: c [
    | t |
    self typeFacts isNil ifTrue: [^nil].
    t := typeFacts ivarTypeNamed: aString in: c.
    t isNil ifTrue: [^nil].
    t := t withoutNil.
    (t isNever or: [t isAny]) ifTrue: [^nil].
    ^t
  ]

  "--- cache des vérifications (épique #214, étape 1). Une vérification gardée (classe -> sélecteur
   -> {problèmes. dépendances. numéro. méthode compilée}) reste bonne tant que : sa méthode est la
   même ; chaque méthode dont un résultat inféré a servi (dépendances, transitives) est toujours en
   place ; aucun changement noté depuis son numéro ne touche les clés de sa méthode ou de ses
   dépendances (sélecteurs et symboles de leurs littéraux, noms de leur classe et des superclasses ;
   calculées à la demande, seulement s'il y a eu des changements). Changements
   notés : structure du code (index : sélecteurs ajoutés ou retirés d'un côté ; classe créée,
   retirée ou déplacée : tout), annotations oubliées (sélecteurs et nom de la classe), déclarations
   écrites hors de la lecture des annotations (tout)."
  cacheEnabled [ ^cacheOff ~~ true ]
  cacheEnabled: aBoolean [ cacheOff := aBoolean not. checks := nil ]
  checks [ ^checks ifNil: [checks := IdentityDictionary new] ]
  changeSerial [ ^changeSerial ifNil: [0] ]
  changeLog [ ^changeLog ifNil: [changeLog := OrderedCollection new] ]
  "keys : sélecteurs et noms de classes (symboles), ou #all"
  noteChange: keys [
    checks isNil ifTrue: [^self].
    changeSerial := self changeSerial + 1.
    self changeLog addLast: changeSerial -> keys.
    "journal borné : une vérification plus ancienne que lui est refaite"
    changeLog size > 256 ifTrue: [changeLog removeFirst]
  ]
  "déclaration écrite (hors lecture des annotations, qui ne change rien selon l'ordre) : tout"
  declarationsChanged [ (loadingAnnotations isNil or: [loadingAnnotations = 0]) ifTrue: [self noteChange: #all] ]
  "un changement noté depuis serial touche-t-il les clés d'une des méthodes ?"
  changedSince: serial methods: methods [
    | first |
    serial = self changeSerial ifTrue: [^false].
    first := changeLog isEmpty ifTrue: [nil] ifFalse: [changeLog first key].
    (first isNil or: [first > (serial + 1)]) ifTrue: [^true].
    changeLog reverseDo: [:a |
      a key <= serial ifTrue: [^false].
      a value == #all ifTrue: [^true].
      (methods anySatisfy: [:m | | keys | keys := self keysOf: m. a value anySatisfy: [:x | keys includes: x]]) ifTrue: [^true]].
    ^false
  ]
  "côté dont la structure a changé (refreshSide:) : sélecteurs ajoutés (pas encore dans l'index) et
   retirés (table remplacée : l'ancienne est intacte) ; classe nouvelle ou superclasse changée : tout"
  noteStructureOf: side stamp: stamp [
    | keys old |
    checks isNil ifTrue: [^self].
    (stamp isNil or: [(stamp at: 3) ~~ side superclass]) ifTrue: [^self noteChange: #all].
    keys := OrderedCollection new.
    side selectorsAndMethodsDo: [:x :m | ((selectorIndex at: x ifAbsent: [#()]) includes: side) ifFalse: [keys add: x]].
    old := stamp at: 1.
    (old notNil and: [old ~~ (side instVarAt: 2)]) ifTrue: [
      1 to: old size by: 2 do: [:i | | x | x := old at: i. (x notNil and: [(side includesSelector: x) not]) ifTrue: [keys add: x]]].
    keys isEmpty ifFalse: [self noteChange: keys asArray]
  ]
  "--- relevé des dépendances d'un calcul : rend {valeur. méthodes (IdentitySet)}"
  recordDuring: aBlock [
    | f v |
    "méthodes, entrées déjà relevées (une entrée n'est versée qu'une fois)"
    f := Array with: IdentitySet new with: IdentitySet new.
    depFrames isNil ifTrue: [depFrames := OrderedCollection new].
    depFrames addLast: f.
    v := aBlock ensure: [depFrames removeLast].
    ^Array with: v with: (f at: 1)
  ]
  noteDep: aMethod [
    (depFrames isNil or: [depFrames isEmpty]) ifTrue: [^self].
    (depFrames last at: 1) add: aMethod
  ]
  noteInferred: e [
    | f |
    (depFrames isNil or: [depFrames isEmpty]) ifTrue: [^self].
    f := depFrames last.
    ((f at: 2) includes: e) ifTrue: [^self].
    (f at: 2) add: e.
    (f at: 1) add: (e at: 1); addAll: (e at: 3)
  ]
  "clés d'une méthode (gardées : une méthode compilée ne change pas) : sélecteurs et symboles de
   ses littéraux (et de ses blocs), noms de sa classe et des superclasses"
  keysOf: aMethod [
    | r c |
    (keyMemo isNil or: [keyMemo size > 20000]) ifTrue: [keyMemo := IdentityDictionary new].
    ^keyMemo at: aMethod ifAbsent: [
      r := IdentitySet new.
      self addLiteralKeysOf: aMethod to: r.
      c := aMethod methodClass.
      c isNil ifFalse: [c := c instanceClass].
      [c notNil] whileTrue: [r add: c name asSymbol. c := c superclass].
      keyMemo at: aMethod put: r]
  ]
  addLiteralKeysOf: aMethod to: r [
    r add: aMethod selector.
    aMethod literals do: [:l |
      (l isSymbol) ifTrue: [r add: l].
      (l isKindOf: CompiledMethod) ifTrue: [self addLiteralKeysOf: l to: r]]
  ]
  isInstalled: aMethod [
    | c |
    c := aMethod methodClass.
    ^c notNil and: [(c compiledMethodAt: aMethod selector ifAbsent: [nil]) == aMethod]
  ]
  "problèmes gardés de la méthode compilée aMethod (sélecteur sel du côté side), nil s'il faut la
   vérifier ; une dépendance qui n'est plus en place oublie aussi les résultats inférés (ils
   peuvent en dépendre)"
  cachedProblemsOf: sel in: side method: aMethod [
    | perSide e |
    checks isNil ifTrue: [^nil].
    "changements de structure faits depuis (classGeneration) notés d'abord"
    self syncIndex.
    perSide := checks at: side ifAbsent: [^nil].
    e := perSide at: sel ifAbsent: [^nil].
    ((e at: 4) == aMethod and: [(self changedSince: (e at: 3) methods: ((e at: 2) , {aMethod})) not]) ifTrue: [
      ((e at: 2) allSatisfy: [:m | self isInstalled: m]) ifTrue: [^e at: 1].
      inferred := nil. implementors := nil].
    perSide removeKey: sel.
    ^nil
  ]
  cacheProblems: problems of: sel in: side method: aMethod deps: deps serial: serial [
    (self checks at: side ifAbsentPut: [IdentityDictionary new]) at: sel put: {problems. deps asArray. serial. aMethod}
  ]
  "nombre de vérifications gardées"
  cachedCheckCount [ ^checks isNil ifTrue: [0] ifFalse: [checks inject: 0 into: [:a :d | a + d size]] ]
  "résultat déclaré de sel sur la classe k elle-même (primitives : PrimitiveTypes), self remplacé ;
   any sans déclaration"
  declaredResultOf: sel in: k [
    | info s ref |
    info := self classInfo: k instanceClass name asString.
    info isNil ifTrue: [^TyType any].
    s := info declaredSigFor: sel meta: k isMeta.
    s isNil ifTrue: [^TyType any].
    ref := TyRef name: k instanceClass name asString args: #().
    s := self substSig: s with: Dictionary new selfType: (k isMeta ifTrue: [TyMeta of: ref] ifFalse: [ref]).
    "générique : sans arguments connus, un paramètre borné vaut sa borne (sinon any)"
    s isGeneric ifTrue: [| b |
      b := Dictionary new.
      s params do: [:p | p bound isNil ifFalse: [b at: p name put: p bound]].
      s := self instantiate: s with: b].
    ^s result
  ]
  annotationSigs [ ^annotationSigs ifNil: [annotationSigs := Dictionary new] ]
  "sélecteurs compris par toute valeur de aType (classes vivantes ; union : ceux de tous ses membres,
   nil compté seulement s'il est seul) ; nil pour any ou unknown (pas de complétion)"
  selectorsFor: aType [
    | ms sets r |
    ms := aType members.
    (ms size > 1) ifTrue: [ms := ms reject: [:m | m isKindOf: TyNil]].
    sets := ms collect: [:m | self selectorsOfMember: m].
    (sets anySatisfy: [:x | x isNil]) ifTrue: [^nil].
    sets isEmpty ifTrue: [^nil].
    r := sets first.
    2 to: sets size do: [:i | r := r select: [:x | (sets at: i) includes: x]].
    ^r
  ]
  selectorsOfMember: m [
    | c |
    (m isKindOf: TyNil) ifTrue: [^self allSelectorsOf: UndefinedObject].
    m isBlockType ifTrue: [^self allSelectorsOf: BlockClosure].
    m isMeta ifTrue: [
      c := Smalltalk at: m name asSymbol ifAbsent: [nil].
      ^(c isKindOf: Behavior) ifTrue: [self allSelectorsOf: c class] ifFalse: [nil]].
    "protocole écrit ou nommé (un type fourni, types valeurs 8) : ses messages"
    m isProtocol ifTrue: [^(m sigs collect: [:sg | sg selector]) asSet].
    m isRef ifTrue: [
      c := Smalltalk at: m name asSymbol ifAbsent: [nil].
      (c isKindOf: Behavior) ifTrue: [^self allSelectorsOf: c].
      (self protocolInfo: m name) ifNotNil: [:info | ^(info protocol sigs collect: [:sg | sg selector]) asSet].
      ^self allSelectorsOf: Object].
    ^nil
  ]
  allSelectorsOf: aClass [
    | r c |
    r := Set new.
    c := aClass.
    [c notNil] whileTrue: [r addAll: c selectors. c := c superclass].
    ^r
  ]
  "classe vivante d'un type self (TyRef ou TyMeta)"
  TypeEnvironment class >> classNamed: aSelfType [
    | ref c |
    ref := (aSelfType isKindOf: TyMeta) ifTrue: [aSelfType instanceType] ifFalse: [aSelfType].
    c := Smalltalk at: ref name asSymbol ifAbsent: [Object].
    ^(aSelfType isKindOf: TyMeta) ifTrue: [c class] ifFalse: [c]
  ]
  "type écrit d'une variable d'instance (classTypes, pragmas du corps), en remontant les superclasses ;
   nil sans déclaration"
  declaredIvarType: aName in: aClass [
    | info cur seen |
    self loadAnnotationsOf: aClass instanceClass.
    cur := aClass instanceClass name asString.
    seen := Set new.
    [cur notNil and: [(seen includes: cur) not]] whileTrue: [
      seen add: cur.
      info := self classInfo: cur.
      info isNil ifTrue: [^nil].
      (info ivars includesKey: aName) ifTrue: [^info ivars at: aName].
      cur := info superRef isNil ifTrue: [nil] ifFalse: [info superRef name]].
    ^nil
  ]
  "types écrits dans chaque variable d'instance d'une instance de aClass : union des affectations par
   les méthodes de aClass et de ses superclasses (blocs compris), élargie ; nom → TyType (absente :
   jamais affectée)"
  inferredIvarTypesOf: aClass [
    | writes names r c w |
    writes := Dictionary new.
    c := aClass.
    [c notNil] whileTrue: [
      c selectors do: [:sel | | m |
        m := c compiledMethodAt: sel.
        [TyBytecodeInferrer ivarWritesOf: m in: c env: self into: writes] on: Error do: [:e | nil]].
      c := c superclass].
    names := aClass allInstVarNames.
    r := Dictionary new.
    w := TypeChecker new setEnv: self.
    writes keysAndValuesDo: [:i :t | (i + 1 between: 1 and: names size) ifTrue: [r at: (names at: i + 1) asString put: (w widen: t)]].
    ^r
  ]
]

TypeEnvironment extend [
  "signature déclarée (pas seulement comprise) d'un message, en remontant les superclasses ; nil sinon"
  declaredSigFor: aSymbol onClass: ref [
    | cur seen |
    cur := ref.
    seen := Set new.
    [cur notNil and: [(seen includes: cur name) not]] whileTrue: [| info s b |
      seen add: cur name.
      info := self classInfo: cur name.
      info isNil ifTrue: [^nil].
      b := self bindings: info params to: cur args.
      s := info declaredSigFor: aSymbol meta: false.
      s isNil ifFalse: [^self substSig: s with: b selfType: ref].
      cur := info superRef isNil ifTrue: [nil] ifFalse: [self subst: info superRef with: b]].
    ^nil
  ]
]

TyClassInfo extend [
  copyInfo [
    | c |
    c := TyClassInfo named: name.
    c superRef: superRef; params: self paramParams; liveClass: liveClass; strict: strict; initStrict: initStrict.
    self lateInits do: [:x | c lateInits add: x].
    ivars keysAndValuesDo: [:k :v | c ivars at: k put: v].
    #(false true) do: [:m | (self sigs: m) keysAndValuesDo: [:k :v | (c sigs: m) at: k put: v]].
    ^c
  ]
]

Object subclass: TypeChecker [
  | env ctx selfType className meta returnType problems bindings facts assigned methodName returns received receivedMemo spans decls liveValues liveGlobals strict strictIvars exactNext quiet provenIvars |
  "vérification au Ctrl-S du Browser (TypeChecker enabled:, 94-typestools.st)"
  Enabled := true.
  "--- entrées"
  "problèmes d'une méthode (source) de la classe (ou métaclasse) aClass"
  TypeChecker class >> checkMethod: aString in: aClass [ ^self checkMethod: aString in: aClass env: TypeEnvironment standard ]
  TypeChecker class >> checkMethod: aString in: aClass env: anEnv [
    | m err |
    anEnv loadAnnotationsOf: aClass instanceClass.
    err := nil.
    m := [StParser new parseMethod: aString] on: StParseError do: [:e | err := TypeProblem line: e line message: 'syntaxe : ' , e messageText. nil].
    err isNil ifFalse: [^{err}].
    ^self new setEnv: anEnv; checkMethodNode: m className: aClass instanceClass name asString meta: aClass isMeta
  ]
  "résultat inféré (TyType) de la méthode source de la classe (ou métaclasse) aClass ; any si son
   source ne s'analyse pas"
  TypeChecker class >> inferResultOf: aString in: aClass env: anEnv [
    | m |
    m := [StParser new parseMethod: aString] on: StParseError do: [:e | nil].
    m isNil ifTrue: [^TyType any].
    ^self new setEnv: anEnv; inferResultOfNode: m className: aClass instanceClass name asString meta: aClass isMeta
  ]
  "problèmes de toutes les méthodes d'une classe (les deux côtés), chacun avec sa méthode"
  TypeChecker class >> checkClass: aClass [ ^self checkClass: aClass env: TypeEnvironment standard ]
  TypeChecker class >> checkClass: aClass env: anEnv [
    | r |
    r := OrderedCollection new.
    anEnv loadAnnotationsOf: aClass.
    {aClass. aClass class} do: [:side |
      (side selectors asArray sort; yourself) do: [:sel | | src |
        "méthode aplatie d'un composite : vérifiée dans son composant"
        src := (side compositeProvenanceOf: sel) isNil ifTrue: [side sourceCodeAt: sel] ifFalse: [nil].
        src isNil ifFalse: [
          (self checkCompiled: (side compiledMethodAt: sel) selector: sel in: side env: anEnv)
            do: [:p | p method: side name , '>>' , sel; methodClass: side selector: sel. r add: p]]]].
    ^r asArray
  ]
  "problèmes de la méthode compilée aMethod (sélecteur sel du côté side), gardés par l'environnement
   (cache des vérifications : TypeEnvironment>>cachedProblemsOf:in:method:) tant qu'elle et ce dont
   elle dépend ne changent pas"
  TypeChecker class >> checkCompiled: aMethod selector: sel in: side env: anEnv [
    | r serial rec |
    anEnv cacheEnabled ifFalse: [^self checkMethod: aMethod source in: side env: anEnv].
    r := anEnv cachedProblemsOf: sel in: side method: aMethod.
    r isNil ifFalse: [^r].
    "numéro pris avant : un changement pendant la vérification la fera refaire"
    anEnv checks.
    serial := anEnv changeSerial.
    rec := anEnv recordDuring: [self checkMethod: aMethod source in: side env: anEnv].
    anEnv cacheProblems: (rec at: 1) of: sel in: side method: aMethod deps: (rec at: 2) serial: serial.
    ^rec at: 1
  ]
  "problèmes d'un texte source (classes GNU, Eval) vérifié sans être chargé : ses classes et leurs
   annotations sont déclarées dans une copie de l'environnement"
  TypeChecker class >> checkSource: aString [ ^self checkSource: aString env: TypeEnvironment standard ]
  TypeChecker class >> checkSource: aString env: baseEnv [
    | prog env r err |
    err := nil.
    prog := [StParser new parseProgram: aString] on: StParseError do: [:e | err := TypeProblem line: e line message: 'syntaxe : ' , e messageText. nil].
    err isNil ifFalse: [^{err}].
    env := baseEnv fork.
    r := OrderedCollection new.
    prog items do: [:it | (it isKindOf: StClassNode) ifTrue: [self declareClassNode: it env: env]].
    prog items do: [:it |
      (it isKindOf: StClassNode) ifTrue: [
        it methods do: [:m | | side |
          side := (it kind == #classExtend or: [m classSide]).
          ((self new setEnv: env) checkMethodNode: m className: it name asString meta: side)
            do: [:p | p method: it name , (side ifTrue: [' class'] ifFalse: ['']) , '>>' , m selector. r add: p]]].
      (it isKindOf: StEvalNode) ifTrue: [
        ((self new setEnv: env) checkSequence: it body className: 'UndefinedObject') do: [:p | p method: 'Eval'. r add: p]]].
    ^r asArray
  ]
  "--- déclarations tirées des pragmas"
  "le source a-t-il peut-être des pragmas de typage ? (évite d'analyser les autres)"
  TypeChecker class >> mayHaveTypes: aString [
    ^#('<args:' '<arg:' '<returns:' '<return:' '<var:' '<typeParams:' '<ivar:') anySatisfy: [:k | (aString indexOfSubstring: k) > 0]
  ]
  "valeurs d'un pragma par mot-clé : <arg: #x type: 'T'> → {'arg:' -> #x. 'type:' -> 'T'}"
  TypeChecker class >> partsOf: aPragma [
    | d kws |
    d := Dictionary new.
    kws := (TySig selector: aPragma selector args: #() result: nil) keywords.
    kws size = aPragma arguments size ifTrue: [kws doWithIndex: [:k :i | d at: k put: (aPragma arguments at: i)]].
    ^d
  ]
  "signature (TySig, types non résolus) écrite par les pragmas d'une méthode, ou nil"
  TypeChecker class >> sigOf: aMethodNode [
    | args result named any |
    args := (1 to: aMethodNode numArgs) collect: [:i | nil].
    result := nil.
    any := false.
    named := #().
    aMethodNode pragmas do: [:p | | d |
      d := self partsOf: p.
      (d includesKey: 'typeParams:') ifTrue: [named := TypeParser parseParams: (d at: 'typeParams:')].
      (d includesKey: 'args:') ifTrue: [
        any := true.
        (d at: 'args:') doWithIndex: [:t :i | i <= args size ifTrue: [args at: i put: (TypeParser parse: t)]]].
      (d includesKey: 'returns:') ifTrue: [any := true. result := TypeParser parse: (d at: 'returns:')].
      (d includesKey: 'return:') ifTrue: [any := true. result := TypeParser parse: (d at: 'return:')].
      ((d includesKey: 'arg:') and: [d includesKey: 'type:']) ifTrue: [| i |
        i := aMethodNode argumentNames indexOf: (d at: 'arg:') asSymbol.
        i > 0 ifTrue: [any := true. args at: i put: (TypeParser parse: (d at: 'type:'))]]].
    any ifFalse: [^nil].
    ^TySig params: named selector: aMethodNode selector args: (args collect: [:t | t ifNil: [TyType any]]) result: (result ifNil: [TyType any])
  ]
  TypeChecker class >> declareFrom: aMethodNode in: aName meta: aBoolean env: anEnv [
    | s |
    s := self sigOf: aMethodNode.
    s isNil ifFalse: [anEnv declareSig: s in: aName meta: aBoolean]
  ]
  "pragmas de classe : <ivar: #a type: 'T'>, <typeParams: 'K V'>, <superclass: 'Collection<T>'>"
  TypeChecker class >> declareClassPragmas: pragmas in: aName env: anEnv [
    pragmas do: [:p | | d |
      d := self partsOf: p.
      ((d includesKey: 'ivar:') and: [d includesKey: 'type:']) ifTrue: [anEnv declareIvar: (d at: 'ivar:') asString type: (d at: 'type:') in: aName].
      p selector == #typeStrict ifTrue: [(anEnv ensureClass: aName) strict: true. anEnv declarationsChanged].
      p selector == #initStrict ifTrue: [(anEnv ensureClass: aName) initStrict: true. anEnv declarationsChanged].
      (d includesKey: 'lateInit:') ifTrue: [(anEnv ensureClass: aName) lateInits add: (d at: 'lateInit:') asString. anEnv declarationsChanged].
      (d includesKey: 'typeParams:') ifTrue: [(anEnv ensureClass: aName) params: (TypeParser parseParams: (d at: 'typeParams:'))].
      (d includesKey: 'superclass:') ifTrue: [(anEnv ensureClass: aName) superRef: (TypeParser parse: (d at: 'superclass:'))]]
  ]
  TypeChecker class >> declareClassNode: aClassNode env: anEnv [
    | info |
    info := anEnv ensureClass: aClassNode name asString.
    (aClassNode isDefinition and: [aClassNode superclassName notNil]) ifTrue: [info superRef: (TyRef name: aClassNode superclassName asString args: #())].
    self declareClassPragmas: aClassNode pragmas in: aClassNode name asString env: anEnv.
    "méthode de classe classTypes : ses pragmas sont ceux de la classe"
    aClassNode methods do: [:m |
      (m selector == #classTypes and: [aClassNode kind == #classExtend or: [m classSide]]) ifTrue: [
        self declareClassPragmas: m pragmas in: aClassNode name asString env: anEnv]].
    aClassNode methods do: [:m | | side |
      side := aClassNode kind == #classExtend or: [m classSide].
      "une méthode sans types du texte est comprise (signature any)"
      ((anEnv classInfo: aClassNode name asString) declaredSigFor: m selector meta: side) isNil ifTrue: [
        anEnv declareSig: (anEnv anySigFor: m selector) in: aClassNode name asString meta: side].
      [self declareFrom: m in: aClassNode name asString meta: side env: anEnv] on: TypeSyntaxError do: [:e | nil]]
  ]

  setEnv: anEnv [ env := anEnv. problems := OrderedCollection new. bindings := Dictionary new. facts := Dictionary new. assigned := OrderedCollection new ]
  problems [ ^problems asArray ]
  problem: aString at: aNode [ problems add: (TypeProblem line: (aNode isNil ifTrue: [0] ifFalse: [aNode line]) message: aString) ]
  "type écrit dans un pragma (problème si invalide ou si un nom est inconnu ; any alors)"
  parseType: aString at: aNode [
    | t unknown |
    aString isString ifFalse: [self problem: 'type attendu dans le pragma' at: aNode. ^TyType any].
    t := [TypeParser parse: aString] on: TypeSyntaxError do: [:e | self problem: 'type invalide : ' , e messageText at: aNode. nil].
    t isNil ifTrue: [^TyType any].
    unknown := env unknownNamesIn: t in: ctx.
    unknown isEmpty ifFalse: [self problem: 'type inconnu : ' , (unknown inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , ', ' , b]]) at: aNode. ^TyType any].
    ^t
  ]
  "contexte de la classe : self, paramètres de type"
  setClass: aName meta: aBoolean [
    | info params |
    className := aName. meta := aBoolean.
    info := env classInfo: aName.
    params := info isNil ifTrue: [#()] ifFalse: [info paramParams].
    selfType := TyRef name: aName args: (params collect: [:p | TyRef name: p name args: #()]).
    meta ifTrue: [selfType := TyMeta of: selfType].
    ctx := TyContext selfType: selfType params: params.
    info isNil ifFalse: [
      meta ifFalse: [info ivars keysAndValuesDo: [:k :t | bindings at: k put: (TyBinding name: k type: t kind: #ivar)]]].
    self declareInheritedIvars: info
  ]
  declareInheritedIvars: info [
    | cur seen |
    meta ifTrue: [^self].
    cur := info isNil ifTrue: [nil] ifFalse: [info superRef].
    seen := Set new.
    [cur notNil and: [(seen includes: cur name) not]] whileTrue: [| i |
      seen add: cur name.
      i := env classInfo: cur name.
      i isNil
        ifTrue: [cur := nil]
        ifFalse: [
          i ivars keysAndValuesDo: [:k :t | (bindings includesKey: k) ifFalse: [bindings at: k put: (TyBinding name: k type: t kind: #ivar)]].
          cur := i superRef]]
  ]
  checkMethodNode: m className: aName meta: aBoolean [
    | sig |
    self setClass: aName meta: aBoolean.
    sig := [TypeChecker sigOf: m] on: TypeSyntaxError do: [:e | self problem: 'type invalide : ' , e messageText at: m. nil].
    "paramètres de type de la méthode : opaques dans son corps"
    (sig notNil and: [sig isGeneric]) ifTrue: [ctx := ctx withParams: sig params].
    "sans pragmas : la signature déclarée à part (déclarations), le corps restant du code non
     annoté : les paramètres de type de la classe y valent any"
    sig isNil ifTrue: [| info |
      info := env classInfo: aName.
      sig := info isNil ifTrue: [nil] ifFalse: [info declaredSigFor: m selector meta: aBoolean].
      (sig notNil and: [info params notEmpty]) ifTrue: [sig := env substSig: sig with: (env bindings: info params to: #()) selfType: nil].
      (sig notNil and: [sig isGeneric]) ifTrue: [sig := env instantiate: sig with: Dictionary new].
      selfType := TyRef name: aName args: #().
      aBoolean ifTrue: [selfType := TyMeta of: selfType].
      ctx := TyContext selfType: selfType params: #()].
    "noms des types écrits"
    sig isNil ifFalse: [(sig args , {sig result}) do: [:t | (env unknownNamesIn: t in: ctx) do: [:n | self problem: 'type inconnu : ' , n at: m]]].
    m argumentNames doWithIndex: [:a :i |
      bindings at: a asString put: (TyBinding name: a asString type: (sig isNil ifTrue: [(self factArgType: i of: m) ifNil: [TyType any]] ifFalse: [sig args at: i]) kind: #arg).
      env stats isNil ifFalse: [env stats note: #argument type: (bindings at: a asString) type]].
    self noteDeclarations: m arguments kind: #arg.
    "mode strict : arguments déclarés, résultat déclaré ou inféré autre que any (pas pendant
     l'inférence d'un résultat)"
    strict := returns isNil and: [env isStrict: aName].
    strict ifTrue: [self checkStrict: m sig: sig meta: aBoolean].
    (returns isNil and: [aBoolean and: [env isInitStrict: aName]]) ifTrue: [self checkInitOf: m].
    returnType := (sig isNil or: [sig result isAny]) ifTrue: [nil] ifFalse: [sig result].
    "méthode à primitive : le type déclaré est celui de la primitive ; son code de repli (primitive
     refusée : mauvais receveur ou arguments) n'est pas vérifié contre lui"
    (m primitive isInteger and: [m primitive ~= 0]) ifTrue: [returnType := nil].
    self noteReceived: m.
    self declareTemps: m temporaries pragmas: m pragmas.
    self typeOfStatements: m statements.
    (returnType notNil and: [m statements isEmpty or: [(self statementExits: m statements last) not]]) ifTrue: [
      (self assignable: TyType selfType to: returnType) ifFalse: [
        self problem: 'la méthode rend self (' , selfType printString , ') au lieu de ' , returnType printString at: (m statements isEmpty ifTrue: [m] ifFalse: [m statements last])]].
    ^self problems
  ]
  "résultat inféré d'une méthode sans type de résultat écrit : union des ^ (élargie), et self si
   elle peut finir sans ^"
  inferResultOfNode: m className: aName meta: aBoolean [
    | t |
    returns := OrderedCollection new.
    self checkMethodNode: m className: aName meta: aBoolean.
    (m statements isEmpty or: [(self statementExits: m statements last) not]) ifTrue: [returns add: TyType selfType].
    t := TyType union: returns asArray.
    ^self widen: t
  ]
  checkSequence: aSequence className: aName [
    self setClass: aName meta: false.
    self declareTemps: aSequence temporaries pragmas: aSequence pragmas.
    self typeOfStatements: aSequence statements.
    ^self problems
  ]
  "temporaires (types des pragmas <var: #t type: 'T'>, sinon inférés)"
  declareTemps: temps pragmas: pragmas [
    temps do: [:v | bindings at: v name asString put: (TyBinding name: v name asString type: nil kind: #inferred)].
    pragmas do: [:p | | d |
      d := TypeChecker partsOf: p.
      ((d includesKey: 'var:') and: [d includesKey: 'type:']) ifTrue: [| b |
        b := bindings at: (d at: 'var:') asString ifAbsent: [nil].
        b isNil
          ifTrue: [self problem: 'pas de temporaire ' , (d at: 'var:') asString at: p]
          ifFalse: [
            bindings at: b name put: (TyBinding name: b name type: (self parseType: (d at: 'type:') at: p) kind: #temp).
            facts removeKey: b name ifAbsent: [nil]]]].
    self noteDeclarations: temps kind: #temp
  ]

  "--- assignable dans le contexte"
  assignable: a to: b [ ^env isAssignable: a to: b in: ctx ]
  "type d'une valeur rangée dans une variable sans type écrit"
  widen: t [
    t isTuple ifTrue: [^t asArrayType].
    t isRef ifTrue: [
      t name = 'SmallInteger' ifTrue: [^TyType named: 'Integer'].
      (t name = 'True' or: [t name = 'False']) ifTrue: [^TyType named: 'Boolean']].
    t isUnion ifTrue: [^TyType union: (t members collect: [:m | self widen: m])].
    ^t
  ]

  "--- instructions"
  "type de la dernière instruction (nil si aucune) ; rétrécissement après une branche qui sort"
  typeOfStatements: statements [
    | t |
    t := TyType nilType.
    statements do: [:s |
      t := self typeOf: s.
      self narrowAfter: s].
    ^t
  ]
  narrowAfter: s [
    | sel cond fx |
    s isMessage ifFalse: [^self].
    sel := s selector.
    (#(#ifTrue: #ifFalse:) includes: sel) ifFalse: [^self].
    (s arguments first isBlock and: [self alwaysExits: s arguments first]) ifFalse: [^self].
    cond := self conditionFacts: s receiver.
    fx := sel == #ifTrue: ifTrue: [cond at: 2] ifFalse: [cond at: 1].
    fx keysAndValuesDo: [:k :v | facts at: k put: v]
  ]
  "le bloc (inliné) sort-il toujours ? dernière instruction ^… ou d'un type never"
  alwaysExits: aBlock [
    aBlock statements isEmpty ifTrue: [^false].
    ^self statementExits: aBlock statements last
  ]
  "l'instruction sort-elle toujours ? ^…, error:…, ou ifTrue:ifFalse: dont les deux branches sortent"
  statementExits: s [
    s isReturn ifTrue: [^true].
    s isMessage ifFalse: [^false].
    (#(#error: #subclassResponsibility #shouldNotImplement #signal #signal:) includes: s selector) ifTrue: [^true].
    (#(#ifTrue:ifFalse: #ifFalse:ifTrue: #ifNil:ifNotNil: #ifNotNil:ifNil:) includes: s selector) ifTrue: [
      ^s arguments allSatisfy: [:a | a isBlock and: [self alwaysExits: a]]].
    ^false
  ]

  "--- expressions"
  "type d'un nœud ; relevé dans la carte des types si elle est demandée (typeMapOf:in:)"
  typeOf: node [
    | t |
    t := self typeOfNode: node.
    spans isNil ifFalse: [self note: node type: t].
    ^t
  ]
  typeOfNode: node [
    node isReturn ifTrue: [^self typeOfReturn: node].
    node isAssignment ifTrue: [^self typeOfAssignment: node].
    node isVariable ifTrue: [^self typeOfVariable: node].
    node isLiteralArray ifTrue: [^self typeOfLiteralArray: node].
    node isLiteral ifTrue: [^self typeOfLiteral: node value].
    node isBrace ifTrue: [^TyType named: 'Array' args: {self widen: (TyType union: (node elements collect: [:e | self typeOf: e]))}].
    node isBlock ifTrue: [^self typeOfBlock: node expected: nil].
    node isCascade ifTrue: [^self typeOfCascade: node].
    node isMessage ifTrue: [^self typeOfMessage: node].
    ^TyType any
  ]
  typeOfLiteral: v [
    v isNil ifTrue: [^TyType nilType].
    v isSymbol ifTrue: [^TyType named: 'Symbol'].
    v isString ifTrue: [^TyType named: 'String'].
    v isInteger ifTrue: [^TyType named: 'Integer'].
    v isCharacter ifTrue: [^TyType named: 'Character'].
    (v == true or: [v == false]) ifTrue: [^TyType named: 'Boolean'].
    ^TyType named: v class name asString
  ]
  typeOfLiteralArray: node [
    | ts u |
    node isByteArray ifTrue: [^TyType named: 'ByteArray'].
    node contents isEmpty ifTrue: [^TyType named: 'Array' args: {TyType any}].
    ts := node contents collect: [:e |
      e isLiteralArray ifTrue: [self typeOfLiteralArray: e] ifFalse: [self typeOfLiteral: e value]].
    u := TyType union: ts.
    "éléments de types différents (16 au plus) : un tuple"
    (u isUnion and: [ts size <= 16]) ifTrue: [^TyTuple elements: (ts collect: [:t | t isTuple ifTrue: [t] ifFalse: [self widen: t]])].
    ^TyType named: 'Array' args: {u isTuple ifTrue: [u] ifFalse: [self widen: u]}
  ]
  typeOfVariable: node [
    | n b g |
    n := node name.
    n == #self ifTrue: [^TyType selfType].
    n == #super ifTrue: [^TyType selfType].
    n == #nil ifTrue: [^TyType nilType].
    (n == #true or: [n == #false]) ifTrue: [^TyType named: 'Boolean'].
    n == #thisContext ifTrue: [^TyType any].
    (facts includesKey: n asString) ifTrue: [^facts at: n asString].
    b := bindings at: n asString ifAbsent: [nil].
    (b isNil and: [strict == true and: [self isUntypedIvar: n]]) ifTrue: [self strictIvar: n at: node].
    (b isNil and: [env typeFacts notNil and: [self isUntypedIvar: n]]) ifTrue: [
      (self factIvarType: n) ifNotNil: [:t | env stats isNil ifFalse: [env stats note: #ivar type: t]. ^t]].
    env stats isNil ifFalse: [
      (b notNil and: [b kind == #ivar]) ifTrue: [env stats note: #ivar type: b type].
      (b isNil and: [self isUntypedIvar: n]) ifTrue: [env stats note: #ivar type: TyType any]].
    (b notNil and: [b kind == #ivar]) ifTrue: [^self ivarReadType: b].
    b isNil ifFalse: [^(b kind == #inferred and: [b declared isNil]) ifTrue: [TyType any] ifFalse: [b type]].
    n == #Transcript ifTrue: [^TyType named: 'TextCollector'].
    "do-it du Workspace : variables de la session, type de leur valeur"
    (liveValues notNil and: [liveValues includesKey: n asString]) ifTrue: [^TyType ofValue: (liveValues at: n asString)].
    (liveGlobals == true and: [n first isLowercase and: [Smalltalk includesKey: n asSymbol]]) ifTrue: [^TyType ofValue: (Smalltalk at: n asSymbol)].
    "une classe connue de l'environnement (vivante, ou déclarée par le texte vérifié)"
    (n first isUppercase and: [(env classInfo: n asString) notNil]) ifTrue: [^TyMeta of: (TyRef name: n asString args: #())].
    (self componentRefType: n) ifNotNil: [:t | ^t].
    ^TyType any
  ]
  "mode strict (<typeStrict>, env strict: / strictPackage:) : pas de any implicite dans les
   arguments, le résultat et les variables d'instance ; any écrit reste permis"
  checkStrict: m sig: sig meta: aBoolean [
    | c r |
    sig isNil ifTrue: [
      m argumentNames do: [:a | self problem: 'strict : argument ' , a asString , ' sans type (any implicite)' at: m].
      c := self liveClass.
      r := c isNil ifTrue: [nil] ifFalse: [env inferredResultOf: m selector in: c].
      "un constructeur reconnu rend une instance (le nil, #496)"
      ((r isNil or: [r isAny]) and: [(aBoolean and: [self isInstanceConstructor: m]) not]) ifTrue: [
        self problem: 'strict : résultat sans type (any implicite)' at: m]]
  ]
  isInstanceConstructor: m [
    | c cm |
    c := env liveClassNamed: className.
    c isNil ifTrue: [^false].
    cm := c class compiledMethodAt: m selector ifAbsent: [nil].
    cm isNil ifTrue: [^false].
    ^env initCensus returnsInstance: cm for: c
  ]
  "le nil, étapes 3 et 4 (#498, #499) : dans une classe <initStrict>, une variable déclarée sans
   | nil que les constructeurs n'affectent pas tous (ou une classe sans constructeur reconnu), ou
   paresseuse (lue ici directement, pas par son accesseur), peut être nil quand on la lit : T | nil
   (une affectation ou un test plus haut dans la méthode la rétrécit, comme pour un temporaire) ;
   <lateInit:> la fait lire comme T"
  ivarReadType: b [
    | t |
    t := b type.
    (meta == true or: [t isAny or: [t includesNil]]) ifTrue: [^t].
    (env isInitStrict: className) ifFalse: [^t].
    (self ivarProven: b name) ifTrue: [^t].
    ^TyType union: {t. TyType nilType}
  ]
  ivarProven: n [
    | c census |
    provenIvars isNil ifTrue: [provenIvars := Dictionary new].
    ^provenIvars at: n asString ifAbsentPut: [
      (env isLateInit: n in: className)
        ifTrue: [true]
        ifFalse: [
          c := env liveClassNamed: className.
          c isNil
            ifTrue: [true]
            ifFalse: [
              census := env initCensus.
              census depEnv: env.
              [(census isLazy: n in: c) not and: [(census provenOf: c) includes: n asString]] ensure: [census depEnv: nil]]]]
  ]
  "le nil, étape 2 (#497) : un constructeur (méthode de classe reconnue, InitCensus) d'une classe
   <initStrict> affecte sur tous ses chemins chaque variable déclarée sans | nil, sauf <lateInit:> et
   les variables paresseuses (lues par leur accesseur) ; classe vivante, méthode compilée en place"
  checkInitOf: m [
    | c k census cm |
    c := env liveClassNamed: className.
    c isNil ifTrue: [^self].
    k := c class.
    cm := k compiledMethodAt: m selector ifAbsent: [nil].
    cm isNil ifTrue: [^self].
    census := env initCensus.
    census depEnv: env.
    [(census isConstructor: cm for: c) ifFalse: [^self].
     (census unassignedBy: cm for: c) do: [:x | | t |
       t := env declaredIvarType: x in: c.
       (t notNil and: [t isAny not and: [t includesNil not and: [(env isLateInit: x in: className) not and: [(census isLazy: x in: c) not]]]]) ifTrue: [
         self problem: 'initialisation : ' , x , ' n''est pas affecté par ' , c name , ' class>>' , m selector at: m]]]
      ensure: [census depEnv: nil]
  ]
  strictIvar: n at: node [
    strict == true ifFalse: [^self].
    strictIvars isNil ifTrue: [strictIvars := Set new].
    (strictIvars includes: n asString) ifTrue: [^self].
    strictIvars add: n asString.
    self problem: 'strict : variable d''instance ' , n asString , ' sans type (any implicite)' at: node
  ]
  "variable d'instance (côté instance) de la classe vérifiée, vivante, sans type déclaré (mesures
   seulement)"
  isUntypedIvar: n [ ^self instVarNames includes: n asString ]
  "classe vivante vérifiée (nil sinon)"
  liveClass [
    | c |
    className isNil ifTrue: [^nil].
    c := env liveClassNamed: className.
    c isNil ifTrue: [^nil].
    ^meta == true ifTrue: [c class] ifFalse: [c]
  ]
  "base de faits : argument i de la méthode vérifiée, variable d'instance non déclarée"
  factArgType: i of: m [
    | c |
    env typeFacts isNil ifTrue: [^nil].
    c := self liveClass.
    c isNil ifTrue: [^nil].
    ^env factArgType: i selector: m selector class: c
  ]
  factIvarType: n [
    | c |
    env typeFacts isNil ifTrue: [^nil].
    c := self liveClass.
    c isNil ifTrue: [^nil].
    ^env factIvarType: n asString class: c
  ]
  "composites (83-composite.st) : dans un composant, local est le composant ; dans un composite, un
   nom d'emplacement est son composant (receveur seulement : ses envois vont aux méthodes du
   composant) ; nil sinon"
  componentRefType: n [
    | c comp |
    (className isNil or: [meta == true]) ifTrue: [^nil].
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    (c isKindOf: Behavior) ifFalse: [^nil].
    (n == #local and: [(c respondsTo: #isComponentClass) and: [c isComponentClass]]) ifTrue: [^TyRef name: className args: #()].
    ((c respondsTo: #isComposite) and: [c isComposite]) ifFalse: [^nil].
    comp := c layout componentAt: n.
    ^comp isNil ifTrue: [nil] ifFalse: [TyRef name: comp name asString args: #()]
  ]
  typeOfReturn: node [
    | t |
    t := returnType isNil ifTrue: [self typeOf: node value] ifFalse: [self typeOf: node value expected: returnType].
    "inférence du résultat (inferResultOf:in:env:) : types des ^ relevés"
    returns isNil ifFalse: [returns add: t].
    (returnType notNil and: [(self assignable: t to: returnType) not]) ifTrue: [
      self problem: 'résultat ' , t printString , ' : ' , returnType printString , ' attendu' at: node].
    ^TyType never
  ]
  typeOfAssignment: node [
    | name b t |
    name := node variable name asString.
    b := bindings at: name ifAbsent: [nil].
    "v := [… v …] : dans le bloc (exécuté plus tard), v est le bloc lui-même (bloc récursif), pas sa
     valeur d'avant"
    (node value isBlock and: [b notNil and: [b kind == #inferred]]) ifTrue: [facts at: name put: TyType any].
    t := (b notNil and: [b declared notNil]) ifTrue: [self typeOf: node value expected: b declared] ifFalse: [self typeOf: node value].
    assigned add: name.
    spans isNil ifFalse: [self note: node variable type: t].
    "variable sans type connu (variable d'instance non annotée) : l'affectation efface son rétrécissement"
    b isNil ifTrue: [
      (strict == true and: [self isUntypedIvar: name]) ifTrue: [self strictIvar: name at: node].
      facts removeKey: name ifAbsent: [nil]. ^t].
    b kind == #inferred
      ifTrue: [
        "temporaire sans type écrit : son type est l'union (élargie) de ses affectations, comme un let
         TypeScript sans valeur initiale ; la dernière affectation vaut jusqu'à la suivante. En mode
         strict seulement, la première affectation non nil fixe le type et une affectation d'un autre
         type est signalée (hors mode strict : 104 signalements classés à la main, aucun vrai problème)"
        env stats isNil ifFalse: [env stats note: #temp type: t].
        t isNever ifFalse: [
          "self rangé dans une variable : la classe (la variable peut ensuite recevoir une autre
           instance de la classe)"
          t isSelfType ifTrue: [t := selfType].
          strict == true ifTrue: [self checkFixed: b with: t at: node].
          b declared: (b declared isNil ifTrue: [self widen: t] ifFalse: [TyType union: {b declared. self widen: t}]).
          facts at: name put: (self widen: t)]]
      ifFalse: [
        (self assignable: t to: b declared)
          ifTrue: [facts at: name put: (self narrow: b declared to: t)]
          ifFalse: [
            self problem: name , ' := ' , t printString , ' : ' , b declared printString , ' attendu' at: node.
            facts removeKey: name ifAbsent: [nil]]].
    ^t
  ]
  checkFixed: b with: t at: node [
    | w nonNil |
    (t isAny or: [t isUnknown]) ifTrue: [^self].
    w := self widen: t.
    nonNil := w withoutNil.
    nonNil isNever ifTrue: [^self].
    b fixed isNil ifTrue: [^b fixed: nonNil line: node line].
    (self assignable: nonNil to: b fixed) ifFalse: [
      self problem: b name , ' := ' , w printString , ' : ' , b fixed printString ,
        ' attendu (type fixé par la première affectation, ligne ' , b fixedLine printString , ')' at: node]
  ]
  "type d'une variable écrite après l'affectation d'une valeur de type t : une union écrite se réduit
   aux membres qui acceptent la valeur ; sinon le type écrit (garde ses arguments génériques)"
  narrow: declared to: t [
    | keep |
    (t isAny or: [t isNever]) ifTrue: [^declared].
    declared isUnion ifFalse: [^declared].
    keep := declared members select: [:m | t members anySatisfy: [:x | self assignable: x to: m]].
    ^keep isEmpty ifTrue: [declared] ifFalse: [TyType union: keep]
  ]
  "type d'une expression là où un type est attendu (un bloc littéral prend les types d'arguments)"
  typeOf: node expected: aType [
    (node isBlock and: [aType notNil and: [aType isBlockType]]) ifTrue: [^self typeOfBlock: node expected: aType].
    ^self typeOf: node
  ]
  "bloc : types des arguments (pragmas, sinon attendus, sinon any), résultat (dernière instruction)"
  typeOfBlock: node expected: aType [
    | argTypes saved r declaredResult |
    saved := self saveScope.
    argTypes := node argumentNames collect: [:a | TyType any].
    (aType notNil and: [aType numArgs = node numArgs]) ifTrue: [argTypes := aType args copy].
    (aType notNil and: [aType numArgs ~= node numArgs]) ifTrue: [
      self problem: 'bloc à ' , node numArgs printString , ' argument(s) : ' , aType numArgs printString , ' attendu(s) (' , aType printString , ')' at: node].
    declaredResult := nil.
    node body pragmas do: [:p | | d |
      d := TypeChecker partsOf: p.
      ((d includesKey: 'arg:') and: [d includesKey: 'type:']) ifTrue: [| i |
        i := node argumentNames indexOf: (d at: 'arg:') asSymbol.
        i = 0
          ifTrue: [self problem: 'pas d''argument ' , (d at: 'arg:') asString at: p]
          ifFalse: [| t | t := self parseType: (d at: 'type:') at: p.
            (aType notNil and: [aType numArgs = node numArgs and: [(self assignable: (aType args at: i) to: t) not]]) ifTrue: [
              self problem: 'argument ' , (d at: 'arg:') asString , ' : ' , t printString , ' ne reçoit pas ' , (aType args at: i) printString at: p].
            argTypes at: i put: t]].
      (d includesKey: 'returns:') ifTrue: [declaredResult := self parseType: (d at: 'returns:') at: p]].
    node argumentNames doWithIndex: [:a :i | bindings at: a asString put: (TyBinding name: a asString type: (argTypes at: i) kind: #arg). facts removeKey: a asString ifAbsent: [nil]].
    self noteDeclarations: node arguments kind: #blockArg.
    self declareTemps: node temporaries pragmas: node body pragmas.
    r := self typeOfStatements: node statements.
    declaredResult isNil ifFalse: [
      (self assignable: r to: declaredResult) ifFalse: [self problem: 'bloc : résultat ' , r printString , ' : ' , declaredResult printString , ' attendu' at: node].
      r := declaredResult].
    (aType notNil and: [aType isBlockType and: [(self assignable: r to: aType result) not]]) ifTrue: [
      self problem: 'bloc : résultat ' , r printString , ' : ' , aType result printString , ' attendu' at: node].
    self restoreScope: saved.
    ^TyBlock args: argTypes result: r
  ]
  "portée sauvée / rétablie autour d'un bloc ; les variables affectées dedans perdent leur
   rétrécissement"
  "(Dictionary>>copy partage le stockage : vraie copie)"
  copyOf: aDictionary [ | d | d := Dictionary new: aDictionary size * 2 + 4. aDictionary keysAndValuesDo: [:k :v | d at: k put: v]. ^d ]
  saveScope [ ^{self copyOf: bindings. self copyOf: facts. assigned size} ]
  "après le bloc, une variable affectée dedans vaut l'union de son type d'avant et de sa dernière
   valeur dans le bloc (la branche a pu ne pas s'exécuter)"
  restoreScope: saved [ ^self restoreScope: saved exact: false ]
  "exact : le bloc a été exécuté en entier (une des deux branches d'un ifTrue:ifFalse:) : une
   variable affectée dedans vaut sa dernière valeur, sans l'union avec son type d'avant"
  restoreScope: saved exact: exact [
    | inner innerFacts innerBindings before |
    inner := (assigned copyFrom: (saved at: 3) + 1 to: assigned size) asArray.
    innerFacts := facts.
    innerBindings := bindings.
    bindings := saved at: 1.
    facts := saved at: 2.
    "branche exécutée en entier : son état de fin vaut (rétrécissements compris), sauf ses propres
     variables (temporaires et argument du bloc)"
    exact ifTrue: [
      facts := Dictionary new.
      innerFacts keysAndValuesDo: [:k :v |
        ((innerBindings includesKey: k) and: [(bindings includesKey: k) not]) ifFalse: [facts at: k put: v]].
      ^self].
    inner do: [:n | | b |
      b := bindings at: n ifAbsent: [nil].
      before := facts at: n ifAbsent: [b isNil ifTrue: [nil] ifFalse: [b declared]].
      ((innerFacts includesKey: n) and: [exact or: [before notNil]])
        ifTrue: [facts at: n put: (exact ifTrue: [innerFacts at: n] ifFalse: [TyType union: {before. innerFacts at: n}])]
        ifFalse: [facts removeKey: n ifAbsent: [nil]]]
  ]
  "bloc inliné (branche, corps de boucle) : rétrécissement donné, mêmes variables"
  typeOfInlined: node facts: someFacts [
    | saved r exact |
    exact := exactNext == true.
    exactNext := false.
    node isBlock ifFalse: [^self typeOfSend: #value receiverType: (self typeOf: node) args: #() at: node].
    saved := self saveScope.
    someFacts keysAndValuesDo: [:k :v | facts at: k put: v].
    self declareTemps: node temporaries pragmas: node body pragmas.
    r := self typeOfStatements: node statements.
    self restoreScope: saved exact: exact.
    ^r
  ]
  "les deux branches d'un ifTrue:ifFalse: ou d'un ifNil:ifNotNil: : chacune part de l'état d'avant
   (pas de la fin de l'autre) et garde sa fin exacte ; après, l'union des fins des branches qui ne
   sortent pas toujours (une variable sans fait dans l'une n'en a plus). aBlock rend le type d'une
   branche, son argument et son indice"
  branches: args do: aBlock [
    | start ends ts |
    start := self copyOf: facts.
    ends := OrderedCollection new.
    ts := OrderedCollection new.
    args doWithIndex: [:a :i |
      facts := self copyOf: start.
      exactNext := true.
      ts add: (aBlock value: a value: i).
      exactNext := false.
      (a isBlock and: [self alwaysExits: a]) ifFalse: [ends add: facts]].
    ends isEmpty
      ifTrue: [facts := start]
      ifFalse: [
        facts := ends first.
        (ends copyFrom: 2 to: ends size) do: [:e |
          facts keys do: [:k |
            (e includesKey: k)
              ifTrue: [facts at: k put: (TyType union: {facts at: k. e at: k})]
              ifFalse: [facts removeKey: k]]]].
    ^ts
  ]
  typeOfCascade: node [
    | r t |
    r := self typeOf: node receiver.
    t := r.
    node messages do: [:m | t := self typeOfSend: m selector receiverType: r args: m arguments at: m].
    ^t
  ]

  "--- envois"
  typeOfMessage: node [
    | sel r t b |
    sel := node selector.
    "sélecteurs en ligne (ifTrue:, and:, whileTrue:, to:do:, ifNil:…) : tous commencent par i, a, o,
     w ou t ; les autres envois ne passent pas par les tests"
    ('iaowt' includes: sel first) ifTrue: [
      (#(#ifTrue: #ifFalse: #ifTrue:ifFalse: #ifFalse:ifTrue:) includes: sel) ifTrue: [^self typeOfIf: node].
      (#(#and: #or:) includes: sel) ifTrue: [^self typeOfAndOr: node].
      (#(#whileTrue: #whileFalse: #whileTrue #whileFalse) includes: sel) ifTrue: [(node receiver isBlock) ifTrue: [^self typeOfWhile: node]].
      (#(#to:do: #to:by:do:) includes: sel) ifTrue: [node arguments last isBlock ifTrue: [^self typeOfToDo: node]].
      (#(#ifNil: #ifNotNil: #ifNil:ifNotNil: #ifNotNil:ifNil:) includes: sel) ifTrue: [^self typeOfIfNil: node]].
    ((sel == #match: or: [sel == #match:otherwise:]) and: [node arguments first isBrace]) ifTrue: [^self typeOfMatch: node].
    node isSuperSend ifTrue: [^self typeOfSuperSend: node].
    r := self typeOf: node receiver.
    t := self typeOfSend: sel receiverType: r args: node arguments at: node.
    r isTuple ifTrue: [t := self tupleElementOf: r send: sel args: node arguments ifNone: [t]].
    t := self decodedTypeOf: node ifNone: [t].
    "receveur any : borné par les messages qu'il reçoit dans la méthode"
    (r isAny and: [t isAny and: [node receiver isVariable]]) ifTrue: [
      b := self receivedResultOf: sel for: node receiver name.
      b isNil ifFalse: [t := b]].
    env stats isNil ifFalse: [env stats note: #receiver type: r. env stats note: #send type: t].
    ^t
  ]
  "décodage par un type écrit (types valeurs 8) : « 'T' asType decode: d » (fromJson:, fromWire:) est
   de type T, « 'T' asType fromCsv: s » de type Array<T> : un type fourni (TypeProvider) donne
   tout de suite l'accès typé et la complétion"
  decodedTypeOf: node ifNone: aBlock [
    | rcv lit t |
    (#(#decode: #fromJson: #fromCsv: #fromWire:) includes: node selector) ifFalse: [^aBlock value].
    rcv := node receiver.
    (rcv isMessage and: [rcv selector == #asType and: [rcv receiver isLiteral and: [rcv receiver isLiteralArray not]]]) ifFalse: [^aBlock value].
    lit := rcv receiver value.
    lit isString ifFalse: [^aBlock value].
    t := [TypeParser parse: lit] on: Error do: [:e | e return: nil].
    t isNil ifTrue: [^aBlock value].
    node selector == #fromCsv: ifTrue: [^TyRef name: 'Array' args: {t}].
    ^t
  ]
  "filtrage par type (types valeurs 5, 84-typesvaluesmatch.st) : chaque branche « 'T' -> [:x | …] »
   donne à x le type du receveur restreint à T ; un receveur de type connu dont un membre n'est
   couvert par aucune branche (sans otherwise:) : filtrage non exhaustif"
  typeOfMatch: node [
    | r results branchTypes all |
    r := self typeOf: node receiver.
    results := OrderedCollection new.
    branchTypes := OrderedCollection new.
    all := true.
    node arguments first elements do: [:e |
      ((e isMessage and: [e selector == #->]) and: [e arguments first isBlock and: [(self matchKeyType: e receiver) notNil]])
        ifTrue: [| t blk |
          t := self matchKeyType: e receiver.
          branchTypes add: t.
          blk := e arguments first.
          results add: (self typeOfBlock: blk expected: (TyBlock args: (blk numArgs = 0 ifTrue: [#()] ifFalse: [{self restrict: r to: t}]) result: TyType any)) result]
        ifFalse: [all := false. self typeOf: e. results add: TyType any]].
    node arguments size > 1
      ifTrue: [| o |
        o := node arguments last.
        results add: (o isBlock
          ifTrue: [(self typeOfBlock: o expected: (TyBlock args: (o numArgs = 0 ifTrue: [#()] ifFalse: [{r}]) result: TyType any)) result]
          ifFalse: [self typeOf: o. TyType any])]
      ifFalse: [
        (all and: [r isAny not and: [r isUnknown not]]) ifTrue: [| missing |
          missing := r members reject: [:m | branchTypes anySatisfy: [:t | self assignable: m to: t]].
          missing isEmpty ifFalse: [
            self problem: 'filtrage non exhaustif : ' , (TyType union: missing) printString , ' sans branche (' , r printString , ')' at: node]]].
    ^TyType union: results
  ]
  "type d'une clé de branche : texte littéral (le type écrit), nil, nom d'une classe ; nil sinon"
  matchKeyType: k [
    | g |
    (k isLiteral and: [k value isString]) ifTrue: [^self parseType: k value at: k].
    (k isLiteral and: [k value isNil]) ifTrue: [^TyType coerce: 'nil'].
    k isVariable ifFalse: [^nil].
    k name asString = 'nil' ifTrue: [^TyType coerce: 'nil'].
    g := env liveClassNamed: k name asString.
    ^g isNil ifTrue: [nil] ifFalse: [TyRef name: g name asString args: #()]
  ]
  "r restreint aux membres assignables à t (t si aucun, ou si r est inconnu)"
  restrict: r to: t [
    | ms |
    (r isAny or: [r isUnknown]) ifTrue: [^t].
    ms := r members select: [:m | self assignable: m to: t].
    ^ms isEmpty ifTrue: [t] ifFalse: [TyType union: ms]
  ]
  "élément d'un tuple : at: d'un indice littéral, first, last"
  tupleElementOf: r send: sel args: args ifNone: aBlock [
    | i |
    sel == #first ifTrue: [^r elements first].
    sel == #last ifTrue: [^r elements last].
    (sel == #at: and: [args first isLiteral and: [args first isLiteralArray not]]) ifTrue: [
      i := args first value.
      (i isInteger and: [i between: 1 and: r elements size]) ifTrue: [^r elements at: i]].
    ^aBlock value
  ]
  "sélecteurs envoyés à chaque variable de la méthode (cascades comprises)"
  noteReceived: m [
    received := Dictionary new.
    receivedMemo := nil.
    m allNodes do: [:n |
      (n isMessage and: [n receiver notNil and: [n receiver isVariable]]) ifTrue: [| v |
        v := n receiver name.
        (#(#self #super #nil #true #false #thisContext) includes: v) ifFalse: [
          (received at: v asString ifAbsentPut: [Set new]) add: n selector]]]
  ]
  "résultat de sel pour un receveur de type inconnu, d'après les classes qui comprennent tous les
   messages qu'il reçoit (au plus 4 implémentations de sel ; self = ces classes) ; nil sinon"
  receivedResultOf: sel for: aName [
    | memo r |
    received isNil ifTrue: [^nil].
    "les messages reçus par une variable sont fixes dans la méthode : un résultat par variable et
     par sélecteur"
    receivedMemo isNil ifTrue: [receivedMemo := Dictionary new].
    memo := receivedMemo at: aName asString ifAbsentPut: [IdentityDictionary new].
    r := memo at: sel ifAbsent: [memo at: sel put: ((self computeReceivedResultOf: sel for: aName) ifNil: [#none])].
    ^r == #none ifTrue: [nil] ifFalse: [r]
  ]
  computeReceivedResultOf: sel for: aName [
    | sels cands defs t roots |
    sels := received at: aName asString ifAbsent: [nil].
    sels isNil ifTrue: [^nil].
    cands := env classesUnderstandingAll: sels.
    (cands isNil or: [cands isEmpty]) ifTrue: [^nil].
    defs := Set new.
    cands do: [:k | | d | d := k whichClassIncludesSelector: sel. d isNil ifFalse: [defs add: d]].
    (defs isEmpty or: [defs size > 4]) ifTrue: [^nil].
    "les implémentations candidates doivent s'accorder sur un même type de résultat (size →
     Integer partout) : sinon (not de Boolean et d'OutlineQuery) le receveur reste inconnu"
    t := nil.
    defs do: [:d | | r |
      r := self widen: (env inferredResultOf: sel in: d).
      t isNil ifTrue: [t := r] ifFalse: [t = r ifFalse: [t := TyType any]]].
    (t isNil or: [t isAny]) ifTrue: [^nil].
    (t members anySatisfy: [:x | x isSelfType]) ifTrue: [
      roots := cands reject: [:k | cands anySatisfy: [:o | o ~~ k and: [k inheritsFrom: o]]].
      (roots size > 4 or: [roots anySatisfy: [:k | k isMeta]]) ifTrue: [^nil].
      t := TyType union: ((t members reject: [:x | x isSelfType]) asArray ,
        (roots collect: [:k | TyRef name: k name asString args: #()]) asArray)].
    ^t
  ]
  "envoi à super : cherché dans la superclasse, self reste la classe en cours"
  typeOfSuperSend: node [
    | st sig argTypes |
    st := self superType.
    st isAny ifTrue: [node arguments do: [:a | self typeOf: a]. ^TyType any].
    sig := env sigFor: node selector onClass: st subclasses: false selfAs: (meta ifTrue: [selfType] ifFalse: [TyType selfType]).
    sig isNil ifTrue: [
      self problem: st printString , ' ne comprend pas #' , node selector at: node.
      node arguments do: [:a | self typeOf: a].
      ^TyType any].
    sig isGeneric
      ifTrue: [argTypes := self genericArgs: node arguments sig: sig. sig := env instantiate: sig with: (self bindingsFor: sig args: argTypes)]
      ifFalse: [argTypes := (1 to: node arguments size) collect: [:i | self typeOf: (node arguments at: i) expected: (sig args at: i)]].
    1 to: node arguments size do: [:i |
      (self assignable: (argTypes at: i) to: (sig args at: i)) ifFalse: [
        self problem: 'argument ' , i printString , ' de #' , node selector , ' : ' , (argTypes at: i) printString , ' au lieu de ' , (sig args at: i) printString at: (node arguments at: i)]].
    ^sig result
  ]
  superType [
    | info |
    info := env classInfo: className.
    (info isNil or: [info superRef isNil]) ifTrue: [^TyType any].
    ^meta ifTrue: [TyMeta of: info superRef] ifFalse: [info superRef]
  ]
  describe: t [ ^t isSelfType ifTrue: ['self (' , selfType printString , ')'] ifFalse: [t printString] ]
  "envoi de sel à une valeur de type r : compris par chaque membre, arguments, résultat"
  typeOfSend: sel receiverType: r args: argNodes at: node [
    | sigs results ok argTypes |
    "== : envoi spécial jamais cherché (comparaison d'identité), compris de tout objet, même d'un
     mandataire sans superclasse ; son argument est vu pour ses propres problèmes"
    sel == #== ifTrue: [argNodes do: [:x | self typeOf: x]. ^TyRef name: 'Boolean' args: #()].
    (r isBlockType and: [#(#value #value: #value:value: #value:value:value: #value:value:value:value:) includes: sel]) ifTrue: [
      ^self typeOfBlockValue: r args: argNodes at: node].
    (self farTargetOf: r selector: sel) ifNotNil: [:t | ^self typeOfFarSend: sel target: t args: argNodes at: node].
    sigs := OrderedCollection new.
    ok := true.
    r isAny ifFalse: [
      r members do: [:m | | s |
        "nil strict : seulement les messages déclarés pour nil (isNil, ifNil:, printString…)"
        s := m isNilType
          ifTrue: [env declaredSigFor: sel onClass: (TyRef name: 'UndefinedObject' args: #())]
          ifFalse: [env sigFor: sel on: m in: ctx].
        s isNil
          ifTrue: [
            ok := false.
            (m isNilType and: [r isUnion])
              ifTrue: [self problem: '#' , sel , ' envoyé à une valeur peut-être nil (' , r printString , ')' at: node]
              ifFalse: [self problem: (self describe: m) , ' ne comprend pas #' , sel at: node]]
          ifFalse: [sigs add: s]]].
    (sigs anySatisfy: [:s | s isGeneric]) ifTrue: [
      argTypes := self genericArgs: argNodes sig: (sigs detect: [:s | s isGeneric]).
      sigs := sigs collect: [:s | s isGeneric ifTrue: [env instantiate: s with: (self bindingsFor: s args: argTypes)] ifFalse: [s]]]
    ifFalse: [
      argTypes := (1 to: argNodes size) collect: [:i | | expected |
        expected := sigs isEmpty ifTrue: [nil] ifFalse: [(sigs first args at: i) ifNil: [nil]].
        self typeOf: (argNodes at: i) expected: expected]].
    sigs do: [:s |
      1 to: argNodes size do: [:i |
        (self assignable: (argTypes at: i) to: (s args at: i)) ifFalse: [
          self problem: 'argument ' , i printString , ' de #' , sel , ' : ' , (argTypes at: i) printString , ' au lieu de ' , (s args at: i) printString at: (argNodes at: i)]]].
    (r isAny or: [sigs isEmpty]) ifTrue: [^TyType any].
    results := sigs collect: [:s | s result].
    ^TyType union: results
  ]
  "--- envois lointains (épique #258, étape 6). Un mandataire typé par ce qu'il désigne
   (EventualRef<T>, FarRef<T>, LightRef<T>, Promise<T>) transmet ce qu'il ne comprend pas : un tel
   envoi est vérifié contre la signature de T (sélecteur inconnu, argument contraire) et rend une
   promesse du résultat, Promise<R> (une promesse de promesse est une promesse : chaînage). Les
   messages du mandataire lui-même (then:, wait, printString…) gardent les leurs ; sans type désigné
   (T absent ou any) : rien de vérifié, Promise<any>."
  farTargetOf: r selector: sel [
    | c |
    (r isRef and: [r args size <= 1 and: [#('EventualRef' 'FarRef' 'LightRef' 'Promise') includes: r name]]) ifFalse: [^nil].
    c := TypeEnvironment classNamed: r.
    (c canUnderstand: sel) ifTrue: [^nil].
    ^r args isEmpty ifTrue: [TyType any] ifFalse: [r args first]
  ]
  typeOfFarSend: sel target: t args: argNodes at: node [
    | rt |
    (t isAny or: [t isUnknown]) ifTrue: [
      argNodes do: [:a | self typeOf: a].
      ^TyRef name: 'Promise' args: {TyType any}].
    rt := self typeOfSend: sel receiverType: t args: argNodes at: node.
    ^TyRef name: 'Promise' args: {self promisedTypeOf: rt}
  ]
  "type promis par une valeur (celui de la promesse qu'elle est, ou elle-même)"
  promisedTypeOf: t [
    (t isRef and: [t name = 'Promise']) ifTrue: [^t args isEmpty ifTrue: [TyType any] ifFalse: [self promisedTypeOf: t args first]].
    ^t
  ]
  "arguments d'un envoi générique : les autres d'abord (liaisons), puis les blocs littéraux avec les
   types attendus en partie liés (leur résultat lie le reste)"
  genericArgs: argNodes sig: aSig [
    | types names b |
    names := aSig paramNames.
    types := Array new: argNodes size.
    b := Dictionary new.
    1 to: argNodes size do: [:i | | n |
      n := argNodes at: i.
      n isBlock ifFalse: [
        types at: i put: (self typeOf: n expected: (aSig args at: i)).
        env infer: (types at: i) against: (aSig args at: i) params: names into: b]].
    1 to: argNodes size do: [:i | | n expected |
      n := argNodes at: i.
      n isBlock ifTrue: [
        expected := env partial: (aSig args at: i) params: names with: b.
        "un résultat encore libre n'est pas vérifié"
        (expected isBlockType and: [(aSig args at: i) isBlockType]) ifTrue: [
          expected := TyBlock args: expected args result: (self freeResult: (aSig args at: i) result params: names bindings: b)].
        types at: i put: (self typeOf: n expected: expected).
        env infer: (types at: i) against: (aSig args at: i) params: names into: b]].
    ^types
  ]
  freeResult: f params: names bindings: b [
    (f isRef and: [f args isEmpty and: [(names includes: f name) and: [(b includesKey: f name) not]]]) ifTrue: [^TyType any].
    ^env partial: f params: names with: b
  ]
  bindingsFor: aSig args: argTypes [
    | b |
    b := Dictionary new.
    1 to: argTypes size do: [:i | env infer: (argTypes at: i) against: (aSig args at: i) params: aSig paramNames into: b].
    ^b
  ]
  typeOfBlockValue: r args: argNodes at: node [
    | argTypes |
    argNodes size = r numArgs ifFalse: [
      self problem: 'bloc ' , r printString , ' appelé avec ' , argNodes size printString , ' argument(s)' at: node.
      argNodes do: [:a | self typeOf: a].
      ^r result].
    argTypes := argNodes collect: [:a | self typeOf: a].
    argTypes doWithIndex: [:t :i |
      (self assignable: t to: (r args at: i)) ifFalse: [
        self problem: 'argument ' , i printString , ' du bloc : ' , t printString , ' au lieu de ' , (r args at: i) printString at: (argNodes at: i)]].
    ^r result
  ]
  checkCondition: aType at: node [
    (self assignable: aType to: (TyType named: 'Boolean')) ifFalse: [self problem: 'condition ' , aType printString , ' : Boolean attendu' at: node]
  ]
  typeOfIf: node [
    | cond rt sel ts f |
    sel := node selector.
    rt := self typeOf: node receiver.
    self checkCondition: rt at: node receiver.
    cond := self conditionFacts: node receiver.
    ts := OrderedCollection new.
    f := (sel == #ifTrue: or: [sel == #ifTrue:ifFalse:]) ifTrue: [#(1 2)] ifFalse: [#(2 1)].
    node arguments size = 2 ifTrue: [
      ^TyType union: (self branches: node arguments do: [:a :i | self typeOfInlined: a facts: (cond at: (f at: i))])].
    "une seule branche (le nil, #498) : l'autre est vide et part des faits de la condition inverse ;
     après, l'union des deux fins, comme pour ifTrue:ifFalse: (x isNil ifTrue: [x := e] : x vaut
     l'union de e et de x sans nil)"
    (node arguments size = 1 and: [node arguments first isBlock]) ifTrue: [| start ends |
      start := self copyOf: facts.
      ends := OrderedCollection new.
      exactNext := true.
      ts add: (self typeOfInlined: node arguments first facts: (cond at: (f at: 1))).
      exactNext := false.
      (self alwaysExits: node arguments first) ifFalse: [ends add: facts].
      facts := self copyOf: start.
      (cond at: (f at: 2)) keysAndValuesDo: [:k :v | facts at: k put: v].
      ends add: facts.
      facts := ends first.
      (ends copyFrom: 2 to: ends size) do: [:e |
        facts keys do: [:k |
          (e includesKey: k)
            ifTrue: [facts at: k put: (TyType union: {facts at: k. e at: k})]
            ifFalse: [facts removeKey: k]]].
      ts add: TyType nilType.
      ^TyType union: ts].
    node arguments doWithIndex: [:a :i | ts add: (self typeOfInlined: a facts: (cond at: (f at: i)))].
    node arguments size = 1 ifTrue: [ts add: TyType nilType].
    ^TyType union: ts
  ]
  typeOfAndOr: node [
    | cond rt |
    rt := self typeOf: node receiver.
    self checkCondition: rt at: node receiver.
    cond := self conditionFacts: node receiver.
    self checkCondition: (self typeOfInlined: node arguments first facts: (cond at: (node selector == #and: ifTrue: [1] ifFalse: [2]))) at: node arguments first.
    ^TyType named: 'Boolean'
  ]
  "boucle en ligne (aNode) : un tour voit ce que le tour précédent a affecté. Si la boucle affecte une
   variable d'avant elle : un passage silencieux (problèmes, déclarations relevées et statistiques
   remis), dont la fin (l'entrée unie à la fin d'un tour) est l'entrée du vrai passage ; dans un
   passage silencieux, une boucle imbriquée n'est vue qu'une fois (coût linéaire)"
  loop: aBlock over: aNode [
    | np nd st outer |
    quiet == true ifTrue: [^aBlock value].
    outer := false.
    aNode nodesDo: [:n | (outer not and: [n isAssignment and: [bindings includesKey: n variable name asString]]) ifTrue: [outer := true]].
    outer ifFalse: [^aBlock value].
    np := problems size. nd := decls isNil ifTrue: [0] ifFalse: [decls size]. st := env stats.
    quiet := true. env stats: nil.
    [aBlock value] ensure: [quiet := false. env stats: st].
    [problems size > np] whileTrue: [problems removeLast].
    decls isNil ifFalse: [[decls size > nd] whileTrue: [decls removeLast]].
    ^aBlock value
  ]
  typeOfWhile: node [ ^self loop: [self typeOfWhileOnce: node] over: node ]
  typeOfWhileOnce: node [
    | cond rt c |
    rt := self typeOfInlined: node receiver facts: Dictionary new.
    (#(#whileTrue: #whileFalse:) includes: node selector) ifTrue: [
      self checkCondition: rt at: node receiver.
      c := node receiver statements isEmpty ifTrue: [nil] ifFalse: [node receiver statements last].
      cond := c isNil ifTrue: [{Dictionary new. Dictionary new}] ifFalse: [self conditionFacts: c].
      self typeOfInlined: node arguments first facts: (cond at: (node selector == #whileTrue: ifTrue: [1] ifFalse: [2]))].
    ^TyType nilType
  ]
  typeOfToDo: node [
    | rt saved blk d |
    rt := self typeOf: node receiver.
    (self assignable: rt to: (TyType named: 'Integer')) ifFalse: [self problem: 'to:do: : ' , rt printString , ' au lieu de Integer' at: node receiver].
    node arguments allButLastDo: [:a | | t |
      t := self typeOf: a.
      (self assignable: t to: (TyType named: 'Integer')) ifFalse: [self problem: 'to:do: : ' , t printString , ' au lieu de Integer' at: a]].
    blk := node arguments last.
    self loop: [
      saved := self saveScope.
      blk argumentNames do: [:a | bindings at: a asString put: (TyBinding name: a asString type: (TyType named: 'Integer') kind: #arg)].
      d := Dictionary new.
      self typeOfInlined: blk facts: d.
      self restoreScope: saved] over: blk.
    ^rt
  ]
  typeOfIfNil: node [
    | rt nonNil ts sel |
    sel := node selector.
    rt := self typeOf: node receiver.
    nonNil := rt withoutNil.
    ts := OrderedCollection new.
    node arguments size = 2 ifTrue: [
      ^TyType union: (self branches: node arguments do: [:a :i |
        ((TySig selector: sel args: #() result: nil) keywords at: i) = 'ifNil:'
          ifTrue: [self typeOfInlined: a facts: Dictionary new]
          ifFalse: [self typeOfNotNilBlock: a value: nonNil]])].
    node arguments doWithIndex: [:a :i | | kw |
      kw := (TySig selector: sel args: #() result: nil) keywords at: i.
      kw = 'ifNil:'
        ifTrue: [ts add: (self typeOfInlined: a facts: Dictionary new)]
        ifFalse: [ts add: (self typeOfNotNilBlock: a value: nonNil)]].
    node arguments size = 1 ifTrue: [ts add: (sel == #ifNil: ifTrue: [nonNil] ifFalse: [TyType nilType])].
    ^TyType union: ts
  ]
  typeOfNotNilBlock: a value: aType [
    | saved r exact |
    (a isBlock and: [a numArgs = 1]) ifFalse: [^self typeOfInlined: a facts: Dictionary new].
    exact := exactNext == true.
    saved := self saveScope.
    bindings at: a argumentNames first asString put: (TyBinding name: a argumentNames first asString type: aType kind: #arg).
    exactNext := exact.
    r := self typeOfInlined: a facts: Dictionary new.
    self restoreScope: saved exact: exact.
    ^r
  ]

  "--- rétrécissement : #(faits-si-vrai faits-si-faux), Dictionary nom -> type"
  conditionFacts: node [
    | none sel v t |
    none := {Dictionary new. Dictionary new}.
    node isMessage ifFalse: [^none].
    sel := node selector.
    sel == #not ifTrue: [| c | c := self conditionFacts: node receiver. ^{c at: 2. c at: 1}].
    sel == #and: ifTrue: [| a b r |
      a := self conditionFacts: node receiver.
      b := node arguments first isBlock
        ifTrue: [node arguments first statements isEmpty ifTrue: [none] ifFalse: [self conditionFacts: node arguments first statements last]]
        ifFalse: [none].
      r := Dictionary new.
      (a at: 1) keysAndValuesDo: [:k :x | r at: k put: x].
      (b at: 1) keysAndValuesDo: [:k :x | r at: k put: x].
      ^{r. Dictionary new}].
    sel == #or: ifTrue: [| a b r |
      a := self conditionFacts: node receiver.
      b := node arguments first isBlock
        ifTrue: [node arguments first statements isEmpty ifTrue: [none] ifFalse: [self conditionFacts: node arguments first statements last]]
        ifFalse: [none].
      r := Dictionary new.
      (a at: 2) keysAndValuesDo: [:k :x | r at: k put: x].
      (b at: 2) keysAndValuesDo: [:k :x | r at: k put: x].
      ^{Dictionary new. r}].
    "v superclass == C (C classe nommée) : v hérite de C, sa métaclasse (vrai seulement)"
    ((sel == #== and: [node receiver isMessage and: [node receiver selector == #superclass and: [node receiver receiver isVariable]]])
        and: [node arguments first isVariable]) ifTrue: [| g w |
      w := node receiver receiver name asString.
      g := Smalltalk at: node arguments first name ifAbsent: [nil].
      ((g notNil and: [g isKindOf: Behavior]) and: [(#('self' 'super' 'thisContext') includes: w) not]) ifTrue: [
        ^{Dictionary new at: w put: (TyMeta of: (TyRef name: g name asString args: #())); yourself. Dictionary new}]].
    "(v := expression) notNil : le test porte sur v (déjà affectée quand la condition est vue)"
    v := node receiver isVariable
      ifTrue: [node receiver name asString]
      ifFalse: [node receiver isAssignment ifTrue: [node receiver variable name asString] ifFalse: [nil]].
    v isNil ifTrue: [^none].
    (#('self' 'super' 'nil' 'true' 'false' 'thisContext') includes: v) ifTrue: [^none].
    t := self typeOfVariableNamed: v.
    (sel == #isNil or: [(sel == #== or: [sel == #=]) and: [self isNilNode: node arguments first]]) ifTrue: [
      ^{Dictionary new at: v put: TyType nilType; yourself. Dictionary new at: v put: t withoutNil; yourself}].
    (sel == #notNil or: [(sel == #~~ or: [sel == #~=]) and: [self isNilNode: node arguments first]]) ifTrue: [
      ^{Dictionary new at: v put: t withoutNil; yourself. Dictionary new at: v put: TyType nilType; yourself}].
    (sel == #isKindOf: and: [node arguments first isVariable]) ifTrue: [| g |
      g := Smalltalk at: node arguments first name ifAbsent: [nil].
      (g notNil and: [g isKindOf: Behavior]) ifTrue: [| c rest |
        "faux : les membres de l'union qui ne sont pas de cette classe (exclusion)"
        c := TyRef name: g name asString args: #().
        rest := t members reject: [:m | (m isAny or: [m isUnknown]) not and: [self assignable: m to: c]].
        ^{Dictionary new at: v put: c; yourself.
          (t isUnion and: [rest size < t members size]) ifTrue: [Dictionary new at: v put: (TyType union: rest); yourself] ifFalse: [Dictionary new]}]].
    "une classe qui hérite d'une classe nommée : sa métaclasse (vrai seulement : faux n'exclut rien)"
    ((sel == #inheritsFrom: or: [sel == #includesBehavior:]) and: [node arguments first isVariable]) ifTrue: [| g |
      g := Smalltalk at: node arguments first name ifAbsent: [nil].
      (g notNil and: [g isKindOf: Behavior]) ifTrue: [
        ^{Dictionary new at: v put: (TyMeta of: (TyRef name: g name asString args: #())); yourself. Dictionary new}]].
    "comprend le message : any (le type ne dit pas « comprend sel »)"
    (sel == #respondsTo: and: [node arguments first isLiteral and: [node arguments first value isSymbol]]) ifTrue: [
      ^{Dictionary new at: v put: TyType any; yourself. Dictionary new}].
    (#(#isString #isSymbol #isInteger #isNumber #isCharacter #isArray) includes: sel) ifTrue: [| n |
      n := (Dictionary new at: #isString put: 'String'; at: #isSymbol put: 'Symbol'; at: #isInteger put: 'Integer';
        at: #isNumber put: 'Number'; at: #isCharacter put: 'Character'; at: #isArray put: 'Array'; yourself) at: sel.
      "faux : les membres de l'union qui sont de ce genre sont exclus (comme isKindOf:)"
      ^{Dictionary new at: v put: (TyRef name: n args: #()); yourself. self facts: v type: t without: n}].
    ^none
  ]
  isNilNode: n [ ^n isVariable and: [n name == #nil] ]
  "faits de v quand elle n'est pas de la classe nommée : l'union sans ses membres de cette classe"
  facts: v type: t without: aName [
    | c rest |
    t isUnion ifFalse: [^Dictionary new].
    c := TyRef name: aName args: #().
    rest := t members reject: [:m | (m isAny or: [m isUnknown]) not and: [self assignable: m to: c]].
    ^(rest isEmpty or: [rest size = t members size]) ifTrue: [Dictionary new] ifFalse: [Dictionary new at: v put: (TyType union: rest); yourself]
  ]
  typeOfVariableNamed: aString [
    | b |
    (facts includesKey: aString) ifTrue: [^facts at: aString].
    b := bindings at: aString ifAbsent: [nil].
    ^b isNil ifTrue: [TyType any] ifFalse: [b type]
  ]
]

"--- carte des types (outils du bureau : type sous le curseur, volet des types, Workspace)"
"une plage du source [start, stop) (octets à partir de 0) : nom, genre (#variable #arg #temp
 #blockArg #assign #send #expr), type, origine (texte : déclaré, inféré, rétréci…)"
Object subclass: TypeSpan [
  | start stop name kind type origin line |
  TypeSpan class >> start: a stop: b name: n kind: k type: t origin: o line: l [ ^self new setStart: a stop: b name: n kind: k type: t origin: o line: l ]
  setStart: a stop: b name: n kind: k type: t origin: o line: l [ start := a. stop := b. name := n. kind := k. type := t. origin := o. line := l ]
  start [ ^start ]
  stop [ ^stop ]
  name [ ^name ]
  kind [ ^kind ]
  type [ ^type ]
  origin [ ^origin ]
  line [ ^line ]
  size [ ^stop - start ]
  includes: pos [ ^pos >= start and: [pos < stop] ]
  isDeclaration [ ^kind == #arg or: [kind == #temp or: [kind == #blockArg]] ]
  isVariable [ ^kind ~~ #send and: [kind ~~ #expr] ]
  "texte affiché : « x : Integer — inféré … », « #at:put: → String »"
  describe [
    | head |
    head := kind == #send ifTrue: ['#' , name , ' → '] ifFalse: [kind == #expr ifTrue: [''] ifFalse: [name , ' : ']].
    ^head , type printString , ((origin isNil or: [origin isEmpty]) ifTrue: [''] ifFalse: [' — ' , origin])
  ]
  printOn: aStream [ aStream print: start; nextPut: $-; print: stop; space; nextPutAll: self describe ]
]

"carte d'une méthode ou d'un do-it : plages, problèmes ; spanAt: = plage la plus étroite qui contient
 la position (une variable l'emporte sur un envoi de même taille)"
Object subclass: TypeMap [
  | source spans problems |
  TypeMap class >> source: aString spans: aCollection problems: anArray [ ^self new setSource: aString spans: aCollection problems: anArray ]
  setSource: aString spans: aCollection problems: anArray [
    source := aString. problems := anArray.
    spans := aCollection asArray sortedCopyBy: [:a :b | a start < b start or: [a start = b start and: [a size >= b size]]]
  ]
  source [ ^source ]
  spans [ ^spans ]
  problems [ ^problems ]
  declarations [ ^spans select: [:sp | sp isDeclaration] ]
  spanAt: pos [
    | best |
    best := nil.
    spans do: [:sp |
      (sp includes: pos) ifTrue: [
        (best isNil or: [sp size < best size or: [sp size = best size and: [sp isVariable and: [best isVariable not]]]]) ifTrue: [best := sp]]].
    ^best
  ]
  "plage d'une variable (ou d'un envoi) contenant pos ; sinon la plus proche à gauche sur la même
   ligne (curseur juste après un nom)"
  spanNear: pos [
    | sp |
    sp := self spanAt: pos.
    (sp isNil and: [pos > 0]) ifTrue: [sp := self spanAt: pos - 1].
    ^sp
  ]
  typeAt: pos [ | sp | sp := self spanNear: pos. ^sp isNil ifTrue: [nil] ifFalse: [sp type] ]
  describeAt: pos [ | sp | sp := self spanNear: pos. ^sp isNil ifTrue: [nil] ifFalse: [sp describe] ]
  "position (octet à partir de 0) d'une ligne (à partir de 1) et d'un octet de la ligne (à partir de 0)"
  positionOfLine: row byte: col [
    | pos r |
    pos := 0. r := 1.
    [r < row and: [pos < source size]] whileTrue: [
      (source at: pos + 1) = (Character value: 10) ifTrue: [r := r + 1].
      pos := pos + 1].
    ^pos + col
  ]
  describeAtLine: row byte: col [ ^self describeAt: (self positionOfLine: row byte: col) ]
  "--- complétion : sélecteurs compris par le type du receveur qui finit à (ligne, octet) ; nil pour
   le receveur : noms visibles (déclarations, variables de la session, pseudo-variables, classes)"
  completionsAtLine: row byte: col prefix: p [
    ^self completionsAt: (col isNil ifTrue: [nil] ifFalse: [self positionOfLine: row byte: col]) prefix: p
  ]
  completionsAt: pos prefix: p [
    | sp sels |
    pos isNil ifTrue: [^self namesWithPrefix: p].
    sp := nil.
    spans do: [:x | (x stop = pos and: [x start < pos and: [sp isNil or: [x size > sp size]]]) ifTrue: [sp := x]].
    sp isNil ifTrue: [^self namesWithPrefix: p].
    sels := TypeEnvironment standard selectorsFor: sp type.
    sels isNil ifTrue: [^#()].
    ^((sels select: [:s | s startsWith: p]) collect: [:s | s asString]) asSortedCollection asArray
  ]
  namesWithPrefix: p [
    | r |
    r := Set new.
    #('self' 'super' 'nil' 'true' 'false' 'thisContext') do: [:n | r add: n].
    spans do: [:sp | (sp kind ~~ #send and: [sp kind ~~ #expr and: [sp name notEmpty]]) ifTrue: [r add: sp name]].
    (p notEmpty and: [p first isUppercase]) ifTrue: [Smalltalk allClasses do: [:c | r add: c name asString]].
    ^((r select: [:n | (n startsWith: p) and: [n ~= p]]) asSortedCollection: [:a :b | a <= b]) asArray
  ]
  problemsOnLine: n [ ^problems select: [:p | p line = n] ]
]

TypeChecker extend [
  "carte des types d'une méthode (source) de aClass (ou de sa métaclasse)"
  TypeChecker class >> typeMapOf: aString in: aClass [ ^self typeMapOf: aString in: aClass env: TypeEnvironment standard ]
  TypeChecker class >> typeMapOf: aString in: aClass env: anEnv [
    | m err c |
    anEnv loadAnnotationsOf: aClass instanceClass.
    err := nil.
    m := [StParser new parseMethod: aString] on: StParseError do: [:e | err := TypeProblem line: e line message: 'syntaxe : ' , e messageText. nil].
    err isNil ifFalse: [^TypeMap source: aString spans: #() problems: {err}].
    c := self new setEnv: anEnv; startMap.
    c checkMethodNode: m className: aClass instanceClass name asString meta: aClass isMeta.
    ^c mapFor: aString
  ]
  "do-it (Workspace) : self = anObject, les variables de values (nom → valeur) et les globales en
   minuscules de la session ont le type de leur valeur"
  TypeChecker class >> typeMapOfDoIt: aString receiver: anObject values: aDictionary [
    | tree err c cls |
    err := nil.
    tree := [StParser new parseDoIt: aString] on: StParseError do: [:e | err := TypeProblem line: e line message: 'syntaxe : ' , e messageText. nil].
    err isNil ifFalse: [^TypeMap source: aString spans: #() problems: {err}].
    cls := anObject class.
    TypeEnvironment standard loadAnnotationsOf: cls instanceClass.
    c := self new setEnv: TypeEnvironment standard; startMap; liveValues: aDictionary.
    c checkSequence: tree body className: cls instanceClass name asString meta: cls isMeta.
    ^c mapFor: aString
  ]
  startMap [ spans := IdentityDictionary new. decls := OrderedCollection new ]
  liveValues: aDictionary [ liveValues := aDictionary. liveGlobals := true ]
  checkSequence: aSequence className: aName meta: aBoolean [
    | declared |
    self setClass: aName meta: aBoolean.
    self declareTemps: aSequence temporaries pragmas: aSequence pragmas.
    "do-it : une variable affectée sans déclaration (variable de la session) est suivie comme un
     temporaire sans type ; sa valeur actuelle vaut jusqu'à la première affectation"
    liveGlobals == true ifTrue: [
      declared := aSequence temporaries collect: [:v | v name asString].
      aSequence allNodes do: [:a | | n |
        (a isAssignment and: [(n := a variable name asString) first isLowercase and: [(declared includes: n) not and: [(bindings includesKey: n) not]]]) ifTrue: [
          bindings at: n put: (TyBinding name: n type: nil kind: #inferred).
          (liveValues notNil and: [liveValues includesKey: n])
            ifTrue: [facts at: n put: (TyType ofValue: (liveValues at: n))]
            ifFalse: [(Smalltalk includesKey: n asSymbol) ifTrue: [facts at: n put: (TyType ofValue: (Smalltalk at: n asSymbol))]]]]].
    self typeOfStatements: aSequence statements.
    ^self problems
  ]
  note: node type: t [
    (node start isNil or: [node stop isNil]) ifTrue: [^self].
    (node isAssignment or: [node isReturn]) ifTrue: [^self].
    spans at: node put: {t isSelfType ifTrue: [selfType] ifFalse: [t]. self originOf: node}
  ]
  noteDeclarations: nodes kind: aSymbol [
    decls isNil ifTrue: [^self].
    nodes do: [:v | | b | b := bindings at: v name asString ifAbsent: [nil]. b isNil ifFalse: [decls add: {v. b. aSymbol}]]
  ]
  originOf: node [
    | n b |
    node isMessage ifTrue: [^'résultat'].
    node isAssignment ifTrue: [^'affectation'].
    node isVariable ifFalse: [^''].
    n := node name.
    (#(#self #super #nil #true #false #thisContext) includes: n) ifTrue: [^''].
    (node parent notNil and: [node parent isAssignment and: [node parent variable == node]]) ifTrue: [^'valeur affectée'].
    b := bindings at: n asString ifAbsent: [nil].
    (b notNil and: [b kind == #inferred]) ifTrue: [^self originOfBinding: b].
    (facts includesKey: n asString) ifTrue: [^'rétréci ici'].
    b isNil ifFalse: [^self originOfBinding: b].
    (liveValues notNil and: [liveValues includesKey: n asString]) ifTrue: [^'valeur de la session'].
    (liveGlobals == true and: [n first isLowercase and: [Smalltalk includesKey: n asSymbol]]) ifTrue: [^'valeur de la session'].
    (n first isUppercase and: [(env classInfo: n asString) notNil]) ifTrue: [^'classe'].
    (self instVarNames includes: n asString) ifTrue: [^'variable d''instance non typée'].
    (self componentRefType: n) isNil ifFalse: [^'composant'].
    ^'non typé'
  ]
  instVarNames [
    | c |
    (className isNil or: [meta == true]) ifTrue: [^#()].
    c := Smalltalk at: className asSymbol ifAbsent: [nil].
    ^(c isKindOf: Behavior) ifTrue: [c allInstVarNames collect: [:x | x asString]] ifFalse: [#()]
  ]
  originOfBinding: b [
    b kind == #arg ifTrue: [^b type isAny ifTrue: ['argument non typé'] ifFalse: ['argument']].
    b kind == #temp ifTrue: [^'déclaré (<var:>)'].
    b kind == #ivar ifTrue: [^'variable d''instance déclarée'].
    b declared isNil ifTrue: [^(facts includesKey: b name) ifTrue: ['valeur de la session'] ifFalse: ['jamais affecté']].
    b fixed notNil ifTrue: [^'inféré : fixé par la première affectation (ligne ' , b fixedLine printString , ')'].
    ^'inféré : union des affectations'
  ]
  mapFor: aString [
    | r |
    r := OrderedCollection new.
    spans keysAndValuesDo: [:node :tv | | k nm |
      k := node isMessage ifTrue: [#send] ifFalse: [node isVariable ifTrue: [#variable] ifFalse: [node isAssignment ifTrue: [#assign] ifFalse: [#expr]]].
      nm := node isMessage ifTrue: [node selector asString] ifFalse: [node isVariable ifTrue: [node name asString] ifFalse: [node isAssignment ifTrue: [node variable name asString] ifFalse: ['']]].
      (node isVariable and: [node parent notNil and: [node parent isAssignment and: [node parent variable == node]]]) ifTrue: [k := #assign].
      r add: (TypeSpan start: node start stop: node stop name: nm kind: k type: (tv at: 1) origin: (tv at: 2) line: node line)].
    decls do: [:d | | v b |
      v := d at: 1. b := d at: 2.
      (v start notNil and: [v stop notNil]) ifTrue: [
        r add: (TypeSpan start: v start stop: v stop name: v name asString kind: (d at: 3) type: b type origin: (self originOfBinding: b) line: v line)]].
    ^TypeMap source: aString spans: r problems: self problems
  ]
]

TyType class extend [
  "type d'une valeur vivante (sans arguments de type : any)"
  ofValue: v [
    "un mandataire : any (le connaître demanderait de lui envoyer des messages : docs/proxys.md)"
    (LiveObjectMirror isProxy: v) ifTrue: [^TyType any].
    v isNil ifTrue: [^TyType nilType].
    (v == true or: [v == false]) ifTrue: [^TyType named: 'Boolean'].
    v isInteger ifTrue: [^TyType named: 'Integer'].
    v isSymbol ifTrue: [^TyType named: 'Symbol'].
    v isString ifTrue: [^TyType named: 'String'].
    ((v isKindOf: Behavior) and: [v isMeta not]) ifTrue: [^TyMeta of: (TyRef name: v name asString args: #())].
    ^TyType named: v class name asString
  ]
]

SequenceableCollection extend [
  allButLastDo: aBlock [ 1 to: self size - 1 do: [:i | aBlock value: (self at: i)] ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior BlockClosure Character CompiledMethod Dictionary Error IdentityDictionary
  IdentitySet LiveObjectMirror Object OrderedCollection SequenceableCollection Set Smalltalk StClassNode
  StEvalNode StParseError StParser TyBlock TyClassInfo TyContext TyMeta TyNil TyRef TySig TyTuple TyType
  TypeDeclarations TypeEnvironment TypeParser TypeSyntaxError UndefinedObject"
