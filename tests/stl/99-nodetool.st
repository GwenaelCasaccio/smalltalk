"Distribution, étape 9 : outil « Nœuds » dans un bureau de test — description d'un nœud
 (NodeReport), liste des nœuds, connexion, écoute et rendez-vous depuis l'application, pair fermé,
 tout fermer"
Eval [
  | alpha beta scr d type t waitFor |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  alpha := Node named: 'nt-alpha'.
  beta := Node named: 'nt-beta'.
  beta secret: nil.
  beta listenOn: 47590.
  beta register: 42 as: 'réponse'.
  '--- description' displayNl.
  (NodeReport of: beta) displayNl.
  '--- application' displayNl.
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ToolJob grace: 100000.
  t := NodeTool openIn: d.
  t window title printNl.
  ((t list items collect: [:n | n name]) includes: 'nt-alpha') printNl.
  t list selectItem: alpha. t showNode.
  ((t info text indexOfSubstring: 'Pairs (0)') > 0) printNl.
  "c : connecter alpha à beta"
  t window focusView: t list.
  d handleEvent: $c value.
  10 timesRepeat: [d handleEvent: Key backspace].
  type value: 'localhost:47590'.
  d handleEvent: Key enter.
  (waitFor value: [alpha peers size = 1]) printNl.
  (waitFor value: [d message = 'Connecté : localhost:47590']) printNl.
  t list selectItem: alpha. t showNode.
  ((t info text indexOfSubstring: 'nt-beta — vivant') > 0) printNl.
  t list selectItem: beta. t showNode.
  ((t info text indexOfSubstring: 'Écoute 127.0.0.1:47590') > 0) printNl.
  ((t info text indexOfSubstring: 'Noms : réponse') > 0) printNl.
  "e : écouter ; port invalide refusé"
  t window focusView: t list.
  t list selectItem: alpha.
  t listen: 'abc'.
  d message printNl.
  t listen: '47591'.
  (waitFor value: [alpha servers size = 1]) printNl.
  "f : fermer un pair par son nom"
  t closePeer: 'personne'.
  d message printNl.
  t closePeer: 'nt-beta'.
  d message printNl.
  (waitFor value: [alpha peers isEmpty and: [beta peers isEmpty]]) printNl.
  "r : rendez-vous (réseau simulé) : un autre nœud attend dans la salle"
  [(Node named: 'nt-gamma') rendezvous: 'salle-outil'] fork.
  (Delay forMilliseconds: 50) wait.
  t rendezvous: 'salle-outil'.
  (waitFor value: [alpha peers size = 1]) printNl.
  (alpha peers first remoteName) printNl.
  "x : tout fermer (confirmation)"
  t window focusView: t list.
  t list selectItem: alpha.
  d handleEvent: $x value.
  d handleEvent: $o value.
  (waitFor value: [alpha peers isEmpty]) printNl.
  (alpha servers allSatisfy: [:s | s socket isClosed]) printNl.
  beta close.
  Transcript showCr: 'fin'
]
