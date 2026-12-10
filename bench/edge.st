"unités: 8000 — envois à travers un bord (plan des bords et des vues) : 2000 envois directs, 2000 à travers un bord à sélecteurs explicites (mandataire compilé, résultat entier), 2000 qui rendent l'objet lui-même (son mandataire), 2000 qui rendent un objet neuf (opaque, table faible)"
Object subclass: EdgeBenchBox [
  | n |
  EdgeBenchBox class >> new [ ^self basicNew setN ]
  setN [ n := 0 ]
  bump [ n := n + 1. ^n ]
  same [ ^self ]
  fresh [ ^Object new ]
]
Eval [ | b p |
  b := EdgeBenchBox new.
  1 to: 2000 do: [:i | b bump].
  p := (Edge on: b allowing: #(#bump #same #fresh)) proxy.
  1 to: 2000 do: [:i | p bump].
  1 to: 2000 do: [:i | p same].
  1 to: 2000 do: [:i | p fresh] ]
