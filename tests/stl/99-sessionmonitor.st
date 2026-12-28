"Outils réseau 2 (#145) : moniteur de session dans un bureau de test — deux répliques, empreintes
 côte à côte, comparaison forcée au même point du flot, divergence provoquée vue par l'outil,
 instantané, quitter"
Eval [
  | waitFor r s1 s2 src scr d t txt has k0 |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  has := [:str | t sync: [t showSession]. (t info text indexOfSubstring: str) > 0].
  VmWorld makeTemplate.
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47662.
  src := 'Object subclass: SmCounter [
  | n |
  replicaInput: m [ n := (n ifNil: [0]) + (m at: 2). Replica publish: {#n. n} ]
]'.
  s1 := ReplicatedSession join: 'moni' at: 'localhost:47662' digestEvery: 0.
  s1 load: src.
  s1 model: 'SmCounter'.
  s1 submit: #(#add 1).
  s2 := ReplicatedSession join: 'moni' at: 'localhost:47662' digestEvery: 0.
  (s2 waitReadyMs: 20000) printNl.
  {s1 room. s2 participants size. s1 isEncrypted} printNl.
  scr := Screen width: 120 height: 34.
  d := Desktop on: scr.
  t := SessionMonitor openOn: s2 in: d.
  t window title printNl.
  (t session == s2) printNl.
  (has value: 'Salle : moni (en clair)') printNl.
  (has value: 'Participants (2)') printNl.
  (has value: '(aucune encore)') printNl.
  "c : comparer maintenant — les deux répliques au même numéro, égales"
  t window focusView: t list.
  d handleEvent: $c value.
  d message printNl.
  (waitFor value: [(s2 peerDigests at: s1 client id ifAbsent: [Dictionary new]) notEmpty and: [s2 digests notEmpty]]) printNl.
  k0 := s2 digests keys anyOne.
  {(s2 peerDigests at: s1 client id) keys asArray = {k0}. ((s2 peerDigests at: s1 client id) at: k0) = (s2 digests at: k0)} printNl.
  (has value: 'n°      ici') printNl.
  (has value: '≠') printNl.
  "divergence : la réplique de s2 faussée hors du flot, puis une comparaison"
  s2 replica input: #(#add 1000) at: 1.
  s1 checkNow.
  (waitFor value: [s2 divergences = 1 and: [s2 isReady]]) printNl.
  (waitFor value: [has value: 'Divergences : 1 · reprises : 1']) printNl.
  (has value: 'divergence au numéro') printNl.
  (t list labels at: (t list items indexOf: s2)) displayNl.
  "de nouveau d'accord après la reprise"
  s1 checkNow.
  (waitFor value: [(s2 digests keys select: [:k | k > k0]) size >= 1 and: [((s2 peerDigests at: s1 client id) keys select: [:k | (s2 digests includesKey: k)]) size >= 1]]) printNl.
  (((s2 peerDigests at: s1 client id) keys select: [:k | s2 digests includesKey: k]) allSatisfy: [:k | ((s2 peerDigests at: s1 client id) at: k) = (s2 digests at: k)]) printNl.
  "p : instantané gardé par l'outil"
  ToolJob grace: 100000.
  t window focusView: t list.
  d handleEvent: $p value.
  (waitFor value: [(t snapshotOf: s2) notNil]) printNl.
  ((d message startsWith: 'Instantané pris : ') and: [(t snapshotOf: s2) size > 1000]) printNl.
  (has value: 'Instantané pris il y a') printNl.
  "q : quitter (confirmé)"
  t window focusView: t list.
  d handleEvent: $q value.
  d handleEvent: $o value.
  (waitFor value: [s2 state = #closed]) printNl.
  t sync: [t refresh].
  (t list items includes: s2) printNl.
  t closeActiveWindow.
  "depuis une application partagée : l'action du menu de sa fenêtre"
  ((#(#SharedWorkspace #SharedChat #SharedDeckView #SharedOutlineTool #SharedApplication #AgendaTool)
    collect: [:n | (Smalltalk at: n) actions includes: #sessionMonitor]) allSatisfy: [:b | b]) printNl.
  ((Smalltalk at: #Workspace) actions includes: #sessionMonitor) printNl.
  r close. s1 close.
  'fin' displayNl
]
