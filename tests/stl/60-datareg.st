"Registre de données : graphes typés (références partagées, cycles), polymorphisme fermé, crochets,
 validateurs ; données forgées refusées"
Object subclass: Person [
  | name age friends born pet |
  name [ ^name ] name: s [ name := s ]
  age [ ^age ] age: n [ age := n ]
  friends [ ^friends ifNil: [friends := OrderedCollection new] ]
  born [ ^born ] born: d [ born := d ]
  pet [ ^pet ] pet: p [ pet := p ]
  printOn: s [ s nextPutAll: 'Person(' , name , ')' ]
]
Object subclass: Animal [ | name | name [ ^name ] name: s [ name := s ] ]
Animal subclass: Dog [ ]
Animal subclass: Cat [ ]
Eval [
  | reg ptype a b c data back dec r forge |
  reg := DataRegistry new.
  ptype := DataType object: Person.
  (reg register: Person fields: {
    #name -> (DataType string max: 40).
    #age -> (DataType optional: (DataType integer min: 0 max: 150)).
    #friends -> (DataType orderedOf: ptype).
    #born -> (DataType optional: (DataType object: Date)).
    #pet -> (DataType optional: (DataType kindOf: Animal))})
    validate: [:p | p name isEmpty ifTrue: [DataError signal: 'empty name']];
    afterDecode: [:p | p friends size > 1 ifTrue: [p friends sort: [:x :y | x name <= y name]]].
  reg register: Date fields: {#days -> DataType integer}.
  reg register: Dog fields: {#name -> DataType string}.
  "Cat n'est pas enregistré : refusé même s'il hérite d'Animal"
  "--- un graphe avec cycle et partage"
  a := Person new name: 'Ana'; age: 30; born: (Date year: 1996 month: 5 day: 4); pet: (Dog new name: 'Rex'); yourself.
  b := Person new name: 'Bo'; yourself.
  c := Person new name: 'Cy'; age: 7; yourself.
  a friends add: c; add: b.
  b friends add: a.
  c friends add: b.
  data := reg encode: a as: ptype.
  data printNl.
  back := reg decode: data as: ptype.
  back printNl.
  back born printNl.
  back pet class printNl.
  back pet name printNl.
  "crochet : amis triés ; cycle et partage reconstruits"
  (back friends collect: [:p | p name]) asArray printNl.
  "partage : Bo, ami d'Ana et de Cy, est un seul objet ; cycle : l'ami de Bo est Ana elle-même"
  (((back friends at: 2) friends first) == back friends first) printNl.
  ((back friends first friends first) == back) printNl.
  (back == a) printNl.
  "--- encodage refusé : classe non enregistrée, non acceptée"
  ([reg encode: (a pet: (Cat new name: 'Tom'); yourself) as: ptype] on: DataError do: [:e | e messageText]) printNl.
  a pet: nil.
  "--- données forgées"
  forge := [:d | [reg decode: d as: ptype. #accepte] on: DataError do: [:e | e messageText]].
  (forge value: {#graph. #(#ref 1). {#(#obj 1 'Fs' #())}}) printNl.
  (forge value: {#graph. #(#ref 1). {#(#obj 1 'Smalltalk' #())}}) printNl.
  (forge value: {#graph. #(#ref 1). {#(#obj 1 'Person' #('x'))}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {42. nil. #(#arr). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. 200. #(#arr). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. -1. #(#arr). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {#x. nil. #(#arr). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {String new: 41. nil. #(#arr). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {''. nil. #(#arr). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. nil. {#arr. #(#ref 9)}. nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. nil. {#arr. #(#ref 1)}. nil. nil}}. {#obj. 1. 'Person'. {'y'. nil. #(#arr). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. nil. #(#arr). nil. #(#ref 2)}}. {#obj. 2. 'Person'. {'y'. nil. #(#arr). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. nil. #(#arr). #(#ref 2). nil}}. {#obj. 2. 'Dog'. {'Rex'}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. nil. 'pas un tableau'. nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. nil. #(#pirate). nil. nil}}}}) printNl.
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. nil. #(). nil. nil}}}}) printNl.
  (forge value: #(#graph #(#ref 1) #())) printNl.
  (forge value: 'texte') printNl.
  (forge value: #(#graph 'texte' #())) printNl.
  "un objet hors de la liste des enregistrements"
  (forge value: {#graph. #(#ref 1). {{#obj. 1. 'Person'. {'x'. nil. {#arr. {#obj. 2. 'Person'. {'y'. nil. #(#arr). nil. nil}}}. nil. nil}}}}) printNl.
  "plafonds"
  dec := DataDecoder new registry: reg; maxObjects: 2; yourself.
  ([dec decode: (reg encode: back as: ptype) as: ptype] on: DataError do: [:e | e messageText]) printNl.
  dec := DataDecoder new registry: reg; maxValues: 10; yourself.
  ([dec decode: (reg encode: back as: ptype) as: ptype] on: DataError do: [:e | e messageText]) printNl.
  "un nom de champ inconnu à l'enregistrement"
  ([reg register: Dog fields: {#age -> DataType integer}] on: DataError do: [:e | e messageText]) printNl.
  "valeurs simples à la racine"
  (reg decode: #(#graph #(#arr 1 2 3) #()) as: (DataType arrayOf: DataType integer)) printNl.
  (reg decode: #(#graph #(#arr) #()) as: (DataType arrayOf: DataType integer)) printNl
]
Eval [
  | reg w r p |
  "--- depuis un conteneur : encodé dans le monde, vérifié par le registre de l'hôte"
  reg := DataRegistry named: #people put: DataRegistry new.
  reg root: #person put: (DataType object: Person).
  reg register: Person fields: {#name -> DataType string. #age -> (DataType optional: DataType integer).
    #friends -> (DataType optional: (DataType orderedOf: (DataType object: Person))).
    #born -> (DataType optional: DataType string). #pet -> (DataType optional: DataType string)}.
  w := World cloneOf: nil size: 16777216.
  p := w evaluate: '| a | a := Person new name: ''Zed''; age: 3; yourself. a friends add: a. a' as: #person in: #people.
  p printNl.
  (p friends first == p) printNl.
  "le conteneur triche (son registre accepte plus) : l'hôte refuse"
  w evaluate: '(DataRegistry named: #people) register: Dog fields: {#name -> DataType string}. (DataRegistry named: #people) root: #person put: (DataType kindOf: Object). 1'.
  r := [w evaluate: 'Dog new name: ''Rex''; yourself' as: #person in: #people] on: WorldError do: [:e | e messageText].
  r printNl.
  r := [w evaluate: '3' as: #person in: #people] on: WorldError do: [:e | e messageText].
  r printNl.
  r := [w evaluate: '3' as: #person in: #absent] on: WorldError do: [:e | e messageText].
  r printNl.
  "union : premier type qui convient"
  ((DataRegistry new) decode: #(#graph #(#arr 3 'x' nil) #()) as: (DataType arrayOf: (DataType optional: (DataType union: {DataType integer. DataType string})))) printNl.
  ([(DataRegistry new) decode: #(#graph #(#arr #s) #()) as: (DataType arrayOf: (DataType union: {DataType integer. DataType string}))] on: DataError do: [:e | e messageText]) printNl.
  "graphe profond : 100 personnes en chaîne, à travers le conteneur (format plat)"
  p := w evaluate: '| a b | a := Person new name: ''p1''; yourself. b := a. 2 to: 100 do: [:i | | c | c := Person new name: ''p'' , i printString; yourself. b friends add: c. b := c]. a' as: #person in: #people.
  r := 0. [p notNil] whileTrue: [r := r + 1. p := p friends isEmpty ifTrue: [nil] ifFalse: [p friends first]].
  r printNl.
  "encodage : une valeur d'un autre type est refusée ; une alternative qui échoue ne laisse rien"
  ([(DataRegistry new) encode: Object new as: DataType string] on: DataError do: [:e | e messageText]) printNl.
  reg := DataRegistry new.
  reg register: Person fields: {#name -> DataType string. #age -> DataType integer}.
  ([reg encode: (Person new name: 'Al'; yourself) as: (DataType union: {DataType object: Person. DataType integer})] on: DataError do: [:e | e messageText]) printNl.
  (reg encode: 7 as: (DataType union: {DataType object: Person. DataType integer})) printNl
]
