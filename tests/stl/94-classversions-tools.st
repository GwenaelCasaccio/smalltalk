"Historique des classes, étape 6 : volet Versions du Browser (Alt-V : lignée, la plus récente
 d'abord, ▸ = la classe vivante, F/C = forme/code changés ; migrations déclarées ; différence avec la
 classe ; revenir) et commande des shells history"
Eval [
  | st d s br p labels key r |
  ChangeLog path: '/tmp/cvt/changes'.
  st := ClassHistoryStore on: '/tmp/cvt/history'.
  ClassHistoryStore default: st.
  Object subclass: #CvT.
  (Smalltalk at: #CvT) instanceVariableNames: 'a'.
  (Smalltalk at: #CvT) compile: 'a ^a'.
  (Smalltalk at: #CvT) instanceVariableNames: 'a b'.
  (Smalltalk at: #CvT) compile: 'a ^a + 1'.
  (Smalltalk at: #CvT) class compile: 'shapeMigrations [ ^{ShapeMigration from: #(''a'') to: #(''a'' ''b'') do: [:old :new | new at: ''b'' put: 0]} ]'.
  st sync.
  (history migrations: 'CvT') shellString displayNl.
  "--- volet"
  s := Screen width: 140 height: 34.
  d := Desktop on: s.
  br := Browser openIn: d.
  br selectClass: (Smalltalk at: #CvT).
  br showPane: #versions.
  d draw.
  p := br pane: #versions.
  p title displayNl.
  "dates et empreintes varient : marque, nature du changement et champs"
  labels := p list labels collect: [:l | | i |
    i := (1 to: l size) detect: [:k | (l at: k) isDigit] ifNone: [0].
    ((l startsWith: '—') or: [i = 0])
      ifTrue: [l]
      ifFalse: [(l copyFrom: 1 to: i - 1) , (l copyFrom: (l indexOf: $() to: l size)]].
  labels do: [:l | l displayNl].
  "la version la plus ancienne avec des champs a : la différence, puis y revenir"
  p list selection: 4.
  br selectedVersion fieldNames printNl.
  (br selectedVersion diffFromLive includesSubstring: '- ') printNl.
  key := br selectedVersion key.
  br restoreVersion: br selectedVersion.
  {(Smalltalk at: #CvT) instVarNames. (((Smalltalk at: #CvT) sourceCodeAt: #a) includesSubstring: '+'). (st versionAt: key) isLive} printNl.
  d draw.
  (p list labels first startsWith: '▸') printNl.
  "--- commande des shells"
  (history class: 'CvT') title displayNl.
  ((history class: 'CvT') lines first startsWith: '> ') printNl.
  ((history diff: 'CvT') lines anySatisfy: [:l | l startsWith: '+ ']) printNl.
  (history previous: 'CvT') title displayNl.
  (Smalltalk at: #CvT) instVarNames printNl.
  (history restore: 'CvT' to: (key copyFrom: 1 to: 6)) title size > 0 ifTrue: ['revenu' displayNl].
  (Smalltalk at: #CvT) instVarNames printNl.
  r := [history restore: 'CvT' to: 'ab'] on: Error do: [:e | e messageText].
  r displayNl.
  r := [history restore: 'CvT' to: 'ffffffff'] on: Error do: [:e | e messageText].
  r displayNl.
  r := [history class: 'PasDeTelleClasse'] on: Error do: [:e | e messageText].
  r displayNl.
  (history sessions lines size >= 1) printNl.
  history printNl.
  st close.
  ClassHistoryStore default: nil.
  ClassHistoryStore enabled: false.
  r := [history class: 'CvT'] on: Error do: [:e | e messageText].
  r displayNl
]
