"Typage structurel graduel, étape 7 : intégration. TypeReport (compte rendu d'une vérification),
 TypeChecker checkClasses:in: (toute classe par le protocole des miroirs : système vivant, modèle,
 conteneur), commande des shells typecheck, Browser : problèmes de types au Ctrl-S (dans la barre
 d'état, sans empêcher la compilation : TypeChecker enabled:), menu « Vérifier les types de la
 classe » / « … du modèle » (liste des méthodes avec leurs problèmes)."

Object subclass: TypeReport [
  | title problems |
  TypeReport class >> title: aString problems: aCollection [ ^self new setTitle: aString problems: aCollection ]
  setTitle: aString problems: aCollection [ title := aString. problems := aCollection asArray ]
  title [ ^title ]
  problems [ ^problems ]
  size [ ^problems size ]
  isEmpty [ ^problems isEmpty ]
  isOk [ ^problems isEmpty ]
  do: aBlock [ problems do: aBlock ]
  summary [ ^title , ' : ' , (problems isEmpty ifTrue: ['aucun problème de types'] ifFalse: [problems size printString , ' problème(s) de types']) ]
  printOn: aStream [ aStream nextPutAll: self summary ]
  shellString [
    | s nl |
    nl := String with: (Character value: 10).
    s := WriteStream on: String new.
    s nextPutAll: self summary.
    problems do: [:p | s nextPutAll: nl; nextPutAll: '  '; nextPutAll: p printString].
    ^s contents
  ]
  displayString [ ^self shellString ]
]

TypeProblem extend [
  "miroir de la méthode (pour les outils), nil si inconnue"
  methodMirror [
    (methodClass isNil or: [selector isNil]) ifTrue: [^nil].
    methodClass isClassMirror ifTrue: [^methodClass methodAt: selector].
    ^(methodClass compiledMethodAt: selector ifAbsent: [nil]) ifNotNil: [:m | LiveEnvironment default mirrorOnMethod: m]
  ]
]

TypeChecker class extend [
  enabled [ ^Enabled ]
  enabled: aBoolean [ Enabled := aBoolean ]
  "classes données par leurs miroirs (côté instance), dans leur environnement : système vivant
   (checkClass:), ou modèle / conteneur : classes et annotations déclarées dans une copie de
   l'environnement standard, puis chaque méthode vérifiée ; problèmes avec leur miroir"
  checkClasses: classMirrors in: anEnvironment [
    | env r |
    anEnvironment isLive ifTrue: [
      r := OrderedCollection new.
      classMirrors do: [:c | r addAll: (self checkClass: c reflectee)].
      ^r asArray].
    env := TypeEnvironment standard fork.
    classMirrors do: [:c | self declareMirror: c env: env].
    r := OrderedCollection new.
    classMirrors do: [:c |
      {c. c classSide} do: [:side | | sources |
        sources := OrderedCollection new.
        side methodSourcesDo: [:sel :src | sources add: sel -> src].
        (sources asArray sort: [:a :b | a key <= b key]; yourself) do: [:a |
          a value isNil ifFalse: [| m |
            m := [StParser new parseMethod: a value] on: StParseError do: [:e | nil].
            m isNil ifFalse: [
              ((self new setEnv: env) checkMethodNode: m className: c name meta: side isMeta) do: [:p |
                p method: side name , '>>' , a key; methodClass: side selector: a key.
                r add: p]]]]]].
    ^r asArray
  ]
  declareMirror: c env: env [
    | info |
    info := env ensureClass: c name.
    c superclass isNil ifFalse: [info superRef isNil ifTrue: [info superRef: (TyRef name: c superclass name args: #())]].
    {c. c classSide} do: [:side |
      side methodSourcesDo: [:sel :src |
        src isNil ifFalse: [| m |
          m := [StParser new parseMethod: src] on: StParseError do: [:e | nil].
          m isNil ifFalse: [
            (info declaredSigFor: sel meta: side isMeta) isNil ifTrue: [env declareSig: (env anySigFor: sel) in: c name meta: side isMeta].
            [self declareFrom: m in: c name meta: side isMeta env: env] on: TypeSyntaxError do: [:e | nil]]]]].
    (c classSide includesSelector: #classTypes) ifTrue: [| m |
      m := [StParser new parseMethod: (c classSide sourceAt: #classTypes)] on: StParseError do: [:e | nil].
      m isNil ifFalse: [self declareClassPragmas: m pragmas in: c name env: env]]
  ]
  "problèmes d'une méthode compilée dans le système vivant (ses annotations relues d'abord) ; #()
   si la vérification est coupée ou échoue"
  "texte ajouté à un message : « — types : ligne 2 : … (+2, ⚠ dans le source, Alt-T) »"
  summaryOf: problems [
    | t |
    problems isEmpty ifTrue: [^''].
    t := ' — types : ligne ' , problems first line printString , ' : ' , problems first message.
    problems size > 1 ifTrue: [t := t , ' (+' , (problems size - 1) printString , ')'].
    ^t , ' ⚠ Alt-T'
  ]
  "problèmes des méthodes d'un changeset (ajoutées ou modifiées, classes déjà présentes du système
   vivant), chacun avec sa méthode"
  problemsOfChanges: aChangeList [
    | r |
    self enabled ifFalse: [^#()].
    r := OrderedCollection new.
    aChangeList changes do: [:ch | | cls src |
      cls := ch liveOwnerOrNil.
      src := ch methodSource.
      (cls notNil and: [src notNil]) ifTrue: [
        ([self checkMethod: src in: cls] on: Error do: [:e | #()]) do: [:p |
          p method: ch ownerName , '>>' , (ch selector ifNil: ['?']) asString. r add: p]]].
    ^r asArray
  ]
  problemsAfterCompiling: aSource in: aBehavior [
    self enabled ifFalse: [^#()].
    ^[TypeEnvironment standard forgetAnnotationsOf: aBehavior instanceClass.
      self checkMethod: aSource in: aBehavior] on: Error do: [:e | #()]
  ]
]

"--- commande des shells"
Command subclass: TypecheckCommand [
  helpText [ ^'typecheck class: Foo           check the types of a class (both sides)
  typecheck method: ''Foo>>bar''    one method (''Foo class>>bar'' for the class side)
  typecheck file: ''x.st''          a source file, checked without loading it
  typecheck source: ''…''           a source text (GNU class syntax, Eval)
  typecheck on / off              type problems shown when compiling in the Browser
types are written in pragmas: <args: #(''Integer'') returns: ''String | nil''>, <arg: #x type: ''T''>,
<var: #t type: ''Array<T>''>, <typeParams: ''T''> ; instance variables in a class method
classTypes [ <ivar: #a type: ''Integer''> ] ; untyped code is any (see docs/types.md)' ]
  value [ ^self help ]
  classNamed: x [
    | c |
    c := x isString ifTrue: [Smalltalk at: x asSymbol ifAbsent: [nil]] ifFalse: [x].
    (c isNil or: [(c isKindOf: Behavior) not]) ifTrue: [^RunError signal: 'typecheck: no class ' , x printString].
    ^c
  ]
  class: x [ | c | c := self classNamed: x. ^TypeReport title: c name problems: (TypeChecker checkClass: c instanceClass) ]
  method: aString [
    | i cname sel c meta src |
    i := aString indexOfSubstring: '>>'.
    i = 0 ifTrue: [^RunError signal: 'typecheck: Class>>selector expected'].
    cname := (aString copyFrom: 1 to: i - 1) trimSeparators.
    sel := (aString copyFrom: i + 2 to: aString size) trimSeparators asSymbol.
    meta := cname endsWith: ' class'.
    meta ifTrue: [cname := (cname copyFrom: 1 to: cname size - 6) trimSeparators].
    c := self classNamed: cname.
    meta ifTrue: [c := c class].
    src := c sourceCodeAt: sel.
    src isNil ifTrue: [^RunError signal: 'typecheck: no method ' , aString].
    ^TypeReport title: aString problems: (TypeChecker checkMethod: src in: c)
  ]
  file: aPath [ ^TypeReport title: aPath problems: (TypeChecker checkSource: (Fs read: aPath)) ]
  source: aString [ ^TypeReport title: 'source' problems: (TypeChecker checkSource: aString) ]
  on [ TypeChecker enabled: true. ^'type checking on (Browser)' ]
  off [ TypeChecker enabled: false. ^'type checking off (Browser)' ]
  printOn: aStream [ aStream nextPutAll: 'typecheck' ]
]

Eval [ Smalltalk at: 'typecheck' put: TypecheckCommand new ]

"--- Browser"
Browser extend [
  "carte des types du source affiché : méthode choisie d'une classe du système vivant"
  typeMapFor: aString [
    (env isLive and: [self target notNil and: [selList selectedItem notNil]]) ifFalse: [^nil].
    ^TypeChecker typeMapOf: aString in: self target reflectee
  ]
  "texte ajouté au message « Compilé : … » : problèmes de types de la méthode (système vivant)"
  typeText: aMethodMirror [
    | ps t |
    (env isLive and: [self target notNil]) ifFalse: [^''].
    ps := TypeChecker problemsAfterCompiling: aMethodMirror source in: self target reflectee.
    source showProblems: ps.
    ^TypeChecker summaryOf: ps
  ]
  "problèmes de types de la classe choisie, ou de tout le modèle (calcul par ToolJob)"
  typeCheckClass [
    current isNil ifTrue: [^desktop message: 'Choisir une classe'].
    desktop message: 'Vérification des types…'.
    ToolJob run: [[TypeChecker checkClasses: {current instanceSide} in: env] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:ps | self showTypeProblems: ps title: 'Types : ' , current instanceSide name]
  ]
  typeCheckModel [
    env isLive ifTrue: [^self typeCheckClass].
    desktop message: 'Vérification des types du modèle…'.
    ToolJob run: [[TypeChecker checkClasses: env classes in: env] on: Error do: [:e | 'Erreur : ' , e messageText]]
      in: desktop then: [:ps | self showTypeProblems: ps title: 'Types : ' , env name]
  ]
  showTypeProblems: ps title: aString [
    | notes ms |
    ps isString ifTrue: [^desktop message: ps].
    ps isEmpty ifTrue: [^desktop message: aString , ' : aucun problème'].
    notes := Dictionary new.
    ms := OrderedCollection new.
    ps do: [:p | | m |
      m := p methodMirror.
      m isNil ifFalse: [
        (notes includesKey: m) ifFalse: [ms add: m].
        (notes at: m ifAbsentPut: [OrderedCollection new]) add: 'ligne ' , p line printString , ' : ' , p message]].
    MethodList openIn: desktop title: aString , ' (' , ps size printString , ')' methods: ms notes: notes.
    desktop message: ps size printString , ' problème(s) de types dans ' , ms size printString , ' méthode(s)'
  ]
]

"--- bulles de types : MethodList (méthode choisie, système vivant), Workspace (do-it)"
MethodList extend [
  typeMapFor: aString [
    | m c |
    m := list selectedItem.
    m isNil ifTrue: [^nil].
    c := [m methodClass reflectee] on: Error do: [:e | nil].
    (c isKindOf: Behavior) ifFalse: [^nil].
    ^TypeChecker typeMapOf: aString in: c
  ]
]
Workspace extend [
  typeMapFor: aString [ ^TypeChecker typeMapOfDoIt: aString receiver: nil values: nil ]
]
MethodList extend [
  typeText: aMethodMirror [
    | c ps |
    c := [aMethodMirror methodClass reflectee] on: Error do: [:e | nil].
    (c isKindOf: Behavior) ifFalse: [^''].
    ps := TypeChecker problemsAfterCompiling: aMethodMirror source in: c.
    source showProblems: ps.
    ^TypeChecker summaryOf: ps
  ]
]
"--- changesets : méthodes vérifiées avant l'application"
Change extend [
  "source d'une méthode ajoutée ou modifiée (nil sinon)"
  methodSource [
    (kind == #addMethod or: [kind == #changeMethod]) ifTrue: [^newText].
    kind == #compile ifTrue: [^commandArray at: 2].
    ^nil
  ]
  "classe (ou métaclasse) vivante qui recevra la méthode, ou nil"
  liveOwnerOrNil [
    | name side c |
    kind == #compile
      ifTrue: [name := commandArray at: 3. side := name endsWith: ' class'. side ifTrue: [name := name copyFrom: 1 to: name size - 6]]
      ifFalse: [name := className. side := self isClassSide].
    name isNil ifTrue: [^nil].
    c := Smalltalk at: name asSymbol ifAbsent: [nil].
    (c isKindOf: Behavior) ifFalse: [^nil].
    ^side ifTrue: [c class] ifFalse: [c]
  ]
]
ChangesTool extend [
  typeNote [
    | ps t |
    ps := TypeChecker problemsOfChanges: changes.
    ps isEmpty ifTrue: [^''].
    t := WriteStream on: String new.
    t nextPutAll: 'Problèmes de types avant l''application :'; nl.
    ps do: [:p | t nextPutAll: p printString; nl].
    list selection: 0.
    text text: t contents.
    ^' (types : ' , ps size printString , ' problème(s), voir le texte)'
  ]
]
