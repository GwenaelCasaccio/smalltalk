"unités: 2000 — base objet : encodage puis décodage d'un enregistrement (objet de 6 champs : entiers, symbole, nil, références) ; 1000 objets et 1000 tableaux de 8 éléments"
Object subclass: BenchRec [ | a b c d e f | init [ a := 12. b := -3000. c := #etat. d := nil. e := 'nom'. f := 123456 ] ]
Eval [ | schema codec r objs refs res bytes arr |
  schema := DbSchema new.
  codec := DbCodec on: schema.
  objs := Array new: 1.
  objs at: 1 put: 'nom'.
  refs := [:o | 1].
  res := [:oid | objs at: oid].
  r := BenchRec new init.
  arr := #(1 2 3 400 -5 #x nil true) copy.
  1 to: 1000 do: [:i |
    bytes := codec encode: r refs: refs.
    codec decode: bytes resolve: res].
  1 to: 1000 do: [:i |
    bytes := codec encode: arr refs: refs.
    codec decode: bytes resolve: res] ]
