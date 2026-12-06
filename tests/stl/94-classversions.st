"Historique des classes, étape 5 : différences entre versions, retour à une version par le Deployer
 (définition, méthodes ajoutées, modifiées et retirées des deux côtés, instances migrées), noté
 comme un événement ; refus sans rien changer"
Eval [
  | st v1 lin o log r |
  ChangeLog path: '/tmp/cv/changes'.
  st := ClassHistoryStore on: '/tmp/cv/history'.
  ClassHistoryStore default: st.
  Object subclass: #CvA.
  (Smalltalk at: #CvA) instanceVariableNames: 'x'.
  (Smalltalk at: #CvA) compile: 'x ^x'.
  (Smalltalk at: #CvA) compile: 'x: v x := v'.
  (Smalltalk at: #CvA) compile: 'foo ^1'.
  (Smalltalk at: #CvA) class compile: 'make ^self new x: 5; yourself'.
  v1 := st headOf: (Smalltalk at: #CvA).
  "la classe évolue"
  (Smalltalk at: #CvA) instanceVariableNames: 'x y'.
  (Smalltalk at: #CvA) compile: 'foo ^2'.
  (Smalltalk at: #CvA) compile: 'bar ^y'.
  (Smalltalk at: #CvA) class compile: 'other ^3'.
  (Smalltalk at: #CvA) class removeSelector: #make.
  o := (Smalltalk at: #CvA) new x: 7; yourself.
  st sync.
  lin := st lineageOf: (Smalltalk at: #CvA).
  Transcript showCr: {lin size. v1 isLive. lin last isLive} printString.
  Transcript showCr: ((lin last diffFrom: v1) lines select: [:l | l first = $+ or: [l first = $-]]) size printString.
  Transcript showCr: (((st lastDiffOf: (Smalltalk at: #CvA)) splitLines select: [:l | l startsWith: '+ ']) asArray) printString.
  "le changeset du retour"
  Transcript showCr: ((v1 changesToRestore changes collect: [:c | {c kind. c selector}]) asArray) printString.
  "retour à la première version"
  log := st restore: (Smalltalk at: #CvA) to: v1 key.
  Transcript showCr: {v1 isLive. (Smalltalk at: #CvA) instVarNames. (Smalltalk at: #CvA) selectors asArray sort. (Smalltalk at: #CvA) class selectors asArray sort} printString.
  "l'instance a été migrée (champ gardé par nom) ; foo est revenue"
  Transcript showCr: {o x. o foo. (Smalltalk at: #CvA) make x} printString.
  "noté : la lignée reprend la première version"
  lin := st lineageOf: (Smalltalk at: #CvA).
  Transcript showCr: {lin last = v1. (st previousOf: (Smalltalk at: #CvA)) = (lin at: lin size - 1)} printString.
  "et revenir à la précédente"
  st restorePrevious: (Smalltalk at: #CvA).
  Transcript showCr: {(Smalltalk at: #CvA) instVarNames. o foo. (st headOf: (Smalltalk at: #CvA)) isLive} printString.
  "déjà à jour : rien à faire"
  Transcript showCr: (st headOf: (Smalltalk at: #CvA)) restore printString.
  "refus"
  r := [st restore: (Smalltalk at: #CvA) to: 'inconnue'] on: DeployError do: [:e | e messageText].
  Transcript showCr: r printString.
  r := [st restore: Object to: v1 key] on: DeployError do: [:e | e messageText].
  Transcript showCr: r printString.
  st close.
  ClassHistoryStore enabled: false
]

"le source d'une méthode de classe relu d'un texte complet garde son indentation (marge = celle de la ligne)"
Eval [
  | c src |
  Object subclass: #CvB.
  c := Smalltalk at: #CvB.
  c class compile: 'make
  | x |
  x := 3.
  ^x'.
  src := c class sourceCodeAt: #make.
  Smalltalk loadSource: c fileOutString.
  Transcript showCr: {(c class sourceCodeAt: #make) = src. c make} printString
]
