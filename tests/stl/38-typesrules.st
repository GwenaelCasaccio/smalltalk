"Épique #258, étape 2 : règles tirées des faux positifs de la ligne de base (== compris de tout objet,
 rétrécissements par inheritsFrom:, respondsTo:, superclass ==, exclusion par isInteger… dans la
 branche fausse, bloc récursif, déclarations de raisedTo: et des intervalles) et deux vrais défauts
 corrigés (SheetRange>>to: d'autre chose qu'une colonne, at:ifAbsent: d'une SequenceableCollection)"
Eval [
  | show |
  show := [:label :src :cls | | ps |
    ps := TypeChecker checkMethod: src in: cls.
    Transcript showCr: label , ' : ' , (ps isEmpty ifTrue: ['(aucun)'] ifFalse: [(ps collect: [:p | p message]) asArray printString])].
  show value: '== d''un mandataire' value: 'other: x [ ^self == x ]' value: FarRef.
  show value: 'inheritsFrom:' value: 'foo: c [ <arg: #c type: ''Behavior''> ^(c inheritsFrom: TestCase) ifTrue: [c suite] ifFalse: [nil] ]' value: Object.
  show value: 'sans inheritsFrom:' value: 'foo: c [ <arg: #c type: ''Behavior''> ^c suite ]' value: Object.
  show value: 'respondsTo:' value: 'foo: c [ <arg: #c type: ''Behavior''> ^(c respondsTo: #suite) ifTrue: [c suite] ifFalse: [nil] ]' value: Object.
  show value: 'superclass ==' value: 'foo: c [ <arg: #c type: ''Behavior''> ^c superclass == TestCase ifTrue: [c suite] ifFalse: [nil] ]' value: Object.
  show value: 'isInteger faux' value: 'foo: x [ <arg: #x type: ''Integer | Array''> x isInteger ifTrue: [^0]. ^x at: 1 ]' value: Object.
  show value: 'isInteger vrai' value: 'foo: x [ <arg: #x type: ''Integer | Array''> x isInteger ifFalse: [^0]. ^x at: 1 ]' value: Object.
  show value: 'bloc récursif' value: 'foo [ | f | f := nil. f := [:n | n < 2 ifTrue: [1] ifFalse: [n * (f value: n - 1)]]. ^f value: 5 ]' value: Object.
  show value: 'raisedTo: entier' value: 'foo [ ^(2 raisedTo: 10) even ]' value: Object.
  show value: 'raisedTo: flottant' value: 'foo [ ^(2 raisedTo: 0.5) even ]' value: Object.
  show value: 'intervalle de flottants' value: 'foo [ ^Interval from: 1.5 to: 3 by: 0.5 ]' value: Object.
  "vrais défauts corrigés"
  ([(1 to: 3) at: 5 ifAbsent: [#absent]] value) printNl.
  ((1 to: 3) at: 2 ifAbsent: [#absent]) printNl.
  ('abc' at: 0 ifAbsent: [#absent]) printNl.
  [| sh v |
    sh := Sheet named: 'r'.
    sh at: 'B1' formula: '(A to: 5) size'.
    v := sh at: 'B1'.
    {v kind. v message} printNl] value
]
