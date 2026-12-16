"Plans (étape 6) : requêtes et agenda.
 - Échéances des tâches (Task) : daysLeftFrom:, isOverdueOn:, isDueOn:, isDueWithin:from:, dueKey
   (variantes sans date de référence : aujourd'hui).
 - OutlineQuery : critère sur les tâches, composable (& | not) : open done overdue dueToday
   dueWithin: tagged: state: priorityAtMost: titleIncludes: where: ; matches:on: (tâche, jour de
   référence), select:on:, on: (un plan ou une collection de tâches).
 - Agenda : tâches d'un ou de plusieurs plans (on:, files:, directory: — seuls les fichiers *.st qui
   commencent par « Outline title: » sont évalués), en AgendaEntry (tâche, plan, chemin) ; today:
   fixe le jour de référence ; select: (requête ou bloc), overdue, upcoming:, open, undated, byDate,
   tagged: ; dans les pipes du shell : agenda ==> where: [:e | e isOverdue] ==> sortBy: [:e | e dueKey].
 - Commande des shells agenda (plans du répertoire courant), agenda in: dir, agenda file: f,
   agenda overdue / today / week / tagged: #x.
 - AgendaTool (bureau) : vues (AgendaView : Semaine, À faire, Fait, Étiquettes ; extensibles par
   AgendaTool addView:), 1-9 change de vue, r recharge, Entrée ouvre la tâche dans son plan
   (OutlineTool), Espace état suivant (dans l'outil qui a le plan ouvert, annulable ; sinon dans le
   fichier, enregistré). Un plan ouvert dans un outil est pris tel qu'il est (même non enregistré)."

"--- tri : copie triée (Array)"
Collection extend [
  sortedCopyBy: aBlock [ | a | a := self asArray copy. a sort: aBlock. ^a ]
]

"--- échéances"
Task extend [
  "jours avant l'échéance (négatif : en retard ; nil : pas de date)"
  daysLeftFrom: aDate [ ^(due isKindOf: Date) ifTrue: [due - aDate] ifFalse: [nil] ]
  daysLeft [ ^self daysLeftFrom: Date today ]
  isOverdueOn: aDate [ | d | d := self daysLeftFrom: aDate. ^d notNil and: [d < 0 and: [self isOpen]] ]
  isOverdue [ ^self isOverdueOn: Date today ]
  isDueOn: aDate [ ^(self daysLeftFrom: aDate) = 0 ]
  isDueToday [ ^self isDueOn: Date today ]
  "échéance dans les n jours à venir (aujourd'hui compris)"
  isDueWithin: n from: aDate [ | d | d := self daysLeftFrom: aDate. ^d notNil and: [d >= 0 and: [d <= n]] ]
  isDueWithin: n [ ^self isDueWithin: n from: Date today ]
  "clé de tri : jour de l'échéance, les tâches sans date à la fin"
  dueKey [ ^(due isKindOf: Date) ifTrue: [due days] ifFalse: [1000000000] ]
  priorityKey [ ^priority ifNil: [1000000000] ]
]

"--- requêtes"
Object subclass: OutlineQuery [
  | name block |
  OutlineQuery class >> named: aString block: aBlock [ ^self basicNew setName: aString block: aBlock ]
  "aBlock : [:tâche :jour | booléen]"
  OutlineQuery class >> where: aBlock [
    ^self named: 'where' block: (aBlock numArgs = 1 ifTrue: [[:t :d | aBlock value: t]] ifFalse: [aBlock])
  ]
  OutlineQuery class >> all [ ^self named: 'all' block: [:t :d | true] ]
  OutlineQuery class >> open [ ^self named: 'open' block: [:t :d | t isOpen] ]
  OutlineQuery class >> done [ ^self named: 'done' block: [:t :d | t isComplete] ]
  OutlineQuery class >> overdue [ ^self named: 'overdue' block: [:t :d | t isOverdueOn: d] ]
  OutlineQuery class >> dueToday [ ^self named: 'today' block: [:t :d | t isDueOn: d] ]
  OutlineQuery class >> dueWithin: n [ ^self named: 'within ' , n printString block: [:t :d | t isDueWithin: n from: d] ]
  OutlineQuery class >> undated [ ^self named: 'undated' block: [:t :d | (t due isKindOf: Date) not] ]
  OutlineQuery class >> tagged: aSymbol [ ^self named: 'tagged ' , aSymbol block: [:t :d | t hasTag: aSymbol] ]
  OutlineQuery class >> state: aSymbol [ ^self named: 'state ' , aSymbol block: [:t :d | t state == aSymbol] ]
  OutlineQuery class >> priorityAtMost: n [ ^self named: 'priority <= ' , n printString block: [:t :d | t priority notNil and: [t priority <= n]] ]
  "tâches d'une base de plans nommée (agenda des bases)"
  OutlineQuery class >> base: aName [ ^self named: 'base ' , aName block: [:t :d | (t respondsTo: #baseName) and: [t baseName = aName]] ]
  OutlineQuery class >> titleIncludes: aString [ ^self named: 'title ' , aString block: [:t :d | t title includesSubstring: aString] ]
  setName: aString block: aBlock [ name := aString. block := aBlock ]
  name [ ^name ]
  matches: aTask on: aDate [ ^(block value: aTask value: aDate) == true ]
  matches: aTask [ ^self matches: aTask on: Date today ]
  & other [ ^OutlineQuery named: '(' , name , ' & ' , other name , ')' block: [:t :d | (self matches: t on: d) and: [other matches: t on: d]] ]
  | other [ ^OutlineQuery named: '(' , name , ' | ' , other name , ')' block: [:t :d | (self matches: t on: d) or: [other matches: t on: d]] ]
  not [ ^OutlineQuery named: 'not ' , name block: [:t :d | (self matches: t on: d) not] ]
  "tâches d'un plan (ou d'une collection de tâches) qui satisfont la requête"
  select: aSource on: aDate [
    | tasks |
    tasks := (aSource isKindOf: OutlineNode) ifTrue: [aSource tasks] ifFalse: [aSource].
    ^tasks select: [:t | self matches: t on: aDate]
  ]
  on: aSource [ ^self select: aSource on: Date today ]
  printOn: aStream [ aStream nextPutAll: 'OutlineQuery('; nextPutAll: name; nextPut: $) ]
]

"--- agenda"
Object subclass: AgendaEntry [
  | task outline path base |
  AgendaEntry class >> task: aTask outline: anOutline path: aPath [ ^self basicNew setTask: aTask outline: anOutline path: aPath ]
  "tâche d'une base de plans (PlanAgendaTask : lue dans l'index, le plan n'est pas chargé)"
  AgendaEntry class >> task: aPlanAgendaTask base: aPlanBase [ ^(self basicNew setTask: aPlanAgendaTask outline: nil path: nil) setBase: aPlanBase; yourself ]
  setTask: aTask outline: anOutline path: aPath [ task := aTask. outline := anOutline. path := aPath ]
  setBase: aPlanBase [ base := aPlanBase ]
  task [ ^task ]
  "plan de la tâche (celui d'une base est chargé à la demande)"
  outline [ (outline isNil and: [base notNil]) ifTrue: [^base outlineAt: task number]. ^outline ]
  path [ ^path ]
  base [ ^base ]
  isBaseEntry [ ^base notNil ]
  baseName [ ^base isNil ifTrue: [nil] ifFalse: [task baseName] ]
  "deux entrées d'une base sont égales si elles désignent la même tâche (sélection gardée en
   relisant l'agenda)"
  = other [
    base isNil ifTrue: [^self == other].
    ^(other isKindOf: AgendaEntry) and: [other isBaseEntry and: [task = other task]]
  ]
  hash [ ^base isNil ifTrue: [self identityHash] ifFalse: [task hash] ]
  title [ ^task title ]
  due [ ^task due ]
  state [ ^task state ]
  tags [ ^task tags ]
  priority [ ^task priority ]
  isOpen [ ^task isOpen ]
  isComplete [ ^task isComplete ]
  isOverdue [ ^task isOverdue ]
  dueKey [ ^task dueKey ]
  priorityKey [ ^task priorityKey ]
  hasTag: aSymbol [ ^task hasTag: aSymbol ]
  "nom du plan : fichier sans répertoire, sinon titre"
  source [
    | i |
    base isNil ifFalse: [^task planTitle].
    path isNil ifTrue: [^outline title].
    i := path size.
    [i > 0 and: [(path at: i) ~= $/]] whileTrue: [i := i - 1].
    ^path copyFrom: i + 1 to: path size
  ]
  "suite des indices des enfants depuis la racine (retrouver la tâche dans un plan relu)"
  indexPath [
    | r n |
    r := OrderedCollection new.
    n := task.
    [n parent notNil] whileTrue: [r addFirst: n index. n := n parent].
    ^r asArray
  ]
  printOn: aStream [
    base isNil ifFalse: [aStream nextPut: $[; nextPutAll: self baseName; nextPutAll: '] '].
    aStream nextPutAll: task outlineLabel; nextPutAll: ' — '; nextPutAll: self source
  ]
]

"--- tâche d'une base dans l'agenda : une entrée de l'index (PlanTaskEntry, 99-outlinebase.st)
 et sa base ; comprend ce que les requêtes et les vues demandent à une tâche (le plan n'est
 chargé que par task)"
Object subclass: PlanAgendaTask [
  | entry base baseName |
  PlanAgendaTask class >> entry: aPlanTaskEntry base: aPlanBase [ ^self new setEntry: aPlanTaskEntry base: aPlanBase ]
  setEntry: e base: b [ entry := e. base := b. baseName := b name ]
  entry [ ^entry ]
  base [ ^base ]
  baseName [ ^baseName ]
  number [ ^entry number ]
  id [ ^entry id ]
  title [ ^entry title ]
  state [ ^entry state ]
  due [ ^entry due ]
  priority [ ^entry priority ]
  tags [ ^entry tags ]
  hasTag: aSymbol [ ^entry hasTag: aSymbol ]
  isComplete [ ^entry isComplete ]
  isOpen [ ^entry isOpen ]
  planTitle [ ^entry planTitle ]
  daysLeftFrom: aDate [ ^(self due isKindOf: Date) ifTrue: [self due - aDate] ifFalse: [nil] ]
  isOverdueOn: aDate [ | d | d := self daysLeftFrom: aDate. ^d notNil and: [d < 0 and: [self isOpen]] ]
  isOverdue [ ^self isOverdueOn: Date today ]
  isDueOn: aDate [ ^(self daysLeftFrom: aDate) = 0 ]
  isDueWithin: n from: aDate [ | d | d := self daysLeftFrom: aDate. ^d notNil and: [d >= 0 and: [d <= n]] ]
  dueKey [ ^(self due isKindOf: Date) ifTrue: [self due days] ifFalse: [1000000000] ]
  priorityKey [ ^self priority ifNil: [1000000000] ]
  outlineLabel [
    | s |
    s := WriteStream on: (String new: 40).
    s nextPut: $[; nextPutAll: self state; nextPutAll: '] '.
    self priority isNil ifFalse: [s nextPut: $#; print: self priority; space].
    s nextPutAll: self title.
    self due isNil ifFalse: [s nextPutAll: ' <'; nextPutAll: self due displayString; nextPut: $>].
    self tags isEmpty ifFalse: [s nextPutAll: ' :'. self tags do: [:t | s nextPutAll: t; nextPut: $:]].
    ^s contents
  ]
  "la tâche elle-même (son plan est chargé par la session du processus)"
  task [ ^base taskOf: entry ]
  = other [ ^(other isKindOf: PlanAgendaTask) and: [baseName = other baseName and: [self number = other number and: [self id = other id]]] ]
  hash [ ^entry key hash ]
  printOn: aStream [ aStream nextPut: $[; nextPutAll: baseName; nextPutAll: '] '; nextPutAll: self outlineLabel ]
]

Object subclass: Agenda [
  | entries today bases problems |
  Agenda class >> new [ ^self basicNew setEntries: OrderedCollection new ]
  "tâches d'un plan (path : son fichier, ou nil)"
  Agenda class >> on: anOutline [ ^self new add: anOutline path: nil; yourself ]
  Agenda class >> on: anOutline path: aPath [ ^self new add: anOutline path: aPath; yourself ]
  Agenda class >> files: paths [
    | a |
    a := self new.
    paths do: [:p | a addFile: p].
    ^a
  ]
  "plans d'un répertoire : fichiers *.st qui commencent par « Outline title: » (les autres ne sont
   pas évalués), triés par nom"
  Agenda class >> directory: aDir [
    | d names |
    d := Fs absolute: aDir.
    names := (Fs names: d) sortedCopyBy: [:x :y | x <= y].
    ^self files: ((names select: [:n | n endsWith: '.st'])
      collect: [:n | d = '/' ifTrue: ['/' , n] ifFalse: [d , '/' , n]])
  ]
  Agenda class >> isOutlineFile: aPath [
    | t |
    (Fs isDirectory: aPath) ifTrue: [^false].
    t := [Fs read: aPath] on: FileError do: [:e | nil].
    t isNil ifTrue: [^false].
    ^(t trimSeparators indexOfSubstring: 'Outline title:') = 1
  ]
  setEntries: c [ entries := c ]
  "tâches des bases de plans nommées (nil : toutes celles du registre) ; une base indisponible
   est notée (problems : Associations nom -> raison), les autres sont lues"
  Agenda class >> bases: names [
    | a reg |
    a := self new.
    reg := PlanBases current.
    (names isNil ifTrue: [reg names] ifFalse: [names]) do: [:n | | b |
      b := [reg named: n] on: PlanBaseError do: [:e | a noteProblem: n reason: e messageText. nil].
      b isNil ifFalse: [a addBase: b]].
    ^a
  ]
  addBase: aPlanBase [
    "instantané de la session du processus avancé au dernier commit"
    aPlanBase db inTransaction ifFalse: [aPlanBase db refresh].
    bases isNil ifTrue: [bases := OrderedCollection new].
    bases add: aPlanBase.
    aPlanBase taskEntries do: [:e | entries add: (AgendaEntry task: (PlanAgendaTask entry: e base: aPlanBase) base: aPlanBase)]
  ]
  noteProblem: aName reason: aString [
    problems isNil ifTrue: [problems := OrderedCollection new].
    problems add: aName -> aString
  ]
  "bases lues (PlanBase), noms, bases indisponibles (Associations nom -> raison)"
  bases [ ^bases ifNil: [#()] ]
  baseNames [ ^self bases collect: [:b | b name] ]
  problems [ ^problems ifNil: [#()] ]
  add: anOutline path: aPath [
    anOutline tasks do: [:t | entries add: (AgendaEntry task: t outline: anOutline path: aPath)]
  ]
  "plan vivant d'un outil ouvert sur ce fichier (nil sinon)"
  Agenda class >> liveOutlineFor: aPath [
    | t |
    t := OutlineTool openTools detect: [:x | x path = aPath] ifNone: [nil].
    ^t isNil ifTrue: [nil] ifFalse: [t outline]
  ]
  "ajoute le plan du fichier : celui de l'outil qui l'a ouvert, sinon le fichier relu (ignoré s'il
   ne commence pas par « Outline title: » ou ne se charge pas)"
  addFile: aPath [
    | p o |
    p := Fs absolute: aPath.
    o := Agenda liveOutlineFor: p.
    o isNil ifFalse: [self add: o path: p. ^o].
    (Agenda isOutlineFile: p) ifFalse: [^nil].
    o := [Outline load: p] on: Error do: [:e | nil].
    o isNil ifFalse: [self add: o path: p].
    ^o
  ]
  entries [ ^entries ]
  size [ ^entries size ]
  isEmpty [ ^entries isEmpty ]
  do: aBlock [ entries do: aBlock ]
  outlines [ | r | r := OrderedCollection new. entries do: [:e | (r includes: e outline) ifFalse: [r add: e outline]]. ^r ]
  "jour de référence (aujourd'hui par défaut)"
  today [ ^today ifNil: [Date today] ]
  today: aDate [ today := aDate ]
  "entrées dont la tâche satisfait la requête (ou le bloc [:entrée | ])"
  select: aQueryOrBlock [
    | d |
    d := self today.
    ^(aQueryOrBlock isKindOf: OutlineQuery)
      ifTrue: [entries select: [:e | aQueryOrBlock matches: e task on: d]]
      ifFalse: [entries select: aQueryOrBlock]
  ]
  sorted: aCollection [ ^aCollection sortedCopyBy: [:a :b | a dueKey < b dueKey or: [a dueKey = b dueKey and: [a priorityKey <= b priorityKey]]] ]
  open [ ^self sorted: (self select: OutlineQuery open) ]
  done [ ^self select: OutlineQuery done ]
  overdue [ ^self sorted: (self select: OutlineQuery overdue) ]
  dueToday [ ^self sorted: (self select: OutlineQuery dueToday & OutlineQuery open) ]
  "en retard ou dans les n prochains jours, non finies"
  upcoming: n [ ^self sorted: (self select: (OutlineQuery overdue | (OutlineQuery dueWithin: n)) & OutlineQuery open) ]
  undated [ ^self select: OutlineQuery undated & OutlineQuery open ]
  tagged: aSymbol [ ^self sorted: (self select: (OutlineQuery tagged: aSymbol)) ]
  "Array d'Associations jour -> entrées (triées par jour), pour les entrées données"
  byDate: aCollection [
    | days sorted |
    days := OrderedCollection new.
    aCollection do: [:e | (e due isKindOf: Date) ifTrue: [(days includes: e due) ifFalse: [days add: e due]]].
    sorted := days sortedCopyBy: [:a :b | a <= b].
    ^sorted collect: [:day | day -> (self sorted: (aCollection select: [:e | e due = day]))]
  ]
  "étiquettes de toutes les tâches, triées"
  tags [
    | r |
    r := OrderedCollection new.
    entries do: [:e | e tags do: [:t | (r includes: t) ifFalse: [r add: t]]].
    ^r sortedCopyBy: [:a :b | a <= b]
  ]
  asPipeInput [ ^self sorted: entries ]
  printOn: aStream [ aStream nextPutAll: 'Agenda('; print: entries size; nextPutAll: ' tâches)' ]
]

"--- commande des shells : agenda (tâches ouvertes des plans du répertoire courant, triées)"
Command subclass: AgendaCommand [
  helpText [ ^'agenda               open tasks of the outline databases (PlanBases), or else of the
                       outlines (*.st) of the current directory
  agenda base: name    open tasks of one outline database      agenda bases   their names
  agenda in: dir       open tasks of the outlines of dir
  agenda file: path    open tasks of one outline
  agenda overdue       overdue tasks       agenda today    due today
  agenda week          overdue or due within 7 days
  agenda tagged: #x    tasks tagged x      agenda all      every task (an Agenda)
  agenda ==> where: [:e | e priority = 1] ==> sortBy: [:e | e dueKey]
  agenda calendars     the calendars of ~/.st/agenda (EventCalendar)
  agenda events        events and due tasks of the next 7 days (occurrences)
  agenda on: ''2026-12-17''  events and due tasks of one day
  agenda add: ''Dentist'' at: ''2026-12-17 10:00'' for: 30 minutes   new event (first calendar, saved)' ]
  "toutes les bases de plans du registre (PlanBases), sinon les plans du répertoire courant"
  all [ ^PlanBases current names isEmpty ifTrue: [Agenda directory: '.'] ifFalse: [Agenda bases: nil] ]
  base: aName [ ^(Agenda bases: (Array with: aName)) open ]
  bases [ ^PlanBases names ]
  value [ ^self all open ]
  in: aDir [ ^(Agenda directory: aDir) open ]
  file: aPath [ ^(Agenda files: (Array with: aPath)) open ]
  overdue [ ^self all overdue ]
  today [ ^self all dueToday ]
  week [ ^self all upcoming: 7 ]
  tagged: aSymbol [ ^(self all tagged: aSymbol) select: [:e | e isOpen] ]
]

"--- vues de l'agenda (bureau) : lignes = String (en-têtes) ou AgendaEntry"
Object subclass: AgendaView [
  name [ ^self subclassResponsibility ]
  rowsFor: anAgenda [ ^self subclassResponsibility ]
  header: aString [ ^'── ' , aString , ' ──' ]
]
AgendaView subclass: AgendaWeekView [
  name [ ^'Semaine' ]
  rowsFor: anAgenda [
    | r late today |
    r := OrderedCollection new.
    today := anAgenda today.
    late := anAgenda overdue.
    late isEmpty ifFalse: [r add: (self header: 'En retard'). r addAll: late].
    0 to: 6 do: [:k | | day es |
      day := today + k.
      es := anAgenda sorted: (anAgenda select: [:e | e isOpen and: [e due = day]]).
      r add: (self header: day longString , (k = 0 ifTrue: [' (aujourd''hui)'] ifFalse: [''])).
      r addAll: es].
    ^r
  ]
]
AgendaView subclass: AgendaTodoView [
  name [ ^'À faire' ]
  rowsFor: anAgenda [
    | r |
    r := OrderedCollection new.
    (anAgenda byDate: anAgenda open) do: [:a | r add: (self header: a key longString). r addAll: a value].
    anAgenda undated isEmpty ifFalse: [r add: (self header: 'Sans date'). r addAll: (anAgenda undated sortedCopyBy: [:a :b | a priorityKey <= b priorityKey])].
    ^r
  ]
]
AgendaView subclass: AgendaDoneView [
  name [ ^'Fait' ]
  rowsFor: anAgenda [ ^anAgenda done ]
]
AgendaView subclass: AgendaTagView [
  name [ ^'Étiquettes' ]
  rowsFor: anAgenda [
    | r |
    r := OrderedCollection new.
    anAgenda tags do: [:t | r add: (self header: t). r addAll: ((anAgenda tagged: t) select: [:e | e isOpen])].
    ^r
  ]
]

View subclass: AgendaStatus [
  | tool |
  tool: anAgendaTool [ tool := anAgendaTool ]
  canFocus [ ^false ]
  drawOn: c [
    | t right |
    t := self theme.
    c fill: c bounds attr: t status.
    "(l'agenda n'est pas encore lu au premier dessin d'un agenda ouvert depuis un autre processus)"
    right := tool statusRight.
    c text: ' ' , tool viewLabels x: 0 y: 0 width: (c width - (Utf8 columnsOf: right) - 1 max: 0) attr: t status.
    c text: right x: (c width - (Utf8 columnsOf: right) max: 0) y: 0 attr: t status
  ]
]

Application subclass: AgendaTool [
  | window list status agenda source viewIndex baseFilter basesMode subscriptions reloadPending pane planner plannerView calendarPaths editLog reminders shares |
  "bases montrées (nil : toutes), gardées d'une ouverture à l'autre"
  FilterPath := nil.
  AgendaTool class >> filterPath [ ^FilterPath ifNil: [Fs expand: '~/.st/plans/agenda'] ]
  AgendaTool class >> filterPath: aPath [ FilterPath := aPath ]
  "filtre enregistré : nil (toutes) ou Array de noms"
  AgendaTool class >> savedFilter [
    | p t ls |
    p := self filterPath.
    t := [(Fs exists: p) ifTrue: [Fs read: p] ifFalse: [nil]] on: Error do: [:e | nil].
    t isNil ifTrue: [^nil].
    ls := t splitLines reject: [:l | l isEmpty].
    (ls isEmpty or: [ls first = '*']) ifTrue: [^nil].
    ^ls asArray
  ]
  AgendaTool class >> saveFilter: anArrayOrNil [
    | s nl p |
    nl := String with: (Character value: 10).
    s := WriteStream on: (String new: 64).
    anArrayOrNil isNil
      ifTrue: [s nextPutAll: '*'; nextPutAll: nl]
      ifFalse: [anArrayOrNil do: [:n | s nextPutAll: n; nextPutAll: nl]].
    p := self filterPath.
    [PlanBase ensureDirectory: (Fs dirname: p). Fs write: p with: s contents] on: Error do: [:e | nil]
  ]
  AgendaTool class >> appName [ ^'Agenda' ]
  "dans un vat léger par défaut : le registre des bases et le filtre (~/.st/plans), les répertoires
   des bases inscrites (lus au lancement, dans l'hôte), ou le répertoire donné (sans base : le répertoire courant, en lecture)"
  AgendaTool class >> defaultPlacement [ ^#vat ]
  AgendaTool class >> vatFiles [
    | bases |
    bases := ([PlanBases current entries collect: [:a | a value]] on: Error do: [:e | #()]) asArray.
    "sans base : les plans du répertoire courant (lus seulement)"
    ^({Fs dirname: PlanBases current path. Fs dirname: self filterPath. self calendarDirectory} , bases) asSet asArray
      , (bases isEmpty ifTrue: [{{Fs absolute: Fs cwd. false}}] ifFalse: [#()])
  ]
  AgendaTool class >> appDescription [ ^'calendriers et tâches des plans : mois, semaine, jour, à venir ; tâches à faire, faites, par étiquette' ]
  AgendaTool class >> appCategory [ ^'Organisation' ]
  "actions et touches : 99-plannertool.st (vues du calendrier comprises)"
  "bases de plans s'il y en a (filtre enregistré), sinon les plans du répertoire courant"
  start [
    | d |
    PlanBases current names isEmpty ifFalse: [^self openBasesIn: desktop filter: AgendaTool savedFilter].
    d := Fs absolute: Fs cwd.
    self openIn: desktop source: [Agenda directory: d] title: 'Agenda : ' , d
  ]
  "agenda des bases de plans (filtre : nil = toutes, ou Array de noms)"
  AgendaTool class >> openIn: aDesktop bases: anArrayOrNil [
    ^self runNew: [:app | app openBasesIn: aDesktop filter: anArrayOrNil] in: aDesktop
  ]
  openBasesIn: aDesktop filter: anArrayOrNil [
    basesMode := true.
    baseFilter := anArrayOrNil.
    self openIn: aDesktop source: [Agenda bases: self visibleBaseNames] title: 'Agenda des plans'.
    self subscribeBases.
    window onClose: [:w | self unsubscribeBases. self closeShares].
    ^self
  ]
  "avis des modifications de chaque base du registre (étape 6) : l'agenda se relit (une fois
   pour une rafale d'avis) si la base est montrée"
  subscribeBases [
    self unsubscribeBases.
    subscriptions := OrderedCollection new.
    PlanBases current available do: [:b |
      subscriptions add: b -> (b subscribe: self do: [:n | self baseChanged: b])]
  ]
  unsubscribeBases [
    subscriptions isNil ifFalse: [subscriptions do: [:a | a key unsubscribe: a value]].
    subscriptions := nil
  ]
  baseChanged: aPlanBase [
    (self visibleBaseNames includes: aPlanBase name) ifFalse: [^self].
    reloadPending == true ifTrue: [^self].
    reloadPending := true.
    self post: [reloadPending := false. self reload]
  ]
  isBasesMode [ ^basesMode == true ]
  baseFilter [ ^baseFilter ]
  "bases montrées : le filtre, restreint aux bases du registre (toutes s'il n'y en a pas)"
  visibleBaseNames [
    | all |
    all := PlanBases current names.
    baseFilter isNil ifTrue: [^all].
    ^all select: [:n | baseFilter includes: n]
  ]
  "montre ces bases (nil ou toutes : nil) ; filtre enregistré"
  showBases: anArrayOrNil [
    baseFilter := (anArrayOrNil isNil or: [(PlanBases current names reject: [:n | anArrayOrNil includes: n]) isEmpty])
      ifTrue: [nil] ifFalse: [anArrayOrNil asArray].
    AgendaTool saveFilter: baseFilter.
    self reload
  ]
  toggleBase: aName [
    | names |
    names := self visibleBaseNames asOrderedCollection.
    (names includes: aName) ifTrue: [names remove: aName] ifFalse: [names add: aName].
    self showBases: (PlanBases current names select: [:n | names includes: n])
  ]
  "dialogue : une case par base"
  chooseBases [
    | f all |
    self isBasesMode ifFalse: [^desktop message: 'Agenda d''un répertoire : pas de bases'].
    all := PlanBases current names.
    f := FormDialog title: 'Bases montrées dans l''agenda'.
    all do: [:n | f add: n label: n field: (Checkbox label: '' value: (self visibleBaseNames includes: n))].
    window openDialog: f then: [:r | self showBases: (all select: [:n | (r at: n) == true])]
  ]
  "texte de la ligne d'état sur les bases"
  basesText [
    | s |
    self isBasesMode ifFalse: [^''].
    s := WriteStream on: (String new: 64).
    s nextPutAll: ' · bases : '.
    baseFilter isNil
      ifTrue: [s nextPutAll: 'toutes']
      ifFalse: [self visibleBaseNames do: [:n | s nextPutAll: n] separatedBy: [s nextPutAll: ', ']].
    agenda isNil ifFalse: [agenda problems do: [:a | s nextPutAll: ' · '; nextPutAll: a key; nextPutAll: ' indisponible']].
    ^s contents
  ]
  Views := nil.
  AgendaTool class >> views [ ^Views ifNil: [Views := OrderedCollection new add: AgendaWeekView new; add: AgendaTodoView new; add: AgendaDoneView new; add: AgendaTagView new;
    "vues du calendrier (99-plannertool.st)"
    add: (PlannerModeView name: 'Mois' mode: #month); add: (PlannerModeView name: 'Heures' mode: #week);
    add: (PlannerModeView name: 'Jour' mode: #day); add: (PlannerModeView name: 'À venir' mode: #list); yourself] ]
  AgendaTool class >> addView: anAgendaView [ self views add: anAgendaView ]
  "source : bloc qui (re)construit l'agenda"
  AgendaTool class >> openIn: aDesktop source: aBlock title: aString [ ^self runNew: [:app | app openIn: aDesktop source: aBlock title: aString] in: aDesktop ]
  AgendaTool class >> openIn: aDesktop directory: aDir [
    | d |
    d := Fs absolute: aDir.
    ^self runNew: [:app | app openIn: aDesktop source: [Agenda directory: d] title: 'Agenda : ' , d] in: aDesktop
      granting: [:app :cap | app grantPath: d by: cap]
  ]
  AgendaTool class >> openIn: aDesktop on: anOutline [
    ^self openIn: aDesktop source: [Agenda on: anOutline] title: 'Agenda : ' , anOutline title
  ]
  openIn: aDesktop source: aBlock title: aString [
    self attachTo: aDesktop.
    source := aBlock.
    list := ListView new.
    list displayBlock: [:row | row isString ifTrue: [row] ifFalse: [self labelOf: row]].
    list onOpen: [:row | self openEntry: row].
    status := AgendaStatus new tool: self.
    "calendriers et vues du calendrier (99-plannertool.st)"
    self setUpPlanner.
    viewIndex := self defaultViewIndex.
    pane := AgendaPane new.
    pane show: self contentView.
    window := self open: ((SplitView vertical: (Array with: pane with: status)) weights: #(1 -1); yourself) title: aString.
    window menuBlock: [self menuEntries].
    window focusView: self contentView.
    self reload.
    self startReminders.
    ^self
  ]
  "vue montrée : la liste des tâches, ou le calendrier (vues du calendrier)"
  contentView [ ^self view isPlannerMode ifTrue: [plannerView] ifFalse: [list] ]
  "texte de droite de la ligne d'état"
  statusRight [
    self view isPlannerMode ifTrue: [^self plannerStatus].
    ^self entryCount printString , ' tâches' , self basesText , ' · ' ,
      (agenda isNil ifTrue: [Date today] ifFalse: [agenda today]) isoString
  ]
  window [ ^window ]
  list [ ^list ]
  agenda [ ^agenda ]
  view [ ^self class views at: viewIndex ]
  viewLabels [
    | s |
    s := WriteStream on: (String new: 64).
    self class views doWithIndex: [:v :i |
      i > 1 ifTrue: [s space].
      i = viewIndex ifTrue: [s nextPut: $[].
      s print: i; nextPut: $:; nextPutAll: v name.
      i = viewIndex ifTrue: [s nextPut: $]]].
    ^s contents
  ]
  entryCount [ ^(list items reject: [:r | r isString]) size ]
  labelOf: anEntry [
    ^'  ' , (anEntry isBaseEntry ifTrue: ['[' , anEntry baseName , '] '] ifFalse: ['']) , anEntry task outlineLabel , ' — ' , anEntry source
  ]
  reload [
    agenda := source value.
    planner isNil ifFalse: [planner tasks: agenda].
    self refresh
  ]
  refresh [
    | sel |
    self view isPlannerMode ifTrue: [plannerView refresh. ^desktop invalidate].
    sel := list selectedItem.
    list items: (self view rowsFor: agenda).
    (sel notNil and: [sel isString not]) ifTrue: [list selectItem: sel].
    (list selectedItem isNil or: [list selectedItem isString]) ifTrue: [self selectFirstEntry].
    desktop invalidate
  ]
  selectFirstEntry [
    | i |
    i := 0.
    list items doWithIndex: [:r :k | (i = 0 and: [r isString not]) ifTrue: [i := k]].
    list selection: i
  ]
  showView: i [
    (i between: 1 and: self class views size) ifFalse: [^self].
    viewIndex := i.
    self view isPlannerMode ifTrue: [plannerView mode: self view mode].
    pane current == self contentView ifFalse: [
      pane show: self contentView.
      window focusView: self contentView].
    self refresh
  ]
  selectedEntry [ | r | r := list selectedItem. ^(r isNil or: [r isString]) ifTrue: [nil] ifFalse: [r] ]
  menuEntries [
    | r |
    r := OrderedCollection new.
    self class views doWithIndex: [:v :i | r add: (i printString , ' ' , v name) -> [self showView: i]].
    r add: 'Recharger (r)' -> [self reloadAll].
    self view isPlannerMode ifTrue: [r addAll: self plannerMenuEntries].
    self isBasesMode ifTrue: [
      r add: 'Bases' -> (({'Toutes' -> [self showBases: nil]. 'Choisir… (b)' -> [self chooseBases]} ,
        (PlanBases current names collect: [:n | ((self visibleBaseNames includes: n) ifTrue: ['✓ '] ifFalse: ['  ']) , n -> [self toggleBase: n]])) asArray)].
    r add: 'Ouvrir la tâche (Entrée)' -> [self openEntry: self selectedEntry].
    r add: 'Fermer (F4)' -> [desktop close: window].
    ^r asArray
  ]
  "outil qui a ce plan ouvert (nil sinon)"
  toolFor: anEntry [
    ^OutlineTool openTools
      detect: [:t | t desktop == desktop and: [t outline == anEntry outline or: [anEntry path notNil and: [t path = anEntry path]]]]
      ifNone: [nil]
  ]
  "ouvre le plan de la tâche (ou active son outil) et y sélectionne la tâche"
  openEntry: anEntry [
    | w tool node |
    (anEntry isNil or: [anEntry isString]) ifTrue: [^self].
    anEntry isBaseEntry ifTrue: [^self openBaseEntry: anEntry].
    tool := self toolFor: anEntry.
    tool isNil
      ifTrue: [
        anEntry path isNil ifTrue: [^desktop message: 'Plan sans fichier'].
        tool := OutlineTool openIn: desktop file: anEntry path]
      ifFalse: [desktop activate: tool window].
    node := tool outline == anEntry outline
      ifTrue: [anEntry task]
      ifFalse: [tool outline nodeAtPath: anEntry indexPath].
    node isNil ifFalse: [tool tree selectNode: node. tool showDetail: node].
    ^tool
  ]
  "état suivant : dans l'outil qui a le plan ouvert (historique, annulable), sinon dans le
   fichier (enregistré) ; puis l'agenda est relu"
  "tâche d'une base : outil du plan ouvert (ou activé), la tâche choisie (par son processus)"
  openBaseEntry: anEntry [
    | t b k id |
    b := anEntry base. k := anEntry task number. id := anEntry task id.
    (b outlineAt: k) isNil ifTrue: [^desktop message: 'Plan absent de la base ' , b name].
    t := OutlineTool toolFor: b number: k in: desktop.
    t isNil
      ifTrue: [t := OutlineTool openIn: desktop base: b number: k]
      ifFalse: [desktop activate: t window].
    t isNil ifTrue: [^nil].
    t post: [| node |
      node := t outline nodeWithId: id.
      node isNil ifFalse: [t tree selectNode: node. t showDetail: node]].
    ^t
  ]
  "état suivant d'une tâche d'une base : par l'outil qui a le plan ouvert (son historique, sa
   session), sinon par une transaction de l'agenda ; puis l'agenda est relu"
  advanceBaseEntry: anEntry [
    | b k id t o task |
    b := anEntry base. k := anEntry task number. id := anEntry task id.
    t := OutlineTool toolFor: b number: k in: desktop.
    t isNil
      ifTrue: [
        o := b loadedOutlineAt: k.
        task := o isNil ifTrue: [nil] ifFalse: [o nodeWithId: id].
        (task notNil and: [task isTask]) ifTrue: [PlanBase origin: self do: [b update: o touching: (Array with: task) do: [task advance]]]]
      ifFalse: [
        t sync: [| node |
          node := t outline nodeWithId: id.
          (node notNil and: [node isTask]) ifTrue: [t run: node editAdvance]]].
    self reload
  ]
  advance [
    | e tool node |
    e := self selectedEntry.
    e isNil ifTrue: [^self].
    e isBaseEntry ifTrue: [^self advanceBaseEntry: e].
    tool := self toolFor: e.
    tool isNil
      ifTrue: [
        e task advance.
        e path isNil ifFalse: [e outline saveTo: e path]]
      ifFalse: [
        node := tool outline == e outline ifTrue: [e task] ifFalse: [tool outline nodeAtPath: e indexPath].
        (node notNil and: [node isTask]) ifTrue: [tool run: node editAdvance]].
    self reload
  ]
]

OutlineNode extend [
  "nœud désigné par une suite d'indices d'enfants (nil s'il n'existe plus)"
  nodeAtPath: anArray [
    | n |
    n := self.
    anArray do: [:i | (n notNil and: [i <= n children size]) ifTrue: [n := n children at: i] ifFalse: [n := nil]].
    ^n
  ]
]

OutlineTool extend [
  agenda [ ^AgendaTool openIn: desktop on: outline ]
]

Eval [
  Smalltalk at: 'agenda' put: AgendaCommand new.
  Application register: AgendaTool
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: AgendaPane Application Array Character Checkbox Collection Command Date Error FileError FormDialog Fs ListView
  Object OrderedCollection Outline OutlineNode OutlineTool PlanBase PlanBaseError PlanBases PlannerModeView Smalltalk
  SplitView String Task Utf8 View WriteStream"
