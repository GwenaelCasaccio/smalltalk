"Outils réseau 8 (#148) : présence dans les applications partagées — curseur et sélection des
 autres dans le Workspace partagé, élément choisi dans le plan partagé, en couleur ; les présents
 dans le titre ; publiée à part (envoi direct) : la réplique et ses empreintes ne changent pas ;
 présence forgée refusée"
Eval [
  | waitFor r d1 d2 w1 w2 s1 s2 ver marks bad o p1 p2 n scr |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  VmWorld makeTemplate.
  "format vérifié et borné"
  (SessionPresence fromWire: #(#p 'workspace' 2 3 nil nil)) printNl.
  (SessionPresence fromWire: #(#p 'workspace' 2 3 #(0 1 2 4) nil)) printNl.
  bad := {#(#p 'workspace' -1 3 nil nil). #(#p 'workspace' 2 3 #(1 2) nil). {#p. String new: 33 withAll: $a. 0. 0. nil. nil}.
    #(#p 'workspace' 2 3 nil #(1 #x)). {#p. 'outline'. 0. 0. nil. (1 to: 33) asArray}. #(#q 'workspace' 2 3 nil nil). 42.
    #(#p 'workspace' 2 3000000 nil nil)}.
  (bad collect: [:m | SessionPresence fromWire: m]) printNl.
  (SessionPresence colors collect: [:c | c]) size printNl.
  {SessionPresence colorOf: 1. SessionPresence colorOf: 2. SessionPresence colorIndexOf: 2} printNl.
  "deux Workspace partagés"
  r := Reflector new.
  r tickMs: 50.
  r listenOn: 47666.
  d1 := Desktop on: (Screen width: 100 height: 30).
  d2 := Desktop on: (Screen width: 100 height: 30).
  w1 := SharedWorkspace join: 'pres' at: 'localhost:47666' in: d1.
  (waitFor value: [w1 isReady]) printNl.
  w1 sync: [w1 editor text: 'premiere ligne' , (String with: Character lf) , 'deuxieme ligne'. w1 localChange].
  w2 := SharedWorkspace join: 'pres' at: 'localhost:47666' in: d2.
  (waitFor value: [w2 isReady and: [w2 editor text = w1 editor text]]) printNl.
  s1 := w1 sharedSession. s2 := w2 sharedSession.
  "les présents dans le titre"
  (waitFor value: [w1 window title includesSubstring: 'présents : 1 (moi), 2 yellow']) printNl.
  (waitFor value: [w2 window title includesSubstring: 'présents : 2 (moi), 1 green']) printNl.
  "le curseur et la sélection du premier, vus chez le second (couleur du participant 1)"
  ver := {w1 knownVersion. w2 knownVersion}.
  w1 sync: [w1 editor row: 1 col: 4].
  (waitFor value: [(w2 editor peerMarks) anySatisfy: [:m | (m at: 1) = 1 and: [(m at: 2) = 4]]]) printNl.
  w2 editor peerMarks printNl.
  w1 sync: [w1 editor row: 0 col: 0. w1 editor selectAll].
  (waitFor value: [(w2 editor peerMarks) anySatisfy: [:m | (m at: 3) notNil]]) printNl.
  w2 editor peerMarks printNl.
  "rien dans le modèle : même version ; empreintes comparées, aucune divergence"
  ({w1 knownVersion. w2 knownVersion} = ver) printNl.
  n := s1 eventCount.
  s1 checkNow.
  (waitFor value: [s1 eventCount > n and: [s2 eventCount > n]]) printNl.
  (Delay forMilliseconds: 200) wait.
  (s1 divergences + s2 divergences) printNl.
  "au terminal : la cellule du curseur de l'autre en couleur (l'éditeur dessiné seul)"
  scr := Screen width: 30 height: 4.
  w2 sync: [w2 editor peerMarks: {{1. 4. nil. 2}}. w2 editor bounds: (Rect x: 0 y: 0 width: 30 height: 4). w2 editor drawOn: (Canvas on: scr)].
  ((scr attrAtX: 4 y: 1) = (Attr fg: 0 bg: 2)) printNl.
  ((scr attrAtX: 5 y: 1) = (Attr fg: 0 bg: 2)) printNl.
  "une présence forgée par un pair : ignorée"
  n := s2 presence size.
  s2 presence: 'v' , (Wire encode: #(#p 'workspace' -7 0 nil nil)) from: s1 client id.
  s2 presence: 'v' , (String new: 2000 withAll: $x) from: s1 client id.
  s2 presence: 'v' , 'pas du wire' from: s1 client id.
  s2 presence: 'v' , (Wire encode: #(#p 'workspace' 0 0 nil nil)) from: 99.
  ((s2 presence at: s1 client id) row) printNl.
  (s2 presence size = n) printNl.
  "départ : sa présence oubliée, le titre à jour"
  w1 sync: [w1 closeActiveWindow].
  (waitFor value: [s2 presence isEmpty]) printNl.
  (waitFor value: [w2 window title endsWith: 'présents : 2 (moi)']) printNl.
  (waitFor value: [w2 editor peerMarks isEmpty]) printNl.
  w2 sync: [w2 closeActiveWindow].
  "plan partagé : l'élément choisi par l'autre"
  o := Outline title: 'plan' do: [:x | x task: 'un'. x task: 'deux'].
  p1 := SharedOutlineTool join: 'plan-pres' at: 'localhost:47666' in: d1 outline: o.
  (waitFor value: [p1 isReady]) printNl.
  p2 := SharedOutlineTool join: 'plan-pres' at: 'localhost:47666' in: d2.
  (waitFor value: [p2 isReady and: [p2 tree items size = p1 tree items size]]) printNl.
  p1 sync: [p1 tree selectItem: (p1 tree items detect: [:x | x title = 'deux'])].
  (waitFor value: [p2 tree peerMarks anySatisfy: [:m | (m at: 1) title = 'deux']]) printNl.
  (p2 tree peerMarks collect: [:m | {(m at: 1) title. m at: 2}]) printNl.
  (waitFor value: [p2 window title includesSubstring: 'présents : 2 (moi), 1 green']) printNl.
  p1 sync: [p1 closeActiveWindow].
  p2 sync: [p2 closeActiveWindow].
  r close.
  'fin' displayNl
]
