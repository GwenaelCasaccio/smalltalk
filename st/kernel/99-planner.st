"Agenda (étape 4) : ce que montre l'application Agenda, calendriers et tâches des plans ensemble.
 - Planner : des calendriers (EventCalendar) et un agenda des tâches des plans (Agenda : plans
   d'un répertoire ou bases de plans, 99-outlineviews.st), filtré par une OutlineQuery (tâches
   ouvertes par défaut) ; occurrencesFrom:to: rend les occurrences des événements et les
   échéances des tâches (TaskOccurrence) des jours demandés, triées ; calendriers masqués
   (hide:/show:) ; recherche dans les deux.
 - TaskOccurrence : l'échéance d'une tâche (AgendaEntry) le jour de son due, comme une occurrence
   d'un jour entier (kind #due ; couleur rouge si elle est en retard, jaune sinon)."

Object subclass: TaskOccurrence [
  | entry date overdue key |
  TaskOccurrence class >> entry: anAgendaEntry date: aDate overdue: aBoolean [ ^self basicNew setEntry: anAgendaEntry date: aDate overdue: aBoolean ]
  setEntry: e date: d overdue: b [ entry := e. date := d. overdue := b. key := Array with: date days with: -1 ]
  entry [ ^entry ]
  task [ ^entry task ]
  date [ ^date ]
  start [ ^date asDateTime ]
  end [ ^(date + 1) asDateTime ]
  lastDay [ ^date ]
  covers: aDate [ ^aDate = date ]
  title [ ^entry title ]
  isAllDay [ ^true ]
  isTask [ ^true ]
  isOverdue [ ^overdue == true ]
  kind [ ^#due ]
  calendar [ ^nil ]
  event [ ^nil ]
  location [ ^nil ]
  color [ ^self isOverdue ifTrue: [#red] ifFalse: [#yellow] ]
  timeString [ ^self isOverdue ifTrue: ['échéance dépassée'] ifFalse: ['échéance'] ]
  sortKey [ ^key ]
  precedes: other [
    | a b |
    a := self sortKey. b := other sortKey.
    (a at: 1) = (b at: 1) ifFalse: [^(a at: 1) < (b at: 1)].
    (a at: 2) = (b at: 2) ifFalse: [^(a at: 2) < (b at: 2)].
    "les tâches avant les événements d'un jour entier, puis par titre"
    other isTask ifFalse: [^true].
    ^self title <= other title
  ]
  = other [ ^(other isKindOf: TaskOccurrence) and: [entry = other entry and: [date = other date]] ]
  hash [ ^entry hash bitXor: date hash ]
  printOn: aStream [ aStream nextPutAll: date isoString; nextPutAll: ' ⚑ '; nextPutAll: self title ]
]

Object subclass: Planner [
  | calendars hidden tasks taskQuery today |
  Planner class >> new [ ^self basicNew setUp ]
  Planner class >> calendars: aCollection [ | p | p := self new. aCollection do: [:c | p addCalendar: c]. ^p ]
  setUp [ calendars := OrderedCollection new. hidden := Set new. taskQuery := OutlineQuery open ]
  calendars [ ^calendars ]
  addCalendar: anEventCalendar [ calendars add: anEventCalendar. ^anEventCalendar ]
  removeCalendar: anEventCalendar [ calendars remove: anEventCalendar ifAbsent: [nil]. hidden remove: anEventCalendar name ifAbsent: [nil] ]
  calendarNamed: aString [ ^calendars detect: [:c | c name = aString] ifNone: [nil] ]
  "calendriers montrés (les masqués gardent leurs événements)"
  isShown: anEventCalendar [ ^(hidden includes: anEventCalendar name) not ]
  hide: anEventCalendar [ hidden add: anEventCalendar name ]
  show: anEventCalendar [ hidden remove: anEventCalendar name ifAbsent: [nil] ]
  toggle: anEventCalendar [ (self isShown: anEventCalendar) ifTrue: [self hide: anEventCalendar] ifFalse: [self show: anEventCalendar] ]
  visibleCalendars [ ^calendars select: [:c | self isShown: c] ]
  "tâches des plans : un Agenda (nil : aucune)"
  tasks [ ^tasks ]
  tasks: anAgenda [ tasks := anAgenda ]
  "tâches montrées : une OutlineQuery (nil : aucune tâche)"
  taskQuery [ ^taskQuery ]
  taskQuery: anOutlineQuery [ taskQuery := anOutlineQuery ]
  showsTasks [ ^tasks notNil and: [taskQuery notNil] ]
  today [ ^today ifNil: [Date today] ]
  today: aDate [ today := aDate. tasks isNil ifFalse: [tasks today: aDate] ]
  "échéances des tâches des jours d1 à d2 ; une tâche en retard et ouverte apparaît aussi
   aujourd'hui (si aujourd'hui est dans la plage)"
  taskOccurrencesFrom: d1 to: d2 [
    | r t |
    r := OrderedCollection new.
    self showsTasks ifFalse: [^r].
    t := self today.
    (tasks select: taskQuery) do: [:e | | d late |
      d := e due.
      (d isKindOf: Date) ifTrue: [
        late := d < t and: [e isOpen].
        (d >= d1 and: [d <= d2]) ifTrue: [r add: (TaskOccurrence entry: e date: d overdue: late)].
        (late and: [t >= d1 and: [t <= d2]]) ifTrue: [r add: (TaskOccurrence entry: e date: t overdue: true)]]].
    ^r
  ]
  occurrencesFrom: d1 to: d2 [
    | r |
    r := OrderedCollection new.
    self visibleCalendars do: [:c | r addAll: (c occurrencesFrom: d1 to: d2)].
    r addAll: (self taskOccurrencesFrom: d1 to: d2).
    ^r asArray sort: [:a :b | a precedes: b]; yourself
  ]
  occurrencesOn: aDate [ ^(self occurrencesFrom: aDate to: aDate) select: [:o | o covers: aDate] ]
  "occurrences à venir à partir de maintenant (n jours), sans celles qui sont finies"
  upcoming: n from: aDateTime [
    ^(self occurrencesFrom: aDateTime date to: aDateTime date + n) reject: [:o | o isTask not and: [o end <= aDateTime]]
  ]
  "événements (de tous les calendriers) et tâches dont le titre contient le texte"
  search: aString [
    | r k |
    r := OrderedCollection new.
    calendars do: [:c | r addAll: (c search: aString)].
    tasks isNil ifFalse: [
      k := aString asLowercase.
      r addAll: (tasks entries select: [:e | e title asLowercase includesSubstring: k])].
    ^r asArray
  ]
  printOn: aStream [ aStream nextPutAll: 'a Planner('; print: calendars size; nextPutAll: ' calendars'; nextPutAll: (tasks isNil ifTrue: [''] ifFalse: [', ' , tasks size printString , ' tasks']); nextPut: $) ]
]

"rappels (étape 7) : les occurrences dont l'heure du rappel (début moins le rappel de
 l'événement) est passée depuis la dernière vérification, une seule fois chacune ; un rappel
 reporté revient à l'heure dite. L'horloge : l'heure murale lue à la création, avancée par
 l'horloge monotone (Delay) ; elle avance donc aussi sous l'horloge virtuelle des tests (MemFs a
 une heure murale fixe). check rend les rappels nouveaux (CalendarOccurrence)."
Object subclass: Reminders [
  | planner base baseMs last fired snoozed clock |
  Reminders class >> on: aPlanner [ ^self new setPlanner: aPlanner ]
  setPlanner: aPlanner [
    planner := aPlanner.
    base := DateTime now.
    baseMs := Delay millisecondClock.
    fired := Set new.
    snoozed := OrderedCollection new.
    last := self now
  ]
  "horloge remplacée (tests) : un bloc qui rend un DateTime"
  clock: aBlock [ clock := aBlock. last := self now ]
  now [ clock isNil ifFalse: [^clock value]. ^base + (Duration seconds: Delay millisecondClock - baseMs // 1000) ]
  "plus long rappel des événements (borne de la recherche des occurrences)"
  longestAlarm [
    | m |
    m := 0 minutes.
    planner calendars do: [:c | c events do: [:e | (e alarm notNil and: [e alarm > m]) ifTrue: [m := e alarm]]].
    ^m
  ]
  keyOf: anOccurrence [ ^Array with: anOccurrence event identityHash with: anOccurrence start asUnixSeconds with: anOccurrence title ]
  alarmTimeOf: anOccurrence [ ^anOccurrence start - anOccurrence event alarm ]
  "occurrences dont l'heure du rappel est dans ]t1, t2]"
  alarmsFrom: t1 to: t2 [
    | r |
    r := OrderedCollection new.
    (planner occurrencesFrom: t1 date to: (t2 + self longestAlarm) date) do: [:o |
      (o isTask not and: [o event alarm notNil]) ifTrue: [| a |
        a := self alarmTimeOf: o.
        (a > t1 and: [a <= t2]) ifTrue: [r add: o]]].
    ^r
  ]
  "rappels nouveaux depuis la dernière vérification (et reports échus)"
  check [
    | now r |
    now := self now.
    r := OrderedCollection new.
    now > last ifTrue: [
      (self alarmsFrom: last to: now) do: [:o | | k |
        k := self keyOf: o.
        (fired includes: k) ifFalse: [fired add: k. r add: o]]].
    (snoozed select: [:a | a key <= now]) do: [:a | snoozed remove: a. r add: a value].
    last := now max: last.
    ^r asArray
  ]
  "le rappel revient dans aDuration"
  snooze: anOccurrence for: aDuration [ snoozed add: (self now + aDuration) -> anOccurrence ]
  pending [ ^snoozed size ]
  "texte d'un rappel : « 10:00 Réunion (dans 15 min) · Salle 2 »"
  messageFor: anOccurrence [
    | d |
    d := anOccurrence start - self now.
    ^anOccurrence start time isoString , ' ' , anOccurrence title ,
      (d asSeconds > 0 ifTrue: [' (dans ' , ((Duration seconds: d asSeconds + 59 // 60 * 60) displayString) , ')'] ifFalse: [' (maintenant)']) ,
      (anOccurrence location isNil ifTrue: [''] ifFalse: [' · ' , anOccurrence location])
  ]
]

"requires: Array Date DateTime Delay Duration Object OrderedCollection OutlineQuery Set"
