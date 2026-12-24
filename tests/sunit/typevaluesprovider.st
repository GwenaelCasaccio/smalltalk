"Les types comme valeurs, étape 8 (#245) : fournisseurs de types (CSV, JSON, SQL) et synthèse guidée
 par les types."

TestCase subclass: TypeValuesProviderTest [
  csv [ ^'nom,habitants,cotiere,note
Brest,139000,true,
Lyon,522000,false,4.5
' ]
  testCsvGivesAType [
    | t |
    t := TypeProvider typeOfCsv: self csv.
    (self expect: t printString) to equal: '{ cotiere -> Boolean; habitants -> Integer; nom -> String; note -> Float | nil }'.
    (self expect: (TypeProvider fieldNameOf: 'Code postal')) to equal: 'code_postal'.
    (self expect: (TypeProvider fieldNameOf: '2024')) to equal: 'f2024'
  ]
  testDeclaredCsvTypeDecodesAndIsKnownToTheChecker [
    <timeout: 60000>
    | rows src map pos |
    TypeProvider declare: 'ProviderVille' csv: self csv.
    rows := 'ProviderVille' asType fromCsv: self csv.
    (self expect: rows size) to equal: 2.
    (self expect: (rows at: 2) habitants) to equal: 522000.
    (self expect: (rows at: 1) note) to beNil.
    "accès typé : le vérificateur connaît les champs"
    src := 'probe [ | rows | rows := ''ProviderVille'' asType fromCsv: ''nom
a''. ^rows first habitantz ]'.
    (self expect: ((TypeChecker checkMethod: src in: Object) collect: [:p | p message]) asArray)
      to equal: #('ProviderVille ne comprend pas #habitantz').
    src := 'probe [ | rows | rows := ''ProviderVille'' asType fromCsv: ''nom
a''. ^rows first habitants + 1 ]'.
    (self expect: (TypeChecker checkMethod: src in: Object)) to beEmpty.
    "complétion au Workspace"
    src := 'rows := ''ProviderVille'' asType fromCsv: ''nom''. rows first'.
    map := TypeChecker typeMapOfDoIt: src receiver: nil values: Dictionary new.
    pos := src size + 1.
    (self expect: (((map completionsAt: pos prefix: 'ha') , (map completionsAt: pos - 1 prefix: 'ha')) includes: 'habitants')) to beTrue
  ]
  testCsvRowsWithRenamedHeader [
    <timeout: 60000>
    | t rows |
    t := TypeProvider declare: 'ProviderCode' csv: 'Code postal,Ville
29200,Brest
'.
    rows := TypeProvider csvRows: 'Code postal,Ville
29200,Brest
69001,"Lyon, 1er"
' as: 'ProviderCode'.
    (self expect: (rows collect: [:r | r code_postal]) asArray) to equal: #(29200 69001).
    (self expect: (rows at: 2) ville) to equal: 'Lyon, 1er'
  ]
  testJsonExample [
    <timeout: 60000>
    | t c |
    t := TypeProvider typeOfJson: '[{"id": 1, "tags": ["a"], "prix": 2.5}, {"id": 2, "tags": [], "remise": null}]'.
    (self expect: t printString) to equal: 'Array<{ id -> Integer; prix -> Float | nil; remise -> nil; tags -> Array<String> }>'.
    TypeProvider declare: 'ProviderCommande' json: '{"id": 1, "client": {"nom": "a"}, "lignes": [{"sku": "x", "qte": 2}]}'.
    c := 'ProviderCommande' asType fromJson: '{"id": 7, "client": {"nom": "b"}, "lignes": [{"sku": "y", "qte": 3}]}'.
    (self expect: c id) to equal: 7.
    (self expect: c lignes first qte) to equal: 3.
    (self expect: ['ProviderCommande' asType fromJson: '{"id": "x", "client": {"nom": "b"}, "lignes": []}']) to raise: TypeDecodeError.
    (self expect: [TypeProvider declare: 'ProviderX' json: '3']) to raise: TypeSyntaxError
  ]
  testSqlSchema [
    | t |
    t := TypeProvider typeOfSql: 'CREATE TABLE client (
  id INTEGER PRIMARY KEY,
  nom VARCHAR(40) NOT NULL,
  note DECIMAL(4, 2),
  actif BOOLEAN,
  CONSTRAINT u UNIQUE (nom)
)'.
    (self expect: t printString) to equal: '{ actif -> Boolean | nil; id -> Integer; nom -> String; note -> Float | Integer | nil }'.
    (self expect: [TypeProvider typeOfSql: 'SELECT 1']) to raise: TypeSyntaxError
  ]
  testUntrustedTextsAreBounded [
    (self expect: [TypeProvider typeOfCsv: 'a,b
1']) to raise: CsvError.
    (self expect: [TypeProvider typeOfJson: '{']) to raise: Error.
    (self expect: [TypeProvider typeOfJson: ((String new: 40 withAll: $[) , (String new: 40 withAll: $]))]) to raise: Error
  ]
  testSynthesisStringToInteger [
    <timeout: 60000>
    | s c |
    s := (TypeSynthesis from: 'String' to: 'Integer') examples: {'abc' -> 3. '' -> 0}.
    c := s candidates collect: [:x | x printString].
    (self expect: (c includes: 'x size')) to beTrue.
    (self expect: (c includes: 'x hash')) to beFalse.
    c do: [:e | (self expect: (e includesSubstring: 'print')) to beFalse]
  ]
  testSynthesisChecksAndTests [
    <timeout: 60000>
    | s cands |
    s := TypeSynthesis from: 'Integer' to: 'String'.
    cands := s candidates.
    (self expect: cands notEmpty) to beTrue.
    cands do: [:c |
      (self expect: (s checks: c)) to beTrue.
      (self expect: ((c valueFor: 42) isString)) to beTrue].
    (self expect: ((TypeSynthesis from: 'Integer' to: 'String') examples: {12 -> '12'}; candidates) notEmpty) to beTrue
  ]
]
