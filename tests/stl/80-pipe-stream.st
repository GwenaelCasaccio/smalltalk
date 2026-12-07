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
  "lue en flux, l'étape ne garde pas d'historique (mémoire bornée)"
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

"arrêt en cascade"
Eval [
  | src s1 s2 p r user nl |
  nl := String with: (Character value: 10).

  "interruption de la dernière étape pendant l'attente : toutes les étapes en amont sont arrêtées"
  src := run stream: 'sleep 100'.
  s1 := src | (Pipe exec: 'cat').
  s2 := s1 | (Pipe exec: 'cat').
  p := [r := [s2 result] on: UserInterrupt do: [:e | #stop]] fork.
  "attendre que p soit bloqué dans result (une fin de tranche peut tomber avant son on:do:)"
  [p isWaiting] whileFalse: [Processor yield].
  p signal: UserInterrupt new.
  [r isNil] whileTrue: [Processor yield].
  r printNl.
  src job status printNl.
  s1 job status printNl.
  s2 job status printNl.
  (s1 pump isNil and: [s2 pump isNil]) printNl.

  "le programme en aval finit avant la fin de l'amont : l'amont est arrêté (comme SIGPIPE) ;
   la source de l'utilisateur continue"
  user := Job open: #('cat').
  s1 := user | (Pipe exec: 'cat').
  s2 := s1 | (Pipe exec: 'echo fini').
  "l'aval fini d'abord : l'écriture suivante de la pompe échoue toujours (sinon, un morceau arrivé
   avant la fin d'echo passait, la pompe attendait la suite et l'amont ne s'arrêtait jamais)"
  s2 job wait.
  user write: 'donnees', nl.
  [s1 job isRunning] whileTrue: [Processor yield].
  s1 job status printNl.
  s2 output printNl.
  user isRunning printNl.
  user closeInput; wait.
  user status printNl
]

"mode écho borné : un programme bavard ne noie pas l'écran ; la suite reste dans le résultat"
Eval [
  | out r nl text |
  nl := String with: (Character value: 10).
  text := 'a' , nl , 'b' , nl , 'c' , nl , 'd' , nl , 'e' , nl.
  Processor activeProcess environment at: #liveOutput put: true.
  Job echoLines: 3.
  out := Transcript capture: [r := run line: 'cat' stdin: text].
  out withoutAnsi printNl.
  (r output = text) printNl.
  r hiddenSize printNl.
  r isSilentResult printNl.
  r shellString withoutAnsi printNl.
  "limite atteinte pile à la fin d'un morceau : rien de plus à montrer, pas de note"
  out := Transcript capture: [r := run line: 'cat' stdin: 'x' , nl , 'y' , nl , 'z' , nl].
  out printNl.
  r isSilentResult printNl.
  "limite en octets (une sortie sans fin de ligne)"
  Job echoLines: nil; echoBytes: 4.
  out := Transcript capture: [r := run line: 'cat' stdin: 'abcdefgh'].
  out withoutAnsi printNl.
  r hiddenSize printNl.
  "sans limite"
  Job echoBytes: nil.
  ((Transcript capture: [run line: 'cat' stdin: text]) = text) printNl.
  Fs echoLines: 1000. Job echoBytes: 262144.
  Fs echoLines printNl.
  Processor activeProcess environment at: #liveOutput put: false
]
