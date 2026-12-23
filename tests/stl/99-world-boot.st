"Mondes démarrés à vide depuis des fichiers (World bootFrom:) : noyau complet, sous-ensemble, sources
 du noyau gardées, rien de partagé avec l'hôte"
Eval [
  | names w r small |
  names := World kernelFileNames.
  (names size > 30) printNl.
  names first printNl.
  ((World kernelSource: '10-object.st') indexOfSubstring: 'Object') > 0 ifTrue: ['source gardée' printNl].
  (World kernelSource: 'absent.st') printNl.
  "--- un monde vide : rien que les classes de base créées par le runtime (evaluate: a besoin du
   noyau : on:do:, printString)"
  w := World bootFromSources: #() size: 2097152.
  w isDead printNl.
  w state printNl.
  "--- un sous-ensemble du noyau"
  small := World bootFrom: #('10-object.st' '30-number.st' '40-collection.st' '50-string.st' '60-stream.st' '70-process.st' '80-exception.st') size: 2097152.
  (small evaluate: '(OrderedCollection new add: 3; add: 4; yourself) inject: 0 into: [:a :b | a + b]') printNl.
  (small evaluate: '[1/0] on: ZeroDivide do: [:e | #rattrape]') printNl.
  (small evaluate: '(1 to: 5) collect: [:i | i * i]') printNl.
  (small evaluate: 'Smalltalk includesKey: #Desktop') printNl.
  (small evaluate: 'Smalltalk includesKey: #Fs') printNl.
  "rien de la session"
  Smalltalk at: #SessionSecret put: 'motdepasse'.
  (small evaluate: 'Smalltalk includesKey: #SessionSecret') printNl.
  "sans compilateur Smalltalk dans ce sous-ensemble, un fichier ne se charge pas (le runtime n'a plus
   de compilateur écrit en Lisp depuis l'étape 10h-6 de l'épique #299 : 99-vmworld-boot charge des
   classes dans un noyau qui a le compilateur) ; une globale posée dans le monde n'existe pas dans l'hôte"
  ([small load: 'Object subclass: OnlyThere [ v [ ^7 ] ]'] on: WorldError do: [:e | e messageText]) printNl.
  small evaluate: 'Smalltalk at: #OnlyThere put: 7'.
  (small evaluate: 'Smalltalk at: #OnlyThere') printNl.
  (Smalltalk includesKey: #OnlyThere) printNl.
  "cloner et remettre à zéro un monde démarré à vide"
  r := World cloneOf: small size: 2097152.
  (r evaluate: 'Smalltalk at: #OnlyThere') printNl.
  r evaluate: 'Smalltalk at: #Trace put: 1'.
  r resetFrom: small.
  (r evaluate: 'Smalltalk includesKey: #Trace') printNl.
  "--- erreurs : fichier inconnu, fichier en erreur"
  ([World bootFrom: #('10-object.st' 'pas-la.st') size: 2097152] on: WorldError do: [:e | e messageText]) printNl.
  Fs write: '/casse.st' with: 'Object subclass: C [ m [ ^ ] ]'.
  ([World bootFrom: #('10-object.st' '/casse.st') size: 2097152] on: WorldError do: [:e | e messageText]) printNl.
  "l'hôte est intact"
  (OrderedCollection new add: 1; yourself) printNl
]
