"Changement de forme sans collecte complète : instances anciennes et jeunes migrées, références
 restées (tableau ancien que rien ne réécrit) suivies, valeurs gardées par nom, hachage d'identité,
 dictionnaire par identité, méthodes recompilées appelées sur une ancienne référence, sous-classe,
 deux changements de suite ; nombre de collectes complètes, heap-verify"
Object subclass: RsLz [
  | x y |
  x [ ^x ] x: v [ x := v ]
  y [ ^y ] y: v [ y := v ]
  sum [ ^x + y ]
]
RsLz subclass: RsLzSub [
  | z |
  z [ ^z ] z: v [ z := v ]
]
Eval [
  | olds youngs holder d h full f0 sub r |
  full := [(Smalltalk gcStats at: #collections) - (Smalltalk gcStats at: #minorCollections)].
  olds := (1 to: 50) collect: [:i | RsLz new x: i; y: i * 10; yourself].
  sub := RsLzSub new x: 1; y: 2; z: 3; yourself.
  holder := olds copy , {sub}.
  d := IdentityDictionary new. olds do: [:o | d at: o put: o x].
  h := (olds at: 7) identityHash.
  Smalltalk gc. Smalltalk gc.
  youngs := (1 to: 20) collect: [:i | RsLz new x: 100 + i; y: 0; yourself].
  f0 := full value.
  "une variable devant, une renommée de place : w x y"
  Deployer new defineClass: 'RsLz' superclass: 'Object' instVarNames: #('w' 'x' 'y') classVars: #().
  RsLz compile: 'w [ ^w ]'. RsLz compile: 'w: v [ w := v ]'.
  r := {full value - f0. (Lisp globalNamed: 'fwd-live') value.
    RsLz allInstVarNames size. (holder at: 7) x. (holder at: 7) y. (holder at: 7) w. (holder at: 7) sum.
    (holder at: 7) identityHash = h. (holder at: 7) == (olds at: 7).
    d at: (holder at: 7). (youngs at: 3) x. sub z. sub x. RsLzSub allInstVarNames size}.
  r printNl.
  (holder at: 7) w: #neuf.
  {(olds at: 7) w. (holder at: 7) class name} printNl.
  "second changement aussitôt (transférés encore présents) : y retirée"
  RsLz removeSelector: #y; removeSelector: #y:; removeSelector: #sum.
  f0 := full value.
  Deployer new defineClass: 'RsLz' superclass: 'Object' instVarNames: #('w' 'x') classVars: #().
  {full value - f0. RsLz allInstVarNames size. (holder at: 7) x. (holder at: 7) w. (holder at: 51) z. (holder at: 51) x} printNl.
  (holder allSatisfy: [:o | o instSize = o class allInstVarNames size]) printNl.
  Smalltalk gc.
  {(Lisp globalNamed: 'fwd-live') value. (Lisp evaluate: '(heap-verify)'). (holder at: 7) == (olds at: 7)} printNl
]
