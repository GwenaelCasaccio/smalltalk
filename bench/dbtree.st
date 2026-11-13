"unités: 3000 — base objet : recherche dans un PersistentDictionary de 3000 entrées (1500 clés entières, 1500 chaînes)"
Eval [ | d e s |
  d := PersistentDictionary new.
  1 to: 3000 do: [:i | d at: i put: i].
  e := PersistentDictionary new.
  1 to: 1500 do: [:i | e at: i printString put: i].
  s := 0.
  1 to: 1500 do: [:i | s := s + (d at: i)].
  1 to: 1500 do: [:i | s := s + (e at: i printString)] ]
