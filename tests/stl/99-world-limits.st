"Conteneurs durcis (World sur VmWorld) : quota de mémoire Lisp (vérifié après chaque demande : la
 mémoire de l'enfant est à lui), sortie, réponse, temps, source, scellé (pour toujours), modèle
 propre (démarré depuis les sources du noyau), remises à zéro"
Object subclass: HostOnly [ ]
Eval [
  | w t r big |
  w := World new: 16777216.
  "--- runtime memory: each new global's name takes some (symbols are heap objects); past the quota,
   the child dies"
  w lispQuota: 300000.
  w lispQuota printNl.
  (w evaluate: '3 + 4') printNl.
  r := [w evaluate: '1 to: 100000 do: [:i | Smalltalk at: (''sym'' , i printString) asSymbol put: i]. #fini' budget: nil] on: WorldError do: [:e | e messageText].
  r printNl.
  w isDead printNl.
  w deathReason printNl.
  "l'hôte continue"
  (3 + 4) printNl.
  "--- remise à zéro : vivant, quota de nouveau disponible, limites gardées"
  w resetFrom: nil.
  w state printNl.
  w lispQuota printNl.
  (w evaluate: '6 * 7') printNl.
  r := [w evaluate: '1 to: 100000 do: [:i | Smalltalk at: (''sym'' , i printString) asSymbol put: i]. #fini' budget: nil] on: WorldError do: [:e | e messageText].
  r printNl.
  w resetFrom: nil.
  w lispQuota: 0.
  "--- sortie : tronquée"
  w outputLimit: 100.
  (w evaluate: '1 to: 1000 do: [:i | Transcript show: ''abcdef'']. 1') printNl.
  w output size printNl.
  w outputTruncated printNl.
  w outputLimit: 0.
  "--- réponse : bornée"
  w resultLimit: 1000.
  (w evaluate: '''court''') printNl.
  r := [w evaluate: 'String new: 5000'] on: WorldError do: [:e | e messageText].
  r printNl.
  r := [w evaluate: '(1 to: 500) asArray'] on: WorldError do: [:e | e messageText].
  r printNl.
  w at: #Big put: 'x'.
  (w evaluate: 'Smalltalk at: #Big put: (String new: 3000). 1') printNl.
  r := [w at: #Big] on: WorldError do: [:e | e messageText].
  r printNl.
  w resultLimit: 0.
  "--- temps : une boucle infinie est suspendue à l'échéance (raison #time), le budget reste
   (50 ms : une collecte mineure de l'hôte, ≈ 6,6 ms virtuelles, ne doit pas épuiser la reprise)"
  w timeLimit: 50.
  w timeLimit printNl.
  (w evaluate: '[true] whileTrue' budget: 1000000000) printNl.
  w isSuspended printNl.
  w suspendReason printNl.
  (w resume: 1000) printNl.
  w suspendReason printNl.
  w resetFrom: nil.
  w timeLimit: 0.
  "--- source : bornée (les demandes ; les compilations faites dans le monde ne le sont pas)"
  w sourceLimit: 200.
  w sourceLimit printNl.
  r := [w evaluate: (String new: 300 withAll: $1)] on: WorldError do: [:e | e messageText].
  r printNl.
  (w evaluate: 'Compiler evaluate: ''1 + 1''') printNl.
  w sourceLimit: 0.
  "--- scellé : pas de modification des classes, méthodes ni globales ; le reste marche"
  w sealed: true.
  w isSealed printNl.
  (w evaluate: '(3 to: 5) inject: 0 into: [:a :b | a + b]') printNl.
  #('Object subclass: #Evil' 'Object compile: ''evil [ ^1 ]''' 'Smalltalk at: #Evil put: 3'
    'Object removeSelector: #printString' 'Compiler evaluate: ''1''' 'Object new becomeForward: 3')
    do: [:src | ([w evaluate: src] on: WorldError do: [:e | #refuse]) printNl].
  (w evaluate: 'Smalltalk includesKey: #Evil') printNl.
  (w evaluate: '3 printString') printNl.
  ([w sealed: false] on: WorldError do: [:e | e messageText]) printNl.
  "--- modèle propre : ne voit pas ce que l'hôte a défini après lui"
  "28 Mo, comme le modèle par défaut (World template) : le noyau entier ne tient plus dans 24 Mo"
  t := World makeTemplate: 29360128.
  (World template == t) printNl.
  t isTemplate printNl.
  Smalltalk at: #SessionSecret put: 'motdepasse'.
  big := World fromTemplate: 29360128.
  (big evaluate: 'Smalltalk includesKey: #SessionSecret') printNl.
  "un clone de l'hôte, lui, la voit"
  w resetFrom: nil.
  (w evaluate: 'Smalltalk at: #SessionSecret') printNl.
  "remise à zéro depuis le modèle : ce que l'invité a défini disparaît"
  big evaluate: 'Smalltalk at: #Trace put: 1'.
  (big evaluate: 'Smalltalk includesKey: #Trace') printNl.
  big resetFromTemplate.
  (big evaluate: 'Smalltalk includesKey: #Trace') printNl.
  "un monde tué se remet à zéro"
  big lispQuota: 1000000.
  [big evaluate: '1 to: 100000 do: [:i | Smalltalk at: (''k'' , i printString) asSymbol put: i]' budget: nil] on: WorldError do: [:e | nil].
  big isDead printNl.
  big resetFromTemplate.
  big isDead printNl.
  (big evaluate: '2 + 2') printNl.
  "les remises à zéro ne consomment pas de mémoire Lisp nouvelle (blocs et tables réutilisés)"
  20 timesRepeat: [big resetFromTemplate].
  (big evaluate: '1 + 1') printNl.
  big size printNl.
  "--- l'hôte est intact"
  (Smalltalk at: #SessionSecret) printNl.
  HostOnly name printNl
]
