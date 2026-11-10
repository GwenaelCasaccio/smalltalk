"Pipes au fil de l'eau entre programmes, et sortie montrée au fur et à mesure (mode écho)"
Eval [
  | src st r out nl |
  nl := String with: (Character value: 10).

  "une source en cours alimente le programme suivant morceau par morceau"
  src := Job open: #('cat').
  st := src | (Pipe exec: 'cat').
  st printNl.
  src write: 'un'.
  st nextChunk printNl.
  src write: 'deux'.
  st nextChunk printNl.
  src closeInput.
  st nextChunk printNl.
  st output printNl.
  st status printNl.

  "chaîne de trois étapes depuis run stream:"
  r := (run stream: 'echo a b') | (Pipe exec: 'cat') | (Pipe exec: 'cat').
  r class printNl.
  r output printNl.
  "étape de texte après une étape en cours : attend le résultat"
  ((run stream: 'echo l1') | (Pipe exec: 'cat') | Pipe lines) printNl.
  "entrée déjà complète : comme avant (ProcessResult)"
  ('abc' | (Pipe exec: 'cat')) class printNl.
  ('abc' | (Pipe exec: 'cat')) output printNl.

  "mode écho (ShellTool) : la sortie est montrée tout de suite et pas répétée dans le résultat"
  Processor activeProcess environment at: #liveOutput put: true.
  out := Transcript capture: [r := run line: 'echo vu'].
  out printNl.
  r isEchoed printNl.
  r isSilentResult printNl.
  r shellString printNl.
  r output printNl.
  out := Transcript capture: [r := run line: 'false'].
  r shellString withoutAnsi printNl.
  "Pipe exec: ne montre rien : sa sortie part vers l'étape suivante"
  out := Transcript capture: [r := 'x' | (Pipe exec: 'cat')].
  out printNl.
  r isEchoed printNl.
  Processor activeProcess environment at: #liveOutput put: false.
  (run line: 'echo pas vu') isEchoed printNl
]
