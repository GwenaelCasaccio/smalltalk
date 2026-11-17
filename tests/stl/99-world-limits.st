"Conteneurs durcis : quota de mémoire Lisp, sortie, réponse, temps, source, monde scellé, modèle
 propre, remise à zéro dans les mêmes blocs"
Object subclass: HostOnly [ ]
Eval [
  | w t r big |
  w := World new: 16777216.
  "--- mémoire Lisp : compilations et symboles consomment le malloc partagé ; une compilation qui
   dépasserait le quota échoue proprement (Lisp memory exhausted), le conteneur reste vivant"
  w lispQuota: 300000.
  w lispQuota printNl.
  (w evaluate: '3 + 4') printNl.
  (w lispUsed > 0) printNl.
  r := [w evaluate: '1 to: 100000 do: [:i | Compiler evaluate: ''3 + 4'']. #fini'] on: WorldError do: [:e | e messageText].
  r printNl.
  w isDead printNl.
  w deathReason printNl.
  "l'hôte continue"
  (3 + 4) printNl.
  "--- remise à zéro : vivant, quota de nouveau disponible, limites gardées"
  w resetFrom: nil.
  w state printNl.
  w lispUsed printNl.
  w lispQuota printNl.
  (w evaluate: '6 * 7') printNl.
  r := [w evaluate: '1 to: 100000 do: [:i | (''sym'' , i printString) asSymbol]. #fini'] on: WorldError do: [:e | e messageText].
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
  "--- temps : une boucle infinie est suspendue à l'échéance (raison #time), le budget reste"
  w timeLimit: 5.
  w timeLimit printNl.
  (w evaluate: '[true] whileTrue' budget: 1000000000) printNl.
  w isSuspended printNl.
  w suspendReason printNl.
  (w resume: 1000) printNl.
  w suspendReason printNl.
  w resetFrom: nil.
  w timeLimit: 0.
  "--- source : bornée, y compris pour les compilations faites dans le monde"
  w sourceLimit: 200.
  w sourceLimit printNl.
  r := [w evaluate: (String new: 300 withAll: $1)] on: WorldError do: [:e | e messageText].
  r printNl.
  r := [w evaluate: 'Compiler evaluate: (String new: 3000 withAll: $1)'] on: WorldError do: [:e | e messageText].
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
  w sealed: false.
  "--- modèle propre : ne voit pas ce que l'hôte a défini après lui"
  t := World makeTemplate: 16777216.
  (World template == t) printNl.
  t isTemplate printNl.
  Smalltalk at: #SessionSecret put: 'motdepasse'.
  big := World fromTemplate: 16777216.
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
  big lispQuota: 100000.
  [big evaluate: '1 to: 100000 do: [:i | (''k'' , i printString) asSymbol]'] on: WorldError do: [:e | nil].
  big isDead printNl.
  big resetFromTemplate.
  big isDead printNl.
  (big evaluate: '2 + 2') printNl.
  "les remises à zéro ne consomment pas de mémoire Lisp nouvelle (blocs et tables réutilisés)"
  20 timesRepeat: [big resetFromTemplate].
  (big evaluate: '1 + 1') printNl.
  big size printNl.
  "pas de remise à zéro ni de limites depuis un monde"
  r := [w evaluate: 'World template resetFrom: nil'] on: WorldError do: [:e | #refuse].
  r printNl.
  "--- l'hôte est intact"
  (Smalltalk at: #SessionSecret) printNl.
  HostOnly name printNl
]
