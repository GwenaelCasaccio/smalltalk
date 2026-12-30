"Conteneurs : injection de code (World>>load:) — classes GNU, extend, Eval chargés dans le monde,
 erreurs du chargeur, monde scellé, temps et mémoire bornés aussi pendant un chargement"
Eval [
  | w r |
  w := World fromTemplate: 8388608.
  w load: 'Object subclass: Meeting [
  | when who |
  Meeting class >> at: d with: people [ ^self new setWhen: d who: people ]
  setWhen: d who: people [ when := d. who := people ]
  who [ ^who ]
  summary [ ^when printString , '' : '' , who size printString , '' personnes'' ]
]
Integer extend [ double [ ^self * 2 ] ]
Eval [ Smalltalk at: #LoadedOnce put: 21 double ]'.
  (w evaluate: '(Meeting at: 3 with: #(#a #b)) summary') printNl.
  (w evaluate: 'Smalltalk at: #LoadedOnce') printNl.
  (w evaluate: '5 double') printNl.
  "rien dans l'hôte"
  (Smalltalk includesKey: #Meeting) printNl.
  (5 respondsTo: #double) printNl.
  "erreurs du chargeur : rapportées, avec la ligne"
  r := [w load: 'Object subclass: Bad [
  ok [ ^1 ]
  pasok [ ^ ]
]'. #charge] on: WorldError do: [:e | e messageText].
  r printNl.
  "une erreur à l'exécution d'un Eval chargé est fatale au monde"
  r := [w load: 'Eval [ 1/0 ]'. #charge] on: WorldError do: [:e | e messageText].
  r printNl.
  w isDead printNl.
  w resetFromTemplate.
  "monde scellé : refusé"
  w sealed: true.
  r := [w load: 'Object subclass: Evil [ ]'. #charge] on: WorldError do: [:e | e messageText].
  r printNl.
  "un monde scellé le reste : un autre monde pour la suite"
  w := World fromTemplate: 16777216.
  "temps et mémoire bornés pendant le chargement : le monde meurt, l'hôte continue"
  w timeLimit: 5.
  r := [w load: 'Eval [ [true] whileTrue ]'. #charge] on: WorldError do: [:e | e messageText].
  r printNl.
  w isDead printNl.
  w resetFromTemplate.
  w timeLimit: 0.
  (w evaluate: 'Smalltalk includesKey: #Meeting') printNl.
  w lispQuota: 20000.
  "runtime memory: compilations no longer take any (the Smalltalk compiler compiles in the heap,
   epic #299, step 7c), nor symbols (heap objects since contract 7); each new global's name does"
  r := [w load: 'Eval [ 1 to: 3000 do: [:i | Smalltalk at: (''q'' , i printString) asSymbol put: i] ]'. #charge] on: WorldError do: [:e | e messageText].
  r printNl.
  w resetFromTemplate.
  w lispQuota: 0.
  "source bornée"
  w sourceLimit: 50.
  r := [w load: (String new: 2000 withAll: $ )] on: WorldError do: [:e | e messageText].
  r printNl.
  w sourceLimit: 0.
  (3 + 4) printNl
]
