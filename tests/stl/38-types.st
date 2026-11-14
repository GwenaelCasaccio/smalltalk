"Typage, étape 2 : langage des types (TypeParser, TyType) : types spéciaux, noms et génériques,
 unions normalisées (aplaties, sans doublon, triées, nil à la fin, any/unknown absorbants, never
 neutre), blocs, protocoles anonymes, signatures de messages, parenthèses, écriture canonique
 (relue à l'identique), égalité structurelle, erreurs de syntaxe avec leur position"
Eval [
  | p rt err sig |
  p := [:s | (TypeParser parse: s) printString].
  rt := [:s | | t | t := TypeParser parse: s. (TypeParser parse: t printString) = t].
  err := [:s | [TypeParser parse: s. 'ok'] on: TypeSyntaxError do: [:e | e messageText]].
  "--- types spéciaux et noms"
  #('any' 'unknown' 'never' 'nil' 'self' 'instance' 'Integer' 'Array<T>' 'Dictionary<K, V>' 'Array<Array<Integer>>' ' Dictionary < String ,Array< T > > ')
    do: [:s | (p value: s) printNl].
  ((TypeParser parse: 'any') == TyType any) printNl.
  (p value: 'Integer class') printNl.
  (p value: 'Array<T> class | nil') printNl.
  (TypeParser parse: 'Integer class') isMeta printNl.
  ((TypeParser parse: 'Integer') isRef) printNl.
  ((TypeParser parse: 'Dictionary<K, V>') args collect: [:a | a name]) printNl.
  "--- unions"
  #('Integer | nil' 'nil | Integer' 'String | Integer | String' 'Integer | (String | nil) | Symbol'
    'Integer | any' 'unknown | Integer' 'any | unknown' 'never | Integer' 'never | never' 'nil | nil'
    'Array<Integer | nil> | nil') do: [:s | (p value: s) printNl].
  ((TypeParser parse: 'Integer | nil') includesNil) printNl.
  ((TypeParser parse: 'Integer | String | nil') withoutNil) printNl.
  ((TypeParser parse: 'nil') withoutNil) printNl.
  ((TypeParser parse: 'Integer') | TyType nilType) printNl.
  (TyType union: #()) printNl.
  "--- blocs"
  #('[Integer]' '[:Integer | String]' '[:Integer :T | Boolean]' '[:(Integer | nil) | String | nil]' '[[:T | R]]' '[:[:A | B] | C]')
    do: [:s | (p value: s) printNl].
  (TypeParser parse: '[:Integer :T | Boolean]') numArgs printNl.
  "--- protocoles et signatures"
  (p value: '{ size -> Integer; at: Integer -> T; + Number -> Number }') printNl.
  (p value: '{ do: [:T | any] -> self; }') printNl.
  (p value: '{}') printNl.
  sig := TypeParser parseSignature: 'at: Integer put: T | nil -> T'.
  sig printNl.
  sig selector printNl.
  sig args printNl.
  sig result printNl.
  (TypeParser parseSignature: 'size') printNl.
  (TypeParser parseSignature: '<= Magnitude -> Boolean') printNl.
  (TypeParser parseSignature: ', String -> String') printNl.
  (TypeParser parseSignature: '-> any -> Association<self, any>') printNl.
  (TypeParser parseSignature: 'inject: T into: [:T :E | T] -> T') printNl.
  ((TypeParser parse: '{ size -> Integer; at: Integer -> T }') sigFor: #at:) printNl.
  "--- écriture canonique relue à l'identique, égalité"
  (#('Integer | nil' '[:Integer :T | Boolean]' '{ size -> Integer; at: Integer -> T }' 'Array<[:(T | nil) | R] | nil>' '[:{ x -> Integer } | self]')
    allSatisfy: [:s | rt value: s]) printNl.
  ((TypeParser parse: 'String | Integer') = (TypeParser parse: 'Integer|String')) printNl.
  ((TypeParser parse: 'Array<Integer>') = (TypeParser parse: 'Array<String>')) printNl.
  ((TypeParser parse: '{ a -> X; b -> Y }') = (TypeParser parse: '{ b -> Y; a -> X }')) printNl.
  (Set new add: 'Integer | nil' asType; add: 'nil | Integer' asType; yourself) size printNl.
  "--- erreurs"
  #('' 'Integer |' 'integer' 'Array<' 'Array<Integer' 'Array<Integer,>' '[:Integer' '[:Integer Boolean]' '(Integer' 'Integer)'
    '{ size -> Integer; size -> String }' '{ size' '3' 'Integer String') do: [:s | (err value: s) printNl].
  ([TypeParser parseSignature: 'at: -> T'] on: TypeSyntaxError do: [:e | e position]) printNl.
  (TypeParser parseOrNil: 'Integer |') printNl
]
