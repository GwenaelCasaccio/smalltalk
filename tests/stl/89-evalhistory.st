"Historique des évaluations du Workspace (EvalHistory) : sessions, évaluations, textes (ordre
 alphabétique, nombre, récence), recherche, brouillon, limites, persistance, deux instances (comme
 deux processus st), historique fermé sans erreur"
Eval [
  | h t s1 s2 e h2 ids long |
  t := 1794729600 * 1000000.
  h := EvalHistory on: '/hist/a'.
  h clock: [t := t + 60000000].
  (Fs exists: '/hist/a') printNl.
  s1 := h newSession.
  s2 := h newSessionNamed: 'essais'.
  {s1. s2} printNl.
  (h sessionAt: s1) name printNl.
  (h sessionAt: s2) name printNl.
  (h sessionAt: 99) printNl.
  "--- évaluations"
  h record: ((EvalEntry text: '  3 + 4  ') session: s1; result: '7'; resultClass: 'SmallInteger'; kind: #printIt; micros: 12; yourself).
  h record: ((EvalEntry text: 'Transcript showCr: ''x''') session: s1; output: 'x
'; yourself).
  h record: ((EvalEntry text: '1/0') session: s2; status: #error; result: 'ZeroDivide'; yourself).
  h record: ((EvalEntry text: '3 + 4') session: s2; result: '7'; yourself).
  h record: ((EvalEntry text: '   ') session: s1; yourself).
  h record: ((EvalEntry text: 'Date today') yourself).
  h sync.
  h evalCount printNl.
  (h evalsOf: s1) printNl.
  (h evalsOf: s2) printNl.
  e := (h evalsOf: s1) first.
  {e text. e result. e resultClass. e kind. e micros. e isOk. e session. e timeString} printNl.
  (h evalAt: 2) output printNl.
  (h evalAt: 3) status printNl.
  (h evalAt: 5) session printNl.
  (h recent: 2) printNl.
  (h recent: 50) size printNl.
  "--- sessions : la plus récemment utilisée d'abord, nombre d'évaluations"
  (h sessions collect: [:s | {s id. s name. s count}]) printNl.
  "--- textes"
  h texts printNl.
  (h textsBy: #count) printNl.
  ((h textsBy: #recent) collect: [:x | x text]) printNl.
  (h textInfo: '3 + 4 ') lastId printNl.
  (h textInfo: 'absent') printNl.
  ([h textsBy: #taille] on: EvalHistoryError do: [:x | x messageText]) printNl.
  ((h search: 'date') collect: [:x | x text]) printNl.
  ((h search: 'Date') collect: [:x | x text]) printNl.
  ((h search: 'zz') collect: [:x | x text]) printNl.
  "--- brouillon, renommage"
  h draft: 'a := 1.
b := a + 1' of: s1.
  h rename: s2 to: 'divisions'.
  h rename: 99 to: 'rien'.
  h sync.
  (h sessionAt: s1) draft printNl.
  (h sessionAt: s2) name printNl.
  "--- limites (octets, sans couper un caractère)"
  (EvalHistory truncate: 'éé' max: 3) printNl.
  (EvalHistory truncate: 'abc' max: 3) printNl.
  long := String new: 10000 withAll: $r.
  h record: ((EvalEntry text: 'long') result: long; output: long; yourself).
  h sync.
  e := (h recent: 1) first.
  {e id. e result size. e output size} printNl.
  (h stats at: 3) printNl.
  "--- persistance"
  h close.
  h isOpen printNl.
  h record: (EvalEntry text: 'après fermeture').
  h sync.
  h newSession printNl.
  ([h evalCount] on: EvalHistoryError do: [:x | x messageText]) printNl.
  h := EvalHistory on: '/hist/a'.
  h evalCount printNl.
  ((h evalsOf: s1) collect: [:x | x text]) printNl.
  (h sessionAt: s1) draft printNl.
  "--- deux instances sur la même base : n° sans doublon, chacune voit l'autre"
  h2 := EvalHistory onUnshared: '/hist/a'.
  1 to: 5 do: [:i |
    h record: ((EvalEntry text: 'h ' , i printString) session: s1; yourself).
    h2 record: ((EvalEntry text: 'h2 ' , i printString) session: s1; yourself)].
  h sync. h2 sync.
  ids := (h2 evalsOf: s1) collect: [:x | x id].
  {ids size. ids asSet size. h evalCount. h2 evalCount} printNl.
  ((h textInfo: 'h2 5') notNil and: [(h2 textInfo: 'h 5') notNil]) printNl.
  h2 close.
  h close.
  "--- historique par défaut"
  EvalHistory default: (EvalHistory on: '/hist/b').
  EvalHistory default directory printNl.
  EvalHistory default newSession printNl.
  EvalHistory default close.
  EvalHistory enabled: false.
  EvalHistory default printNl.
  EvalHistory enabled: false
]
