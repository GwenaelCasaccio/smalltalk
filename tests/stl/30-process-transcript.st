"un processus créé pendant une capture du Transcript (Workspace : ToolEval) n'en hérite pas : la
 capture n'est plus lue une fois finie ; il écrit là où l'on écrivait avant elle"
Eval [
  | done go out w inner |
  done := Semaphore new.
  "le processus forké n'écrit qu'une fois la capture finie (go) : pas d'un délai, qu'une traduction
   du JIT des méthodes (comptée en instructions) peut dépasser"
  go := Semaphore new.
  "sans redirection : le terminal"
  out := Transcript capture: [
    'dans la capture' displayNl.
    [go wait. 'du processus forké' displayNl. done signal] fork].
  go signal.
  done wait.
  out printNl.
  "sous une redirection ordinaire, captures imbriquées : la redirection d'avant la première capture"
  w := WriteStream on: String new.
  Transcript redirectTo: w during: [
    out := Transcript capture: [
      inner := Transcript capture: [
        [go wait. 'vers w' displayNl. done signal] fork.
        'interne' displayNl].
      'externe' displayNl].
    go signal.
    done wait].
  inner printNl.
  out printNl.
  w contents printNl.
  "une redirection ordinaire reste héritée"
  w := WriteStream on: String new.
  Transcript redirectTo: w during: [['hérité' displayNl. done signal] fork. done wait].
  w contents printNl.
  "un processus attendu dans la capture y écrit"
  (Transcript capture: [[Transcript show: 'enfant'. done signal] fork. done wait]) printNl
]

"le chemin du Workspace : ToolEval sous la redirection du Transcript du bureau"
Eval [
  | w done |
  Processor timeSlice: 0.
  w := WriteStream on: String new.
  done := Semaphore new.
  Smalltalk at: #TranscriptDone put: done.
  Transcript redirectTo: w during: [
    ToolEval evaluate: '[1 to: 3 do: [:i | i printNl. Processor yield]] fork.
      [101 to: 103 do: [:i | i printNl. Processor yield]. TranscriptDone signal] fork. #ok' for: nil tee: true.
    done wait].
  (w contents splitLines reject: [:l | l isEmpty]) asArray printNl
]
