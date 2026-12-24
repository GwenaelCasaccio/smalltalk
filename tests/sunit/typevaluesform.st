"Les types comme valeurs, étape 7 (#244) : formulaires générés depuis les types, DSL typé relu sans
 exécution, colonnes typées du tableur, inspecteur qui refuse une valeur hors du type."

Object subclass: FormOwner [
  | name |
  FormOwner class >> classTypes [ <ivar: #name type: 'String'> ]
  name [ ^name ]
]

Object subclass: FormAccount [
  | label balance rate active tags note owner |
  FormAccount class >> classTypes [
    <ivar: #label type: 'Symbol'>
    <ivar: #balance type: 'Integer where [:n | n >= 0]'>
    <ivar: #balance default: 0>
    <ivar: #rate type: 'Float | nil'>
    <ivar: #active type: 'Boolean | nil'>
    <ivar: #tags type: 'Array<Symbol> | nil'>
    <ivar: #note type: 'String | nil'>
    <ivar: #owner type: 'FormOwner | nil'>
  ]
  label [ ^label ] balance [ ^balance ] rate [ ^rate ] active [ ^active ] tags [ ^tags ] note [ ^note ] owner [ ^owner ]
]

TestCase subclass: TypeValuesFormTest [
  testKindsFromTypes [
    | f |
    f := TypedForm for: FormAccount.
    (self expect: (f fields collect: [:x | x kind]) asArray) to equal: #(#text #number #number #check #list #text #form).
    (self expect: (f fields collect: [:x | x isNullable]) asArray) to equal: #(false false true true true true true).
    (self expect: (f textOf: 'balance')) to equal: '0'
  ]
  testEditsANewInstanceWithoutHandWrittenCode [
    | f a |
    f := TypedForm for: FormAccount.
    f text: 'courant' for: 'label'; text: '120' for: 'balance'; text: '2' for: 'rate'.
    f text: 'true' for: 'active'; text: 'vip, pro' for: 'tags'.
    (f subformOf: 'owner') text: 'Alice' for: 'name'.
    a := f apply.
    (self expect: a label) to equal: #courant.
    (self expect: a balance) to equal: 120.
    (self expect: a rate) to equal: 2.0.
    (self expect: a active) to equal: true.
    (self expect: a tags) to equal: #(#vip #pro).
    (self expect: a note) to beNil.
    (self expect: a owner name) to equal: 'Alice'
  ]
  testInvalidInputIsRefusedWithAClearMessage [
    | f |
    f := TypedForm for: FormAccount.
    f text: 'x' for: 'label'.
    f text: 'douze' for: 'balance'.
    (self expect: (f errorOf: 'balance')) to equal: 'nombre attendu'.
    f text: '-5' for: 'balance'.
    (self expect: ((f errorOf: 'balance') startsWith: 'prédicat faux')) to beTrue.
    f text: 'peut-être' for: 'active'.
    (self expect: (f errorOf: 'active')) to equal: 'true ou false attendu'.
    (self expect: f isValid) to beFalse.
    (self expect: (f errors keys asSortedCollection: [:a :b | a <= b]) asArray) to equal: #('active' 'balance').
    (self expect: [f apply]) to raise: BuildError.
    (self expect: ([f apply] on: BuildError do: [:e | e return: e field])) to equal: 'balance'
  ]
  testEditsACopy [
    | a f b |
    a := FormAccount build: [:x | x label: #a; balance: 5; note: 'n'].
    f := TypedForm for: a.
    (self expect: (f textOf: 'note')) to equal: 'n'.
    f text: '7' for: 'balance'; clear: 'note'.
    b := f apply.
    (self expect: b balance) to equal: 7.
    (self expect: b note) to beNil.
    (self expect: b owner) to beNil.
    (self expect: a balance) to equal: 5
  ]
  testDialog [
    | f d a |
    f := TypedForm for: FormOwner.
    d := f dialog.
    (d field: 'name') text: 'Bob'.
    d close: #ok.
    (self expect: d isDone) to beTrue.
    (self expect: d answer name) to equal: 'Bob'.
    f := TypedForm for: FormAccount.
    d := f dialog.
    (d field: 'label') text: 'x'.
    (d field: 'balance') text: '-1'.
    (self expect: ((d field: 'balance') error startsWith: 'prédicat faux')) to beTrue.
    d close: #ok.
    (self expect: d isDone) to beFalse.
    (self expect: (d status text includesSubstring: 'balance')) to beTrue.
    (d field: 'balance') text: '3'.
    (d field: 'owner.name') text: 'Carole'.
    d close: #ok.
    a := d answer.
    (self expect: a balance) to equal: 3.
    (self expect: a owner name) to equal: 'Carole'
  ]
  testDslReadWithoutExecution [
    | a txt b |
    a := TypedReader read: 'FormAccount build: [:b | b label: #c; balance: 9; tags: #(#x #y); active: true; note: nil]' as: FormAccount.
    (self expect: a balance) to equal: 9.
    (self expect: a tags) to equal: #(#x #y).
    txt := TypedReader dslStringOf: a.
    (self expect: txt) to equal: 'FormAccount build: [:b | b label: #c; balance: 9; active: true; tags: #(#x #y)]'.
    b := TypedReader read: txt as: FormAccount.
    (self expect: b tags) to equal: a tags.
    #('FormAccount build: [:b | b label: #c; balance: Smalltalk]'
      'FormAccount build: [:b | b label: #c; balance: 3 + 4]'
      'FormAccount build: [:b | b label: #c; perform: #halt]'
      'FormAccount build: [:b | b label: #c; balance: -1]'
      'Smalltalk at: #X put: 3'
      'FormAccount build: [:b | b label: ''c'']') do: [:t |
        (self expect: [TypedReader read: t as: FormAccount]) to raise: BuildError]
  ]
  testSheetTypedColumns [
    | s |
    s := Sheet new.
    s column: 'B' type: 'Integer where [:n | n > 0]'.
    s enter: '3' at: 'B1'.
    (self expect: (s cellAt: 'B1') value) to equal: 3.
    (self expect: [s enter: 'abc' at: 'B2']) to raise: Error.
    (self expect: [s enter: '-2' at: 'B2']) to raise: Error.
    (self expect: (s errorOf: 'abc' column: 2)) to equal: 'colonne B : String au lieu de Integer where [:n | n > 0]'.
    s enter: '=B1 * 2' at: 'B3'.
    s enter: 'abc' at: 'A1'.
    (self expect: (s cellAt: 'A1') value) to equal: 'abc'
  ]
  testInspectorRefusesValuesOutsideTheType [
    | a i k |
    a := FormAccount build: [:x | x label: #a].
    k := FormAccount allInstVarNames indexOf: 'balance'.
    (self expect: (TypedForm errorOf: 5 field: k of: FormAccount)) to beNil.
    (self expect: ((TypedForm errorOf: -5 field: k of: FormAccount) startsWith: 'balance : prédicat faux')) to beTrue.
    (self expect: (TypedForm errorOf: 'x' field: k of: FormAccount)) to equal: 'balance : String au lieu de Integer where [:n | n >= 0]'.
    (self expect: (TypedForm errorOf: 'x' field: 1 of: Object)) to beNil
  ]
]
