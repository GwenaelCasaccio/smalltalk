"Typage, épique #214, étape 7 : contrats à l'exécution, en option, avec désignation du
 responsable (le « blame » de Typed Racket). Coupés par défaut, sans aucun coût : les méthodes ne
 changent pas. Activés pour une classe ou un paquet, les méthodes qui ont une signature déclarée
 (pragmas ou déclarations à part, en remontant ; jamais une inférée) sont recompilées avec des
 gardes : arguments à l'entrée (responsable : l'appelant, nommé par sa méthode), chaque retour
 (responsable : la méthode elle-même). Les méthodes gardées gardent leur source et leurs numéros
 de ligne (les gardes sont insérées sur les lignes existantes) ; elles sont installées sans passer
 par l'historique ni le journal des changements ; la désactivation réinstalle les originales
 (sauf une méthode recompilée entre-temps, laissée telle quelle). Une primitive n'est pas gardée.

   TypeContracts enableClass: Account.          ou enablePackage: 'Banque'
   TypeContracts forClasses: {Account} during: [suite run].
   TypeContracts mode: #log.                    les violations notées (violations) au lieu d'être signalées
   TypeContracts disableAll.

 Une violation : TypeContractError (une BoundaryTypeError), dont blame dit le responsable
 ('l''appelant UndefinedObject>>doit', 'la méthode Account>>balance'). Une garde ne se vérifie
 pas pendant une autre (pas de récursion quand des classes du noyau sont gardées)."

BoundaryTypeError subclass: TypeContractError [
  | blame |
  blame [ ^blame ]
  blame: aString [ blame := aString ]
  messageText [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'contrat de '; nextPutAll: boundary; nextPutAll: ' : '; nextPutAll: what; nextPutAll: ' : ';
      nextPutAll: (TypeConformance describeValue: value); nextPutAll: ' au lieu de '; print: expected;
      nextPutAll: ' (responsable : '; nextPutAll: blame; nextPutAll: ')'.
    ^s contents
  ]
]

Object subclass: TypeContracts [
  "Guarded : identifiant -> {classe. sélecteur. signature. originale. gardée} ; Busy : une garde
   en cours ; Mode : #signal ou #log ; Log : violations notées"
  Guarded := nil.
  Busy := false.
  Mode := #signal.
  Log := nil.
  Conformance := nil.
  NextId := 0.
  TypeContracts class >> sharedVariables [ ^#(#Guarded #Busy #Mode #Log #Conformance #NextId) ]
  TypeContracts class >> guarded [ ^Guarded ifNil: [Guarded := Dictionary new] ]
  TypeContracts class >> mode [ ^Mode ]
  TypeContracts class >> mode: aSymbol [
    (#(#signal #log) includes: aSymbol) ifFalse: [^self error: 'mode : #signal ou #log'].
    Mode := aSymbol
  ]
  TypeContracts class >> violations [ ^Log ifNil: [Log := OrderedCollection new] ]
  TypeContracts class >> clearViolations [ Log := OrderedCollection new ]
  "le contenu d'une collection : 8 éléments regardés (une garde à chaque appel)"
  TypeContracts class >> conformance [ ^Conformance ifNil: [Conformance := TypeConformance new limit: 8; yourself] ]
  "méthodes gardées en ce moment"
  TypeContracts class >> guardedMethods [ ^(self guarded values collect: [:g | g at: 5]) asArray ]
  TypeContracts class >> isGuarded: aClass [ ^self guarded anySatisfy: [:g | (g at: 1) == aClass] ]
  "--- activation"
  TypeContracts class >> enableClass: aClass [ ^self enableClasses: {aClass} ]
  TypeContracts class >> enablePackage: aString [ ^self enableClasses: (TypecheckCommand classesOfPackage: aString) ]
  "toutes les versions gardées compilées avant d'en installer une (le compilateur ne passe pas
   par les gardes)"
  TypeContracts class >> enableClasses: classes [
    | todo |
    todo := OrderedCollection new.
    classes do: [:c | {c. c class} do: [:side | todo addAll: (self guardedVersionsOf: side)]].
    todo do: [:p | | side |
      side := p at: 5.
      side primInstall: (p at: 2) selector: (p at: 1) selector.
      self guarded at: (p at: 3) put: {side. (p at: 1) selector. p at: 4. p at: 1. p at: 2}].
    ^todo size
  ]
  TypeContracts class >> disableClass: aClass [
    (self guarded keys select: [:k | | g | g := self guarded at: k. (g at: 1) == aClass or: [(g at: 1) == aClass class]])
      do: [:k | self restore: k]
  ]
  TypeContracts class >> disableAll [ self guarded keys asArray do: [:k | self restore: k] ]
  TypeContracts class >> forClasses: classes during: aBlock [
    classes do: [:c | self enableClass: c].
    ^aBlock ensure: [classes do: [:c | self disableClass: c]]
  ]
  "les méthodes de side (déjà gardées : laissées) ; toutes compilées avant d'être installées"
  TypeContracts class >> guardedVersionsOf: side [
    | b todo |
    b := TypedBoundary named: 'contrats'.
    todo := OrderedCollection new.
    side selectors asArray do: [:sel | | m sig |
      m := side compiledMethodAt: sel.
      sig := b declaredSigOf: sel for: side.
      (sig notNil and: [(self guarded anySatisfy: [:g | (g at: 5) == m]) not]) ifTrue: [
        (self guardedVersionOf: m in: side sig: sig) ifNotNil: [:p | todo add: p , {side}]]].
    ^todo
  ]
  TypeContracts class >> restore: id [
    | g |
    g := self guarded at: id ifAbsent: [^self].
    self guarded removeKey: id.
    (((g at: 1) includesSelector: (g at: 2)) and: [((g at: 1) compiledMethodAt: (g at: 2)) == (g at: 5)])
      ifTrue: [(g at: 1) primInstall: (g at: 4) selector: (g at: 2)]
  ]
  "{originale. gardée. identifiant. signature}, ou nil (primitive, source illisible, échec)"
  TypeContracts class >> guardedVersionOf: m in: side sig: sig [
    | src node id text cm |
    src := m source.
    src isNil ifTrue: [^nil].
    node := [StParser parseMethod: src] on: Error do: [:e | nil].
    (node isNil or: [node primitive ~= 0]) ifTrue: [^nil].
    id := self nextId.
    text := self guardedSource: src node: node id: id sig: sig.
    text isNil ifTrue: [^nil].
    cm := [StCompiler compile: text in: side install: false] on: Error do: [:e | nil].
    (cm isKindOf: CompiledMethod) ifFalse: [^nil].
    "la source et les lignes de l'originale (les gardes sont sur les lignes existantes)"
    cm instVarAt: 9 put: src.
    ^{m. cm. id. sig}
  ]
  TypeContracts class >> nextId [
    NextId := (NextId ifNil: [0]) + 1.
    ^NextId
  ]
  "la source avec ses gardes : entrée (arguments) avant la première instruction, chaque ^ et la
   fin de la méthode (self rendu) ; nil si la méthode n'a rien à garder"
  TypeContracts class >> guardedSource: src node: node id: id sig: sig [
    | edits stmts args close |
    edits := OrderedCollection new.
    stmts := node body statements.
    args := node argumentNames.
    node nodesDo: [:n | n isReturn ifTrue: [| span |
      span := self valueSpanOf: n in: src.
      span isNil ifTrue: [^nil].
      edits add: {span at: 1. span at: 2. '(TypeContracts result: ('. ') of: ' , id printString , ' receiver: self)'}]].
    (stmts isEmpty or: [stmts last isReturn not]) ifTrue: [| at |
      stmts isEmpty
        ifTrue: [close := src size. [close > 0 and: [(src at: close) ~= $]]] whileTrue: [close := close - 1]. close = 0 ifTrue: [^nil]. at := close - 1]
        ifFalse: [at := stmts last stop].
      edits add: {at. at. (stmts isEmpty ifTrue: [' '] ifFalse: ['. ']) , '^TypeContracts result: self of: ' , id printString , ' receiver: self'. ''}].
    args isEmpty ifFalse: [| at w |
      at := stmts isEmpty ifTrue: [(edits detect: [:e | (e at: 1) = (e at: 2)]) at: 1] ifFalse: [stmts first start].
      w := WriteStream on: String new.
      w nextPutAll: 'TypeContracts enter: '; print: id; nextPutAll: ' args: {'.
      args doWithIndex: [:a :i | i > 1 ifTrue: [w nextPutAll: '. ']. w nextPutAll: a].
      w nextPutAll: '} receiver: self. '.
      "avant le reste au même endroit (fin d'une méthode vide)"
      edits addFirst: {at. at. w contents. ''}].
    ^self render: src from: 0 to: src size edits: edits asArray
  ]
  "texte de la valeur rendue par un ^ (positions 0, fin exclue) : les parenthèses qui l'entourent
   comprises (le noeud ne les compte pas)"
  TypeContracts class >> valueSpanOf: aReturn in: src [
    | a b |
    a := aReturn value start.
    "après le ^ : ce qui précède la valeur (parenthèses ouvrantes)"
    [a > 0 and: [(src at: a) ~= $^]] whileTrue: [a := a - 1].
    a = 0 ifTrue: [^nil].
    b := aReturn value stop.
    [(self parenBalanceOf: (src copyFrom: a + 1 to: b)) > 0] whileTrue: [
      [b < src size and: [(src at: b + 1) ~= $)]] whileTrue: [b := b + 1].
      b >= src size ifTrue: [^nil].
      b := b + 1].
    ^{a. b}
  ]
  "parenthèses ouvertes moins fermées, hors chaînes, commentaires, caractères $x"
  TypeContracts class >> parenBalanceOf: aString [
    | n i c |
    n := 0. i := 1.
    [i <= aString size] whileTrue: [
      c := aString at: i.
      c = $$ ifTrue: [i := i + 1] ifFalse: [
      (c = $' or: [c = $"]) ifTrue: [| q |
        q := c. i := i + 1.
        [i <= aString size and: [(aString at: i) ~= q]] whileTrue: [i := i + 1]] ifFalse: [
      c = $( ifTrue: [n := n + 1].
      c = $) ifTrue: [n := n - 1]]].
      i := i + 1].
    ^n
  ]
  "edits : {début (0). fin exclue. avant. après} : une insertion (début = fin) ou une valeur
   entourée, dont les modifications intérieures (retours dans un bloc rendu) sont faites dedans ;
   à positions égales, dans l'ordre de la liste"
  TypeContracts class >> render: src from: lo to: hi edits: edits [
    | out pos rest |
    out := WriteStream on: String new.
    pos := lo.
    rest := edits asOrderedCollection.
    [rest isEmpty] whileFalse: [| e inner |
      e := rest inject: rest first into: [:best :x | (x at: 1) < (best at: 1) ifTrue: [x] ifFalse: [best]].
      rest remove: e.
      inner := rest select: [:x | (e at: 2) > (e at: 1) and: [(x at: 1) >= (e at: 1) and: [(x at: 2) <= (e at: 2)]]].
      inner do: [:x | rest remove: x].
      (e at: 1) < pos ifTrue: [^nil].
      out nextPutAll: (src copyFrom: pos + 1 to: (e at: 1)); nextPutAll: (e at: 3).
      (e at: 2) > (e at: 1) ifTrue: [| t |
        t := self render: src from: (e at: 1) to: (e at: 2) edits: inner.
        t isNil ifTrue: [^nil].
        out nextPutAll: t].
      out nextPutAll: (e at: 4).
      pos := e at: 2].
    out nextPutAll: (src copyFrom: pos + 1 to: hi).
    ^out contents
  ]
  "--- gardes (appelées par les méthodes gardées)"
  "Busy posé avant tout envoi : une garde ne passe pas par une autre méthode gardée"
  TypeContracts class >> enter: id args: args receiver: r [
    | g caller |
    Busy == true ifTrue: [^self].
    Busy := true.
    caller := thisContext sender sender.
    [g := self guarded at: id ifAbsent: [nil].
     g isNil ifFalse: [
       (g at: 3) args doWithIndex: [:t :i |
         (i <= args size and: [(self conformance value: (args at: i) conforms: t) not]) ifTrue: [
           self violation: g what: 'argument ' , i printString expected: t value: (args at: i)
             responsible: #sender blame: 'l''appelant ' , (self describe: caller)]]]]
      ensure: [Busy := false]
  ]
  TypeContracts class >> result: v of: id receiver: r [
    | g t ok |
    Busy == true ifTrue: [^v].
    Busy := true.
    [g := self guarded at: id ifAbsent: [nil].
     g isNil ifFalse: [
       t := (g at: 3) result.
       ok := t isSelfType
         ifTrue: [(self conformance classOfValue: v) isNil or: [self conformance class: v class conforms: t self: r class]]
         ifFalse: [self conformance value: v conforms: t].
       ok ifFalse: [
         self violation: g what: 'résultat' expected: t value: v responsible: #receiver
           blame: 'la méthode ' , (g at: 1) name , '>>' , (g at: 2)]]]
      ensure: [Busy := false].
    ^v
  ]
  TypeContracts class >> describe: aContext [
    | m c |
    aContext isNil ifTrue: [^'?'].
    "un bloc : la méthode qui le contient (contexte englobant, champ 6)"
    c := aContext.
    [c method selector isNil and: [(c instVarAt: 6) notNil]] whileTrue: [c := c instVarAt: 6].
    m := c method.
    ^(m respondsTo: #methodClass)
      ifTrue: [(m methodClass isNil ifTrue: ['?'] ifFalse: [m methodClass name]) , '>>' , (m selector ifNil: ['?'])]
      ifFalse: ['?']
  ]
  TypeContracts class >> violation: g what: w expected: t value: v responsible: r blame: aString [
    | e |
    e := TypeContractError new.
    e setBoundary: (g at: 1) name , '>>' , (g at: 2) selector: (g at: 2) what: w expected: t value: v responsible: r.
    e blame: aString.
    Mode == #log ifTrue: [^self violations add: e messageText].
    ^e signal
  ]
]

"Types observés à l'exécution (épique #279, étape 2), à la façon de MonkeyType ou TypeProf. Le
 temps d'un bloc, les méthodes des classes données sont recompilées avec un prologue qui note la
 classe de chaque argument (TypeObserver class >> note:args:), puis les originales reviennent ;
 coupé, rien ne change. À la fin, les variables d'instance des objets vivants de ces classes
 (allInstances, 1000 au plus par classe) sont relevées. Le résultat sert de propositions (TypeFacts
 en mode proposition : observed:), jamais de faits.

   obs := TypeObserver observeClasses: {Account} during: [AccountTest suite run].
   obs typeOfArg: 1 of: Account >> #deposit:.     obs typeOfIvar: 'balance' in: Account.

 Huit classes au plus par argument ou variable (au-delà : any). Une note ne se fait pas pendant une
 autre (classes du noyau observées : pas de récursion)."
Object subclass: TypeObserver [
  | methods args ivars |
  Current := nil.
  Busy := false.
  TypeObserver class >> sharedVariables [ ^#(#Current #Busy) ]
  TypeObserver class >> maxClasses [ ^8 ]
  init [ methods := Dictionary new. args := IdentityDictionary new. ivars := IdentityDictionary new ]
  TypeObserver class >> observeClasses: classes during: aBlock [
    | o todo |
    o := self new init; yourself.
    todo := OrderedCollection new.
    classes do: [:c | {c instanceClass. c instanceClass class} do: [:side |
      side selectors asArray do: [:sel | | m |
        m := side compiledMethodAt: sel.
        (m primitive <= 0 and: [m numArgs > 0]) ifTrue: [
          (o observedVersionOf: m) ifNotNil: [:cm | todo add: {side. sel. m. cm}]]]]].
    Current := o.
    [todo do: [:t | (t at: 1) primInstall: (t at: 4) selector: (t at: 2)].
     aBlock value]
      ensure: [
        Current := nil.
        todo do: [:t |
          (((t at: 1) includesSelector: (t at: 2)) and: [((t at: 1) compiledMethodAt: (t at: 2)) == (t at: 4)])
            ifTrue: [(t at: 1) primInstall: (t at: 3) selector: (t at: 2)]]].
    o noteIvarsOf: classes.
    ^o
  ]
  "la méthode avec le prologue, ou nil (source illisible, échec de compilation)"
  observedVersionOf: m [
    | src node at id text cm stmts w |
    src := m source.
    src isNil ifTrue: [^nil].
    node := [StParser parseMethod: src] on: Error do: [:e | nil].
    (node isNil or: [node primitive ~= 0]) ifTrue: [^nil].
    stmts := node body statements.
    stmts isEmpty
      ifTrue: [at := src size. [at > 0 and: [(src at: at) ~= $]]] whileTrue: [at := at - 1]. at = 0 ifTrue: [^nil]. at := at - 1]
      ifFalse: [at := stmts first start].
    id := methods size + 1.
    w := WriteStream on: String new.
    w nextPutAll: 'TypeObserver note: '; print: id; nextPutAll: ' args: {'.
    node argumentNames doWithIndex: [:a :i | i > 1 ifTrue: [w nextPutAll: '. ']. w nextPutAll: a].
    w nextPutAll: '}. '.
    text := TypeContracts render: src from: 0 to: src size edits: {{at. at. w contents. ''}}.
    text isNil ifTrue: [^nil].
    cm := [StCompiler compile: text in: m methodClass install: false] on: Error do: [:e | nil].
    (cm isKindOf: CompiledMethod) ifFalse: [^nil].
    cm instVarAt: 9 put: src.
    methods at: id put: m.
    ^cm
  ]
  TypeObserver class >> note: id args: values [
    | o |
    o := Current.
    (o isNil or: [Busy == true]) ifTrue: [^self].
    Busy := true.
    [o note: id args: values] ensure: [Busy := false]
  ]
  note: id args: values [
    | m sets |
    m := methods at: id ifAbsent: [^self].
    sets := args at: m ifAbsentPut: [(1 to: values size) collect: [:i | IdentitySet new]].
    values doWithIndex: [:v :i | self add: v basicClass to: (sets at: i)]
  ]
  add: aClass to: aSet [ (aSet includes: #many) ifFalse: [aSet size >= self class maxClasses ifTrue: [aSet add: #many] ifFalse: [aSet add: aClass]] ]
  noteIvarsOf: classes [
    classes do: [:c | | k names per insts |
      k := c instanceClass.
      names := k allInstVarNames.
      per := ivars at: k ifAbsentPut: [Dictionary new].
      insts := [k allInstances] on: Error do: [:e | #()].
      (insts first: (insts size min: 1000)) do: [:x |
        names doWithIndex: [:n :i | self add: (x instVarAt: i) basicClass to: (per at: n asString ifAbsentPut: [IdentitySet new])]]]
  ]
  "classes vues (IdentitySet, #many : trop), nil si rien n'a été vu"
  argClassesOf: aMethod at: i [ ^(args at: aMethod ifAbsent: [^nil]) at: i ifAbsent: [nil] ]
  ivarClassesNamed: aString in: aClass [
    | k |
    k := aClass.
    [k notNil] whileTrue: [((ivars at: k ifAbsent: [nil]) ifNotNil: [:per | per at: aString ifAbsent: [nil]]) ifNotNil: [:s | ^s]. k := k superclass].
    ^nil
  ]
  "type d'un ensemble de classes vues (nil : rien) ; sans nil si withoutNil"
  TypeObserver class >> typeOf: aSet withoutNil: aBoolean [
    | ts |
    aSet isNil ifTrue: [^nil].
    (aSet includes: #many) ifTrue: [^TyType any].
    ts := OrderedCollection new.
    aSet do: [:c |
      c == UndefinedObject
        ifTrue: [aBoolean ifFalse: [ts add: TyType nilType]]
        ifFalse: [ts add: (c isMeta ifTrue: [TyType any] ifFalse: [TyType named: c name asString])]].
    ts isEmpty ifTrue: [^nil].
    ^TyType union: ts asArray
  ]
  typeOfArg: i of: aMethod [ ^self class typeOf: (self argClassesOf: aMethod at: i) withoutNil: false ]
  typeOfIvar: aString in: aClass [ ^self class typeOf: (self ivarClassesNamed: aString in: aClass) withoutNil: true ]
  observedMethodCount [ ^args size ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array BoundaryTypeError CompiledMethod Dictionary Error IdentityDictionary IdentitySet Object
  OrderedCollection StCompiler StParser String TyType TypeConformance TypecheckCommand TypedBoundary
  UndefinedObject WriteStream"
