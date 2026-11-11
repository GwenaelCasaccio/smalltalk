"unités: 4000 — IdentityDictionary at:put: puis at: (1000 objets), IdentitySet add: / includes: (1000)"
Eval [ | d s objs n |
  objs := (1 to: 1000) collect: [:i | Object new].
  d := IdentityDictionary new.
  objs do: [:o | d at: o put: o].
  objs do: [:o | n := d at: o].
  s := IdentitySet new.
  objs do: [:o | s add: o].
  objs do: [:o | s includes: o] ]
