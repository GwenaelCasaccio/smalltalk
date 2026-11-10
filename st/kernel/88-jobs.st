"Jobs : programmes lancés en arrière-plan. `run background: 'sleep 5'` renvoie un Job ; `jobs` les liste ; `job wait: 1`, `job kill: 1`, `job output: 1`"
Object extend [
  isJob [ ^false ]
]

Object subclass: Job [
  | id command status output reported shown gone |
  Table := OrderedCollection new.
  Keep := 20.
  "Table est partagée par tous les processus : toujours manipulée sous Lock (non réentrant)"
  Lock := Semaphore forMutualExclusion.
  Job class >> start: argv stdin: input [
    | a st j line |
    a := ''. line := ''.
    argv do: [:w | a := a , w , (String new: 1 withAll: (Character value: 0)). line := line isEmpty ifTrue: [w] ifFalse: [line , ' ' , w]].
    st := Fs sys: 31 a: a b: input.
    st < 0 ifTrue: [^FileError code: 0 - st path: argv first].
    j := self basicNew setId: st command: line.
    Lock critical: [Table add: j].
    ^j
  ]
  "le job numéro n, ou RunError"
  Job class >> at: n [
    | found |
    found := Lock critical: [Table detect: [:j | j id = n] ifNone: [nil]].
    found isNil ifTrue: [^RunError signal: 'no such job: ' , n printString].
    ^found
  ]
  Job class >> all [ ^Lock critical: [Table do: [:j | j refresh]. (Table reject: [:j | j gone]) asArray] ]
  "oublie les jobs terminés"
  Job class >> prune [
    ^Lock critical: [
      Table do: [:j | j isRunning ifFalse: [j forget]].
      Table := Table reject: [:j | j gone].
      Table asArray]
  ]
  "ne garde que les Keep derniers jobs terminés déjà signalés"
  Job class >> trim [
    Lock critical: [| old |
      old := Table select: [:j | j isRunning not and: [j reported]].
      1 to: old size - Keep do: [:i | (old at: i) forget].
      Table := Table reject: [:j | j gone]]
  ]
  "affiche (une seule fois) les jobs terminés depuis le dernier prompt"
  Job class >> reportFinished [
    | done |
    done := Lock critical: [
      Table select: [:j | j isRunning not and: [j reported not]]].
    done do: [:j |
      j markReported.
      (Ansi wrap: '[' , j id printString , '] ' , j statusString , '  ' , j command with: '2') displayNl].
    self trim
  ]
  setId: n command: c [ id := n. command := c. status := nil. output := ''. reported := false. shown := 0. gone := false ]
  id [ ^id ]
  command [ ^command ]
  reported [ ^reported ]
  markReported [ reported := true ]
  gone [ ^gone ]
  "libère le job terminé côté système ; il disparaît de la table au prochain prune"
  forget [ status isNil ifFalse: [Fs sys: 35 a: id printString b: ''. gone := true] ]
  isJob [ ^true ]
  "interroge le système : met à jour le statut et la sortie capturée"
  query: op wait: ms [
    | st |
    st := Fs sys: op a: id printString b: ms.
    output := Fs primFetch.
    st = -11 ifTrue: [^self].
    status := st < 0 ifTrue: [255] ifFalse: [st]
  ]
  refresh [ status isNil ifTrue: [self query: 32 wait: ''] ]
  isRunning [ self refresh. ^status isNil ]
  status [ self refresh. ^status ]
  output [ self refresh. ^output ]
  "attend la fin du job (Ctrl-C interrompt l'attente)"
  wait [ [self isRunning] whileTrue: [self query: 33 wait: '50']. ^self ]
  "attend au plus ms millisecondes ; vrai si le job est terminé"
  wait: ms [ status isNil ifTrue: [self query: 33 wait: ms printString]. ^self isRunning not ]
  "sortie arrivée depuis le dernier appel"
  newOutput [
    | s |
    self refresh.
    s := output size > shown ifTrue: [output copyFrom: shown + 1 to: output size] ifFalse: [''].
    shown := output size.
    ^s
  ]
  "affiche la sortie au fur et à mesure jusqu'à la fin du job (Ctrl-C interrompt)"
  follow [
    [self isRunning] whileTrue: [
      Transcript show: self newOutput. Terminal flush.
      self query: 33 wait: '50'].
    Transcript show: self newOutput. Terminal flush.
    ^self
  ]
  kill [ status isNil ifTrue: [Fs sys: 34 a: id printString b: '']. ^self ]
  succeeded [ ^self wait status = 0 ]
  result [ self wait. ^ProcessResult output: output status: status command: command ]
  lines [ ^self wait output splitLines ]
  asPipeInput [ ^self wait output ]
  statusString [
    ^self isRunning ifTrue: ['running'] ifFalse: [status = 0 ifTrue: ['done'] ifFalse: ['exit ' , status printString]]
  ]
  printOn: aStream [ aStream nextPutAll: 'Job('; print: id; nextPutAll: ' '; nextPutAll: command; nextPutAll: ' '; nextPutAll: self statusString; nextPut: $) ]
  shellRow [
    | s |
    s := self statusString.
    ^'[' , id printString , '] ' , (s = 'running' ifTrue: [Ansi yellow: s] ifFalse: [s = 'done' ifTrue: [Ansi green: s] ifFalse: [Ansi red: s]]) , '  ' , command
  ]
  shellString [ ^self shellRow ]
]

Command subclass: Jobs [
  helpText [ ^'jobs     list the background jobs (see run background:, job help)' ]
  value [ ^Job all ]
]

Command subclass: JobCmd [
  helpText [ ^'job at: n          the job number n
  job wait: n        wait for job n to finish, returns it
  job kill: n        terminate job n
  job output: n      output captured so far
  job follow: n      show the output as it arrives until the job ends (Ctrl-C stops)
  job prune          forget finished jobs
  jobs               list the jobs
  Jobs also understand: wait wait: follow newOutput kill isRunning status output lines result (and work as pipe sources)' ]
  value [ ^self helpText ]
  at: n [ ^Job at: n ]
  wait: n [ ^(Job at: n) wait ]
  kill: n [ ^(Job at: n) kill ]
  output: n [ ^(Job at: n) output ]
  follow: n [ ^(Job at: n) follow ]
  prune [ ^Job prune ]
]

Run extend [
  background: line [ ^self background: line stdin: '' ]
  background: line stdin: text [
    | words |
    words := self split: line.
    words isEmpty ifTrue: [^RunError signal: 'empty command'].
    ^Job start: words stdin: text
  ]
  background: c args: list [
    | argv |
    argv := OrderedCollection new. argv add: c.
    list do: [:w | argv add: w].
    ^Job start: argv stdin: ''
  ]
]

Eval [
  Smalltalk at: 'jobs' put: Jobs new.
  Smalltalk at: 'job' put: JobCmd new
]
