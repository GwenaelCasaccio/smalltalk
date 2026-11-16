"unités: 300000 — allocation de courte durée pendant qu'un gros graphe reste vivant (dictionnaire de 50 000 chaînes, recopié par chaque collecte complète)"
Eval [ | d a |
  d := Dictionary new.
  1 to: 50000 do: [:i | d at: i put: 'valeur ' , i printString].
  1 to: 300000 do: [:i | a := Array new: 30. a at: 1 put: i].
  (d at: 777) size ]
