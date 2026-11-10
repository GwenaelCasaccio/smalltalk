"Variables d'environnement propres à chaque processus (héritées, copiées à la modification,
 transmises aux programmes lancés)"
Eval [
  | done child got |
  done := Semaphore new.
  env at: 'X' put: 'parent'.
  (env at: 'X') printNl.

  "l'enfant hérite ; ses modifications ne remontent pas"
  [child := env at: 'X'.
   env at: 'X' put: 'enfant'.
   env at: 'Y' put: 'y'.
   got := (run command: 'printenv' args: #('X')) output.
   done signal] fork.
  done wait.
  child printNl.
  got printNl.
  (env at: 'X') printNl.
  (env at: 'Y') printNl.

  "un programme lancé voit les variables du processus"
  (run command: 'printenv' args: #('X')) output printNl.

  "supprimer une variable du système pour un processus seulement"
  (env at: 'HOME') printNl.
  [env remove: 'HOME'.
   got := env at: 'HOME'.
   child := (run command: 'printenv' args: #('HOME')) status.
   done signal] fork.
  done wait.
  got printNl.
  child printNl.
  (env at: 'HOME') printNl.

  "liste, nom invalide, expansion"
  (env all detect: [:a | a key = 'X']) value printNl.
  ([env at: 'A-B' put: '1'] on: FileError do: [:e | #invalide]) printNl.
  (env expand: 'x=$X ${X}') printNl
]
