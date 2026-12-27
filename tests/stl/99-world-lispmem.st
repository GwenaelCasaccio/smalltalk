"Mémoire d'un conteneur (VM à part) : un très gros source, compilé dans l'enfant, prend sa mémoire
 (son tas depuis que le compilateur Smalltalk y compile, épique #299 étape 7c : la mémoire Lisp du
 compilateur du runtime avant, quota vérifié après la demande) ; l'enfant meurt, jamais l'hôte ;
 remis à zéro, il repart. Selon l'allocation qui trouve le tas plein, l'enfant meurt du tas plein
 (primitive, trap 2) ou d'une erreur qu'il ne rattrape pas (repli de basicNew:, épique #455) ; une
 évaluation peut aussi rendre l'erreur de compilation sans que l'enfant meure"
Eval [ | w big r |
  w := World fromTemplate: 16777216.
  w lispQuota: 2097152.
  "un très gros source : des milliers de nœuds, plus que le quota"
  big := WriteStream on: (String new: 400000).
  big nextPutAll: 'Eval [ | x | '.
  30000 timesRepeat: [big nextPutAll: 'x := 3 + 4. '].
  big nextPutAll: ' ]'.
  r := [w load: big contents. 'chargé'] on: WorldError do: [:e | e messageText].
  (r startsWith: 'conteneur mort') printNl.
  w isDead printNl.
  (#('tas plein' 'erreur fatale') includes: w deathReason) printNl.
  "le conteneur repart (remis à zéro depuis le modèle, quota gardé)"
  w resetFromTemplate.
  (w evaluate: '3 + 4') printNl.
  "même chose pour une évaluation"
  r := [w evaluate: (big contents copyFrom: 8 to: big contents size - 2) budget: nil] on: WorldError do: [:e | e messageText].
  ((r startsWith: 'conteneur mort') or: [r startsWith: 'erreur de compilation']) printNl.
  (w isDead not or: [#('tas plein' 'erreur fatale') includes: w deathReason]) printNl.
  "l'hôte est intact"
  (3 + 4) printNl
]
