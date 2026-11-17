"Mémoire Lisp épuisée pendant l'analyse ou la génération : erreur claire (« Lisp memory
 exhausted »), pas une fausse erreur de syntaxe ni la mort du conteneur (ni d'écriture sur les
 globales Lisp) ; le conteneur reste utilisable"
Eval [ | w big r |
  w := World fromTemplate: 16777216.
  w lispQuota: 2097152.
  "un très gros source : des milliers de nœuds, plus que le quota"
  big := WriteStream on: (String new: 400000).
  big nextPutAll: 'Eval [ | x | '.
  30000 timesRepeat: [big nextPutAll: 'x := 3 + 4. '].
  big nextPutAll: ' ]'.
  r := [w load: big contents. 'chargé'] on: WorldError do: [:e | e messageText].
  ((r indexOfSubstring: 'Lisp memory exhausted') > 0) printNl.
  ((r indexOfSubstring: 'expected') > 0) printNl.
  w isDead printNl.
  "le conteneur continue (la mémoire déjà prise ne revient pas : remis à zéro, il repart)"
  w resetFromTemplate.
  (w evaluate: '3 + 4') printNl.
  "même chose pour une évaluation (do-it compilé dans le conteneur)"
  r := [w evaluate: (big contents copyFrom: 8 to: big contents size - 2)] on: WorldError do: [:e | e messageText].
  ((r indexOfSubstring: 'Lisp memory exhausted') > 0) printNl.
  w isDead printNl
]
