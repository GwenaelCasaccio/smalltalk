"Le nil, étape 0 (épique #280, #495) : recensement de l'initialisation des variables d'instance.
 Lu dans les bytecodes, sans inférence. Pour chaque variable d'instance d'une classe :
   #constructed   écrite par l'initialisation de tous les constructeurs de la classe ;
   #partly        écrite par l'initialisation de certains constructeurs seulement ;
   #lazy          écrite par son accesseur (même nom, sans argument), qui la lit aussi :
                  initialisation paresseuse, ^x ifNil: [x := …] ;
   #optional      écrite par d'autres méthodes seulement : nil après la construction ;
   #neverWritten  jamais écrite par une méthode (réflexion, décodage, primitive).
 Constructeur : méthode de classe (de la classe ou d'une superclasse) qui envoie new, basicNew,
 new: ou basicNew: à self ou à super, puis des messages à l'objet obtenu (gardé dans un temporaire,
 dupliqué par une cascade, ou rendu par un message envoyé à l'objet neuf) : ce sont les entrées de
 son initialisation. L'initialisation est faite des méthodes de ces entrées et, en remontant, des
 messages qu'elles envoient à self ou à super. Une classe sans constructeur reconnu : ses variables
 écrites par une autre méthode sont #optional, et la classe est notée sans constructeur (objets
 décodés, créés par basicNew ailleurs, ou classes jamais instanciées)."
Object subclass: InitCensus [
  | classes rows inits facts memo definite depEnv proven |
  InitCensus class >> categories [ ^#(#constructed #partly #lazy #optional #neverWritten) ]
  InitCensus class >> creationSelectors [ ^#(#new #basicNew #new: #basicNew:) ]
  "tout le système, ou les classes données"
  InitCensus class >> system [ ^self classes: TypeStats allClasses ]
  InitCensus class >> classes: aCollection [ ^self new setClasses: aCollection ]
  setClasses: aCollection [
    classes := aCollection reject: [:c | c isMeta].
    inits := IdentityDictionary new
  ]

  "--- lecture des bytecodes"
  "la méthode et ses blocs (littéraux de PUSH_BLOCK), en remontant"
  codesOf: m do: aBlock [
    | code n pc op |
    aBlock value: m.
    code := m instVarAt: 5. n := code size. pc := 1.
    [pc <= n] whileTrue: [
      op := code at: pc.
      (op = 23 and: [pc < n]) ifTrue: [| b |
        b := m literals at: (code at: pc + 1) + 1 ifAbsent: [nil].
        b class == CompiledMethod ifTrue: [self codesOf: b do: aBlock]].
      pc := pc + (TypeFacts lengthOf: op)]
  ]
  "indices (à partir de 0) des variables écrites (STORE_IVAR) et lues (PUSH_IVAR) par m et ses blocs"
  stores: m [ ^self ivarOps: 10 in: m ]
  reads: m [ ^self ivarOps: 6 in: m ]
  ivarOps: anOp in: m [
    | r |
    r := Set new.
    self codesOf: m do: [:c | | code n pc op |
      code := c instVarAt: 5. n := code size. pc := 1.
      [pc <= n] whileTrue: [
        op := code at: pc.
        (op = anOp and: [pc < n]) ifTrue: [r add: (code at: pc + 1)].
        pc := pc + (TypeFacts lengthOf: op)]].
    ^r
  ]
  "envois de m (et de ses blocs) dont le receveur est de l'étiquette tag : #self (self), #super
   (envoi à super), #fresh (objet neuf d'une création envoyée à self ou à super) ; un ensemble de
   sélecteurs"
  sendsOf: m to: tag [ ^(self factsOf: m) at: tag ]
  "ce que m et ses blocs font, lu par un parcours linéaire qui suit la pile (le code produit par le
   compilateur est structuré) et les temporaires qui gardent un objet neuf. Clés : #self #super
   #fresh (sélecteurs envoyés à chacun) ; #created (créations envoyées à self ou à super :
   {sélecteur. envoi à super}) ; #calls (sélecteur envoyé à self -> sélecteurs envoyés à son
   résultat) ; #returns (ce que rendent les retours de la méthode : #fresh, #self, #other,
   {#sent. sélecteur} résultat d'un message à l'objet neuf, {#call. sélecteur} résultat d'un envoi
   à self). Gardé par méthode (une méthode compilée ne change pas)"
  factsOf: m [
    facts isNil ifTrue: [facts := IdentityDictionary new].
    ^facts at: m ifAbsentPut: [| d |
      d := Dictionary new.
      #(#self #super #fresh #created #returns #argsTo) do: [:k | d at: k put: Set new].
      d at: #calls put: Dictionary new.
      d at: #pragma put: (self class hasConstructorPragma: m).
      self codesOf: m do: [:c | self scan: c main: c == m pragma: (d at: #pragma) into: d].
      d]
  ]
  "pragma <constructor> dans le source (les pragmas ne sont pas gardés dans la méthode compilée)"
  InitCensus class >> hasConstructorPragma: m [
    | src |
    m methodClass isNil ifTrue: [^false].
    m methodClass isMeta ifFalse: [^false].
    src := [m source] on: Error do: [:e | nil].
    ^src notNil and: [src isString and: [(src indexOfSubstring: '<constructor>') > 0]]
  ]
  "étiquette d'un objet de la pile : #self #fresh #other, ou {#sent. sel} / {#call. sel}"
  isFresh: t [ ^t == #fresh or: [t isArray and: [(t at: 1) == #sent]] ]
  "{#call. sel} : résultat d'un envoi de sel à self ; {#callSent. sel. sel2} : résultat de sel2
   envoyé à ce résultat (et ainsi de suite)"
  isCall: t [ ^t isArray and: [(t at: 1) == #call or: [(t at: 1) == #callSent]] ]
  "cible (à partir de 1) du saut à pc (JUMP, JUMP_FALSE, JUMP_TRUE : adresse sur 16 bits, petit
   boutiste, à partir de 0), nil si ce n'en est pas un"
  InitCensus class >> jumpTargetAt: pc in: code [
    | op |
    op := code at: pc.
    (op between: 20 and: 22) ifFalse: [^nil].
    pc + 2 > code size ifTrue: [^nil].
    ^(code at: pc + 1) + ((code at: pc + 2) * 256) + 1
  ]
  scan: c main: isMain pragma: anyCreation into: d [
    | code n pc op stack temps lits push pop top live saved |
    code := c instVarAt: 5. n := code size. pc := 1. lits := c literals.
    stack := OrderedCollection new.
    temps := Dictionary new.
    push := [:t | stack addLast: t].
    pop := [:k | | v | v := nil. k timesRepeat: [stack isEmpty ifFalse: [v := stack removeLast]]. v].
    top := [stack isEmpty ifTrue: [#other] ifFalse: [stack last]].
    "atteignabilité : le code après un retour ou un saut n'est atteint que par un saut ; la pile y
     est celle du premier saut vu vers lui"
    live := true.
    saved := Dictionary new.
    [pc <= n] whileTrue: [| x y |
      (saved includesKey: pc) ifTrue: [
        live ifFalse: [stack := (saved at: pc) copy].
        live := true].
      op := code at: pc.
      x := pc < n ifTrue: [code at: pc + 1] ifFalse: [0].
      y := pc + 1 < n ifTrue: [code at: pc + 2] ifFalse: [0].
      live ifFalse: [op := -1].
      op = 0 ifTrue: [push value: #self].
      ((op between: 1 and: 4) or: [op = 6 or: [op = 7 or: [op = 8 or: [op = 23 or: [(op between: 29 and: 30) or: [op = 32]]]]]]) ifTrue: [push value: #other].
      op = 5 ifTrue: [push value: (temps at: x ifAbsent: [(isMain and: [x < c numArgs]) ifTrue: [Array with: #arg with: x + 1] ifFalse: [#other]])].
      op = 9 ifTrue: [temps at: x put: top value].
      op = 13 ifTrue: [pop value: 1].
      op = 14 ifTrue: [push value: top value].
      (op = 15 or: [op = 16 or: [op = 28]]) ifTrue: [| sel rcv creation tag |
        sel := lits at: x + 1 ifAbsent: [nil].
        "arguments de la méthode passés tels quels à l'objet neuf : {sélecteur. position. argument}"
        (sel isSymbol and: [stack size > y and: [self isFresh: (stack at: stack size - y)]]) ifTrue: [
          1 to: y do: [:i | | a |
            a := stack at: stack size - y + i.
            (a isArray and: [(a at: 1) == #arg]) ifTrue: [(d at: #argsTo) add: {sel. i. a at: 2}]]].
        pop value: y.
        rcv := pop value: 1.
        op = 16 ifTrue: [rcv := #super].
        tag := (rcv isArray and: [(rcv at: 1) == #sent]) ifTrue: [#fresh] ifFalse: [rcv].
        (sel isSymbol and: [tag == #self or: [tag == #super or: [tag == #fresh]]]) ifTrue: [(d at: tag) add: sel].
        (sel isSymbol and: [self isCall: rcv]) ifTrue: [
          ((d at: #calls) at: (rcv at: 2) ifAbsentPut: [Set new]) add: sel].
        creation := (self class creationSelectors includes: sel) and: [rcv == #self or: [rcv == #super or: [anyCreation]]].
        creation ifTrue: [(d at: #created) add: {sel. rcv == #super}].
        push value: (creation
          ifTrue: [#fresh]
          ifFalse: [(self isFresh: rcv)
            ifTrue: [Array with: #sent with: sel]
            ifFalse: [(self isCall: rcv)
              ifTrue: [Array with: #callSent with: (rcv at: 2) with: sel]
              ifFalse: [(rcv == #self and: [sel isSymbol]) ifTrue: [Array with: #call with: sel] ifFalse: [#other]]]])].
      (op = 26 or: [op = 33]) ifTrue: [pop value: 2. push value: #other].
      "retours de la méthode : RETURN_TOP et RETURN_SELF dans son code, RETURN_HOME dans ses blocs"
      ((isMain and: [op = 17]) or: [isMain not and: [op = 27]]) ifTrue: [| t |
        t := top value.
        (d at: #returns) add: ((t == #fresh or: [t == #self or: [(self isFresh: t) or: [self isCall: t]]]) ifTrue: [t] ifFalse: [#other])].
      (isMain and: [op = 18]) ifTrue: [(d at: #returns) add: #self].
      "(RETURN_TOP, BLOCK_RETURN, RETURN_HOME, sauts conditionnels ; RETURN_SELF ne dépile rien)"
      (op = 17 or: [op = 19 or: [op = 21 or: [op = 22 or: [op = 27]]]]) ifTrue: [pop value: 1].
      (op between: 20 and: 22) ifTrue: [| t |
        t := self class jumpTargetAt: pc in: code.
        (t notNil and: [t > pc]) ifTrue: [saved at: t ifAbsentPut: [stack copy]]].
      ((op between: 17 and: 20) or: [op = 27]) ifTrue: [live := false].
      pc := pc + (TypeFacts lengthOf: (code at: pc))]
  ]

  "--- constructeurs et initialisation"
  "méthode de classe de aClass (côté classe) trouvée pour sel, nil sinon"
  classSide: sel of: aClass [
    | m |
    m := self lookup: sel from: aClass class.
    ^(m notNil and: [m methodClass notNil and: [m methodClass isMeta]]) ifTrue: [m] ifFalse: [nil]
  ]
  "m (méthode de classe) est-elle un constructeur pour aClass ? Elle crée un objet neuf (création
   envoyée à self ou à super, ou à tout receveur sous <constructor>) et lui envoie des messages ou
   le rend, ou elle appelle un constructeur de la classe et en fait autant de son résultat"
  isConstructor: m for: aClass [ ^self isConstructor: m for: aClass depth: 4 ]
  isConstructor: m for: aClass depth: k [
    | f |
    f := self factsOf: m.
    ((f at: #created) notEmpty and: [(f at: #fresh) notEmpty or: [(f at: #returns) anySatisfy: [:r | self isFresh: r]]]) ifTrue: [^true].
    k = 0 ifTrue: [^false].
    ^(self constructorCallsOf: m for: aClass depth: k) notEmpty
  ]
  "sélecteurs des constructeurs appelés par m (envois à self dont le résultat reçoit des messages ou
   est rendu)"
  constructorCallsOf: m for: aClass depth: k [
    | f r |
    f := self factsOf: m.
    r := Set new.
    (f at: #calls) keysDo: [:sel | r add: sel].
    (f at: #returns) do: [:x | (self isCall: x) ifTrue: [r add: (x at: 2)]].
    ^r select: [:sel | | g |
      g := self classSide: sel of: aClass.
      g notNil and: [g ~~ m and: [self isConstructor: g for: aClass depth: k - 1]]]
  ]
  "méthodes de classe de aClass et de ses superclasses (la plus proche d'abord) qui sont des
   constructeurs : {méthode. sélecteurs d'entrée}"
  constructorsOf: aClass [
    | r seen k |
    r := OrderedCollection new.
    seen := Set new.
    k := aClass class.
    [k notNil and: [k isMeta]] whileTrue: [
      k selectorsAndMethodsDo: [:s :m | (seen includes: s) ifFalse: [
        seen add: s.
        (self isConstructor: m for: aClass) ifTrue: [
          r add: {m. self entriesOf: m for: aClass visiting: IdentitySet new}]]].
      k := k superclass].
    ^r
  ]
  "sélecteurs d'entrée de m : messages à l'objet neuf, et ceux des constructeurs qu'elle atteint
   (création qui atteint un new redéfini ou le super new d'une superclasse, constructeur appelé et
   les messages envoyés à son résultat)"
  entriesOf: m for: aClass visiting: seen [
    | f r |
    seen add: m.
    f := self factsOf: m.
    r := Set withAll: (f at: #fresh).
    (f at: #created) do: [:e | | from target |
      from := (e at: 2)
        ifTrue: [m methodClass isNil ifTrue: [nil] ifFalse: [m methodClass superclass]]
        ifFalse: [aClass class].
      target := from isNil ifTrue: [nil] ifFalse: [self lookup: (e at: 1) from: from].
      (target notNil and: [(seen includes: target) not and: [target methodClass notNil and: [target methodClass isMeta]]])
        ifTrue: [r addAll: (self entriesOf: target for: aClass visiting: seen)]].
    (self constructorCallsOf: m for: aClass depth: 4) do: [:sel | | g |
      g := self classSide: sel of: aClass.
      (seen includes: g) ifFalse: [r addAll: (self entriesOf: g for: aClass visiting: seen)].
      r addAll: ((f at: #calls) at: sel ifAbsent: [#()])].
    ^r
  ]
  "le résultat de m (constructeur de aClass) est-il toujours l'objet neuf ? Chaque retour rend
   l'objet créé, le résultat d'un message à l'objet neuf dont la méthode rend toujours self, ou le
   résultat d'un constructeur de la classe qui l'est aussi (TypeEnvironment : résultat instance)"
  returnsInstance: m for: aClass [
    | d |
    memo isNil ifTrue: [memo := IdentityDictionary new].
    d := memo at: m ifAbsentPut: [IdentityDictionary new].
    ^d at: aClass ifAbsentPut: [self returnsInstance: m for: aClass depth: 4]
  ]
  returnsInstance: m for: aClass depth: k [
    | rs |
    (self isConstructor: m for: aClass) ifFalse: [^false].
    rs := (self factsOf: m) at: #returns.
    rs isEmpty ifTrue: [^false].
    ^rs allSatisfy: [:x |
      x == #fresh or: [
        (x isArray and: [(x at: 1) == #sent and: [| g | g := self lookup: (x at: 2) from: aClass. g notNil and: [self returnsSelf: g]]]) or: [
          (self isCall: x) and: [k > 0 and: [| g |
            g := self classSide: (x at: 2) of: aClass.
            g notNil and: [g ~~ m and: [(self returnsInstance: g for: aClass depth: k - 1) and: [
              (x at: 1) == #call or: [| h | h := self lookup: (x at: 3) from: aClass. h notNil and: [self returnsSelf: h]]]]]]]]]]
  ]
  "méthode d'instance qui rend toujours son receveur (yourself, setX: sans ^, ^self)"
  returnsSelf: m [
    | rs |
    rs := (self factsOf: m) at: #returns.
    ^rs notEmpty and: [rs allSatisfy: [:x | x == #self]]
  ]
  "méthodes d'instance de l'initialisation à partir des sélecteurs d'entrée, en remontant les
   envois à self (cherchés depuis aClass) et à super (depuis la superclasse de la classe de la
   méthode)"
  initializationOf: aClass entries: selectors [
    | done todo |
    done := IdentitySet new.
    todo := OrderedCollection new.
    selectors do: [:s | (self lookup: s from: aClass) ifNotNil: [:m | todo add: m]].
    [todo isEmpty] whileFalse: [| m |
      m := todo removeFirst.
      (done includes: m) ifFalse: [
        done add: m.
        (self sendsOf: m to: #self) do: [:s | (self lookup: s from: aClass) ifNotNil: [:g | todo add: g]].
        (self sendsOf: m to: #super) do: [:s | | sup |
          sup := m methodClass isNil ifTrue: [nil] ifFalse: [m methodClass superclass].
          sup isNil ifFalse: [(self lookup: s from: sup) ifNotNil: [:g | todo add: g]]]]].
    ^done
  ]
  "constructeurs qui comptent pour aClass : ceux qu'elle définit, sinon ceux qu'elle hérite (une
   classe qui définit les siens n'est pas faite pour les constructeurs génériques de ses
   superclasses : Interval et Collection class>>with:)"
  ownConstructorsOf: aClass [
    | all own |
    all := self constructorsOf: aClass.
    own := all select: [:e | (e at: 1) methodClass == aClass class].
    ^own isEmpty ifTrue: [all] ifFalse: [own]
  ]
  "variables (indices) écrites par l'initialisation de chaque constructeur de aClass"
  initStoresOf: aClass [
    ^inits at: aClass ifAbsentPut: [
      (self ownConstructorsOf: aClass) collect: [:e | | s |
        s := Set new.
        (self initializationOf: aClass entries: (e at: 2)) do: [:m | s addAll: (self stores: m)].
        {e at: 1. s}]]
  ]

  "méthode de aSymbol trouvée depuis aClass en remontant, nil sinon"
  lookup: aSymbol from: aClass [
    | c |
    c := aClass whichClassIncludesSelector: aSymbol.
    ^c isNil ifTrue: [nil] ifFalse: [c compiledMethodAt: aSymbol ifAbsent: [nil]]
  ]

  "--- affectation définie (#497)"
  "environnement qui relève les méthodes lues (cache des vérifications)"
  depEnv: anEnv [ depEnv := anEnv ]
  note: aMethod in: used [ used add: aMethod ]
  "variables (indices) affectées sur tous les chemins qui finissent normalement m, pour un objet de
   aClass : côté instance, celles de self ; côté classe (constructeur), celles de l'objet construit.
   Une analyse en avant sur les bytecodes, comme le definite assignment de Java : à une jonction,
   l'intersection des chemins ; un saut arrière ne retire rien (une affectation ne fait qu'ajouter).
   Un envoi à self (à l'objet construit) ajoute celles de la méthode trouvée, une création ou un
   appel d'un autre constructeur celles de ce constructeur ; une affectation dans un bloc non en
   ligne ne compte pas (il peut ne pas être exécuté). Une méthode qui ne finit jamais normalement
   (elle signale toujours) affecte tout. Gardé ; un appel récursif n'affecte rien"
  definiteIn: m for: aClass [ ^(self definiteEntryOf: m for: aClass) at: 1 ]
  definiteEntryOf: m for: aClass [
    | d e |
    definite isNil ifTrue: [definite := IdentityDictionary new].
    d := definite at: m ifAbsentPut: [IdentityDictionary new].
    e := d at: aClass ifAbsent: [nil].
    e isNil ifFalse: [
      depEnv isNil ifFalse: [(e at: 2) do: [:g | depEnv noteDep: g]].
      ^e].
    d at: aClass put: {Set new. #()}.
    e := self computeDefinite: m for: aClass.
    d at: aClass put: e.
    depEnv isNil ifFalse: [(e at: 2) do: [:g | depEnv noteDep: g]].
    ^e
  ]
  computeDefinite: m for: aClass [
    | code n pc op stack temps lits state live saved exits classSide used obj all add |
    code := m instVarAt: 5. n := code size. pc := 1. lits := m literals.
    classSide := m methodClass notNil and: [m methodClass isMeta].
    stack := OrderedCollection new.
    temps := Dictionary new.
    state := Set new.
    used := IdentitySet new.
    used add: m.
    all := Set withAll: (0 to: aClass allInstVarNames size - 1).
    obj := #obj.
    live := true.
    saved := Dictionary new.
    exits := nil.
    add := [:g | g isNil ifFalse: [| e | e := self definiteEntryOf: g for: aClass. state addAll: (e at: 1). used add: g; addAll: (e at: 2)]].
    [pc <= n] whileTrue: [| x y len |
      (saved includesKey: pc) ifTrue: [| s |
        s := saved at: pc.
        live
          ifTrue: [state := Set withAll: (state select: [:v | (s at: 1) includes: v])]
          ifFalse: [state := Set withAll: (s at: 1). stack := (s at: 2) copy].
        live := true].
      op := code at: pc.
      len := TypeFacts lengthOf: op.
      x := pc < n ifTrue: [code at: pc + 1] ifFalse: [0].
      y := pc + 1 < n ifTrue: [code at: pc + 2] ifFalse: [0].
      live ifTrue: [
        op = 0 ifTrue: [stack addLast: #self].
        ((op between: 1 and: 4) or: [op = 6 or: [op = 7 or: [op = 8 or: [op = 23 or: [(op between: 29 and: 30) or: [op = 32]]]]]]) ifTrue: [stack addLast: #other].
        op = 5 ifTrue: [stack addLast: (temps at: x ifAbsent: [#other])].
        op = 9 ifTrue: [temps at: x put: (stack isEmpty ifTrue: [#other] ifFalse: [stack last])].
        (op = 10 and: [classSide not]) ifTrue: [state add: x].
        op = 13 ifTrue: [stack isEmpty ifFalse: [stack removeLast]].
        op = 14 ifTrue: [stack addLast: (stack isEmpty ifTrue: [#other] ifFalse: [stack last])].
        (op = 15 or: [op = 16 or: [op = 28]]) ifTrue: [| sel rcv res |
          sel := lits at: x + 1 ifAbsent: [nil].
          y timesRepeat: [stack isEmpty ifFalse: [stack removeLast]].
          rcv := stack isEmpty ifTrue: [#other] ifFalse: [stack removeLast].
          op = 16 ifTrue: [rcv := #super].
          res := #other.
          sel isSymbol ifTrue: [
            classSide
              ifFalse: [
                rcv == #self ifTrue: [add value: (self lookup: sel from: aClass)].
                rcv == #super ifTrue: [add value: (self lookup: sel from: m methodClass superclass)]]
              ifTrue: [
                rcv == obj ifTrue: [add value: (self lookup: sel from: aClass). res := obj].
                ((rcv == #self or: [rcv == #super]) and: [rcv ~~ obj]) ifTrue: [| g |
                  g := rcv == #super
                    ifTrue: [self lookup: sel from: m methodClass superclass]
                    ifFalse: [self classSide: sel of: aClass].
                  (self class creationSelectors includes: sel) ifTrue: [res := obj].
                  (g notNil and: [g methodClass notNil and: [g methodClass isMeta and: [self isConstructor: g for: aClass]]]) ifTrue: [
                    add value: g. res := obj]]]].
          stack addLast: res].
        (op = 26 or: [op = 33]) ifTrue: [
          2 timesRepeat: [stack isEmpty ifFalse: [stack removeLast]]. stack addLast: #other].
        "côté classe, seuls les retours de l'objet construit comptent (^nil, ^self error:, un objet
         d'une autre classe ne construisent pas celui-ci)"
        ((op = 17 or: [op = 18]) and: [classSide not or: [op = 17 and: [stack notEmpty and: [stack last == obj]]]]) ifTrue: [
          exits := exits isNil ifTrue: [(Set withAll: state)] ifFalse: [Set withAll: (exits select: [:v | state includes: v])]].
        (op = 17 or: [op = 19 or: [op = 21 or: [op = 22 or: [op = 27]]]]) ifTrue: [stack isEmpty ifFalse: [stack removeLast]].
        (op between: 20 and: 22) ifTrue: [| t |
          t := self class jumpTargetAt: pc in: code.
          (t notNil and: [t > pc]) ifTrue: [
            (saved includesKey: t)
              ifTrue: [| s | s := saved at: t. saved at: t put: {Set withAll: ((s at: 1) select: [:v | state includes: v]). s at: 2}]
              ifFalse: [saved at: t put: {(Set withAll: state). stack copy}]]].
        ((op between: 17 and: 20) or: [op = 27]) ifTrue: [live := false]].
      pc := pc + len].
    (live and: [classSide not]) ifTrue: [exits := exits isNil ifTrue: [(Set withAll: state)] ifFalse: [Set withAll: (exits select: [:v | state includes: v])]].
    ^{exits ifNil: [all]. used asArray}
  ]
  "x (nom) est-elle paresseuse dans aClass : son accesseur (même nom, sans argument) la lit et l'écrit"
  isLazy: x in: aClass [
    | m i |
    i := aClass allInstVarNames indexOf: x asSymbol.
    i = 0 ifTrue: [i := (aClass allInstVarNames collect: [:v | v asString]) indexOf: x asString].
    i = 0 ifTrue: [^false].
    m := self lookup: x asSymbol from: aClass.
    m isNil ifTrue: [^false].
    ^m numArgs = 0 and: [((self stores: m) includes: i - 1) and: [(self reads: m) includes: i - 1]]
  ]
  "variables de aClass que le constructeur m n'affecte pas sur tous ses chemins (noms)"
  unassignedBy: m for: aClass [
    | d names |
    d := self definiteIn: m for: aClass.
    names := aClass allInstVarNames.
    ^((0 to: names size - 1) reject: [:i | d includes: i]) collect: [:i | (names at: i + 1) asString]
  ]
  "variables affectées sur tous les chemins de tous les constructeurs qui comptent pour aClass
   (noms) ; vide sans constructeur"
  provenOf: aClass [
    proven isNil ifTrue: [proven := IdentityDictionary new].
    ^proven at: aClass ifAbsentPut: [self computeProvenOf: aClass]
  ]
  computeProvenOf: aClass [
    | cs names r |
    cs := self ownConstructorsOf: aClass.
    cs isEmpty ifTrue: [^Set new].
    names := aClass allInstVarNames.
    r := Set withAll: (self definiteIn: (cs first at: 1) for: aClass).
    2 to: cs size do: [:i | | d |
      d := self definiteIn: ((cs at: i) at: 1) for: aClass.
      r := Set withAll: (r select: [:v | d includes: v])].
    ^(r collect: [:i | (names at: i + 1) asString]) asSet
  ]

  "--- le nil des variables lues (#499)"
  "envois unaires à une variable d'instance qui peut être nil après la construction (ni affectée par
   tous les constructeurs, ni <lateInit:> — non vu ici —) et dont nil ne comprend pas le message :
   {méthode. pc. sélecteur. variable}. Lu dans les bytecodes (PUSH_IVAR suivi de l'envoi), pour
   les classes du recensement"
  possibleNilReceivers [
    | r |
    r := OrderedCollection new.
    classes do: [:c | | names ok |
      names := c allInstVarNames.
      ok := self provenOf: c.
      c selectorsAndMethodsDo: [:s :m | | code n pc |
        code := m instVarAt: 5. n := code size. pc := 1.
        [pc + 4 <= n] whileTrue: [| op |
          op := code at: pc.
          (op = 6 and: [((code at: pc + 2) = 15 or: [(code at: pc + 2) = 28]) and: [(code at: pc + 4) = 0]]) ifTrue: [| x sel |
            x := code at: pc + 1.
            sel := m literals at: (code at: pc + 3) + 1 ifAbsent: [nil].
            (x < names size and: [sel isSymbol and: [(UndefinedObject canUnderstand: sel) not and: [(ok includes: (names at: x + 1) asString) not]]])
              ifTrue: [r add: {m. pc + 2. sel. (names at: x + 1) asString}]].
          pc := pc + (TypeFacts lengthOf: op)]]].
    ^r asArray
  ]

  "--- constructeurs typés (#496) : argument d'un constructeur rangé tel quel dans une variable"
  "{nom de la variable. constructeur. numéro de l'argument} : le constructeur passe son argument tel
   quel à une méthode d'entrée qui le range dans la variable (PUSH_TEMP puis STORE_IVAR)"
  argumentFlowOf: aClass [
    | r names |
    r := OrderedCollection new.
    names := aClass allInstVarNames.
    (self ownConstructorsOf: aClass) do: [:e | | m |
      m := e at: 1.
      ((self factsOf: m) at: #argsTo) do: [:t | | g |
        g := self lookup: (t at: 1) from: aClass.
        g isNil ifFalse: [(self ivarsStoringArg: (t at: 2) in: g) do: [:x |
          r add: {(names at: x + 1) asString. m. t at: 3}]]]].
    ^r
  ]
  "indices des variables où m range son argument i (à partir de 1) tel quel"
  ivarsStoringArg: i in: m [
    | code n pc op r |
    r := Set new.
    code := m instVarAt: 5. n := code size. pc := 1.
    [pc + 3 <= n] whileTrue: [
      op := code at: pc.
      (op = 5 and: [(code at: pc + 1) = (i - 1) and: [(code at: pc + 2) = 10]]) ifTrue: [r add: (code at: pc + 3)].
      pc := pc + (TypeFacts lengthOf: op)].
    ^r
  ]
  "types proposés pour les variables de aClass d'après les signatures déclarées de ses constructeurs
   (anEnv) : nom -> union des types des arguments qui y sont rangés ; any et les variables sans
   constructeur typé sont laissés"
  constructorTypesOf: aClass env: anEnv [
    | per r |
    per := Dictionary new.
    anEnv loadAnnotationsOf: aClass.
    (self argumentFlowOf: aClass) do: [:f | | info sig t |
      info := anEnv classInfo: aClass name asString.
      sig := info isNil ifTrue: [nil] ifFalse: [info declaredSigFor: (f at: 2) selector meta: true].
      t := sig isNil ifTrue: [TyType any] ifFalse: [sig args at: (f at: 3)].
      (per at: (f at: 1) ifAbsentPut: [OrderedCollection new]) add: t].
    r := Dictionary new.
    per keysAndValuesDo: [:k :ts | (ts anySatisfy: [:t | t isAny]) ifFalse: [r at: k put: (TyType union: ts)]].
    ^r
  ]

  "--- classement"
  "méthodes d'instance de aClass et de ses sous-classes"
  hierarchyMethodsOf: aClass do: aBlock [
    ({aClass} , aClass allSubclasses asArray) do: [:k | k isMeta ifFalse: [k selectorsAndMethodsDo: [:s :m | aBlock value: m]]]
  ]
  "{classe. variable. catégorie. sans constructeur} pour chaque variable définie par aClass"
  rowsOf: aClass [
    | own first ctors writers r |
    own := aClass instVarNames.
    own isEmpty ifTrue: [^#()].
    first := aClass allInstVarNames size - own size.
    ctors := self initStoresOf: aClass.
    writers := Dictionary new.
    self hierarchyMethodsOf: aClass do: [:m |
      (self stores: m) do: [:x | (writers at: x ifAbsentPut: [OrderedCollection new]) add: m]].
    r := OrderedCollection new.
    own doWithIndex: [:name :i | | x cat ws |
      x := first + i - 1.
      ws := writers at: x ifAbsent: [#()].
      cat := ws isEmpty
        ifTrue: [#neverWritten]
        ifFalse: [| byInit |
          byInit := ctors select: [:e | (e at: 2) includes: x].
          (ctors notEmpty and: [byInit size = ctors size])
            ifTrue: [#constructed]
            ifFalse: [byInit notEmpty
              ifTrue: [#partly]
              ifFalse: [(ws anySatisfy: [:m | m selector = name asSymbol and: [m numArgs = 0 and: [(self reads: m) includes: x]]])
                ifTrue: [#lazy]
                ifFalse: [#optional]]]].
      r add: {aClass. name. cat. ctors isEmpty}].
    ^r
  ]
  rows [
    rows isNil ifFalse: [^rows].
    rows := OrderedCollection new.
    classes do: [:c | rows addAll: (self rowsOf: c)].
    ^rows
  ]
  "catégorie d'une variable (nom) de aClass"
  categoryOf: aName in: aClass [
    (self rowsOf: aClass) do: [:r | (r at: 2) = aName ifTrue: [^r at: 3]].
    ^nil
  ]
  "comptes par catégorie : Dictionary catégorie -> nombre (#total, #noConstructor : variables des
   classes sans constructeur reconnu)"
  countsOf: someRows [
    | d |
    d := Dictionary new.
    self class categories do: [:k | d at: k put: 0].
    d at: #total put: someRows size.
    d at: #noConstructor put: 0.
    someRows do: [:r |
      d at: (r at: 3) put: (d at: (r at: 3)) + 1.
      (r at: 4) ifTrue: [d at: #noConstructor put: (d at: #noConstructor) + 1]].
    ^d
  ]
  totals [ ^self countsOf: self rows ]
  "paquet -> comptes"
  byPackage [
    | g d |
    g := Dictionary new.
    self rows do: [:r | (g at: ((r at: 1) category ifNil: ['(sans catégorie)']) ifAbsentPut: [OrderedCollection new]) add: r].
    d := Dictionary new.
    g keysAndValuesDo: [:p :rs | d at: p put: (self countsOf: rs)].
    ^d
  ]
  "nil après la construction : écrites ailleurs que par l'initialisation (#optional), ou par
   certains constructeurs seulement (#partly)"
  nilAfterConstruction [ ^self rows select: [:r | (r at: 3) == #optional or: [(r at: 3) == #partly]] ]
  "Browser (définition de la classe), le nil (#502) : l'initialisation de chaque variable propre,
   entre guillemets doubles ; vide sans variable. initialisation (vérifiée) : x construite, y
   optionnelle (vérifiée : <initStrict>, ou un paquet du noyau)"
  InitCensus class >> commentFor: aClass [
    | c s rows |
    c := self classes: {aClass}.
    rows := c rowsOf: aClass.
    rows isEmpty ifTrue: [^''].
    s := WriteStream on: String new.
    s nextPutAll: '"initialisation'.
    (self isChecked: aClass) ifTrue: [s nextPutAll: ' (vérifiée)'].
    s nextPutAll: ' :'.
    rows do: [:r | s space; nextPutAll: (r at: 2); space; nextPutAll: (self labelOf: (r at: 3))] separatedBy: [s nextPut: $,].
    s nextPut: $".
    ^s contents
  ]
  "la classe est-elle vérifiée (<initStrict>) ? par l'environnement standard s'il est construit ;
   sinon sans le construire (ouvrir un Browser ne doit pas coûter une vérification) : pragmas de
   classTypes, paquet du noyau"
  InitCensus class >> isChecked: aClass [
    | env src |
    env := TypeEnvironment standardIfBuilt.
    env isNil ifFalse: [^env isInitStrict: aClass name].
    src := DataRegistry classTypesSourceOf: aClass.
    (src notNil and: [(src includesSubstring: '<initStrict>') or: [src includesSubstring: '<typeStrict>']]) ifTrue: [^true].
    ^aClass category notNil and: [KernelInitTypes packages includes: aClass category]
  ]
  InitCensus class >> labelOf: aCategory [
    aCategory == #constructed ifTrue: [^'construite'].
    aCategory == #partly ifTrue: [^'en partie'].
    aCategory == #lazy ifTrue: [^'paresseuse'].
    aCategory == #optional ifTrue: [^'optionnelle'].
    aCategory == #neverWritten ifTrue: [^'jamais écrite'].
    ^aCategory asString
  ]
  "rapport : une ligne par paquet (trié), puis le total"
  report [
    | w line pkgs |
    w := WriteStream on: String new.
    line := [:name :d |
      w nextPutAll: name; nextPutAll: ' : '.
      w print: (d at: #total); nextPutAll: ' variables'.
      self class categories do: [:k | w nextPutAll: ', '; nextPutAll: k; nextPutAll: ' '; print: (d at: k)].
      w nextPutAll: ', sans constructeur '; print: (d at: #noConstructor); nl].
    pkgs := self byPackage.
    (pkgs keys asSortedCollection: [:a :b | a <= b]) do: [:p | line value: p value: (pkgs at: p)].
    line value: 'total' value: self totals.
    ^w contents
  ]
]

"le nil, étape 6 (#501) : les paquets du noyau (BindingInventory kernelClasses) passent les
 vérifications de l'initialisation (affectation définie dans les constructeurs, variable non
 prouvée lue T | nil) ; une classe nouvelle d'un de ces paquets les passe aussi (job CI types :
 la ligne de base ne grandit pas). Restent hors (exempt) : les paquets dont l'état est posé après la
 construction, à reprendre (journal des types, étape 6)"
TypeDeclarations subclass: KernelInitTypes [
  KernelInitTypes class >> exempt [
    ^#('Tableur' 'Discussion' 'Bureau-Composants' 'Données-Registre' 'Agenda' 'Plans')
  ]
  KernelInitTypes class >> packages [
    | s |
    s := Set new.
    BindingInventory kernelClasses do: [:c | | p |
      p := c category.
      (p isNil or: [self exempt includes: p]) ifFalse: [s add: p]].
    ^s asSortedCollection asArray
  ]
  declareIn: env [ self class packages do: [:p | env initStrictPackage: p] ]
]

"requires: Array BindingInventory CompiledMethod DataRegistry Dictionary Error IdentityDictionary IdentitySet
  Object OrderedCollection Set String TyType TypeDeclarations TypeEnvironment TypeFacts TypeStats
  UndefinedObject WriteStream"
