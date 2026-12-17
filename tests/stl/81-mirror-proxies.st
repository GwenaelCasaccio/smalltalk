"Miroirs d'objets et sérialiseurs sur des mandataires (Mock, Promise…) : basicClass est une réponse
 du gestionnaire (Mock, Promise), sans transmettre de message ; le miroir voit la classe Proxy
 (mandataires, étape 4 : docs/proxys.md)"
Eval [
  | m p mm |
  m := Mock named: 'm' of: Object strict: true.
  p := Promise broken: (Error new messageText: 'x').
  {m basicClass == Mock. p basicClass == p class. 3 basicClass == SmallInteger} printNl.
  mm := ObjectMirror on: m.
  {mm objectClass == Proxy. mm fieldNames size > 0} printNl.
  {(ObjectMirror on: p) objectClass == Proxy. p class == Promise} printNl.
  (Mock stateOf: m) printNl
]
