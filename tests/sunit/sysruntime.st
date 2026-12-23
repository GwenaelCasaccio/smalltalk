"Modules du runtime en Smalltalk système (épique #299 ; st/kernel/99-xsystemzruntime.st,
 docs/smalltalk-systeme.md) : un module par nom de fonction, invariants et leurs dépendants, en-tête de
 l'objet de l'amorçage, inclusion de SysRtBase, codec de la base objet. (La traduction assistée du Lisp,
 st/kernel/99-xsystemlisp.st, est partie avec le Lisp à l'étape 10i-3e.)"
TestCase subclass: SysRuntimeTest [
  SysRuntimeTest class >> defaultTimeoutMs [ ^120000 ]
  "collecte complète entre deux tests : les compilations des modules (gros arbres, textes) laissent
   des déchets que le marquage incrémental n'a pas encore rendus quand le test suivant de la même part
   demande un grand objet (tas du harnais à son maximum, 64 Mo)"
  tearDown [ Smalltalk gcAtOnce ]
  "le codec de la base objet (module de l'objet de l'amorçage) : mêmes octets que le code Smalltalk de référence de
   89-db.st (slowOnly), même ordre des références, mêmes objets relus"
  testRuntimeDbCodecAgreesWithItsSmalltalk [
    | schema fast slow objs oids refs res values samples dict cyc |
    schema := DbSchema new.
    fast := DbCodec on: schema.
    slow := (DbCodec on: schema) slowOnly: true; yourself.
    objs := OrderedCollection new. oids := IdentityDictionary new.
    refs := [:o | oids at: o ifAbsent: [objs add: o. oids at: o put: objs size]].
    res := [:oid | objs at: oid].
    values := {nil. true. false. 0. 1. 239. 240. 241. 1000000. -1. -240. -1000000. SmallInteger maxVal. SmallInteger maxVal negated - 1.
      (1 bitShift: 60). (1 bitShift: 70). (1 bitShift: 70) negated. $a. (Character value: 255). (Character value: 8364). #sym. #with:with:.
      Dictionary emptyMarker. 'chaîne'. #[1 2 3]. (Array new: 2). Object new. 1.5. -0.0. 1.0e300. (1/3) asFloat}.
    dict := Dictionary new. dict at: #k put: 1; at: 'clé' put: #v; at: 3 put: nil.
    cyc := Array new: 2. cyc at: 1 put: cyc; at: 2 put: values.
    samples := {values. 'texte ordinaire'. String new: 1000 withAll: $z. #[0 255 7]. #sym. dict.
      OrderedCollection new add: 1; add: 'deux'; yourself. Array new: 0. (1 to: 300) asArray. cyc. 3 -> 'quatre'}.
    [samples do: [:o | | seenF seenS e1 e2 bytes d1 d2 |
       seenF := OrderedCollection new. seenS := OrderedCollection new.
       e1 := fast encode: o refs: [:x | seenF add: x. refs value: x].
       e2 := slow encode: o refs: [:x | seenS add: x. refs value: x].
       (self expect: o class -> e1) to equal: o class -> e2.
       (self expect: (seenF size = seenS size and: [(1 to: seenF size) allSatisfy: [:i | (seenF at: i) == (seenS at: i)]])) to beTrue.
       bytes := e2.
       d1 := fast decode: bytes resolve: res.
       d2 := slow decode: bytes resolve: res.
       (self expect: (slow encode: d1 refs: refs)) to equal: (slow encode: d2 refs: refs).
       (self expect: (fast refsIn: bytes) asArray) to equal: (slow refsIn: bytes) asArray].
     "les primitives réussissent (pas de repli silencieux vers le code Smalltalk)"
     samples do: [:o | | info objs2 bytes |
       info := schema infoFor: o class.
       objs2 := fast primRefsOf: o slots: info slots format: info format empty: Dictionary emptyMarker.
       (self expect: o class -> objs2 isNil) to equal: o class -> false.
       bytes := fast primEncode: o id: info id slots: info slots format: info format oids: (objs2 collect: [:x | refs value: x]) empty: Dictionary emptyMarker.
       (self expect: o class -> bytes) to equal: o class -> (slow encode: o refs: refs)]] value
  ]
  "chaque nom de fonction du runtime est défini par un seul module : deux définitions de même nom dans
   l'objet de l'amorçage empêchent le runtime de démarrer (le lien les refuse)"
  testEachFunctionHasOneModule [
    "(analyse les sources de tous les modules, plus de 120 s virtuelles sous les petits pas du GC)"
    <timeout: 3600000>
    | seen dups |
    seen := Dictionary new. dups := OrderedCollection new.
    SysRuntime moduleNames do: [:m |
      ((StParser parseProgram: (SysRuntime sourceOf: m)) items first methods) do: [:meth |
        (meth pragmas select: [:p | p selector = #lisp:]) do: [:p | | n |
          n := p arguments first.
          (seen includesKey: n) ifTrue: [dups add: n -> {seen at: n. m}] ifFalse: [seen at: n put: m]]]].
    (self expect: seen size) to beAtLeast: 300.
    (self expect: dups asArray) to equal: #()
  ]
  "les fonctions qui plient un invariant du runtime (<invariant:>) sont déclarées : RuntimeInvariant
   >>break: les renvoie vers leur version sans le pli"
  "faits des points sûrs (99-xsystemfacts.st, tenus à la main) : chaque fonction nommée est une
   fonction d'un module du runtime, chaque racine ou transitoire une globale de l'en-tête ; le message
   donne les noms à retirer"
  testFactsNameRuntimeFunctions [
    | names globals stale |
    <timeout: 3600000>
    names := Set new.
    SysRuntime moduleNames do: [:n | | src p |
      src := SysRuntime sourceOf: n.
      p := SysAnalyzer analyze: src including: ((SysAnalyzer includesBase: src) ifTrue: [SysAnalyzer analyzeBase]).
      p ownModules do: [:m | m functions do: [:f | f lispName ifNotNil: [:l | names add: l]]]].
    globals := Set new.
    SysRuntime globalsSource splitLines do: [:l | | w |
      w := l lines. (w notEmpty and: [w first = 'global']) ifTrue: [globals add: (w at: 2)]].
    stale := OrderedCollection new.
    (SysLispFacts collects , SysLispFacts oopResults , SysLispFacts staleOk , (SysLispFacts oopParameters collect: [:a | a first]))
      do: [:x | (names includes: x) ifFalse: [stale add: x]].
    (SysLispFacts roots , SysLispFacts transients) do: [:x | (globals includes: x) ifFalse: [stale add: x]].
    (self expect: stale asArray) to equal: #()
  ]
  testInvariantDependentsAreDeclared [
    <timeout: 3600000>
    (self expect: SysRuntime computedInvariantDependents) to equal: SysRuntime invariantDependents
  ]
  "en-tête de l'objet (étape 10h-5b) : chaque globale déclarée existe dans le runtime, et celles qui
   sont pliées (jamais écrites) ont la valeur déclarée ; chaque fonction d'initialisation est dans SysRtInit"
  testRuntimeGlobalsAgreeWithTheHeader [
    | decl env inits wrong src |
    decl := OrderedCollection new. inits := OrderedCollection new.
    SysRuntime globalsSource splitLines do: [:l | | w |
      w := l lines.
      (w notEmpty and: [w first = 'global']) ifTrue: [decl add: (w at: 2) -> (w at: 3) asNumber].
      (w notEmpty and: [w first = 'init']) ifTrue: [inits add: (w at: 2)]].
    (self expect: decl size > 500) to beTrue.
    env := SysEnvironment functions: inits asArray globals: (decl collect: [:a | a key]) asArray.
    wrong := OrderedCollection new.
    decl do: [:a |
      (env addressOf: a key) isNil
        ifTrue: [wrong add: a key , ' absente']
        ifFalse: [| v | v := (Lisp globalNamed: a key) value.
          ((env isFolded: a key) and: [v ~= a value]) ifTrue: [wrong add: a key , ' vaut ' , v printString]]].
    (self expect: wrong asArray) to equal: #().
    src := SysRuntime sourceOf: #SysRtInit.
    (self expect: (inits reject: [:n | src includesSubstring: '<lisp: ''' , n , '''>']) asArray) to equal: #()
  ]
  "un module qui appelle SysRtBase l'inclut : une petite fonction est inlinée, une autre appelée par
   son nom Lisp (servie par l'objet de SysRtBase), jamais recompilée avec lui (étape 10e)"
  testBaseModuleIsIncluded [
    | o |
    o := SysCompiler new objectOf: 'SysModule subclass: SysTrInc [
  SysTrInc class >> first: v [ ^SysRtBase vecGet: v i: 0 ]
  SysTrInc class >> grow: h [ SysRtBase hashGrow: h. ^0 ]
]' named: #SysTrInc.
    (self expect: (o includesSubstring: 'call hash-grow! 1')) to beTrue.
    (self expect: (o includesSubstring: 'vec-get')) to beFalse.
    (self expect: (o includesSubstring: 'SysRtBase>>')) to beFalse.
    (self expect: (o includesSubstring: 'function SysRtBase')) to beFalse
  ]
  "un invariant du runtime (inv-…) se lit par une fonction <inline> <invariant:> qui rend 1, pliée tant
   qu'il tient ; la fonction qui la lit en dépend (étape 10d, #310)"
  testInvariantFunctionsHaveDependents [
    | c |
    c := SysCompiler new.
    c compile: 'SysModule subclass: SysTrInv [
  SysTrInv class >> invNoProfiler [ <inline> <invariant: ''inv-no-profiler''> ^Lisp at: ''inv-no-profiler'' ]
  SysTrInv class >> tlInv: x [ <lisp: ''tl-inv''> self invNoProfiler = 0 ifFalse: [^0]. ^x ]
]' named: #SysTrInv.
    (self expect: (c invariantDependents at: 'inv-no-profiler') asArray) to equal: #('tl-inv')
  ]
]
