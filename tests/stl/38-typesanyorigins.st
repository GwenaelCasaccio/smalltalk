"Typage, épique #279, étape 0 : origines des any (TypeFacts>>anyOrigins, anyOriginReport) sur un
 petit ensemble (AoBox, AoUse) ; AoOutside est hors de l'ensemble. Argument nommé comme donnée,
 envoyé hors de l'ensemble, envoyé à un receveur inconnu, appelant qui passe any (et sa cause
 racine), argument typé par un appel vu ; variables : setter, autre méthode, valeur calculée"
Object subclass: AoBox [
  | v w keep calc |
  aoV: x [ v := x ]
  aoW: x [ w := x ]
  aoKeep: y [ keep := y ]
  aoTake: n [ ^n ]
  aoCalc [ calc := self perform: #yourself ]
]
Object subclass: AoUse [
  aoRun: b [ b aoV: 3. ^b ]
  aoName [ ^#aoW: ]
  aoOut: x [ ^x ]
  aoFwd: x [ ^AoBox new aoKeep: x ]
  aoBlind: o [ ^o aoTake: 1 ]
  aoLocal [ ^AoBox new aoW: 'x' ]
]
Object subclass: AoOutside [
  go [ AoUse new aoOut: 1; aoFwd: 2; aoBlind: 3 ]
]
Eval [
  | f o |
  f := TypeFacts on: {AoBox. AoUse}.
  f run.
  o := f anyOrigins.
  ((o at: 1) keys asArray sort collect: [:k | k -> ((o at: 1) at: k)]) printNl.
  ((o at: 2) keys asArray sort; yourself) do: [:k | (k , ' : ' , ((o at: 2) at: k) asArray printString) displayNl].
  (f anyOriginOfArg: 1 of: AoBox >> #aoV:) printNl.
  (f anyRootOfArg: 1 of: AoBox >> #aoKeep:) printNl.
  (f argStoredBy: AoBox >> #aoV: index: 0) printNl.
  (f argStoredBy: AoBox >> #aoCalc index: 3) printNl.
  f anyOriginReport displayNl.

  "mode proposition : ce qui n'est pas vu ne compte pas"
  f := TypeFacts on: {AoBox. AoUse}.
  f beOptimistic; run.
  (f argTypesOf: AoBox >> #aoW:) printNl.
  (f ivarTypeNamed: 'w' in: AoBox) printNl.
  (f argTypesOf: AoBox >> #aoTake:) printNl.
  (f argTypesOf: AoUse >> #aoOut:) printNl.
  (f ivarTypeNamed: 'calc' in: AoBox) printNl.
  ((f anyOrigins at: 1) keys asArray sort collect: [:k | k -> ((f anyOrigins at: 1) at: k)]) printNl.
  [TypeEnvironment standard copy typeFacts: f] on: Error do: [:e | e messageText displayNl].
  "avec les appelants : AoOutside appelle AoUse"
  f := TypeFacts proposalsFor: {AoUse}.
  f run.
  f callerCount printNl.
  (f argTypesOf: AoUse >> #aoOut:) printNl.
  (f argTypesOf: AoUse >> #aoFwd:) printNl.
  ((f anyOrigins at: 1) at: #arguments) printNl.
]
