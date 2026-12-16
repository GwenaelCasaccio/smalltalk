"Typage, épique #214, étape 6 : types aux frontières (TypedBoundary, 84-typesboundary.st).
 Valeurs comparées aux signatures déclarées ; violation avec son responsable (l'envoyeur pour un
 argument, le receveur pour un résultat) ; frontières : vat local et vat léger (promesse cassée),
 bord, RPC (avant l'envoi, à l'arrivée, au retour), FFI (types C), base objet (commit refusé) ;
 coupé par défaut"
Object subclass: TbAccount [
  | balance owner |
  TbAccount class >> classTypes [ <ivar: #balance type: 'Integer'> <ivar: #owner type: 'String'> ]
  balance [ <returns: 'Integer'> ^balance ifNil: [0] ]
  deposit: n [ <args: #('Integer') returns: 'Integer'> balance := self balance + n. ^balance ]
  rename: s [ <args: #('String') returns: 'self'> owner := s ]
  tags: a [ <args: #('Array<Symbol>') returns: 'Integer'> ^a size ]
  "résultat déclaré mais faux : la faute est au receveur"
  liar [ <returns: 'Integer'> ^'pas un entier' ]
  free: x [ ^x ]
  forceOwner: x [ owner := x ]
]
Object subclass: TbEcho [
  rpcRequest: m arguments: a [
    m = 'bad' ifTrue: [^'texte'].
    m = 'call' ifTrue: [^(a at: 3) inject: 0 into: [:x :y | x + y]].
    ^a first
  ]
  rpcNotification: m arguments: a [ ]
]
Eval [
  | b a show v k p pair srv cli e db ffi |
  show := [:blk | [blk value printNl] on: BoundaryTypeError do: [:x | x messageText displayNl. x return: nil]].
  b := TypedBoundary named: 'essai'.
  a := TbAccount new.
  '--- valeurs' displayNl.
  show value: [b check: #deposit: arguments: #(3) receiver: a].
  show value: [b check: #deposit: arguments: #('dix') receiver: a].
  show value: [b check: #deposit: arguments: {3/4} receiver: a].
  show value: [b check: #tags: arguments: #(#(#a #b)) receiver: a].
  show value: [b check: #tags: arguments: #(#(#a 2)) receiver: a].
  show value: [b check: #free: arguments: #('tout') receiver: a].
  show value: [b check: #zork arguments: #() receiver: a].
  show value: [b checkResult: a liar of: #liar receiver: a].
  show value: [b checkResult: a of: #rename: receiver: a].
  show value: [b checkResult: 3 of: #rename: receiver: a].
  show value: [(b checkObject: a) class].
  a forceOwner: 42.
  show value: [b checkObject: a].
  a forceOwner: nil.
  b violations printNl.
  [b check: #deposit: arguments: #(nil) receiver: a] on: BoundaryTypeError do: [:x |
    {x responsible. x what. x expected printString. x value. x selector} printNl].
  [b checkResult: a liar of: #liar receiver: a] on: BoundaryTypeError do: [:x | x responsible printNl].
  (TypedBoundary typeForC: 'gint') printNl.
  (TypedBoundary typeOf: 'utf8') printNl.
  '--- vat local' displayNl.
  Processor timeSlice: 0.
  v := Vat local.
  ((a eventual deposit: 'dix') then: [:x | x] catch: [:x | x messageText]) wait displayNl.
  v checkTypes.
  ((a eventual deposit: 'dix') then: [:x | x] catch: [:x | x messageText]) wait displayNl.
  ((a eventual deposit: 5) then: [:x | x]) wait printNl.
  ((a eventual liar) then: [:x | x] catch: [:x | x messageText]) wait displayNl.
  v checkTypes: false.
  v typedBoundary printNl.
  '--- vat léger' displayNl.
  v := Vat light: 'tb'.
  k := (v run: [TbAccount new]) wait.
  ([(k deposit: 'x') wait] on: BrokenPromise do: [:x | x reason class name]) printNl.
  v checkTypes.
  ([(k deposit: 'x') wait] on: BrokenPromise do: [:x | x reason messageText]) displayNl.
  (k deposit: 7) wait printNl.
  '--- bord' displayNl.
  e := Edge on: TbAccount new.
  ([e proxy deposit: 'x'] on: Error do: [:x | x messageText]) printNl.
  e := Edge on: TbAccount new.
  e checkTypes.
  show value: [e proxy deposit: 'x'].
  show value: [e proxy deposit: 2].
  show value: [e proxy liar].
  '--- RPC' displayNl.
  pair := RpcMemoryTransport pair.
  srv := RpcChannel on: pair last handler: TbEcho new.
  cli := RpcChannel on: pair first handler: TbEcho new.
  (cli call: 'echo' arguments: #('libre')) printNl.
  cli signature: 'echo' args: #('Integer') result: 'Integer'.
  cli signature: 'bad' args: #('Integer') result: 'Integer'.
  show value: [cli call: 'echo' arguments: #(4)].
  show value: [cli call: 'echo' arguments: #('quatre')].
  show value: [cli call: 'echo' arguments: #(1 2)].
  show value: [cli call: 'bad' arguments: #(1)].
  srv signature: 'other' args: #('String') result: 'any'.
  ([cli call: 'other' arguments: #(5)] on: RpcError do: [:x | x messageText]) displayNl.
  cli close. srv close.
  '--- FFI (types C)' displayNl.
  pair := RpcMemoryTransport pair.
  srv := RpcChannel on: pair last handler: TbEcho new.
  ffi := FfiSession on: pair first.
  ffi signature: 'Sim.Window.set_size' args: #('gint' 'gint') result: 'gint'.
  show value: [ffi call: (FfiType session: ffi name: 'Sim.Window') method: 'set_size' arguments: #(3 4)].
  show value: [ffi call: (FfiType session: ffi name: 'Sim.Window') method: 'set_size' arguments: #('3' 4)].
  ffi typedBoundary printNl.
  srv close.
  '--- base objet' displayNl.
  db := ObjectDB open: '/tb'.
  db begin. db at: #acc put: (TbAccount new forceOwner: 42; yourself). db commit printNl.
  db checkTypes: true.
  db begin. db at: #acc2 put: (TbAccount new forceOwner: 42; yourself).
  ([db commit] on: BoundaryTypeError do: [:x | x messageText]) displayNl.
  db abort.
  db begin. db at: #acc3 put: (TbAccount new rename: 'Zoé'; yourself). db commit printNl.
  (db includesKey: #acc2) printNl.
  db close
]
