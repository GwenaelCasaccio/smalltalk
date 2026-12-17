"Miroirs d'objets et sérialiseurs sur des mandataires sans superclasse (Mock, Promise…) : la vraie
 classe vient de basicClass (prim 21) sans transmettre de message ; avant, basicClass partait vers
 l'objet représenté (envoi lointain pour une FarRef, appel inattendu pour un Mock strict)"
Eval [
  | m p mm |
  m := Mock named: 'm' of: Object strict: true.
  p := Promise broken: (Error new messageText: 'x').
  {m basicClass == Mock. p basicClass == p class. 3 basicClass == SmallInteger} printNl.
  mm := ObjectMirror on: m.
  {mm objectClass == Proxy. mm fieldNames size > 0} printNl.
  ((ObjectMirror on: p) objectClass == p class) printNl.
  (Mock stateOf: m) printNl
]
