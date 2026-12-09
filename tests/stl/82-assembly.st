"Assemblage (plan des domaines, étape 3) : la vérification commune (Assembly) seule, puis plusieurs
 unités liées ensemble dans l'ordre de leurs dépendances, tout ou rien (Unit linkAll:)"
Eval [
  | try a ua ub uc insts bad |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  '--- Assembly' displayNl.
  a := Assembly new.
  a part: #store provides: #(#add: #size) requires: #().
  a part: #log provides: #(#note: #size) requires: #(#size #now).
  a part: #ui provides: #() requires: #(#note:).
  a computeExports.
  a problems printNl.
  a resolve: #size to: #store.
  a := Assembly new.
  a part: #store provides: #(#add: #size) requires: #().
  a part: #log provides: #(#note: #size) requires: #(#size #now).
  a part: #ui provides: #() requires: #(#note:).
  a resolve: #size to: #store.
  a computeExports.
  (a exports at: #size) printNl.
  a checkRequires.
  a problems printNl.
  a := Assembly new.
  a part: #ui provides: #() requires: #(#note:).
  a part: #log provides: #(#note:) requires: #(#add:).
  a part: #store provides: #(#add:) requires: #().
  a ambient: [:s | false].
  a computeExports; checkRequires; computeOrder.
  {a problems. a order} printNl.
  a := Assembly new.
  a part: #p provides: #(#x) requires: #(#y).
  a part: #q provides: #(#y) requires: #(#x).
  a computeExports; computeOrder.
  {a problems. a order} printNl.
  '--- unités liées ensemble' displayNl.
  "uc requiert la classe de ub, qui requiert celle de ua : données dans le désordre"
  uc := Unit named: 'c' source: 'UaB subclass: UaC [ c [ ^#c ] ]'.
  ub := Unit named: 'b' source: 'UaA subclass: UaB [ b [ ^#b ] ]'.
  ua := Unit named: 'a' source: 'Object subclass: UaA [ a [ ^#a ] ]'.
  (Unit assemble: {uc. ub. ua}) order printNl.
  insts := Unit linkAll: {uc. ub. ua}.
  (insts collect: [:i | i unit name]) printNl.
  {(Smalltalk at: #UaC) new a. (Smalltalk at: #UaC) new c} printNl.
  insts reverseDo: [:i | i unlink].
  (Smalltalk includesKey: #UaA) printNl.
  '--- conflit, requis absent, tout ou rien' displayNl.
  (try value: [Unit linkAll: {ua. Unit named: 'a2' source: 'Object subclass: UaA [ ]'}]) displayNl.
  (try value: [Unit linkAll: {ub}]) displayNl.
  bad := Unit named: 'bad' source: 'UaA subclass: UaBad [ m [ ^ ] ]'.
  (try value: [Unit linkAll: {ua. bad}]) displayNl.
  {Smalltalk includesKey: #UaA. Smalltalk includesKey: #UaBad} printNl
]
