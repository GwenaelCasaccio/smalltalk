"Pas à pas (59-step.lisp, DebugSession) sans bureau : un débogueur de test note chaque arrêt (cadre
 et ligne) et répond par la commande suivante de son script — entrer, passer, sortir, jusqu'à la
 ligne ; blocs de la même méthode ; fin du calcul débogué (sous le plancher : plus d'arrêt) ;
 les autres processus ne sont pas suivis"
Object subclass: DsProbe [
  run [
    | a |
    a := 1.
    a := a + (self double: a).
    a := a + 10.
    ^a
  ]
  double: x [
    | y |
    y := x * 2.
    ^y
  ]
  loop [
    | s |
    s := 0.
    #(1 2) do: [:x |
      s := s + x.
      s := s * 1].
    ^s
  ]
]
Object subclass: DsScript [
  | log cmds floor |
  DsScript class >> cmds: anArray [ ^self new setCmds: anArray ]
  setCmds: anArray [ cmds := anArray asOrderedCollection. log := OrderedCollection new ]
  log [ ^log ]
  isClosed [ ^false ]
  stoppedAt: ctx [
    | c |
    log add: ctx label , ' ' , (ctx method lineAt: ctx pc) printString.
    cmds isEmpty ifTrue: [^nil].
    c := cmds removeFirst.
    c = #into ifTrue: [^DebugSession primStep: 1 context: ctx floor: floor flags: 1].
    c = #over ifTrue: [^DebugSession primStep: 2 context: ctx floor: floor flags: 1].
    c = #out ifTrue: [^DebugSession primStep: 3 context: ctx floor: floor flags: 1].
    "{#to. ligne} : jusqu'à cette ligne de la méthode englobante du cadre"
    ^DebugSession primRunTo: (c at: 2) method: ctx homeContext method floor: floor
  ]
  "sel envoyé à obj, arrêté à la première ligne de la méthode"
  debug: sel on: obj [
    | m r |
    floor := self primContext.
    m := obj class compiledMethodAt: sel.
    Processor activeProcess environment at: #debugger put: self.
    DebugSession primRunTo: (m lineAt: 0) method: m floor: floor.
    r := obj perform: sel.
    DebugSession primStepOff.
    Processor activeProcess environment removeKey: #debugger.
    ^r
  ]
]
Eval [
  | s r other n |
  s := DsScript cmds: #(#into #into #into #into #into #into #into).
  r := s debug: #run on: DsProbe new.
  r printNl.
  s log asArray printNl.
  s := DsScript cmds: #(#over #over #over #over #over).
  (s debug: #run on: DsProbe new) printNl.
  s log asArray printNl.
  s := DsScript cmds: #(#over #into #out #over #over).
  (s debug: #run on: DsProbe new) printNl.
  s log asArray printNl.
  "passer dans une méthode avec un bloc : arrêts dans le bloc (même méthode), jamais dans do:"
  s := DsScript cmds: #(#over #over #over #over #over #over #over).
  (s debug: #loop on: DsProbe new) printNl.
  s log asArray printNl.
  "jusqu'à la ligne 6 (^a)"
  s := DsScript cmds: {{#to. 6}. #over}.
  (s debug: #run on: DsProbe new) printNl.
  s log asArray printNl.
  "pendant un pas à pas, un autre processus n'est pas suivi"
  n := 0.
  other := [1 to: 1000 do: [:i | n := n + 1]] fork.
  s := DsScript cmds: #(#over #over #over #over).
  (s debug: #run on: DsProbe new) printNl.
  [other isTerminated] whileFalse: [Processor yield].
  n printNl.
  s log size printNl
]
