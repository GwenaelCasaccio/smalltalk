"Profileur dans les outils : commande profile, Profile it du Workspace (Alt-P), visionneuse absente"
Object subclass: PCmd [
  work: n [ | s | s := 0. 1 to: n do: [:i | s := s + (i \\ 5)]. ^s ]
]
Eval [ | r d s ws alt e |
  "commande des shells"
  ((profile help indexOfSubstring: 'profile run:') > 0) printNl.
  r := profile run: [PCmd new work: 20000].
  r value printNl.
  (profile last == r) printNl.
  ((r shellString indexOfSubstring: 'PCmd>>work:') > 0) printNl.
  Fs mkdir: '/p'.
  r := profile run: [PCmd new work: 5000] to: '/p/w.callgrind'.
  ((Fs read: '/p/w.callgrind') startsWith: '# callgrind format') printNl.
  (Fs exists: '/p/w.callgrind.sources/PCmd.st') printNl.
  ((profile write: '/p/w2.callgrind') endsWith: 'w2.callgrind') printNl.
  "pas de KCachegrind dans MemFs : erreur claire"
  e := [profile open: '/p/w.callgrind'. 'ouvert'] on: Error do: [:x | x messageText].
  ((e indexOfSubstring: 'no KCachegrind') > 0) printNl.
  e := [profile open: '/p/absent'. 'ouvert'] on: Error do: [:x | x class name].
  e printNl.
  Profiler viewer: 'mon-visualiseur'.
  Profiler viewer printNl.
  Profiler viewer: nil.
  "Workspace : Alt-P profile la ligne, rapport dans la sortie"
  s := Screen width: 80 height: 24.
  d := Desktop on: s.
  ws := Workspace openIn: d.
  ws editor text: 'PCmd new work: 8000'.
  alt := Key withAlt: $p value.
  d handleEvent: alt.
  ws isRunning printNl.
  ((ws output text indexOfSubstring: 'PCmd>>work:') > 0) printNl.
  ((ws output text indexOfSubstring: 'Coût propre') > 0) printNl ]
