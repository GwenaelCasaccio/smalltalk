"Débogueur, partie modèle (sans fenêtre) : cadres, ligne courante, variables, redémarrage"
Object subclass: Calc [
  | n |
  run: k [
    | half |
    half := k // 2.
    ^self fail: half
  ]
  fail: v [ ^self error: 'boom ', v printString ]
  loop [
    n := (n ifNil: [0]) + 1.
    n < 3 ifTrue: [^self error: 'encore'].
    ^n
  ]
  inBlock [ ^#(1) collect: [:x | x foo] ]
]

Eval [
  | frames c v |
  [Calc new run: 10] on: Error do: [:ex | frames := ex debugFrames].
  (frames collect: [:f | f label]) asArray printNl.
  frames first currentLine printNl.
  (frames at: 2) currentLine printNl.
  ((frames at: 2) variables collect: [:a | a key -> (a value isInteger ifTrue: [a value] ifFalse: [a value class])]) asArray printNl.
  (frames at: 2) sourceString displayNl.

  "contexte de bloc"
  [Calc new inBlock] on: Error do: [:ex | frames := ex debugFrames].
  frames first label printNl.
  frames first isBlockContext printNl.
  (frames first variables collect: [:a | a key]) asArray printNl.
  frames first currentLine printNl.

  "redémarrer un cadre : la méthode recommence (ses temporaires remis à nil)"
  c := Calc new.
  v := [c loop] on: Error do: [:ex | ex restartFrom: (ex debugFrames detect: [:f | f method selector == #loop])].
  v printNl.

  "sans bureau, le débogueur n'est pas ouvert"
  ([1 / 0] on: ZeroDivide do: [:ex | Debugger handle: ex]) printNl.

  "le texte d'un do-it lui sert de source"
  (Compiler compile: '3 +
  4' for: nil) source printNl
]
