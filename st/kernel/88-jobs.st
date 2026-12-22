"Jobs : programmes lancés en arrière-plan. `run background: 'sleep 5'` renvoie un Job ; `jobs` les liste ; `job wait: 1`, `job kill: 1`, `job output: 1`"
Object extend [
  isJob [ ^false ]
]

"Un programme lancé ne bloque que le processus Smalltalk qui l'attend, jamais la VM : des threads
 du système lisent et écrivent ses tubes, chaque événement (données, fin d'un flux, fin du
 programme) lève le vecteur 19 de la VM, dont le handler (Job handleEvents) réveille les processus
 qui attendent un job (Waiters, manipulée interruptions masquées)."
Object subclass: Job [
  | id command status reported gone merged sem outAll errAll outFresh errFresh outEof errEof streamed |
  Table := OrderedCollection new.
  Keep := 20.
  "affichage au fil de l'eau (echoUntilDone) : au plus EchoLines lignes et EchoBytes octets par
   programme (nil = sans limite) ; au-delà, une note, et la suite n'est plus montrée"
  EchoLines := 1000.
  EchoBytes := 262144.
  "Table est partagée par tous les processus : toujours manipulée sous Lock (non réentrant)"
  Lock := Semaphore forMutualExclusion.
  Waiters := OrderedCollection new.
  "attentes ciblées (sockets) : clé ('s12') -> objets qui attendent ; réveillés seulement quand
   la VM dit que cette socket a eu un événement (op 85), ou quand tout peut avoir changé"
  Keyed := Dictionary new.
  "variables partagées par tous les domaines (étape 6) : la table des programmes externes lancés"
  Job class >> sharedVariables [ ^#(#Table #Keyed #Lock #Waiters #EchoBytes #EchoLines) ]

  "lance argv ; options : 'merge' (stderr fusionné dans stdout) ou '' ; l'entrée reste ouverte"
  Job class >> launch: argv options: opts [
    | a st line |
    a := ''. line := ''.
    argv do: [:w | a := a , w , (String new: 1 withAll: (Character value: 0)). line := line isEmpty ifTrue: [w] ifFalse: [line , ' ' , w]].
    st := Fs sys: 37 a: a b: opts.
    st < 0 ifTrue: [^FileError code: 0 - st path: argv first].
    ^self basicNew setId: st command: line merged: opts = 'merge'
  ]
  "job d'arrière-plan (liste jobs) : entrée donnée puis fermée, stderr fusionné"
  Job class >> start: argv stdin: input [
    | j |
    j := self launch: argv options: 'merge'.
    input isEmpty ifFalse: [j write: input].
    j closeInput.
    Lock critical: [Table add: j].
    ^j
  ]
  "programme piloté : entrée ouverte (write:, closeInput), stdout et stderr séparés"
  Job class >> open: argv [ ^self launch: argv options: '' ]
  Job class >> openLine: aString [ ^self open: (Run new split: aString) ]
  Job class >> echoLines [ ^EchoLines ]
  Job class >> echoLines: n [ EchoLines := n ]
  Job class >> echoBytes [ ^EchoBytes ]
  Job class >> echoBytes: n [ EchoBytes := n ]
  "tout objet qui répond à wake (job, socket) peut attendre un événement du vecteur 19"
  Job class >> addWaiter: anObject [ Smalltalk withoutInterrupts: [Waiters add: anObject] ]
  Job class >> removeWaiter: anObject [ Smalltalk withoutInterrupts: [Waiters remove: anObject ifAbsent: [nil]] ]
  "attente ciblée : seuls les événements de la clé (ou « tout ») réveillent anObject. Keyed : clé →
   l'inscrit seul (le cas courant : une socket attendue par un processus), ou une OrderedCollection
   des inscrits (une même socket attendue par plusieurs processus y est plusieurs fois)"
  Job class >> addWaiter: anObject key: aKey [
    Smalltalk withoutInterrupts: [ | cur |
      cur := Keyed at: aKey ifAbsent: [nil].
      cur isNil
        ifTrue: [Keyed at: aKey put: anObject]
        ifFalse: [
          cur class == OrderedCollection
            ifTrue: [cur add: anObject]
            ifFalse: [Keyed at: aKey put: (OrderedCollection new add: cur; add: anObject; yourself)]]]
  ]
  Job class >> removeWaiter: anObject key: aKey [
    Smalltalk withoutInterrupts: [ | cur |
      cur := Keyed at: aKey ifAbsent: [nil].
      cur == anObject
        ifTrue: [Keyed removeKey: aKey]
        ifFalse: [
          (cur notNil and: [cur class == OrderedCollection]) ifTrue: [
            cur remove: anObject ifAbsent: [nil].
            cur isEmpty ifTrue: [Keyed removeKey: aKey]]]]
  ]
  "réveille l'inscrit d'une clé, ou chacun"
  Job class >> wakeKeyed: anEntry [
    anEntry class == OrderedCollection ifTrue: [^anEntry do: [:j | j wake]].
    anEntry wake
  ]
  "ce qui est prêt depuis le dernier appel (op 85) : #('s12' …), avec '*' si tout peut avoir
   changé. Le gestionnaire tourne dans le processus interrompu : son résultat système en attente
   (entre primSys et primFetch) est sauvé et rétabli"
  Job class >> readyEvents [
    | p saved n t |
    p := Processor activeProcess.
    saved := p instVarAt: 10.
    n := Fs primSys: 85 a: nil b: nil.
    t := n > 0 ifTrue: [Fs primFetch] ifFalse: [n < 0 ifTrue: ['*'] ifFalse: ['']].
    p instVarAt: 10 put: saved.
    "le plus souvent une seule socket : pas de découpage"
    t isEmpty ifTrue: [^#()].
    (t indexOfSubstring: ' ' startingAt: 1) = 0 ifTrue: [^Array with: t].
    ^t substrings
  ]
  "handler du vecteur 19 (interruptions masquées) : réveille les processus concernés — les
   attentes ciblées des sockets prêtes ; les autres (programmes, VM enfants : événements non
   ciblés) et toutes les attentes ciblées si tout peut avoir changé"
  Job class >> handleEvents [
    | w r all |
    r := self readyEvents.
    all := r includes: '*'.
    all ifTrue: [
      "tables vides (le cas courant d'un réveil sans socket) : rien à refaire (#227)"
      Waiters isEmpty ifFalse: [
        w := Waiters.
        Waiters := OrderedCollection new.
        w do: [:j | j wake]].
      Keyed isEmpty ifTrue: [^self].
      w := Keyed.
      Keyed := Dictionary new.
      ^w do: [:l | self wakeKeyed: l]].
    r do: [:k | | l | l := Keyed removeKey: k ifAbsent: [nil]. l isNil ifFalse: [self wakeKeyed: l]]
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
  setId: n command: c merged: m [
    id := n. command := c. merged := m.
    status := nil. reported := false. gone := false. outEof := false. errEof := false.
    sem := Semaphore new.
    outAll := WriteStream on: (String new: 64). errAll := WriteStream on: (String new: 16).
    outFresh := WriteStream on: (String new: 64). errFresh := WriteStream on: (String new: 16)
  ]
  id [ ^id ]
  command [ ^command ]
  reported [ ^reported ]
  markReported [ reported := true ]
  gone [ ^gone ]
  isJob [ ^true ]
  wake [ sem signal ]

  "--- état : récupère sans attendre ce que le système a reçu"
  "par morceaux de 64 Ko : tout ce qui est disponible, ou un seul morceau pour un job lu en flux
   (nextChunk : pas d'historique, la mémoire reste bornée même pour un programme bavard)"
  "(ce qui est reçu réveille le processus qui attend ce job : voir la fin)"
  pull [
    | o e st p more fresh |
    gone ifTrue: [^self].
    fresh := false.
    more := true.
    [more] whileTrue: [
      o := Fs data: 40 a: id printString b: '1 65536'.
      o isEmpty ifFalse: [fresh := true. streamed == true ifFalse: [outAll nextPutAll: o]. outFresh nextPutAll: o].
      merged ifFalse: [
        e := Fs data: 40 a: id printString b: '2 65536'.
        e isEmpty ifFalse: [fresh := true. errAll nextPutAll: e. errFresh nextPutAll: e]].
      st := Fs sys: 41 a: id printString b: nil.
      st < 0 ifTrue: [fresh ifTrue: [sem signal]. ^self].
      more := streamed ~~ true and: [(st bitAnd: 6) ~= 0]].
    (outEof ~~ ((st bitAnd: 8) ~= 0) or: [errEof ~~ ((st bitAnd: 16) ~= 0)]) ifTrue: [fresh := true].
    outEof := (st bitAnd: 8) ~= 0.
    errEof := (st bitAnd: 16) ~= 0.
    (status isNil and: [(st bitAnd: 1) = 0]) ifTrue: [
      fresh := true.
      p := Fs sys: 32 a: id printString b: nil.
      status := p < 0 ifTrue: [255] ifFalse: [p]].
    "deux processus peuvent tirer le même job (isRunning d'une boucle pendant qu'une pompe attend
     nextChunk) : celui qui attend a pu tester sa condition entre la lecture du système et l'ajout
     ci-dessus, après l'événement du job ; il est réveillé pour la tester à nouveau (au pire un tour
     de plus : waitUntil: oublie les signaux restés avant de s'inscrire)"
    fresh ifTrue: [sem signal]
  ]
  refresh [ self pull ]
  isRunning [ self pull. ^status isNil ]
  "programme fini et sorties entièrement reçues"
  isDone [ self pull. ^status notNil and: [outEof and: [errEof]] ]
  status [ self pull. ^status ]
  "toute la sortie reçue jusqu'ici (stderr comprise pour un job d'arrière-plan ; sauf ce qui a été
   lu en flux par nextChunk)"
  output [ self pull. ^outAll contents ]
  errorOutput [ self pull. ^errAll contents ]
  "reçu depuis le dernier appel, sans attendre"
  readAvailable [ | s | self pull. s := outFresh contents. outFresh reset. ^s ]
  errorAvailable [ | s | self pull. s := errFresh contents. errFresh reset. ^s ]
  newOutput [ ^self readAvailable ]

  "--- entrée"
  write: aString [
    (Fs sys: 38 a: id printString b: aString) < 0 ifTrue: [^RunError signal: command , ': input is closed'].
    ^aString
  ]
  closeInput [ Fs sys: 39 a: id printString b: nil ]

  "--- attente : seul le processus appelant attend (Ctrl-C l'interrompt). La condition de waitUntil:
   doit commencer par interroger le système (pull, isDone…) : elle est évaluée après l'inscription
   dans Waiters, donc aucun événement n'est perdu ; les signaux restés d'avant sont oubliés avant
   l'inscription (sinon chacun fait un tour de plus et une inscription de plus : voir Socket>>waitUntil:)"
  waitUntil: aBlock [
    [sem setSignals: 0.
     Smalltalk withoutInterrupts: [Waiters add: self].
     aBlock value] whileFalse: [sem wait].
    Smalltalk withoutInterrupts: [Waiters remove: self ifAbsent: [nil]]
  ]
  wait [ self waitUntil: [self isDone]. ^self ]
  "attend au plus ms millisecondes ; vrai si le programme est fini"
  wait: ms [
    | end |
    end := Delay millisecondClock + ms.
    [sem setSignals: 0.
     Smalltalk withoutInterrupts: [Waiters add: self].
     self isDone or: [Delay millisecondClock >= end]]
      whileFalse: [sem waitTimeoutMs: (end - Delay millisecondClock max: 1)].
    Smalltalk withoutInterrupts: [Waiters remove: self ifAbsent: [nil]].
    ^self isRunning not
  ]
  "ligne suivante de la sortie (sans fin de ligne), ou nil à la fin"
  nextLine [
    | s i |
    "pull d'abord : la condition doit voir ce qui est déjà arrivé, sinon on attendrait un événement passé"
    self waitUntil: [self pull. (outFresh contents includes: (Character value: 10)) or: [self isDone]].
    s := outFresh contents.
    s isEmpty ifTrue: [^nil].
    i := s indexOf: (Character value: 10).
    outFresh reset.
    i = 0 ifTrue: [^s].
    outFresh nextPutAll: (s copyFrom: i + 1 to: s size).
    ^s copyFrom: 1 to: i - 1
  ]
  "le reste de la sortie, à la fin du programme"
  upToEnd [ self wait. ^self readAvailable ]
  "prochain morceau de sortie (attend qu'il arrive), nil à la fin"
  nextChunk [
    | s |
    streamed := true.
    self waitUntil: [self pull. outFresh size > 0 or: [self isDone]].
    s := self readAvailable.
    ^s isEmpty ifTrue: [nil] ifFalse: [s]
  ]
  "source de pipe au fil de l'eau (voir Pipe exec:)"
  isStreamSource [ ^true ]
  "montre la sortie sur le Transcript au fur et à mesure, jusqu'à la fin"
  "(chaque morceau part tout de suite vers le terminal : tail -f, builds longs ; interrompu, ce
   qui a été montré reste à l'écran). Au plus Job echoLines lignes et echoBytes octets : un
   programme bavard ne noie pas l'écran, la suite reste dans le résultat. Rend le nombre d'octets
   montrés"
  echoUntilDone [ ^self echoUntilDone: EchoLines bytes: EchoBytes ]
  echoUntilDone: maxLines bytes: maxBytes [
    | shown lines cut nl show |
    shown := 0. lines := 0. cut := false.
    nl := String with: (Character value: 10).
    show := [:s | | end i |
      (cut or: [s isEmpty]) ifFalse: [
        end := maxBytes isNil ifTrue: [s size] ifFalse: [s size min: maxBytes - shown].
        maxLines isNil ifFalse: [
          i := 0.
          [lines < maxLines and: [(i := s indexOfSubstring: nl startingAt: i + 1) > 0 and: [i <= end]]]
            whileTrue: [lines := lines + 1].
          lines >= maxLines ifTrue: [end := end min: i]].
        Transcript show: (end = s size ifTrue: [s] ifFalse: [s copyFrom: 1 to: end]).
        shown := shown + end.
        end < s size ifTrue: [
          cut := true.
          (end > 0 and: [(s at: end) value ~= 10]) ifTrue: [Transcript nl].
          Transcript show: (Ansi gray: '… affichage arrêté après ' ,
            ((maxLines notNil and: [lines >= maxLines]) ifTrue: [lines printString , ' lignes'] ifFalse: [shown humanSize]) ,
            ' : la suite est gardée dans le résultat (output) ; Ctrl-C arrête le programme'); nl].
        Transcript flush]].
    [show value: self readAvailable. self isDone]
      whileFalse: [self waitUntil: [self pull. outFresh size > 0 or: [self isDone]]].
    show value: self readAvailable.
    ^shown
  ]
  "affiche la sortie au fur et à mesure jusqu'à la fin (Ctrl-C interrompt)"
  follow [
    [Transcript show: self readAvailable. Terminal flush. self isDone]
      whileFalse: [self waitUntil: [self pull. outFresh size > 0 or: [self isDone]]].
    Transcript show: self readAvailable. Terminal flush.
    ^self
  ]
  kill [ status isNil ifTrue: [Fs sys: 34 a: id printString b: '']. ^self ]
  "libère le job terminé côté système ; il disparaît de la table au prochain prune"
  forget [ (gone not and: [self isRunning not]) ifTrue: [Fs sys: 35 a: id printString b: ''. gone := true] ]
  succeeded [ ^self wait status = 0 ]
  result [ self wait. ^(ProcessResult output: outAll contents status: status command: command) errorOutput: errAll contents; yourself ]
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

"étape de pipe en cours : un programme dont la sortie alimente l'étape suivante au fil de l'eau ;
 son résultat (ProcessResult) n'est attendu qu'à l'affichage ou par asPipeInput. Arrêt en cascade :
 interrompue pendant qu'on l'attend, l'étape arrête sa pompe, son programme puis l'amont (abort) ;
 si son programme se termine avant la fin de l'amont, la pompe arrête l'amont (comme SIGPIPE). Une
 source appartenant à l'utilisateur (Job open:, run background:) n'est pas tuée : on cesse de la lire."
Object subclass: PipeStage [
  | job upstream pump |
  PipeStage class >> on: aJob [ ^self basicNew setJob: aJob ]
  setJob: aJob [ job := aJob ]
  "source et processus pompe (Pipe exec: au fil de l'eau)"
  upstream: aSource pump: aProcess [ upstream := aSource. pump := aProcess ]
  job [ ^job ]
  upstream [ ^upstream ]
  pump [ ^pump ]
  isStreamSource [ ^true ]
  nextChunk [ ^[job nextChunk] ifCurtailed: [self abort] ]
  result [ | r | r := [job result] ifCurtailed: [self abort]. job forget. ^r ]
  "arrête cette étape et, en cascade, les étapes en amont"
  abort [
    | p |
    p := pump. pump := nil.
    (p notNil and: [p ~~ Processor activeProcess]) ifTrue: [p terminate].
    job kill.
    self abortUpstream
  ]
  abortUpstream [ | u | u := upstream. upstream := nil. u isNil ifFalse: [u abortPipe] ]
  abortPipe [ self abort ]
  "fin de la pompe"
  pumpDone [ pump := nil ]
  asPipeInput [ ^self result output ]
  output [ ^self result output ]
  status [ ^self result status ]
  lines [ ^self result lines ]
  isSilentResult [ ^self result isSilentResult ]
  shellString [ ^self result shellString ]
  displayString [ ^self output ]
  printOn: aStream [ aStream nextPutAll: 'PipeStage('; nextPutAll: job command; nextPut: $) ]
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
  Smalltalk at: 'job' put: JobCmd new.
  Smalltalk onSignal: 19 do: [Job handleEvents]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Ansi Array Character Command Delay Dictionary FileError Fs Object OrderedCollection ProcessResult
  Processor Run RunError Semaphore Smalltalk String Terminal Transcript WriteStream"
