"Paquets du noyau (épique #203, étape 1, #205) : chaque unité du noyau (KernelUnit) appartient à un
 paquet, décrit dans le manifeste st/packages.st (ressource embarquée packages.st). Le manifeste est
 un tableau littéral lu par le parser sans rien exécuter : #(nom description #(requis…) #(unités…)).
 Les requis d'un paquet sont ceux du chargement (superclasses, classes étendues, noms des Eval et des
 valeurs initiales) : leur graphe est sans cycle, et l'ordre de chargement se calcule (loadOrder),
 les numéros des fichiers ne servant qu'à départager. Les requis des méthodes (requires:) ne comptent
 pas : une méthode ne cherche un nom qu'à l'exécution."
Error subclass: KernelPackageError [ ]

Object subclass: KernelPackage [
  | name description requires unitNames |
  KernelPackage class >> name: aName description: aString requires: names units: units [
    ^self new setName: aName description: aString requires: names units: units
  ]
  setName: aName description: aString requires: names units: units [
    name := aName. description := aString. requires := names. unitNames := units
  ]
  name [ ^name ]
  description [ ^description ]
  "noms des paquets requis au chargement"
  requires [ ^requires ]
  "noms des fichiers de ses unités, sans .st"
  unitNames [ ^unitNames ]
  printOn: aStream [ aStream nextPutAll: 'KernelPackage '; nextPutAll: name ]
]

Object subclass: KernelPackages [
  | packages |
  "taille maximale du manifeste lu (octets)"
  KernelPackages class >> maxSource [ ^1048576 ]
  "le manifeste embarqué dans la VM, ou nil"
  KernelPackages class >> manifestSource [ ^Fs resource: 'packages.st' ]
  KernelPackages class >> current [
    ^self fromSource: (self manifestSource ifNil: [^KernelPackageError signal: 'manifeste des paquets absent'])
  ]
  "lecture sans exécution : un seul tableau littéral, de la forme attendue ; sinon KernelPackageError"
  KernelPackages class >> fromSource: aString [ ^self new read: aString ]

  read: aString [
    | tree stmts value seen |
    aString isString ifFalse: [^KernelPackageError signal: 'texte attendu'].
    aString size > self class maxSource ifTrue: [^KernelPackageError signal: 'manifeste trop grand'].
    tree := [StParser parseDoIt: aString] on: StParseError do: [:e |
      ^KernelPackageError signal: 'ligne ' , e line printString , ' : ' , e messageText].
    stmts := tree body statements.
    (tree body temporaries isEmpty and: [stmts size = 1 and: [stmts first isLiteralArray]])
      ifFalse: [^KernelPackageError signal: 'un tableau littéral attendu'].
    value := stmts first literalArrayValue.
    seen := Set new.
    packages := value asArray collect: [:e | | p |
      p := self packageFrom: e.
      (seen includes: p name) ifTrue: [^KernelPackageError signal: 'paquet en double : ' , p name].
      seen add: p name.
      p].
    ^self
  ]
  packageFrom: e [
    (e isArray and: [e size = 4 and: [(e at: 1) isString and: [(e at: 2) isString
        and: [(self isNames: (e at: 3)) and: [self isNames: (e at: 4)]]]]])
      ifFalse: [^KernelPackageError signal: 'paquet mal formé : #(nom description #(requis…) #(unités…)) attendu'].
    ^KernelPackage name: (e at: 1) asString description: (e at: 2) asString
      requires: ((e at: 3) collect: [:x | x asString]) units: ((e at: 4) collect: [:x | x asString])
  ]
  isNames: x [ ^x isArray and: [x allSatisfy: [:n | n isString]] ]

  packages [ ^packages ]
  named: aName [ ^packages detect: [:p | p name = aName] ifNone: [nil] ]
  "le paquet d'une unité ('40-collection.st' ou '40-collection'), ou nil"
  packageOf: aUnitName [
    | stem |
    stem := SystemOrganizer unitStem: aUnitName.
    ^packages detect: [:p | p unitNames includes: stem] ifNone: [nil]
  ]
  "paquets requis par aPackage, lui compris, transitivement"
  closureOf: aPackage [
    | r todo |
    r := OrderedCollection new.
    todo := OrderedCollection with: aPackage name.
    [todo isEmpty] whileFalse: [| n p |
      n := todo removeFirst.
      (r includes: n) ifFalse: [
        r add: n.
        p := self named: n.
        p isNil ifFalse: [todo addAll: p requires]]].
    ^r asArray
  ]
  "un cycle des requis (noms des paquets), ou nil"
  requiresCycle [
    | state stack found |
    state := Dictionary new.
    stack := OrderedCollection new.
    found := nil.
    packages do: [:p | found isNil ifTrue: [found := self cycleFrom: p state: state stack: stack]].
    ^found
  ]
  cycleFrom: p state: state stack: stack [
    | s |
    s := state at: p name ifAbsent: [nil].
    s == #done ifTrue: [^nil].
    s == #open ifTrue: [^(stack copyFrom: (stack indexOf: p name) to: stack size) asArray].
    state at: p name put: #open.
    stack addLast: p name.
    p requires do: [:n | | q c |
      q := self named: n.
      q isNil ifFalse: [c := self cycleFrom: q state: state stack: stack. c isNil ifFalse: [^c]]].
    stack removeLast.
    state at: p name put: #done.
    ^nil
  ]

  "ordre de chargement des unités (noms de fichiers) : tri topologique de leurs dépendances au
   chargement, la plus petite par son nom d'abord parmi celles dont les dépendances sont chargées"
  loadOrder [
    "une unité à la fois (allDo:) : leurs textes et leurs éléments ensemble pèsent plusieurs Mo, et
     les garder tous vivants rendait le calcul dix fois plus long sous une petite jeune génération"
    | infos |
    infos := OrderedCollection new.
    KernelUnit allDo: [:u | infos add: (self class loadInfoOf: u)].
    ^self class loadOrderOfInfos: infos
  ]
  "{nom. noms définis. noms nécessaires au chargement} d'une unité"
  KernelPackages class >> loadInfoOf: u [ ^{u name. u provides. u loadNames} ]
  KernelPackages class >> loadOrderOf: units [ ^self loadOrderOfInfos: (units collect: [:u | self loadInfoOf: u]) ]
  KernelPackages class >> loadOrderOfInfos: infos [
    | provider deps placed order remaining |
    provider := Dictionary new.
    infos do: [:i | (i at: 2) do: [:n | provider at: n put: (i at: 1)]].
    deps := Dictionary new.
    infos do: [:i |
      deps at: (i at: 1) put: (((i at: 3) collect: [:n | provider at: n ifAbsent: [nil]])
        reject: [:x | x isNil or: [x = (i at: 1)]]) asSet].
    placed := Set new.
    order := OrderedCollection new.
    remaining := (infos collect: [:i | i at: 1]) asSortedCollection: [:a :b | a <= b].
    [remaining isEmpty] whileFalse: [| next |
      next := remaining detect: [:n | (deps at: n) allSatisfy: [:d | placed includes: d]]
        ifNone: [^KernelPackageError signal: 'dépendances au chargement cycliques'].
      remaining remove: next.
      placed add: next.
      order add: next].
    ^order asArray
  ]
]

KernelUnit extend [
  "noms dont le chargement de l'unité a besoin : superclasses des classes définies, classes étendues,
   noms des Eval, des instructions isolées et des valeurs initiales des variables de classe"
  loadNames [
    | names own |
    names := Set new.
    own := self provides.
    problems := OrderedCollection new.
    self items do: [:it |
      (self isClassItem: it)
        ifTrue: [
          (it at: 2) = 0
            ifTrue: [(it at: 3) isNil ifFalse: [names add: (it at: 3) asString]]
            ifFalse: [names add: (it at: 4) asString].
          (it at: 6) do: [:p | | cls |
            (p at: 2) isNil ifFalse: [
              cls := Smalltalk at: (it at: 4) asSymbol ifAbsent: [nil].
              cls isNil ifFalse: [self noteCompiled: 'zzUnitInit ^(' , (p at: 2) , ')' in: cls class into: names]]]]
        ifFalse: [self noteDoit: (it at: 2) in: UndefinedObject into: names]].
    ^(names reject: [:n | own includes: n]) asSortedCollection asArray
  ]
  "classes définies, lues sans analyser le texte : les lignes de premier niveau « X subclass: Y [ »
   (égal à provides pour chaque unité du noyau, vérifié par kernelpackages.st ; vérification des
   recettes en quelques secondes)"
  quickProvides [
    | r state |
    r := OrderedCollection new.
    "état au début de la ligne : #code, #string (chaîne ouverte) ou #comment"
    state := #code.
    self source splitLines do: [:l | | i rest j start k |
      start := state.
      k := 1.
      [k <= l size] whileTrue: [| c |
        c := l at: k.
        state == #comment
          ifTrue: [c = $" ifTrue: [state := #code]]
          ifFalse: [state == #string
            ifTrue: [c = $' ifTrue: [state := #code]]
            ifFalse: [
              c = $" ifTrue: [state := #comment].
              c = $' ifTrue: [state := #string].
              c = $$ ifTrue: [k := k + 1]]].
        k := k + 1].
      (start == #code and: [l notEmpty and: [l first isLetter]]) ifTrue: [
        i := l indexOfSubstring: ' subclass: '.
        (i > 0 and: [(l copyFrom: 1 to: i - 1) allSatisfy: [:c | c isLetter or: [c isDigit]]]) ifTrue: [
          rest := l copyFrom: i + 11 to: l size.
          j := 1.
          [j <= rest size and: [(rest at: j) isLetter or: [(rest at: j) isDigit]]] whileTrue: [j := j + 1].
          j > 1 ifTrue: [r add: (rest copyFrom: 1 to: j - 1)]]]].
    ^r asArray
  ]
  "unité d'essai faite d'un texte (tests)"
  setSource: aString [ source := aString. items := nil ]
]

"requires: Array Dictionary Error Fs KernelUnit Object OrderedCollection Set Smalltalk StParseError StParser SystemOrganizer
  UndefinedObject"
