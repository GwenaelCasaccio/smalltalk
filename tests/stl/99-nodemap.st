"Outils réseau 4 (#142) : carte des nœuds dans un bureau de test — liens sur le réseau simulé,
 coupure (c), perte du pair après timeoutMs, rétablissement (r), retard (d), nouvelle connexion
 (n), fermeture (f), journal des pannes et de ce qu'elles provoquent, carte en cellules"
Object subclass: NmService [ ping [ ^#pong ] ]
Eval [
  | waitFor net alpha beta gamma p scr d t mapText has |
  Processor timeSlice: 0.
  waitFor := [:blk | | n | n := 0. [blk value or: [n >= 1000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. blk value].
  has := [:str | t sync: [t showLink]. (t info text indexOfSubstring: str) > 0].
  mapText := [| s2 | s2 := Screen width: 40 height: 9. t map bounds: (Rect x: 0 y: 0 width: 40 height: 9). t map drawOnScreen: s2.
    s2 lines collect: [:l | | k | k := l size. [k > 0 and: [(l at: k) value = 32]] whileTrue: [k := k - 1]. l copyFrom: 1 to: k]].
  net := SimNetwork new.
  alpha := Node named: 'nm-alpha'. beta := Node named: 'nm-beta'. gamma := Node named: 'nm-gamma'.
  {alpha. beta. gamma} do: [:n | n heartbeatMs: 100. n timeoutMs: 500. n service: NmService new].
  p := net connect: alpha to: beta.
  net connect: beta to: gamma.
  (p root ping) wait printNl.
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  t := NodeMapTool openIn: d.
  t window title printNl.
  t sync: [t refresh].
  (t list items collect: [:l | l label]) asArray printNl.
  t sync: [t refresh].
  (has value: 'Lien nm-alpha — nm-beta : vivant') printNl.
  (has value: 'Envoyés : ') printNl.
  mapText value do: [:l | l displayNl].
  "c : couper alpha — beta ; les battements manquent, le pair est perdu après timeoutMs"
  t window focusView: t list.
  t sync: [t list selection: 1].
  d handleEvent: $c value.
  d message printNl.
  (has value: 'coupé (rien ne passe)') printNl.
  (waitFor value: [p isAlive not]) printNl.
  p downReason printNl.
  (waitFor value: [has value: 'nm-alpha perd nm-beta (timeout)']) printNl.
  (has value: 'coupure nm-alpha — nm-beta') printNl.
  "the tool's link view catches up with the lost peer in its own process"
  waitFor value: [(t sync: [t link stateText]) = 'perdu (timeout)'].
  (t sync: [t link stateText]) printNl.
  "r : rétablir, n : nouvelle connexion"
  t window focusView: t list.
  d handleEvent: $r value.
  d message printNl.
  ToolJob grace: 100000.
  d handleEvent: $n value.
  (waitFor value: [d message = 'Connectés']) printNl.
  t sync: [t refresh].
  (waitFor value: [t sync: [t link isAlive]]) printNl.
  (has value: 'rétablissement nm-alpha — nm-beta') printNl.
  "d : délai"
  t delay: 'abc'.
  d message printNl.
  t delay: '40'.
  (has value: 'retard 40 ms') printNl.
  (has value: 'délai nm-alpha — nm-beta (40 ms)') printNl.
  "f : fermer (RST)"
  t window focusView: t list.
  d handleEvent: $f value.
  (waitFor value: [alpha peers isEmpty]) printNl.
  t sync: [t refresh].
  (waitFor value: [has value: 'perdu (closed)']) printNl.
  "couper le second lien : la carte le montre coupé (┄), le premier perdu (·)"
  t sync: [t list selection: 2].
  t list selectedItem label displayNl.
  t window focusView: t list.
  d handleEvent: $c value.
  d message displayNl.
  mapText value do: [:l | l displayNl].
  t sync: [t closeActiveWindow].
  NetWatch subscriberCount printNl.
  alpha close. beta close. gamma close.
  'fin' displayNl
]
