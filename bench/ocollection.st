"unités: 350000 — OrderedCollection du noyau : 50 fois 2000 add:, do:, 2000 at:, 1000 removeFirst (référence du banc composite)"
Eval [ | oc s | s := 0. 1 to: 50 do: [:k | oc := OrderedCollection new. 1 to: 2000 do: [:i | oc add: i]. oc do: [:e | s := s + e]. 1 to: 2000 do: [:i | s := s + (oc at: i)]. 1 to: 1000 do: [:i | s := s + oc removeFirst]] ]
