"unités: 6000 — OrderedCollection add: puis do:, Array at:put:/at:, Dictionary at:put:/at:"
Eval [ | oc s a d |
  oc := OrderedCollection new. 1 to: 2000 do: [:i | oc add: i]. s := 0. oc do: [:e | s := s + e].
  a := Array new: 1000. 1 to: 1000 do: [:i | a at: i put: i * 2]. 1 to: 1000 do: [:i | s := s + (a at: i)].
  d := Dictionary new. 1 to: 500 do: [:i | d at: i put: i]. 1 to: 500 do: [:i | s := s + (d at: i)] ]
