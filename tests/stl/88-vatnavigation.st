"Navigation dans le code et processus d'un autre vat (applications en vats légers, suites du plan) :
 CodeNavigation par l'environnement de l'application courante (lecture seule dans un vat, celui du
 Browser, celui des miroirs d'une liste de méthodes), compilation refusée par une liste en lecture
 seule ; outil Processus d'un vat sur les miroirs bornés d'un vat"
Object subclass: NavVatProbe [
  navProbe [ ^self navProbeSent ]
  navProbeSent [ ^1 ]
  waitOn: s [ | local | local := 42. [true] whileTrue: [s wait]. ^local ]
]
Eval [
  | try v done r d ml lv s p app ms |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- navigation dans l''hôte' displayNl.
  {CodeNavigation defaultEnvironment name. CodeNavigation environment name} printNl.
  ((CodeNavigation environment implementorsOf: #navProbe) collect: [:m | m printString]) printNl.
  {CodeNavigation classNamed: 'NavVatProbe'. CodeNavigation classNamed: 'NavVatProbe class'. CodeNavigation classNamed: 'Zork'. CodeNavigation classNamed: 'NavVatProbe x'} printNl.
  '--- navigation dans un vat' displayNl.
  v := Vat forHostCode: 'nav'.
  done := Semaphore new.
  (v newProcess: [r := try value: [{CodeNavigation environment name.
      ((CodeNavigation environment sendersOf: #navProbeSent) collect: [:m | m printString]) asArray.
      CodeNavigation classNamed: 'NavVatProbe class'.
      (try value: [Smalltalk sendersOf: #navProbeSent])}]. done signal]) resume.
  done wait. r printNl.
  "sans la capacité prise au chargement : la liste des classes est refusée (repli vide), la même
   recherche ne trouve rien (ce que faisaient Ctrl-M/N dans une application placée dans un vat)"
  (v newProcess: [r := try value: [(LiveEnvironment default sendersOf: #navProbeSent) size]. done signal]) resume.
  done wait. r printNl.
  '--- liste de méthodes en lecture seule' displayNl.
  d := Desktop on: (Screen width: 100 height: 30).
  ml := MethodList openIn: d title: 'senders' methods: (LiveEnvironment readOnly sendersOf: #navProbeSent).
  {ml codeEnvironment name. ml list items size} printNl.
  ml source text: 'navProbe ^2'.
  ml accept printNl.
  NavVatProbe new navProbe printNl.
  d message printNl.
  "une liste de CompiledMethod : le système vivant, la compilation marche"
  ml := MethodList openIn: d title: 'impl' methods: (Smalltalk implementorsOf: #navProbe).
  ml codeEnvironment name printNl.
  ml source text: 'navProbe ^self navProbeSent + 1'.
  ml accept printNl.
  NavVatProbe new navProbe printNl.
  d windows copy do: [:w | d forceClose: w].
  '--- outil Processus d''un vat' displayNl.
  lv := Vat light: 'calculs'.
  s := Semaphore new.
  p := lv newProcess: [NavVatProbe new waitOn: s].
  p name: 'attente'. p resume.
  "until it waits on s: a slice may end before it gets there"
  1 to: 100 do: [:k | p status == #waiting ifFalse: [Processor yield]].
  app := VatProcessTool openIn: d on: lv.
  (app processList items collect: [:m | m name]) printNl.
  app processList selectItem: (app processList items detect: [:m | m name = 'attente']).
  app showFrames.
  ((app frameList items collect: [:f | f label]) first: 2) printNl.
  app frameList selection: (app frameList items indexOf: (app frameList items detect: [:f | f label = 'NavVatProbe>>waitOn:'])).
  app showFrame.
  (app variableList items collect: [:a | a key -> a value]) asArray printNl.
  (app source text includesSubstring: 's wait') printNl.
  app suspendProcess.
  {p status. d message} printNl.
  "(repris, son wait se termine sans signal : il boucle et attend de nouveau)"
  app resumeProcess.
  "le processus repris doit tourner jusqu'à son wait : l'état lu juste après dépend de la fin de la
   tranche (#ready ou #waiting)"
  1 to: 100 do: [:k | p status == #waiting ifFalse: [Processor yield]].
  p status printNl.
  app interruptProcess.
  1 to: 100 do: [:k | p status == #waiting ifFalse: [Processor yield]].
  {p status. d message} printNl.
  "un processus d'un autre vat n'est jamais montré ; refusé depuis un vat"
  (app processList items anySatisfy: [:m | m name = 'attente']) printNl.
  r := nil.
  (v newProcess: [r := try value: [VatProcessTool openIn: d on: lv]. done signal]) resume.
  done wait. r printNl.
  d windows copy do: [:w | d forceClose: w].
  lv stop. v stop
]
