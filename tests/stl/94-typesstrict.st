"Épique #214, étape 3 : mode strict (<typeStrict> dans classTypes, ou un paquet entier), couverture
 des types par paquet, déclarations tirées de la base de faits."

Object subclass: SxLoose [
  <category: 'Sx-Loose'>
  | count name |
  SxLoose class >> classTypes [ <typeStrict> <ivar: #count type: 'Integer'> ]
  init [ count := 0. name := 'x' ]
  bump: n [ count := count + n. ^count ]
  label [ ^name ]
  typed: n [ <args: #('Integer') returns: 'Integer'> ^n + count ]
  inferred [ ^count + 1 ]
  explicit: x [ <args: #('any') returns: 'any'> ^x ]
]

Object subclass: SxTight [
  <category: 'Sx-Strict'>
  | count |
  SxTight class >> classTypes [ <typeStrict> <ivar: #count type: 'Integer'> ]
  "le mode strict vérifie aussi l'initialisation (le nil, épique #280) : count est affectée par le
   constructeur, donc lue comme Integer ; dans SxLoose, sans constructeur, elle peut être nil"
  SxTight class >> new [ ^super new init ]
  init [ count := 0 ]
  bump: n [ <args: #('Integer') returns: 'Integer'> count := count + n. ^count ]
  count [ ^count ]
]

Object subclass: SxPlain [
  <category: 'Sx-Strict'>
  | v |
  v: x [ v := x ]
  v [ ^v ]
]

Object subclass: SxGen [
  <category: 'Sx-Gen'>
  | items |
  init [ items := OrderedCollection new ]
  add: s [ items add: s. ^s size ]
  sizes [ ^items collect: [:x | x size] ]
  twice: n [ ^n * 2 ]
  name [ ^'gen' ]
  SxGen class >> make [ ^self new init; add: 'a'; yourself ]
]

Eval [
  | lines env |
  lines := [:ps | (ps collect: [:p | p method , ' : ' , p message , ' (' , p kind , ')']) asArray].
  "mode strict par la classe : arguments sans type, résultat any, variable d'instance sans type"
  (lines value: (TypeChecker checkClass: SxLoose)) do: [:l | l displayNl].
  'tight' displayNl.
  (lines value: (TypeChecker checkClass: SxTight)) printNl.
  "SxPlain n'est pas strict ; tout son paquet le devient (dans une copie de l'environnement)"
  (TypeChecker checkClass: SxPlain) size printNl.
  env := TypeEnvironment standard fork.
  env strictPackage: 'Sx-Strict'.
  (env isStrict: 'SxPlain') printNl.
  (env isStrict: 'SxGen') printNl.
  (lines value: (TypeChecker checkClass: SxPlain env: env)) do: [:l | l displayNl].
  (TypeEnvironment standard isStrict: 'SxPlain') printNl.

  "couverture"
  (TypeCoverage classes: {SxTight. SxPlain. SxLoose}) report displayNl.
  ((TypeCoverage classes: {SxTight}) methodPercentOf: 'Sx-Strict') printNl.

  "déclarations tirées des faits (résultats valables pour tout appelant)"
  (TypeCoverage sourceOf: (TypeFacts declarationsFor: {SxGen})) displayNl.
]
