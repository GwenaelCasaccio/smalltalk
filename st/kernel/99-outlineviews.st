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
  | task outline path |
  AgendaEntry class >> task: aTask outline: anOutline path: aPath [ ^self basicNew setTask: aTask outline: anOutline path: aPath ]
  setTask: aTask outline: anOutline path: aPath [ task := aTask. outline := anOutline. path := aPath ]
  task [ ^task ]
  outline [ ^outline ]
  path [ ^path ]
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
  printOn: aStream [ aStream nextPutAll: task outlineLabel; nextPutAll: ' — '; nextPutAll: self source ]
]

Object subclass: Agenda [
  | entries today |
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
  helpText [ ^'agenda               open tasks of the outlines (*.st) of the current directory
  agenda in: dir       open tasks of the outlines of dir
  agenda file: path    open tasks of one outline
  agenda overdue       overdue tasks       agenda today    due today
  agenda week          overdue or due within 7 days
  agenda tagged: #x    tasks tagged x      agenda all      every task (an Agenda)
  agenda ==> where: [:e | e priority = 1] ==> sortBy: [:e | e dueKey]' ]
  all [ ^Agenda directory: '.' ]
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
    right := tool entryCount printString , ' tâches · ' , tool agenda today isoString.
    c text: ' ' , tool viewLabels x: 0 y: 0 width: (c width - (Utf8 columnsOf: right) - 1 max: 0) attr: t status.
    c text: right x: (c width - (Utf8 columnsOf: right) max: 0) y: 0 attr: t status
  ]
]

Application subclass: AgendaTool [
  | window list status agenda source viewIndex |
  AgendaTool class >> appName [ ^'Agenda' ]
  AgendaTool class >> appDescription [ ^'tâches des plans du répertoire : semaine, à faire, fait, étiquettes' ]
  AgendaTool class >> appCategory [ ^'Organisation' ]
  AgendaTool class >> defineActions: a [
    super defineActions: a.
    "(1 to: 9) do: et non to:do: (inliné : sa variable serait partagée par les blocs)"
    (1 to: 9) do: [:i |
      ((a name: ('view' , i printString) asSymbol label: 'Vue ' , i printString do: [:t | t showView: i])
        category: 'Vues'; yourself) visible: [:t | i <= t class views size]].
    (a name: #reload label: 'Recharger' do: [:t | t reload]) category: 'Tâches'.
    (a name: #advance label: 'État suivant' do: [:t | t advance]) category: 'Tâches'.
    (a name: #openEntry label: 'Ouvrir la tâche' do: [:t | t openEntry: t selectedEntry]) category: 'Tâches'; shortcutText: 'Entrée'
  ]
  AgendaTool class >> defineKeys: k [
    super defineKeys: k.
    1 to: 9 do: [:i | k bind: i printString to: ('view' , i printString) asSymbol].
    k bind: 'r' to: #reload.
    k bind: 'Space' to: #advance
  ]
  start [
    | d |
    d := Fs absolute: Fs cwd.
    self openIn: desktop source: [Agenda directory: d] title: 'Agenda : ' , d
  ]
  Views := nil.
  AgendaTool class >> views [ ^Views ifNil: [Views := OrderedCollection new add: AgendaWeekView new; add: AgendaTodoView new; add: AgendaDoneView new; add: AgendaTagView new; yourself] ]
  AgendaTool class >> addView: anAgendaView [ self views add: anAgendaView ]
  "source : bloc qui (re)construit l'agenda"
  AgendaTool class >> openIn: aDesktop source: aBlock title: aString [ ^self runNew: [:app | app openIn: aDesktop source: aBlock title: aString] in: aDesktop ]
  AgendaTool class >> openIn: aDesktop directory: aDir [
    | d |
    d := Fs absolute: aDir.
    ^self openIn: aDesktop source: [Agenda directory: d] title: 'Agenda : ' , d
  ]
  AgendaTool class >> openIn: aDesktop on: anOutline [
    ^self openIn: aDesktop source: [Agenda on: anOutline] title: 'Agenda : ' , anOutline title
  ]
  openIn: aDesktop source: aBlock title: aString [
    self attachTo: aDesktop.
    source := aBlock.
    viewIndex := 1.
    list := ListView new.
    list displayBlock: [:row | row isString ifTrue: [row] ifFalse: [self labelOf: row]].
    list onOpen: [:row | self openEntry: row].
    status := AgendaStatus new tool: self.
    window := self open: ((SplitView vertical: (Array with: list with: status)) weights: #(1 -1); yourself) title: aString.
    window menuBlock: [self menuEntries].
    window focusView: list.
    self reload.
    ^self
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
  labelOf: anEntry [ ^'  ' , anEntry task outlineLabel , ' — ' , anEntry source ]
  reload [
    agenda := source value.
    self refresh
  ]
  refresh [
    | sel |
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
    self refresh
  ]
  selectedEntry [ | r | r := list selectedItem. ^(r isNil or: [r isString]) ifTrue: [nil] ifFalse: [r] ]
  menuEntries [
    | r |
    r := OrderedCollection new.
    self class views doWithIndex: [:v :i | r add: (i printString , ' ' , v name) -> [self showView: i]].
    r add: 'Recharger (r)' -> [self reload].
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
  advance [
    | e tool node |
    e := self selectedEntry.
    e isNil ifTrue: [^self].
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
