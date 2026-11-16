"unités: 300000 — allocation d'objets de courte durée (tableaux de 30 cases : quelques collectes, presque rien de vivant)"
Eval [ | a |
  1 to: 300000 do: [:i | a := Array new: 30. a at: 1 put: i] ]
