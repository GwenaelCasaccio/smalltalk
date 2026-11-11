"Entrées-sorties pilotées d'un programme (Job open:) sans bloquer la VM"
Eval [
  | j line count p r |
  "dialogue : écrire, lire ligne par ligne, fermer l'entrée"
  j := Job open: #('cat').
  j isRunning printNl.
  j write: 'un'; write: (String with: (Character value: 10)); write: 'deux'.
  j nextLine printNl.
  j readAvailable printNl.
  j write: 'trois'.
  j closeInput.
  j upToEnd printNl.
  j nextLine printNl.
  j status printNl.
  ([j write: 'trop tard'] on: RunError do: [:e | e messageText]) printNl.
  j forget.

  "stdout et stderr séparés"
  j := Job open: #('warn' 'attention').
  j wait.
  j output printNl.
  j errorOutput printNl.
  j status printNl.
  j result errorOutput printNl.

  "un processus qui attend une ligne ne bloque pas les autres"
  j := Job open: #('cat').
  line := nil.
  p := [line := j nextLine] fork.
  Processor yield.
  count := 0.
  1 to: 100 do: [:i | count := count + 1].
  line printNl.
  count printNl.
  j write: 'réveil'; write: (String with: (Character value: 10)).
  [line isNil] whileTrue: [Processor yield].
  line printNl.
  j closeInput; wait.

  "attente bornée, arrêt"
  j := Job open: #('sleep' '100').
  (j wait: 20) printNl.
  j kill.
  j wait status printNl.

  "run command: : même résultat qu'avant ; une interruption pendant l'attente arrête le programme"
  (run command: 'echo' args: #('a' 'b')) output printNl.
  (run line: 'false') status printNl.
  p := [r := [run command: 'sleep' args: #('100')] on: UserInterrupt do: [:e | #interrompu]] fork.
  "attendre qu'il soit bloqué dans l'attente du programme (une tranche de temps peut l'interrompre avant)"
  [p isWaiting] whileFalse: [Processor yield].
  p signal: UserInterrupt new.
  [r isNil] whileTrue: [Processor yield].
  r printNl.
  (sh run: 'echo par sh') printNl.
  Fs status printNl
]
