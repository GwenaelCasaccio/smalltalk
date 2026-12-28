"Agenda (étape 6) : l'application Agenda (AgendaTool, 99-outlineviews.st) avec ses calendriers.
 - Vues 5 à 8 (PlannerModeView) : Mois, Heures (semaine en colonnes horaires), Jour, À venir ; la
   vue Mois est celle de l'ouverture quand il y a des calendriers. Les vues 1 à 4 (tâches) restent.
 - Calendriers : fichiers *.st du DSL dans ~/.st/agenda (AgendaTool calendarDirectory), relus sans
   exécution ; un calendrier « Personnel » en mémoire s'il n'y en a aucun ; chaque modification
   est enregistrée tout de suite (le fichier porte le nom du calendrier).
 - Actions (vues du calendrier) : Ctrl-N nouvel événement, e ou Entrée modifier (dialogue : titre,
   début, durée, jour entier, calendrier, répétition, lieu, rappel), Suppr supprimer, < > décaler
   (15 minutes, ou un jour pour un jour entier), + - allonger ou raccourcir, Ctrl-Z / Ctrl-Y
   annuler et refaire (dans l'ordre des modifications, tous calendriers confondus), / rechercher,
   t aujourd'hui, r relire calendriers et tâches ; menu Calendriers : montrer ou masquer chacun,
   nouveau calendrier, couleur suivante, modifier le texte (éditeur), Ctrl-O ouvrir un fichier
   (copié dans le répertoire des calendriers). Entrée sur une échéance ouvre la tâche dans son
   plan."

"vue montrée dans la fenêtre de l'agenda : la liste des tâches ou le calendrier"
View subclass: AgendaPane [
  | current |
  current [ ^current ]
  show: aView [
    current isNil ifFalse: [current parent: nil].
    current := aView.
    aView parent: self.
    self layout.
    self invalidate
  ]
  children [ ^current isNil ifTrue: [#()] ifFalse: [Array with: current] ]
  layout [ current isNil ifFalse: [current bounds: (Rect x: 0 y: 0 width: bounds width height: bounds height)] ]
  drawOn: c [ self drawChildrenOn: c ]
]

AgendaView extend [ isPlannerMode [ ^false ] ]

AgendaView subclass: PlannerModeView [
  | name mode |
  PlannerModeView class >> name: aString mode: aSymbol [ ^self new setName: aString mode: aSymbol ]
  setName: aString mode: aSymbol [ name := aString. mode := aSymbol ]
  name [ ^name ]
  mode [ ^mode ]
  isPlannerMode [ ^true ]
  rowsFor: anAgenda [ ^#() ]
]

AgendaTool class extend [
  "répertoire des calendriers"
  calendarDirectory [ ^EventCalendar fs expand: '~/.st/agenda' ]
  "nom de fichier d'un calendrier : lettres, chiffres, - et _ (les autres caractères deviennent _)"
  fileNameFor: aName [
    | s |
    s := WriteStream on: (String new: aName size).
    aName do: [:ch | s nextPut: ((ch value < 128 and: [ch isLetter or: [ch isDigit or: [ch = $- or: [ch = $_]]]]) ifTrue: [ch] ifFalse: [$_])].
    ^(s contents isEmpty ifTrue: ['agenda'] ifFalse: [s contents]) , '.st'
  ]
  repeatLabels [ ^#('aucune' 'chaque jour' 'chaque semaine' 'chaque mois' 'chaque année') ]
  "période de vérification des rappels"
  reminderPeriodMs [ ^30000 ]
  "rejoint un calendrier partagé (lanceur des sessions) : l'agenda du répertoire courant, en vue
   Mois, et un calendrier au nom de la salle qui la suit"
  joinShared: aRoom at: anAddress in: aDesktop [
    ^self runNew: [:app | | d c |
      d := EventCalendar fs absolute: EventCalendar fs cwd.
      app openIn: aDesktop source: [Agenda directory: d] title: 'Agenda : ' , d.
      c := app planner calendarNamed: (SharedModelView labelOf: aRoom).
      c isNil ifTrue: [c := app addCalendarNamed: (SharedModelView labelOf: aRoom)].
      app showView: (app class views indexOf: (app class views detect: [:v | v isPlannerMode])).
      app share: c room: aRoom at: anAddress.
      app] in: aDesktop
  ]
]

AgendaTool class extend [
  defineActions: a [
    | cal |
    super defineActions: a.
    (1 to: 9) do: [:i |
      ((a name: ('view' , i printString) asSymbol label: 'Vue ' , i printString do: [:t | t showView: i])
        category: 'Vues'; yourself) visible: [:t | i <= t class views size]].
    (a name: #reload label: 'Recharger' do: [:t | t reloadAll]) category: 'Tâches'.
    (a name: #advance label: 'État suivant' do: [:t | t advance]) category: 'Tâches'.
    (a name: #openEntry label: 'Ouvrir la tâche' do: [:t | t openEntry: t selectedEntry]) category: 'Tâches'; shortcutText: 'Entrée'.
    ((a name: #chooseBases label: 'Bases montrées…' do: [:t | t chooseBases]) category: 'Bases'; yourself)
      visible: [:t | t isBasesMode].
    ((a name: #allBases label: 'Toutes les bases' do: [:t | t showBases: nil]) category: 'Bases'; yourself)
      visible: [:t | t isBasesMode].
    cal := [:sel :label :block | ((a name: sel label: label do: block) category: 'Événements'; yourself) visible: [:t | t isPlannerMode]].
    cal value: #newEvent value: 'Nouvel événement…' value: [:t | t newEvent].
    cal value: #editEvent value: 'Modifier l''événement…' value: [:t | t editSelected].
    cal value: #deleteEvent value: 'Supprimer l''événement' value: [:t | t deleteSelected].
    cal value: #later value: 'Décaler plus tard' value: [:t | t moveSelected: 1].
    cal value: #earlier value: 'Décaler plus tôt' value: [:t | t moveSelected: -1].
    cal value: #longer value: 'Allonger' value: [:t | t resizeSelected: 1].
    cal value: #shorter value: 'Raccourcir' value: [:t | t resizeSelected: -1].
    cal value: #undoAgenda value: 'Annuler' value: [:t | t undoAgenda].
    cal value: #redoAgenda value: 'Refaire' value: [:t | t redoAgenda].
    cal value: #searchAgenda value: 'Rechercher…' value: [:t | t search].
    cal value: #goToday value: 'Aujourd''hui' value: [:t | t goToday].
    ((a name: #newCalendar label: 'Nouveau calendrier…' do: [:t | t newCalendar]) category: 'Calendriers'; yourself) visible: [:t | t isPlannerMode].
    ((a name: #openCalendar label: 'Ouvrir un calendrier…' do: [:t | t openCalendar]) category: 'Calendriers'; yourself) visible: [:t | t isPlannerMode]
  ]
  defineKeys: k [
    super defineKeys: k.
    1 to: 9 do: [:i | k bind: i printString to: ('view' , i printString) asSymbol].
    k bind: 'r' to: #reload.
    k bind: 'b' to: #chooseBases.
    k bind: 'Space' to: #advance.
    k bind: 'Ctrl-N' to: #newEvent.
    k bind: 'e' to: #editEvent.
    k bind: 'Delete' to: #deleteEvent.
    k bind: '>' to: #later.
    k bind: '<' to: #earlier.
    k bind: '+' to: #longer.
    k bind: '-' to: #shorter.
    k bind: 'Ctrl-Z' to: #undoAgenda.
    k bind: 'Ctrl-Y' to: #redoAgenda.
    k bind: '/' to: #searchAgenda.
    k bind: 't' to: #goToday.
    k bind: 'Ctrl-O' to: #openCalendar
  ]
]

AgendaTool extend [
  planner [ ^planner ]
  plannerView [ ^plannerView ]
  isPlannerMode [ ^self view isPlannerMode ]
  "--- calendriers"
  setUpPlanner [
    planner := Planner new.
    calendarPaths := IdentityDictionary new.
    editLog := Array with: OrderedCollection new with: OrderedCollection new.
    self loadCalendars.
    plannerView := PlannerView new planner: planner; yourself.
    plannerView onOpen: [:o | self openOccurrence: o].
    plannerView onMove: [:d | desktop invalidate]
  ]
  "--- rappels (étape 7) : vérifiés toutes les 30 secondes tant que l'agenda est ouvert ;
   notification et dialogue Reporter (5 min) / Ignorer"
  reminders [ ^reminders ]
  startReminders [
    | r t |
    r := reminders := Reminders on: planner.
    t := desktop every: AgendaTool reminderPeriodMs do: [self checkReminders].
    t owner: window.
    ^r
  ]
  checkReminders [
    | r |
    r := self reminders.
    r isNil ifTrue: [^#()].
    ^r check do: [:o | self announce: o]
  ]
  announce: anOccurrence [
    | m d |
    m := self reminders messageFor: anOccurrence.
    desktop notify: '⏰ ' , m severity: #warning ms: 10000.
    d := Dialog title: 'Rappel' body: (Label text: m).
    d addButton: 'Reporter (5 min)' value: #snooze.
    d addButton: 'Ignorer' value: #dismiss.
    window openDialog: d then: [:v | v == #snooze ifTrue: [self reminders snooze: anOccurrence for: 5 minutes]]
  ]
  "les calendriers du répertoire (un fichier illisible est passé), sinon un calendrier vide"
  loadCalendars [
    | dir fs |
    dir := AgendaTool calendarDirectory.
    fs := EventCalendar fs.
    ([(fs exists: dir) and: [fs isDirectory: dir]] on: Error do: [:e | false]) ifTrue: [
      ((fs names: dir) sortedCopyBy: [:a :b | a <= b]) do: [:n |
        (n endsWith: '.st') ifTrue: [| p c |
          p := dir , '/' , n.
          c := [EventCalendar load: p] on: Error do: [:e | nil].
          c isNil ifFalse: [planner addCalendar: c. calendarPaths at: c put: p]]]].
    planner calendars isEmpty ifTrue: [planner addCalendar: (EventCalendar named: 'Personnel')]
  ]
  hasCalendarFiles [ ^calendarPaths notEmpty ]
  "vue de l'ouverture : le mois s'il y a des calendriers, sinon la semaine des tâches"
  defaultViewIndex [
    | i |
    self hasCalendarFiles ifFalse: [^1].
    i := 0.
    self class views doWithIndex: [:v :k | (i = 0 and: [v isPlannerMode]) ifTrue: [i := k]].
    ^i max: 1
  ]
  "relit les calendriers et les tâches (r)"
  reloadAll [
    | date |
    date := plannerView date.
    planner calendars copy do: [:c | planner removeCalendar: c].
    calendarPaths := IdentityDictionary new.
    editLog := Array with: OrderedCollection new with: OrderedCollection new.
    self loadCalendars.
    self shares copy do: [:l | | c |
      c := planner calendarNamed: l calendar name.
      c isNil ifTrue: [l close. shares remove: l] ifFalse: [l calendar: c]].
    plannerView date: date.
    self reload
  ]
  plannerStatus [
    | s |
    s := WriteStream on: (String new: 64).
    s nextPutAll: plannerView date longString.
    planner visibleCalendars do: [:c | s nextPutAll: ' · '; nextPutAll: c name].
    planner showsTasks ifTrue: [s nextPutAll: ' · tâches'].
    ^s contents
  ]
  "--- partage par une session répliquée (étape 9, 99-calendarshared.st)"
  shares [ ^shares ifNil: [shares := OrderedCollection new] ]
  shareOf: aCalendar [ ^self shares detect: [:l | l calendar == aCalendar] ifNone: [nil] ]
  "la session répliquée du premier calendrier partagé (moniteur de session), ou nil"
  sharedSession [ ^(shares isNil or: [shares isEmpty]) ifTrue: [nil] ifFalse: [shares first link ifNotNil: [:l | l session]] ]
  "aCalendar suit la salle aRoom du réflecteur anAddress (le texte de la salle l'emporte s'il y en a un)"
  share: aCalendar room: aRoom at: anAddress [
    | l |
    (self shareOf: aCalendar) ifNotNil: [:old | old close. shares remove: old].
    l := SharedCalendarLink share: aCalendar room: aRoom at: anAddress onUpdate: [:c |
      self post: [self sharedUpdate: c of: aCalendar]].
    l onMessage: [:m | self post: [desktop message: m]].
    self shares add: l.
    ^l
  ]
  "un texte reçu d'un pair : appliqué au calendrier, enregistré sans être renvoyé"
  sharedUpdate: aCalendar of: anOriginal [
    | l |
    l := self shares detect: [:x | x calendar name = anOriginal name] ifNone: [^self].
    l apply: aCalendar.
    (editLog at: 1) addLast: l calendar.
    editLog at: 2 put: OrderedCollection new.
    self saveCalendar: l calendar send: false.
    plannerView refresh.
    desktop invalidate
  ]
  unshare: aCalendar [
    | l |
    l := self shareOf: aCalendar.
    l isNil ifTrue: [^self].
    l close.
    shares remove: l.
    desktop message: aCalendar name , ' n''est plus partagé'
  ]
  closeShares [ shares isNil ifFalse: [shares do: [:l | l close]. shares := nil] ]
  stopProcess [
    self closeShares.
    super stopProcess
  ]
  askShare: aCalendar [
    (self shareOf: aCalendar) notNil ifTrue: [^self unshare: aCalendar].
    desktop prompt: 'Salle (salle ou salle#secret) :' initial: aCalendar name then: [:room |
      (room isNil or: [room isEmpty]) ifFalse: [
        desktop prompt: 'Réflecteur :' initial: Platform current reflectorAddress then: [:addr |
          (addr isNil or: [addr isEmpty]) ifFalse: [
            self share: aCalendar room: room at: addr.
            desktop message: aCalendar name , ' partagé dans ' , (SharedModelView labelOf: room)]]]]
  ]
  "enregistre un calendrier dans son fichier (créé dans le répertoire des calendriers) et, s'il
   est partagé, l'écrit dans la session"
  saveCalendar: aCalendar [ ^self saveCalendar: aCalendar send: true ]
  saveCalendar: aCalendar send: aBoolean [
    aBoolean ifTrue: [(self shareOf: aCalendar) ifNotNil: [:l | l send]].
    self writeCalendar: aCalendar
  ]
  writeCalendar: aCalendar [
    | p dir |
    p := calendarPaths at: aCalendar ifAbsent: [nil].
    p isNil ifTrue: [
      dir := AgendaTool calendarDirectory.
      p := dir , '/' , (AgendaTool fileNameFor: aCalendar name)].
    [PlanBase ensureDirectory: (EventCalendar fs dirname: p).
     aCalendar saveTo: p.
     calendarPaths at: aCalendar put: p]
      on: Error do: [:e | desktop message: 'Calendrier non enregistré : ' , e messageText]
  ]
  "après une modification d'un calendrier : notée (annulation), enregistrée, redessinée"
  edited: aCalendar [
    (editLog at: 1) addLast: aCalendar.
    editLog at: 2 put: OrderedCollection new.
    self saveCalendar: aCalendar.
    plannerView refresh.
    desktop invalidate
  ]
  undoAgenda [
    | c |
    self isPlannerMode ifFalse: [^self].
    (editLog at: 1) isEmpty ifTrue: [^desktop message: 'Rien à annuler'].
    c := (editLog at: 1) removeLast.
    c undo.
    (editLog at: 2) addLast: c.
    self saveCalendar: c.
    plannerView refresh. desktop invalidate
  ]
  redoAgenda [
    | c |
    self isPlannerMode ifFalse: [^self].
    (editLog at: 2) isEmpty ifTrue: [^desktop message: 'Rien à refaire'].
    c := (editLog at: 2) removeLast.
    c redo.
    (editLog at: 1) addLast: c.
    self saveCalendar: c.
    plannerView refresh. desktop invalidate
  ]
  "--- événements"
  selectedOccurrence [ ^plannerView selectedOccurrence ]
  selectedEvent [ | o | o := self selectedOccurrence. ^(o isNil or: [o isTask]) ifTrue: [nil] ifFalse: [o event] ]
  openOccurrence: anOccurrence [
    anOccurrence isTask ifTrue: [^self openEntry: anOccurrence entry].
    self editEvent: anOccurrence event
  ]
  goToday [ self isPlannerMode ifTrue: [plannerView today] ]
  "calendrier par défaut d'un nouvel événement : celui de l'événement choisi, sinon le premier montré"
  defaultCalendar [
    | e |
    e := self selectedEvent.
    e notNil ifTrue: [^e calendar].
    ^planner visibleCalendars isEmpty ifTrue: [planner calendars first] ifFalse: [planner visibleCalendars first]
  ]
  "valeurs du dialogue d'un événement (nil : nouvel événement au jour choisi, à 9 h)"
  formFor: anEvent title: aString [
    | f cals sel rep |
    cals := planner calendars collect: [:c | c name].
    f := FormDialog title: aString.
    f add: #title label: 'Titre' field: (Input new text: (anEvent isNil ifTrue: [''] ifFalse: [anEvent title]); yourself).
    f add: #start label: 'Début' field: (Input new text: (anEvent isNil
      ifTrue: [(plannerView date atTime: (Time hour: 9 minute: 0)) displayString]
      ifFalse: [anEvent isAllDay ifTrue: [anEvent start date isoString] ifFalse: [anEvent start displayString]]); yourself).
    f add: #duration label: 'Durée' field: (Input new text: (anEvent isNil ifTrue: ['1h'] ifFalse: [anEvent duration displayString]); yourself).
    f add: #allDay label: 'Jour entier' field: (Checkbox label: '' value: (anEvent notNil and: [anEvent isAllDay])).
    sel := Select options: cals asArray.
    sel select: ((cals indexOf: (anEvent isNil ifTrue: [self defaultCalendar] ifFalse: [anEvent calendar]) name) max: 1).
    f add: #calendar label: 'Calendrier' field: sel.
    rep := Select options: AgendaTool repeatLabels.
    rep select: ((anEvent isNil or: [anEvent recurrence isNil]) ifTrue: [1] ifFalse: [(Recurrence frequencies indexOf: anEvent recurrence frequency) + 1]).
    f add: #repeat label: 'Répétition' field: rep.
    f add: #location label: 'Lieu' field: (Input new text: ((anEvent isNil or: [anEvent location isNil]) ifTrue: [''] ifFalse: [anEvent location]); yourself).
    f add: #remind label: 'Rappel avant' field: (Input new text: ((anEvent isNil or: [anEvent alarm isNil]) ifTrue: [''] ifFalse: [anEvent alarm displayString]); yourself).
    ^f
  ]
  newEvent [
    self isPlannerMode ifFalse: [^self].
    window openDialog: (self formFor: nil title: 'Nouvel événement') then: [:r | r isNil ifFalse: [self applyForm: r to: nil]]
  ]
  editSelected [
    | e |
    self isPlannerMode ifFalse: [^self].
    e := self selectedEvent.
    e isNil ifTrue: [^self selectedOccurrence isNil ifTrue: [desktop message: 'Aucun événement choisi (Tab)'] ifFalse: [self openOccurrence: self selectedOccurrence]].
    self editEvent: e
  ]
  editEvent: anEvent [
    window openDialog: (self formFor: anEvent title: 'Événement') then: [:r | r isNil ifFalse: [self applyForm: r to: anEvent]]
  ]
  "applique les valeurs du dialogue (Dictionary) : nouvel événement si anEvent est nil ; un texte
   invalide est signalé et rien ne change"
  applyForm: r to: anEvent [
    | title allDay start date dur cal rep freq e alarm loc |
    title := (r at: #title) trimSeparators.
    title isEmpty ifTrue: [^desktop message: 'Titre manquant'].
    allDay := (r at: #allDay) == true.
    dur := Duration fromString: (r at: #duration).
    dur isNil ifTrue: [^desktop message: 'Durée invalide : ' , (r at: #duration)].
    allDay
      ifTrue: [
        date := Date fromString: (r at: #start).
        date isNil ifTrue: [start := DateTime fromString: (r at: #start). start isNil ifFalse: [date := start date]].
        date isNil ifTrue: [^desktop message: 'Date invalide : ' , (r at: #start)].
        "début de la journée : le même dans les deux branches"
        start := date asDateTime.
        dur := ((dur asSeconds + 86399) // 86400 max: 1) days]
      ifFalse: [
        start := DateTime fromString: (r at: #start).
        start isNil ifTrue: [^desktop message: 'Début invalide : ' , (r at: #start)]].
    (dur asSeconds between: 0 and: 400 * 86400) ifFalse: [^desktop message: 'Durée trop longue'].
    alarm := (r at: #remind) trimSeparators isEmpty ifTrue: [nil] ifFalse: [Duration fromString: (r at: #remind)].
    ((r at: #remind) trimSeparators notEmpty and: [alarm isNil]) ifTrue: [^desktop message: 'Rappel invalide : ' , (r at: #remind)].
    loc := (r at: #location) trimSeparators.
    cal := planner calendarNamed: (r at: #calendar).
    cal isNil ifTrue: [cal := self defaultCalendar].
    rep := AgendaTool repeatLabels indexOf: (r at: #repeat).
    freq := rep <= 1 ifTrue: [nil] ifFalse: [Recurrence frequencies at: rep - 1].
    e := anEvent isNil
      ifTrue: [allDay
        ifTrue: [CalendarEvent title: title on: start date days: dur asDays]
        ifFalse: [CalendarEvent title: title at: start for: dur]]
      ifFalse: [anEvent].
    "un événement qui change de calendrier en est retiré (une modification de chacun)"
    (anEvent notNil and: [anEvent calendar ~~ cal]) ifTrue: [| old |
      old := anEvent calendar.
      old removeEvent: anEvent.
      self edited: old.
      e := anEvent copy].
    cal edit: [
      e title: title.
      allDay
        ifTrue: [e allDay: true. e start: start. e duration: dur]
        ifFalse: [e allDay: false. e start: start. e duration: dur].
      e location: (loc isEmpty ifTrue: [nil] ifFalse: [loc]).
      e remind: alarm.
      freq isNil
        ifTrue: [e recurrence: nil]
        ifFalse: [(e recurrence notNil and: [e recurrence frequency == freq]) ifFalse: [e every: freq]].
      (cal events includes: e) ifFalse: [cal add: e]].
    self edited: cal.
    plannerView selectOccurrence: (CalendarOccurrence event: e start: e start)
  ]
  deleteSelected [
    | e |
    self isPlannerMode ifFalse: [^self].
    e := self selectedEvent.
    e isNil ifTrue: [^desktop message: 'Aucun événement choisi (Tab)'].
    e calendar removeEvent: e.
    self edited: e calendar
  ]
  "pas d'un déplacement ou d'un changement de durée : 15 minutes, un jour pour un jour entier"
  stepFor: anEvent [ ^anEvent isAllDay ifTrue: [1 day] ifFalse: [15 minutes] ]
  moveSelected: sign [
    | o e d |
    self isPlannerMode ifFalse: [^self].
    o := self selectedOccurrence.
    e := self selectedEvent.
    e isNil ifTrue: [^desktop message: 'Aucun événement choisi (Tab)'].
    d := (self stepFor: e) * sign.
    e calendar moveEvent: e by: d.
    self edited: e calendar.
    plannerView selectOccurrence: (CalendarOccurrence event: e start: o start + d)
  ]
  resizeSelected: sign [
    | o e |
    self isPlannerMode ifFalse: [^self].
    o := self selectedOccurrence.
    e := self selectedEvent.
    e isNil ifTrue: [^desktop message: 'Aucun événement choisi (Tab)'].
    e calendar resizeEvent: e by: (self stepFor: e) * sign.
    self edited: e calendar.
    plannerView selectOccurrence: o
  ]
  "--- recherche : un menu des résultats ; un événement est montré à sa prochaine occurrence"
  search [
    self isPlannerMode ifFalse: [^self].
    desktop prompt: 'Rechercher' initial: '' then: [:t | self showResultsFor: t]
  ]
  showResultsFor: aString [
    | rs entries |
    (aString isNil or: [aString trimSeparators isEmpty]) ifTrue: [^self].
    rs := planner search: aString trimSeparators.
    rs isEmpty ifTrue: [^desktop message: 'Rien trouvé pour « ' , aString , ' »'].
    entries := rs collect: [:x | | when |
      when := (x isKindOf: CalendarEvent)
        ifTrue: [(self nextOccurrenceOf: x) date isoString]
        ifFalse: [x due isNil ifTrue: ['sans date'] ifFalse: [x due isoString]].
      (x title , ' · ' , when) -> [self reveal: x]].
    desktop openMenu: entries asArray atX: 2 y: 2
  ]
  "prochaine occurrence d'un événement à partir d'aujourd'hui (sinon la première)"
  nextOccurrenceOf: anEvent [
    | os |
    os := anEvent occurrencesFrom: planner today to: planner today + 366.
    ^os isEmpty ifTrue: [CalendarOccurrence event: anEvent start: anEvent start] ifFalse: [os first]
  ]
  reveal: anEventOrEntry [
    (anEventOrEntry isKindOf: CalendarEvent) ifTrue: [^plannerView selectOccurrence: (self nextOccurrenceOf: anEventOrEntry)].
    (anEventOrEntry due isKindOf: Date) ifTrue: [plannerView date: anEventOrEntry due]
  ]
  "--- calendriers"
  newCalendar [
    self isPlannerMode ifFalse: [^self].
    desktop prompt: 'Nom du calendrier' initial: '' then: [:t | self addCalendarNamed: t]
  ]
  addCalendarNamed: aString [
    | n c used |
    n := aString isNil ifTrue: [''] ifFalse: [aString trimSeparators].
    n isEmpty ifTrue: [^self].
    (planner calendarNamed: n) notNil ifTrue: [^desktop message: 'Ce calendrier existe déjà'].
    used := planner calendars collect: [:x | x color].
    c := EventCalendar named: n color: (EventCalendar colors detect: [:k | (used includes: k) not] ifNone: [#blue]).
    planner addCalendar: c.
    self saveCalendar: c.
    plannerView refresh. desktop invalidate.
    ^c
  ]
  toggleCalendar: aCalendar [ planner toggle: aCalendar. plannerView refresh. desktop invalidate ]
  nextColorOf: aCalendar [
    | cs |
    cs := EventCalendar colors.
    aCalendar color: (cs at: (cs indexOf: aCalendar color) \\ cs size + 1).
    self saveCalendar: aCalendar.
    plannerView refresh. desktop invalidate
  ]
  "le texte du calendrier dans l'éditeur (r relit l'agenda après l'enregistrement)"
  editCalendarText: aCalendar [
    self saveCalendar: aCalendar.
    (calendarPaths at: aCalendar ifAbsent: [nil]) ifNotNil: [:p | TextEditor openIn: desktop file: p]
  ]
  "un fichier de calendrier (DSL), copié dans le répertoire des calendriers"
  openCalendar [
    self isPlannerMode ifFalse: [^self].
    desktop prompt: 'Fichier du calendrier' initial: '' then: [:p | self importCalendarFile: p]
  ]
  "un fichier .ics (iCalendar) ou .st (DSL)"
  importCalendarFile: aPath [
    | c p |
    (aPath isNil or: [aPath trimSeparators isEmpty]) ifTrue: [^nil].
    p := aPath trimSeparators.
    c := [(p asLowercase endsWith: '.ics')
        ifTrue: [| x | x := EventCalendar fromICalendar: (EventCalendar fs read: p). x name = 'Importé' ifTrue: [x name: ((EventCalendar fs basename: p) copyFrom: 1 to: (EventCalendar fs basename: p) size - 4)]. x]
        ifFalse: [EventCalendar load: p]]
      on: Error do: [:e | desktop message: 'Calendrier illisible : ' , e messageText. nil].
    c isNil ifTrue: [^nil].
    (planner calendarNamed: c name) notNil ifTrue: [desktop message: 'Un calendrier porte déjà ce nom : ' , c name. ^nil].
    planner addCalendar: c.
    self saveCalendar: c.
    plannerView refresh. desktop invalidate.
    ^c
  ]
  "exports : un calendrier en iCalendar, le mois montré en page HTML"
  exportCalendar: aCalendar [
    desktop prompt: 'Exporter en iCalendar vers' initial: ((AgendaTool fileNameFor: aCalendar name) copyFrom: 1 to: (AgendaTool fileNameFor: aCalendar name) size - 3) , '.ics' then: [:p |
      (p isNil or: [p trimSeparators isEmpty]) ifFalse: [self write: aCalendar asICalendar to: p trimSeparators]]
  ]
  exportMonth [
    | d |
    d := plannerView date.
    desktop prompt: 'Exporter le mois en HTML vers' initial: 'agenda-' , (d isoString copyFrom: 1 to: 7) , '.html' then: [:p |
      (p isNil or: [p trimSeparators isEmpty]) ifFalse: [self write: (PlannerHtml month: d of: planner) to: p trimSeparators]]
  ]
  write: aString to: aPath [
    [EventCalendar fs write: aPath with: aString. desktop message: 'Écrit : ' , aPath]
      on: Error do: [:e | desktop message: 'Non écrit : ' , e messageText]
  ]
  plannerMenuEntries [
    | names |
    names := [:block | (planner calendars collect: [:c | c name -> [block value: c]]) asArray].
    ^{'Nouvel événement… (Ctrl-N)' -> [self newEvent].
      'Événement : modifier… (e)' -> [self editSelected].
      'Supprimer l''événement (Suppr)' -> [self deleteSelected].
      'Calendriers' -> {
        'Montrer ou masquer' -> (planner calendars collect: [:c | ((planner isShown: c) ifTrue: ['✓ '] ifFalse: ['  ']) , c name -> [self toggleCalendar: c]]) asArray.
        'Nouveau calendrier…' -> [self newCalendar].
        'Ouvrir un calendrier, .st ou .ics… (Ctrl-O)' -> [self openCalendar].
        'Couleur suivante' -> (names value: [:c | self nextColorOf: c]).
        'Texte dans l''éditeur' -> (names value: [:c | self editCalendarText: c]).
        'iCalendar : exporter…' -> (names value: [:c | self exportCalendar: c]).
        'Partager par une session…' -> (planner calendars collect: [:c | ((self shareOf: c) isNil ifTrue: ['  '] ifFalse: ['✓ ']) , c name -> [self askShare: c]]) asArray}.
      'HTML : exporter le mois…' -> [self exportMonth].
      'Trouver… (/)' -> [self search].
      'Aujourd''hui (t)' -> [self goToday].
      'Défaire (Ctrl-Z)' -> [self undoAgenda].
      'Inverser l''annulation (Ctrl-Y)' -> [self redoAgenda]}
  ]
]

"commande agenda : calendriers et occurrences (aide dans 99-outlineviews.st)"
AgendaCommand extend [
  "calendriers du répertoire (un fichier illisible est passé)"
  calendars [
    | dir fs r |
    dir := AgendaTool calendarDirectory.
    fs := EventCalendar fs.
    r := OrderedCollection new.
    ([(fs exists: dir) and: [fs isDirectory: dir]] on: Error do: [:e | false]) ifFalse: [^r asArray].
    ((fs names: dir) sortedCopyBy: [:a :b | a <= b]) do: [:n |
      (n endsWith: '.st') ifTrue: [([EventCalendar load: dir , '/' , n] on: Error do: [:e | nil]) ifNotNil: [:c | r add: c]]].
    ^r asArray
  ]
  "calendriers et tâches ouvertes des plans (comme agenda)"
  planner [ | p | p := Planner calendars: self calendars. p tasks: self all. ^p ]
  events [ ^self planner upcoming: 6 from: DateTime now ]
  on: aDate [ | d | d := EventCalendar dateOf: aDate. ^self planner occurrencesOn: d ]
  "nouvel événement dans le premier calendrier (créé s'il n'y en a pas), enregistré"
  add: aTitle at: aDateTime for: aDuration [
    | cs c e dir |
    cs := self calendars.
    c := cs isEmpty ifTrue: [EventCalendar named: 'Personnel'] ifFalse: [cs first].
    e := c event: aTitle at: aDateTime for: aDuration.
    dir := AgendaTool calendarDirectory.
    PlanBase ensureDirectory: dir.
    c saveTo: dir , '/' , (AgendaTool fileNameFor: c name).
    ^e
  ]
]

"requires: Agenda AgendaCommand AgendaTool AgendaView Array CalendarEvent CalendarOccurrence Checkbox Date
  DateTime Dialog Duration Error EventCalendar FormDialog IdentityDictionary Input Label OrderedCollection
  PlanBase Planner PlannerHtml PlannerView Platform Rect Recurrence Reminders Select SharedCalendarLink
  SharedModelView String TextEditor Time View WriteStream"
