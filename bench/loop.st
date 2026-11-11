"unités: 20000 — boucle inlinée, 3 envois SmallInteger par tour (+, +, <=)"
Eval [ | s | s := 0. 1 to: 20000 do: [:i | s := s + i] ]
