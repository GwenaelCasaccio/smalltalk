"Compilateur en Smalltalk, étape 8 : cache compilé des textes chargés (StLoader load:, StCache).
 Le premier chargement enregistre ce qui est compilé ($HOME/.st/cache/<clé>.stc), le suivant le
 relit ; une méthode dont les hypothèses ne tiennent plus (variables d'instance, variable de
 classe ou globale) est recompilée depuis le texte ; les do-its sont réexécutés ; un fichier
 abîmé est ignoré et refait ; erreurs identiques ; an unparsable text is not cached."
Object subclass: CacheBox [ | a | ]

Eval [
  | src key pad n src2 src3 |
  "le cache est dans $HOME (/home), qui doit exister"
  (Fs isDirectory: '/home') ifFalse: [Fs mkdir: '/home'].
  pad := String new: 300 withAll: $ .
  Smalltalk at: #CacheRuns put: 0.
  Smalltalk at: #Shadow put: 1.
  src := 'Object subclass: CacheThing [
  | x y |
  K := 3 * 4.
  x [ ^x ] x: v [ x := v ]
  sum [ ^#(1 2 3) inject: K into: [:p :q | p + q] ]
  blk [ ^[:v | v + x + K] ]
  str [ ^''texte'' , #sym , $c printString , #[1 2 3] printString , {1. $a} printString ]
  CacheThing class >> make [ ^self new x: 5; yourself ]
]
CacheBox extend [ getA [ ^a ] shadow [ ^Shadow ] ]
Eval [ Smalltalk at: #CacheRuns put: CacheRuns + 1 ]
"' , pad , '"'.
  key := StCache keyFor: src.
  {StCache enabledFor: src. (StCache read: key) isNil} printNl.
  StCache resetStats.
  (StLoader load: src) printNl.
  {(StCache read: key) isNil. StCache stats} printNl.
  {CacheThing make sum. (CacheThing make blk value: 1). CacheThing make str. CacheRuns. CacheBox new getA. CacheBox new shadow} printNl.
  "relecture : tout est repris, les do-its réexécutés"
  (StLoader load: src) printNl.
  StCache stats printNl.
  {CacheThing make sum. (CacheThing make blk value: 1). CacheThing make str. CacheRuns. CacheBox new shadow} printNl.
  "une variable de classe masque maintenant la globale : shadow est recompilée"
  StLoader new classOf: CacheBox addClassVariable: #Shadow.
  (StLoader new classVariable: #Shadow of: CacheBox) value: 2.
  StCache resetStats.
  (StLoader load: src) printNl.
  StCache stats printNl.
  CacheBox new shadow printNl.
  "variables d'instance changées : getA est recompilée"
  CacheBox primAddInstVarNames: 'z'.
  StCache resetStats.
  (StLoader load: src) printNl.
  StCache stats printNl.
  "fichier abîmé : ignoré, rechargé normalement et réécrit"
  Fs write: (StCache pathFor: key) with: 'abîmé'.
  (StCache read: key) isNil printNl.
  (StLoader load: src) printNl.
  (StCache read: key) isNil printNl.
  CacheRuns printNl.
  "erreurs : les mêmes avec et sans cache (analyse, compilation)"
  src2 := 'Object subclass: CacheBad [ m [ ^zork ] ok [ ^1 ] ]
"' , pad , '"'.
  (StLoader loadCapturing: src2) printNl.
  (StLoader loadCapturing: src2) printNl.
  CacheBad new ok printNl.
  src3 := 'Eval [ 1 + ]
"' , pad , '"'.
  (StLoader loadCapturing: src3) printNl.
  (StLoader loadCapturing: src3) printNl.
  "a parse error is not cached: it can depend on the runtime (a primitive name it does not declare yet)"
  (StCache read: (StCache keyFor: src3)) isNil printNl.
  src3 := 'Object subclass: CachePrim [ m [ <primitive: #noSuchPrimitiveName> ^1 ] ]
"' , pad , '"'.
  (StLoader loadCapturing: src3) printNl.
  (StCache read: (StCache keyFor: src3)) isNil printNl.
  "petits textes et cache coupé : pas de fichier"
  (StCache enabledFor: 'Eval [ 1 ]') printNl.
  StCache enabled: false.
  (StCache enabledFor: src) printNl.
  StCache enabled: true.
  n := (Fs names: StCache directory) size.
  n printNl.
  'fin' printNl
]
