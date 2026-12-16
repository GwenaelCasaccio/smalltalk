"Typage, épique #214, étape 7 : contrats à l'exécution (TypeContracts, 94-typescontracts.st).
 Coupés : rien ne change (mêmes méthodes). Activés pour une classe : gardes aux arguments
 (responsable : l'appelant) et aux retours, y compris dans un bloc et en fin de méthode
 (responsable : la méthode) ; source et lignes gardées ; mode #log ; une méthode recompilée
 entre-temps n'est pas remise ; forClasses:during: ; primitives laissées"
Object subclass: TcAccount [
  | balance |
  balance [ <returns: 'Integer'> ^balance ifNil: [0] ]
  deposit: n [ <args: #('Integer') returns: 'Integer'> balance := self balance + n. ^balance ]
  pick: flag [ <args: #('Boolean') returns: 'Integer'> #(1 2) do: [:x | flag ifTrue: [^'bloc']]. ^7 ]
  touch [ <returns: 'Integer'> balance := 1 ]
  empty: x [ <args: #('String') returns: 'self'> ]
  liar [ <returns: 'Integer'>
    ^'menteur' ]
  plain: x [ ^x ]
  prim [ <primitive: #objectIdentityHash> <returns: 'Integer'> ^0 ]
]
Object subclass: TcClient [
  pay: a [ ^a deposit: 'dix' ]
]
Eval [
  | a before show n |
  show := [:blk | [blk value printNl] on: TypeContractError do: [:x | x messageText displayNl. x return: nil]].
  a := TcAccount new.
  before := TcAccount compiledMethodAt: #deposit:.
  '--- coupés' displayNl.
  show value: [a liar].
  (TypeContracts isGuarded: TcAccount) printNl.
  '--- activés' displayNl.
  n := TypeContracts enableClass: TcAccount.
  n printNl.
  (TypeContracts isGuarded: TcAccount) printNl.
  ((TcAccount compiledMethodAt: #deposit:) == before) printNl.
  ((TcAccount compiledMethodAt: #deposit:) source = before source) printNl.
  show value: [a deposit: 5].
  show value: [a deposit: 'cinq'].
  show value: [TcClient new pay: a].
  show value: [a liar].
  show value: [a pick: false].
  show value: [a pick: true].
  show value: [a touch].
  show value: [a empty: 'x'].
  show value: [a empty: 3].
  show value: [a plain: 3].
  show value: [a prim class].
  [a deposit: nil] on: TypeContractError do: [:x | {x responsible. x blame. x what} printNl].
  [a liar] on: TypeContractError do: [:x | {x responsible. x blame} printNl].
  '--- mode #log' displayNl.
  TypeContracts mode: #log.
  TypeContracts clearViolations.
  (a deposit: 1/2) printNl.
  a liar printNl.
  TypeContracts violations asArray do: [:v | v displayNl].
  TypeContracts mode: #signal.
  '--- désactivés' displayNl.
  TcAccount compile: 'plainer [ ^1 ]'.
  TypeContracts disableClass: TcAccount.
  ((TcAccount compiledMethodAt: #deposit:) == before) printNl.
  (TypeContracts isGuarded: TcAccount) printNl.
  show value: [a liar].
  '--- recompilée entre-temps : laissée' displayNl.
  TypeContracts enableClass: TcAccount.
  TcAccount compile: 'liar [ <returns: ''Integer''> ^42 ]'.
  TypeContracts disableAll.
  a liar printNl.
  '--- pendant un bloc' displayNl.
  show value: [TypeContracts forClasses: {TcAccount} during: [a deposit: 'x']].
  (TypeContracts isGuarded: TcAccount) printNl.
  TypeContracts guardedMethods size printNl
]
