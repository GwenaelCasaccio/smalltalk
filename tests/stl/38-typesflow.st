"Épique #258, étape 1 : flot des branches et des boucles. Les deux branches d'un ifTrue:ifFalse: (ou
 ifNil:ifNotNil:) partent de l'état d'avant, pas de la fin de l'autre ; chacune garde sa fin exacte
 (rétrécissements compris) ; après, l'union des fins des branches qui ne sortent pas. Le corps d'une
 boucle en ligne voit ce que le tour précédent a affecté (passages silencieux jusqu'à stabilité)."
Eval [
  | show |
  show := [:label :src | | ps |
    ps := TypeChecker checkMethod: src in: Object.
    Transcript showCr: label , ' : ' , (ps isEmpty ifTrue: ['(aucun)'] ifFalse: [(ps collect: [:p | p message]) asArray printString])].
  "la branche fausse ne voit pas le nil de la vraie"
  show value: 'branches séparées' value: 'foo [ | s | s := ''a'' trimSeparators. s isEmpty ifTrue: [s := nil] ifFalse: [s := s asSymbol]. ^s ]'.
  "après : l'union des fins"
  show value: 'union des fins' value: 'foo: b [ | s | s := ''a''. b ifTrue: [s := nil] ifFalse: [s := ''b'']. ^s size ]'.
  show value: 'fins non nil' value: 'foo: b [ | s | s := nil. b ifTrue: [s := ''a''] ifFalse: [s := ''b'']. ^s size ]'.
  "une branche qui sort ne compte pas"
  show value: 'branche qui sort' value: 'foo: b [ | s | s := nil. b ifTrue: [s := ''a''] ifFalse: [^0]. ^s size ]'.
  show value: 'ifNil:ifNotNil:' value: 'foo: x [ | s | s := nil. x ifNil: [s := ''a''] ifNotNil: [:v | s := ''b'']. ^s size ]'.
  "le rétrécissement d'une branche vaut à sa fin"
  show value: 'rétrécissement gardé' value: 'foo: c [ | i | i := c detect: [:x | x > 0] ifNone: [nil]. i isNil ifTrue: [i := 0] ifFalse: [i printString]. ^i + 1 ]'.
  "boucle : le tour précédent"
  show value: 'tour précédent' value: 'foo: s [ | cur i | cur := nil. i := 1. [i <= s size] whileTrue: [(s at: i) = $| ifTrue: [cur := WriteStream on: String new] ifFalse: [cur nextPut: $a]. i := i + 1]. ^cur ]'.
  show value: 'tour précédent sûr' value: 'foo: s [ | cur i | cur := WriteStream on: String new. i := 1. [i <= s size] whileTrue: [(s at: i) = $| ifTrue: [cur := WriteStream on: String new] ifFalse: [cur nextPut: $a]. i := i + 1]. ^cur ]'.
  show value: 'to:do:' value: 'foo [ | t | t := nil. 1 to: 3 do: [:i | t isNil ifFalse: [t size]. t := ''a'']. ^t ]'.
  "un seul passage relevé : pas de problème en double"
  show value: 'une fois' value: 'foo [ | t | t := 0. 1 to: 3 do: [:i | 1 to: 2 do: [:j | t foo. t := t + 1]]. ^t ]'
]
