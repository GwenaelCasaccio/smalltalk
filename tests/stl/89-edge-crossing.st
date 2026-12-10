"Un mandataire qui traverse (plan des bords et des vues, étape 7) : Wire, registre de données, base
 objet, vat léger, conteneur"
Object subclass: XcBox [
  | secret |
  init [ secret := 'secret' ]
  val [ <view: #v> ^1 ]
]
Eval [
  | p e try db reg w r |
  try := [:blk | [blk value printString] on: Error do: [:x | x class name , ' : ' , x messageText]].
  e := Edge on: XcBox new init view: #v.
  p := e proxy.
  '--- Wire' displayNl.
  (try value: [Wire encode: p]) displayNl.
  (try value: [Wire encode: {1. p}]) displayNl.
  (try value: [Wire slowEncode: p]) displayNl.
  '--- registre de données' displayNl.
  reg := DataRegistry new.
  (try value: [reg encode: p as: (DataType object: XcBox)]) displayNl.
  '--- base objet' displayNl.
  db := ObjectDB open: '/xc'.
  db begin.
  db at: #p put: p.
  (try value: [db commit]) displayNl.
  db inTransaction ifTrue: [db abort].
  '--- conteneur' displayNl.
  w := VmWorld new.
  w sealed: true.
  w offer: p.
  r := w root.
  (try value: [(r evaluate: 'Vat parent val') wait]) displayNl.
  (try value: [(r evaluate: 'Vat parent membraneTarget') wait]) displayNl.
  e revoke.
  (try value: [(r evaluate: 'Vat parent val') wait]) displayNl.
  w kill
]
