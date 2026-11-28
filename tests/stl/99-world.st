"Conteneurs (World, façade sur VmWorld : une VM enfant par monde) : copie du système, budget
 d'instructions, erreurs, sorties capturées, refus, échanges par copie, mort du tas plein"
Object subclass: Host1 [
  value [ ^#hote ]
]
Eval [
  | w w2 r |
  w := World new: 16777216.
  w printNl.
  w state printNl.
  "--- évaluation et isolation"
  (w evaluate: '3 + 4') printNl.
  (w evaluate: '| a b | a := 6. b := 7. a * b') printNl.
  (w evaluate: 'Host1 new value') printNl.
  (w evaluate: 'Host1 compile: ''value [ ^#invite ]''. Host1 new value') printNl.
  Host1 new value printNl.
  (w evaluate: 'Object subclass: #Guest. Smalltalk at: #Gv put: 42. Gv') printNl.
  (Smalltalk includesKey: #Guest) printNl.
  (Smalltalk includesKey: #Gv) printNl.
  (w evaluate: 'Smalltalk includesKey: #Guest') printNl.
  (w evaluate: 'Gv + 1') printNl.
  w state printNl.
  "deux mondes indépendants"
  w2 := World new: 16777216.
  (w2 evaluate: 'Smalltalk includesKey: #Gv') printNl.
  (w2 evaluate: 'Host1 new value') printNl.
  "--- valeurs : données copiées, autres objets par leur printString"
  (w evaluate: '{1. -2. ''deux''. #trois. $4. #(5 #(6)). nil. true. false. #[1 2]}') printNl.
  (w evaluate: 'Object new') printNl.
  (w evaluate: 'OrderedCollection new add: 3; yourself') printNl.
  (w evaluate: 'nil') printNl.
  "--- sortie capturée (pas sur la sortie de l'hôte)"
  (w evaluate: 'Transcript showCr: ''du conteneur''. 3 printNl. 5') printNl.
  w output printNl.
  w output printNl.
  "--- erreurs ordinaires : rattrapées, le monde reste vivant"
  ([w evaluate: 'nil foo'] on: WorldError do: [:e | e messageText]) printNl.
  ([w evaluate: '1/0'] on: WorldError do: [:e | e messageText]) printNl.
  ([w evaluate: 'self error: ''à moi'''] on: WorldError do: [:e | e messageText]) printNl.
  ([w evaluate: '3 +'] on: WorldError do: [:e | e messageText]) printNl.
  w state printNl.
  (w evaluate: '1 + 1') printNl.
  "--- quota CPU : budget de bytecodes, reprise"
  (w evaluate: '| i | i := 0. [i < 100000] whileTrue: [i := i + 1]. i' budget: 1000) printNl.
  w state printNl.
  w isSuspended printNl.
  (w resume: 1000) printNl.
  (w resume: 100000000) printNl.
  w state printNl.
  ([w resume: 10] on: WorldError do: [:e | e messageText]) printNl.
  (w evaluate: '[true] whileTrue' budget: 5000) printNl.
  "une nouvelle évaluation abandonne celle qui est suspendue"
  (w evaluate: '#nouvelle') printNl.
  "--- processus du monde"
  "le processus créé avance (attendu par des yield : une tranche de temps peut passer entre deux)"
  (w evaluate: '| r n | r := 0. n := 0. [r := 5] fork. [r = 0 and: [n < 1000]] whileTrue: [n := n + 1. Processor yield]. r') printNl.
  (w evaluate: '| s r | s := Semaphore new. r := 0. [r := 9. s signal] fork. s wait. r') printNl.
  "--- échanges : globales du monde"
  w at: #Data put: #(1 'deux' #(3)).
  (w evaluate: 'Data at: 1 put: 100. Data') printNl.
  (w at: #Data) printNl.
  (w at: #Absente) printNl.
  (w at: #Data put: Host1 new) printNl.
  (w evaluate: 'Data') printNl.
  "--- refus : fichiers (l'enfant n'a pas de système de fichiers) ; terminal : la taille copiée ;
   un monde dans un monde : permis (VM imbriquées)"
  ([w evaluate: 'Fs read: ''/x'''] on: WorldError do: [:e | e messageText]) printNl.
  ([w evaluate: 'Terminal sizeCode'] on: WorldError do: [:e | e messageText]) printNl.
  (w evaluate: '(World new: 4194304) evaluate: ''6 * 7''') printNl.
  "--- tas plein (sans budget) : le monde meurt, l'hôte continue"
  r := [w evaluate: '| a | a := OrderedCollection new. [true] whileTrue: [a add: (Array new: 1000)]' budget: nil] on: WorldError do: [:e | e messageText].
  r printNl.
  w state printNl.
  w isDead printNl.
  w deathReason printNl.
  ([w evaluate: '1'] on: WorldError do: [:e | e messageText]) printNl.
  ([w at: #Data put: 1] on: WorldError do: [:e | e messageText]) printNl.
  (w2 evaluate: '2 + 2') printNl.
  (3 + 4) printNl.
  Host1 new value printNl
]
