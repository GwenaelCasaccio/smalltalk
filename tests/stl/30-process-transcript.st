"un processus créé pendant une capture du Transcript (Workspace : ToolEval) n'en hérite pas : la
 capture n'est plus lue une fois finie ; il écrit là où l'on écrivait avant elle"
Eval [
  | done out w inner |
  done := Semaphore new.
  "sans redirection : le terminal"
  out := Transcript capture: [
    'dans la capture' displayNl.
    [(Delay forMilliseconds: 5) wait. 'du processus forké' displayNl. done signal] fork].
  done wait.
  out printNl.
  "sous une redirection ordinaire, captures imbriquées : la redirection d'avant la première capture"
  w := WriteStream on: String new.
  Transcript redirectTo: w during: [
    out := Transcript capture: [
      inner := Transcript capture: [
        [(Delay forMilliseconds: 5) wait. 'vers w' displayNl. done signal] fork.
        'interne' displayNl].
      'externe' displayNl].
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
