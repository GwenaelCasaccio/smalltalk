"Typage, épique #214, étape 2 : base de faits (TypeFacts) par analyse du flot entre les méthodes.
 Arguments inférés des sites d'appel, variables d'instance (union des écritures, contenu d'une
 collection d'après ses ajouts, blocs gardés), résultats, sites, temporaires dans les boucles et
 écrites par un bloc, nil d'une temporaire pas toujours affectée ; sélecteurs ouverts (donnée,
 receveur inconnu) ; requêtes (origine, graphe d'appels, code mort, messages non compris, nil
 possibles, annotations proposées) ; le vérificateur avec la base ; vérification contre l'exécution ;
 rafraîchissement incrémental ; budget de temps (base incomplète refusée)"
Object subclass: FxBox [
  | items count label handler total |
  fxInit [ items := OrderedCollection new. count := 0. label := 'box'. total := 0 ]
  fxPut: aString [ items add: aString. count := count + 1. ^aString ]
  fxCount [ ^count ]
  fxLabel [ ^label ]
  fxFirst [ ^items first ]
  fxTwice: x [ ^x + x ]
  fxOnChange: n [ handler := [:v | v * n] ]
  fxFire [ ^handler value: 3 ]
  fxBad: x [ ^x fxNope ]
  fxLoop [ | t | t := 0. [t < 10] whileTrue: [t := t + 1.5]. ^t ]
  fxOuter [ | t | t := 1. #(1 2) do: [:e | t := 'a']. ^t ]
  fxMaybe: b [ | t | b ifTrue: [t := 3]. ^t ]
  fxNeverCalled: y [ ^y ]
  fxData [ ^#fxByName: ]
  fxByName: z [ ^z ]
  fxAnyway: o [ ^o fxThing: 5 ]
  fxThing: w [ ^w ]
  fxSum [ total := total + count. ^total ]
  fxDouble: x [ ^x * 2 ]
  fxSpec [ ^(self fxDouble: 4) printString: 2 ]
  fxUnion [ ^self fxDouble: 1.5 ]
  fxNil [ ^(self fxMaybe: false) printString: 2 ]
]
FxBox subclass: FxSubBox [
  fxTwice: x [ ^(super fxTwice: x) + 1 ]
]
Object subclass: FxDriver [
  FxDriver class >> fxGo [
    | b s |
    b := FxBox new fxInit.
    b fxPut: 'a'; fxPut: 'bc'.
    b fxOnChange: 2.
    s := FxSubBox new fxInit.
    ^{(b fxTwice: 4) + (b fxTwice: 2.5). s fxTwice: 1. b fxFirst size. b fxFire. b fxLoop. b fxOuter. b fxMaybe: true.
      b fxCount. b fxLabel size. b fxSpec. b fxUnion. b fxAnyway: (Smalltalk at: #FxTarget). b fxSum. b fxData}
  ]
  FxDriver class >> fxBoom [ ^FxBox new fxBad: 3 ]
]
Eval [
  | g f env show m keep r n |
  show := [:t | t isNil ifTrue: ['-'] ifFalse: [t printString]].
  keep := OrderedCollection new.
  Smalltalk at: #FxTarget put: FxBox new.
  5 timesRepeat: [keep add: FxDriver fxGo. keep add: (FxBox new fxInit fxPut: 'k'; yourself)].
  f := TypeFacts on: {FxBox. FxSubBox. FxDriver}.
  f run.
  f isComplete printNl.
  "variables d'instance : union des écritures (et nil), contenu de la collection, blocs gardés"
  #('items' 'count' 'label' 'handler' 'total') do: [:v |
    (v , ' : ' , (show value: (f ivarTypeNamed: v in: FxBox)) , ' — ' , (f originOfIvar: v in: FxBox)) displayNl].
  "arguments (sites d'appel, sous-classe comprise), résultats"
  #(#fxPut: #fxTwice: #fxDouble: #fxOnChange: #fxMaybe: #fxNeverCalled: #fxByName: #fxThing: #fxBad:) do: [:s |
    m := FxBox compiledMethodAt: s.
    (s , ' ' , (f argTypesOf: m) printString , ' -> ' , (show value: (f resultOf: m)) , ' — ' , (f originOfArg: 1 of: m)) displayNl].
  "spécialisation : fxDouble: appelée avec Integer seulement à ce site de fxSpec (l'union est Float | Integer)"
  #(#fxCount #fxLabel #fxFirst #fxFire #fxLoop #fxOuter #fxSum #fxSpec) do: [:s |
    (s , ' -> ' , (show value: (f resultOf: (FxBox compiledMethodAt: s)))) displayNl].
  ('FxSubBox>>fxTwice: ' , (f argTypesOf: (FxSubBox compiledMethodAt: #fxTwice:)) printString , ' -> ' ,
    (show value: (f resultOf: (FxSubBox compiledMethodAt: #fxTwice:)))) displayNl.
  ('fxGo -> ' , (show value: (f resultOf: (FxDriver class compiledMethodAt: #fxGo)))) displayNl.
  "graphe d'appels, code mort"
  ((f callersOf: (FxBox compiledMethodAt: #fxTwice:)) collect: [:x | x printString]) asSortedCollection asArray printNl.
  ((f calleesOf: (FxSubBox compiledMethodAt: #fxTwice:)) collect: [:x | x printString]) asArray printNl.
  ((f deadMethods collect: [:x | x printString]) asSortedCollection asArray) printNl.
  "messages peut-être non compris, nil possibles (pas le nil initial des variables)"
  (f possibleDnus collect: [:d | (d at: 1) printString , ' #' , (d at: 3) , ' ' , (d at: 4) name]) asArray printNl.
  (f possibleNils collect: [:d | (d at: 1) printString , ' #' , (d at: 3)]) asArray printNl.
  (f suggestionsFor: FxBox) do: [:l | l displayNl].
  "le vérificateur avec la base : le défaut de fxBad: (argument Integer) apparaît"
  env := TypeEnvironment standard fork.
  ((TypeChecker checkClass: FxBox env: env) collect: [:p | p method , ' : ' , p message]) asArray printNl.
  env typeFacts: f.
  (env typeFacts == f) printNl.
  ((TypeChecker checkClass: FxBox env: env) collect: [:p | p method , ' : ' , p message]) asArray printNl.
  ((TypeChecker checkClass: FxDriver env: env) collect: [:p | p method , ' : ' , p message]) asArray printNl.
  "contre l'exécution : aucun écart pour le code de l'image"
  r := f verifyLive.
  ((r at: 1) > 0) printNl.
  (r at: 2) printNl.
  "du code hors de l'image (ce do-it) écrit autre chose : l'écart est vu"
  keep add: (FxBox new fxInit; fxOnChange: 2; yourself).
  (keep last instVarNamed: 'label' put: 42).
  ((f verifyLive at: 2) collect: [:e | (e at: 2) , ' ' , (e at: 3) name , ' ' , (e at: 4) printString]) printNl.
  "incrémental : une méthode remplacée ne refait que ce qui en dépend"
  n := f analyses.
  FxBox compile: 'fxLabel [ ^#sym ]'.
  r := f refresh.
  (r > 0 and: [r < 8]) printNl.
  (show value: (f resultOf: (FxBox compiledMethodAt: #fxLabel))) displayNl.
  FxBox compile: 'fxCount [ ^count printString ]'.
  f refresh.
  (show value: (f resultOf: (FxBox compiledMethodAt: #fxCount))) displayNl.
  f refresh printNl.
  "tenue à jour (épique #258, étape 3) : rien de changé, rien à refaire ; une méthode compilée,
   ajoutée ou retirée rend la base périmée ; l'environnement la refait à la lecture ; mêmes faits
   qu'un calcul complet"
  f isStale printNl.
  env typeFacts: f.
  FxBox compile: 'fxTwice: x [ ^x , x ]'.
  FxBox compile: 'fxNew [ ^self fxTwice: ''ab'' ]'.
  FxSubBox removeSelector: #fxTwice:.
  f isStale printNl.
  (env typeFacts == f) printNl.
  f isStale printNl.
  (show value: (f resultOf: (FxBox compiledMethodAt: #fxNew))) displayNl.
  g := TypeFacts on: {FxBox. FxSubBox. FxDriver}.
  g run.
  (f summary = g summary) printNl.
  env typeFacts: nil.
  "budget de temps dépassé : base incomplète, refusée par l'environnement"
  f := TypeFacts on: {FxBox. FxSubBox. FxDriver}.
  f timeLimitMs: -1.
  f run.
  f isComplete printNl.
  env typeFacts: f.
  env typeFacts printNl.
]
