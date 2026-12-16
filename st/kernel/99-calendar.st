"Agenda (étapes 2 et 3) : calendriers d'événements, récurrences, DSL relu sans exécution.
 - EventCalendar : nom, couleur (#blue #green #red #yellow #magenta #cyan), événements ; constructeurs
   du DSL (event:at:for:, event:on:, event:from:to:, avec do: [:e | …]) ; occurrencesFrom:to:
   (jours inclus, triées) ; éditions annulables par instantanés (edit:, undo, redo) ; onChange:.
 - CalendarEvent : titre, début (DateTime), durée, jour entier, lieu, notes, étiquettes, rappel
   (durée avant le début), objet attaché, uid (facultatif : iCalendar, partage), récurrence.
 - Recurrence : #day #week #month #year, intervalle, jours de la semaine (1 = lundi), jusqu'à une
   date ou un nombre de fois, exceptions ; un 31 ou un 29 février absent du mois est sauté.
   datesOf: start from: d1 to: d2 saute directement à la première période utile (sans count).
 - CalendarOccurrence : un événement à une date (début, fin, jours couverts).
 - dslString écrit la forme canonique ; EventCalendar fromString: la relit par CalendarReader (StParser,
   messages de construction seulement, sur des littéraux et des durées « 90 minutes ») : un texte
   venu d'ailleurs ne peut rien exécuter ; seule CalendarError en sort.
 Bornes des données lues : années 1 à 9999, durée d'au plus 400 jours, intervalle 1 à 1000,
 count au plus 100000, au plus 100 étiquettes et 1000 exceptions par événement."

Error subclass: CalendarError [ ]

Object subclass: Recurrence [
  | frequency interval days until count exceptions |
  Recurrence class >> frequencies [ ^#(#day #week #month #year) ]
  Recurrence class >> every: aSymbol [ ^self new setFrequency: aSymbol ]
  setFrequency: aSymbol [
    (Recurrence frequencies includes: aSymbol) ifFalse: [^CalendarError signal: 'unknown frequency ' , aSymbol printString].
    frequency := aSymbol. interval := 1. exceptions := OrderedCollection new
  ]
  postCopy [ exceptions := exceptions copy ]
  frequency [ ^frequency ]
  interval [ ^interval ]
  interval: n [
    (n isInteger and: [n between: 1 and: 1000]) ifFalse: [^CalendarError signal: 'interval: 1 to 1000 expected'].
    interval := n
  ]
  "jours de la semaine (1 = lundi … 7 = dimanche) : récurrence hebdomadaire seulement"
  days [ ^days ]
  onDays: anArray [
    (anArray isArray and: [anArray notEmpty and: [anArray allSatisfy: [:d | d isInteger and: [d between: 1 and: 7]]]])
      ifFalse: [^CalendarError signal: 'onDays: days 1 to 7 expected'].
    frequency == #week ifFalse: [^CalendarError signal: 'onDays: needs every: #week'].
    days := (anArray asSet asArray) sort: [:a :b | a <= b]; yourself
  ]
  until [ ^until ]
  until: aDate [ until := EventCalendar dateOf: aDate ]
  count [ ^count ]
  count: n [
    (n isInteger and: [n between: 1 and: 100000]) ifFalse: [^CalendarError signal: 'count: 1 to 100000 expected'].
    count := n
  ]
  exceptions [ ^exceptions ]
  except: aDate [
    exceptions size >= 1000 ifTrue: [^CalendarError signal: 'too many exceptions'].
    exceptions add: (EventCalendar dateOf: aDate)
  ]
  "candidats de la période p (Array de Dates triées) pour une série qui commence à start"
  candidatesOf: start period: p [
    | base c |
    frequency == #day ifTrue: [^Array with: start + (p * interval)].
    frequency == #week ifTrue: [
      base := start startOfWeek addWeeks: p * interval.
      days isNil ifTrue: [^Array with: (base addDays: start dayOfWeek - 1)].
      ^days collect: [:d | base addDays: d - 1]].
    c := start civil.
    frequency == #month ifTrue: [| total y m |
      total := (c at: 1) * 12 + (c at: 2) - 1 + (p * interval).
      y := total // 12. m := total \\ 12 + 1.
      (c at: 3) > (Date daysInMonth: m year: y) ifTrue: [^#()].
      ^Array with: (Date year: y month: m day: (c at: 3))].
    "#year"
    ((c at: 2) = 2 and: [(c at: 3) = 29 and: [(Date isLeapYear: (c at: 1) + (p * interval)) not]]) ifTrue: [^#()].
    ^Array with: (Date year: (c at: 1) + (p * interval) month: (c at: 2) day: (c at: 3))
  ]
  "première période qui peut toucher d1 (sans count : on saute ; avec count, il faut compter
   depuis le début)"
  firstPeriodOf: start for: d1 [
    | n |
    (count notNil or: [d1 <= start]) ifTrue: [^0].
    frequency == #day ifTrue: [n := d1 days - start days].
    frequency == #week ifTrue: [n := (d1 startOfWeek days - start startOfWeek days) // 7].
    frequency == #month ifTrue: [n := (d1 year * 12 + d1 month) - (start year * 12 + start month)].
    frequency == #year ifTrue: [n := d1 year - start year].
    ^(n // interval - 1) max: 0
  ]
  "dates des occurrences d'une série commencée à start (Date) comprises entre d1 et d2 (inclus)"
  datesOf: start from: d1 to: d2 [
    | r p seen guard last |
    r := OrderedCollection new.
    last := until isNil ifTrue: [d2] ifFalse: [until min: d2].
    p := self firstPeriodOf: start for: d1.
    seen := 0.
    guard := 0.
    [guard := guard + 1.
     guard > 200000 ifTrue: [^r].
     (self candidatesOf: start period: p) do: [:c |
       c >= start ifTrue: [
         seen := seen + 1.
         (count notNil and: [seen > count]) ifTrue: [^r].
         c > last ifTrue: [^r].
         (c >= d1 and: [(exceptions includes: c) not]) ifTrue: [r add: c]]].
     p := p + 1.
     true] whileTrue.
    ^r
  ]
  "--- DSL : instructions « e every: … » (dans le bloc de l'événement)"
  dslStatementsOn: aStream indent: aString [
    aStream nextPutAll: aString; nextPutAll: 'e every: '; nextPutAll: frequency printString; nextPut: $.; nl.
    interval = 1 ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e interval: '; print: interval; nextPut: $.; nl].
    days isNil ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e onDays: '; nextPutAll: (EventCalendar literalOf: days); nextPut: $.; nl].
    until isNil ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e until: '; nextPutAll: until isoString quotedLiteral; nextPut: $.; nl].
    count isNil ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e count: '; print: count; nextPut: $.; nl].
    exceptions do: [:d | aStream nextPutAll: aString; nextPutAll: 'e except: '; nextPutAll: d isoString quotedLiteral; nextPut: $.; nl]
  ]
  "« chaque semaine (lun, mer) jusqu'au 2027-06-30 »"
  displayString [
    | s names |
    s := WriteStream on: (String new: 40).
    s nextPutAll: 'chaque '.
    interval = 1 ifFalse: [s print: interval; space].
    s nextPutAll: (#('jour' 'semaine' 'mois' 'année') at: (Recurrence frequencies indexOf: frequency)).
    days isNil ifFalse: [
      names := days collect: [:d | (Date dayNames at: d) copyFrom: 1 to: 3].
      s nextPutAll: ' ('.
      names do: [:n | s nextPutAll: n] separatedBy: [s nextPutAll: ', '].
      s nextPut: $)].
    until isNil ifFalse: [s nextPutAll: ' jusqu''au '; nextPutAll: until isoString].
    count isNil ifFalse: [s nextPutAll: ', '; print: count; nextPutAll: ' fois'].
    ^s contents
  ]
]

Object subclass: CalendarEvent [
  | title start duration allDay location notes tags alarm object uid recurrence calendar |
  CalendarEvent class >> title: aString at: aDateTime for: aDuration [
    ^self new setTitle: aString; setStart: (EventCalendar dateTimeOf: aDateTime) duration: aDuration allDay: false; yourself
  ]
  "jour entier, n jours à partir de aDate"
  CalendarEvent class >> title: aString on: aDate days: n [
    ^self new setTitle: aString; setStart: (EventCalendar dateOf: aDate) asDateTime duration: n days allDay: true; yourself
  ]
  setTitle: aString [
    aString isString ifFalse: [^CalendarError signal: 'title: string expected'].
    title := aString
  ]
  setStart: aDateTime duration: aDuration allDay: aBoolean [
    ((aDuration isKindOf: Duration) and: [aDuration asSeconds between: 0 and: 400 * 86400])
      ifFalse: [^CalendarError signal: 'duration: 0 to 400 days expected'].
    (aDateTime year between: 1 and: 9999) ifFalse: [^CalendarError signal: 'year: 1 to 9999 expected'].
    start := aDateTime. duration := aDuration. allDay := aBoolean
  ]
  postCopy [
    tags := tags copy.
    recurrence := recurrence copy
  ]
  title [ ^title ]
  title: aString [ self setTitle: aString ]
  start [ ^start ]
  "début changé (durée gardée)"
  start: aDateTime [ self setStart: (EventCalendar dateTimeOf: aDateTime) duration: duration allDay: allDay ]
  duration [ ^duration ]
  duration: aDuration [ self setStart: start duration: aDuration allDay: allDay ]
  end [ ^start + duration ]
  isAllDay [ ^allDay == true ]
  "jour entier sur ces jours (true) ou plage horaire (false, une heure à 9 h par défaut)"
  allDay: aBoolean [
    aBoolean == self isAllDay ifTrue: [^self].
    aBoolean
      ifTrue: [self setStart: start date asDateTime duration: (((duration asSeconds + 86399) // 86400) max: 1) days allDay: true]
      ifFalse: [self setStart: (start date atTime: (Time hour: 9 minute: 0)) duration: 1 hour allDay: false]
  ]
  location [ ^location ]
  location: aString [ (aString isNil or: [aString isString]) ifFalse: [^CalendarError signal: 'location: string expected']. location := aString ]
  notes [ ^notes ]
  notes: aString [ (aString isNil or: [aString isString]) ifFalse: [^CalendarError signal: 'notes: string expected']. notes := aString ]
  tags [ ^tags ifNil: [#()] ]
  tags: anArray [
    (anArray isArray and: [anArray size <= 100 and: [anArray allSatisfy: [:t | t isString]]])
      ifFalse: [^CalendarError signal: 'tags: array of symbols expected'].
    tags := (anArray collect: [:t | t asSymbol]) asArray
  ]
  hasTag: aSymbol [ ^self tags includes: aSymbol asSymbol ]
  "rappel : durée avant le début (nil : aucun)"
  alarm [ ^alarm ]
  remind: aDuration [
    (aDuration isNil or: [(aDuration isKindOf: Duration) and: [aDuration asSeconds between: 0 and: 400 * 86400]])
      ifFalse: [^CalendarError signal: 'remind: duration expected'].
    alarm := aDuration
  ]
  object [ ^object ]
  object: anObject [ object := anObject ]
  uid [ ^uid ]
  uid: aString [ (aString isNil or: [aString isString and: [aString size <= 255]]) ifFalse: [^CalendarError signal: 'uid: string expected']. uid := aString ]
  calendar [ ^calendar ]
  calendar: aCalendar [ calendar := aCalendar ]
  "--- récurrence"
  recurrence [ ^recurrence ]
  recurrence: aRecurrence [ recurrence := aRecurrence ]
  isRecurring [ ^recurrence notNil ]
  every: aSymbol [ recurrence := Recurrence every: aSymbol ]
  needsRecurrence [ recurrence isNil ifTrue: [^CalendarError signal: 'every: expected first'] ]
  interval: n [ self needsRecurrence. recurrence interval: n ]
  onDays: anArray [ self needsRecurrence. recurrence onDays: anArray ]
  until: aDate [ self needsRecurrence. recurrence until: aDate ]
  count: n [ self needsRecurrence. recurrence count: n ]
  except: aDate [ self needsRecurrence. recurrence except: aDate ]
  "--- occurrences"
  "dernier jour touché (fin exclue ; une durée nulle touche le jour du début)"
  lastDayFrom: aDateTime [ ^duration isZero ifTrue: [aDateTime date] ifFalse: [(aDateTime + (duration - 1 second)) date] ]
  spanDays [ ^(self lastDayFrom: start) - start date ]
  occurrencesFrom: d1 to: d2 [
    | dates |
    recurrence isNil ifTrue: [
      ^(start date <= d2 and: [(self lastDayFrom: start) >= d1])
        ifTrue: [Array with: (CalendarOccurrence event: self start: start)]
        ifFalse: [#()]].
    dates := recurrence datesOf: start date from: d1 - self spanDays to: d2.
    ^(dates collect: [:d | CalendarOccurrence event: self start: (DateTime date: d time: start time offset: start offset)]) asArray
  ]
  "« 10:00–11:30 », « toute la journée »"
  timeString [
    allDay == true ifTrue: [^duration asDays > 1 ifTrue: ['jours entiers'] ifFalse: ['toute la journée']].
    ^start time isoString , '–' , self end time isoString
  ]
  "--- DSL"
  "création : « event: 'x' at: '…' for: 90 minutes », « event: 'x' on: '…' », « event: 'x' from: '…' to: '…' »"
  dslCreation [
    | s |
    s := WriteStream on: (String new: 60).
    s nextPutAll: 'event: '; nextPutAll: title quotedLiteral.
    allDay == true
      ifTrue: [
        duration asDays <= 1
          ifTrue: [s nextPutAll: ' on: '; nextPutAll: start date isoString quotedLiteral]
          ifFalse: [s nextPutAll: ' from: '; nextPutAll: start date isoString quotedLiteral; nextPutAll: ' to: '; nextPutAll: (start date + (duration asDays - 1)) isoString quotedLiteral]]
      ifFalse: [s nextPutAll: ' at: '; nextPutAll: (EventCalendar dslOf: start) quotedLiteral; nextPutAll: ' for: '; nextPutAll: duration dslString].
    ^s contents
  ]
  hasBody [ ^recurrence notNil or: [location notNil or: [notes notNil or: [self tags notEmpty or: [alarm notNil or: [object notNil or: [uid notNil]]]]]] ]
  dslBodyOn: aStream indent: aString [
    recurrence isNil ifFalse: [recurrence dslStatementsOn: aStream indent: aString].
    location isNil ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e location: '; nextPutAll: location quotedLiteral; nextPut: $.; nl].
    notes isNil ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e notes: '; nextPutAll: notes quotedLiteral; nextPut: $.; nl].
    self tags isEmpty ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e tags: '; nextPutAll: (EventCalendar literalOf: self tags); nextPut: $.; nl].
    alarm isNil ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e remind: '; nextPutAll: alarm dslString; nextPut: $.; nl].
    object isNil ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e object: '; nextPutAll: (EventCalendar literalOf: object); nextPut: $.; nl].
    uid isNil ifFalse: [aStream nextPutAll: aString; nextPutAll: 'e uid: '; nextPutAll: uid quotedLiteral; nextPut: $.; nl]
  ]
  dslString [
    | s |
    s := WriteStream on: (String new: 100).
    s nextPutAll: 'c '; nextPutAll: self dslCreation.
    self hasBody ifTrue: [
      s nextPutAll: ' do: [:e |'; nl.
      self dslBodyOn: s indent: '  '.
      s nextPutAll: ']'].
    s nextPut: $.; nl.
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: 'a CalendarEvent('; print: title; space; nextPutAll: (allDay == true ifTrue: [start date isoString] ifFalse: [start displayString]); nextPut: $) ]
]

"un événement à une date"
Object subclass: CalendarOccurrence [
  | event start date lastDay key |
  CalendarOccurrence class >> event: anEvent start: aDateTime [ ^self basicNew setEvent: anEvent start: aDateTime ]
  "(jour, dernier jour et clé de tri calculés une fois : le tri et la grille les relisent souvent)"
  setEvent: anEvent start: aDateTime [
    event := anEvent. start := aDateTime.
    date := start date.
    lastDay := event lastDayFrom: start.
    key := Array with: date days with: (event isAllDay ifTrue: [-1] ifFalse: [start time asSeconds])
  ]
  event [ ^event ]
  start [ ^start ]
  end [ ^start + event duration ]
  date [ ^date ]
  lastDay [ ^lastDay ]
  "jours couverts"
  covers: aDate [ ^aDate >= date and: [aDate <= lastDay] ]
  title [ ^event title ]
  isAllDay [ ^event isAllDay ]
  calendar [ ^event calendar ]
  color [ ^event calendar isNil ifTrue: [#blue] ifFalse: [event calendar color] ]
  kind [ ^#event ]
  isTask [ ^false ]
  location [ ^event location ]
  timeString [
    event isAllDay ifTrue: [^event timeString].
    ^start time isoString , '–' , self end time isoString
  ]
  "clé de tri : jour entier d'abord, puis début, puis titre"
  sortKey [ ^key ]
  precedes: other [
    | a b |
    a := self sortKey. b := other sortKey.
    (a at: 1) = (b at: 1) ifFalse: [^(a at: 1) < (b at: 1)].
    (a at: 2) = (b at: 2) ifFalse: [^(a at: 2) < (b at: 2)].
    "(les échéances des tâches, TaskOccurrence, passent avant les événements d'un jour entier)"
    other isTask ifTrue: [^false].
    ^self title <= other title
  ]
  = other [ ^(other isKindOf: CalendarOccurrence) and: [event == other event and: [start = other start]] ]
  hash [ ^event identityHash bitXor: start hash ]
  printOn: aStream [ aStream nextPutAll: start displayString; space; nextPutAll: event title ]
]

Object subclass: EventCalendar [
  | name color events history redoList listeners |
  EventCalendar class >> colors [ ^#(#blue #green #red #yellow #magenta #cyan) ]
  EventCalendar class >> new [ ^self basicNew initCalendar ]
  EventCalendar class >> named: aString [ ^self new name: aString; yourself ]
  EventCalendar class >> named: aString color: aSymbol [ ^(self named: aString) color: aSymbol; yourself ]
  EventCalendar class >> named: aString do: aBlock [ | c | c := self named: aString. aBlock isNil ifFalse: [aBlock value: c]. ^c ]
  EventCalendar class >> named: aString color: aSymbol do: aBlock [ | c | c := self named: aString color: aSymbol. aBlock isNil ifFalse: [aBlock value: c]. ^c ]
  EventCalendar class >> maxHistory [ ^200 ]
  "conversions des arguments du DSL (texte ou objet), CalendarError sinon"
  EventCalendar class >> dateOf: x [
    | d |
    (x isKindOf: Date) ifTrue: [d := x] ifFalse: [
      x isString ifFalse: [^CalendarError signal: 'date expected'].
      d := Date fromString: x.
      d isNil ifTrue: [^CalendarError signal: 'bad date ' , x printString]].
    (d year between: 1 and: 9999) ifFalse: [^CalendarError signal: 'year: 1 to 9999 expected'].
    ^d
  ]
  EventCalendar class >> dateTimeOf: x [
    | d |
    (x isKindOf: DateTime) ifTrue: [^x].
    (x isKindOf: Date) ifTrue: [^x asDateTime].
    x isString ifFalse: [^CalendarError signal: 'date and time expected'].
    d := DateTime fromString: x.
    d isNil ifTrue: [^CalendarError signal: 'bad date and time ' , x printString].
    ^d
  ]
  "texte d'un instant dans le DSL : sans décalage s'il est le décalage local"
  EventCalendar class >> dslOf: aDateTime [ ^aDateTime offset = DateTime localOffset ifTrue: [aDateTime displayString] ifFalse: [aDateTime isoString] ]
  "texte d'une valeur dans le DSL : littéral (nombre, texte, symbole, booléen, nil, tableau), sinon
   son texte affiché"
  EventCalendar class >> literalOf: anObject [
    (anObject isNil or: [anObject == true or: [anObject == false]]) ifTrue: [^anObject printString].
    "un symbole qui n'est pas un identificateur ASCII s'écrit #'…'"
    anObject isSymbol ifTrue: [
      ^(anObject notEmpty and: [(anObject first isLetter or: [anObject first = $_]) and: [anObject allSatisfy: [:ch | ch value < 128 and: [ch isLetter or: [ch isDigit or: [ch = $_ or: [ch = $:]]]]]]])
        ifTrue: [anObject printString]
        ifFalse: ['#' , anObject asString quotedLiteral]].
    anObject isString ifTrue: [^anObject quotedLiteral].
    ((anObject isKindOf: Integer) or: [anObject isKindOf: Float]) ifTrue: [^anObject printString].
    (anObject isKindOf: Fraction) ifTrue: [^'(' , anObject printString , ')'].
    (anObject isKindOf: Duration) ifTrue: [^'(' , anObject dslString , ')'].
    anObject isArray ifTrue: [^'{' , ((anObject collect: [:e | EventCalendar literalOf: e]) inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , '. ' , b]]) , '}'].
    ^anObject displayString quotedLiteral
  ]
  initCalendar [
    name := 'Agenda'. color := #blue.
    events := OrderedCollection new. history := OrderedCollection new. redoList := OrderedCollection new.
    listeners := OrderedCollection new
  ]
  name [ ^name ]
  name: aString [ aString isString ifFalse: [^CalendarError signal: 'name: string expected']. name := aString ]
  color [ ^color ]
  color: aSymbol [
    (EventCalendar colors includes: aSymbol) ifFalse: [^CalendarError signal: 'unknown color ' , aSymbol printString].
    color := aSymbol
  ]
  events [ ^events ]
  size [ ^events size ]
  isEmpty [ ^events isEmpty ]
  "--- constructeurs du DSL (rendent l'événement)"
  add: anEvent [
    events size >= 100000 ifTrue: [^CalendarError signal: 'too many events'].
    anEvent calendar: self. events add: anEvent. ^anEvent
  ]
  event: aTitle at: aDateTime for: aDuration [ ^self add: (CalendarEvent title: aTitle at: aDateTime for: aDuration) ]
  event: aTitle at: aDateTime for: aDuration do: aBlock [ | e | e := self event: aTitle at: aDateTime for: aDuration. aBlock isNil ifFalse: [aBlock value: e]. ^e ]
  event: aTitle on: aDate [ ^self add: (CalendarEvent title: aTitle on: aDate days: 1) ]
  event: aTitle on: aDate do: aBlock [ | e | e := self event: aTitle on: aDate. aBlock isNil ifFalse: [aBlock value: e]. ^e ]
  "jours entiers, de d1 à d2 inclus"
  event: aTitle from: d1 to: d2 [
    | a b |
    a := EventCalendar dateOf: d1. b := EventCalendar dateOf: d2.
    (b - a between: 0 and: 399) ifFalse: [^CalendarError signal: 'from:to: 1 to 400 days expected'].
    ^self add: (CalendarEvent title: aTitle on: a days: b - a + 1)
  ]
  event: aTitle from: d1 to: d2 do: aBlock [ | e | e := self event: aTitle from: d1 to: d2. aBlock isNil ifFalse: [aBlock value: e]. ^e ]
  "--- requêtes"
  "occurrences des jours d1 à d2 (inclus), triées"
  occurrencesFrom: d1 to: d2 [
    | r |
    r := OrderedCollection new.
    events do: [:e | r addAll: (e occurrencesFrom: d1 to: d2)].
    ^r asArray sort: [:a :b | a precedes: b]; yourself
  ]
  occurrencesOn: aDate [ ^self occurrencesFrom: aDate to: aDate ]
  eventWithUid: aString [ ^events detect: [:e | e uid = aString] ifNone: [nil] ]
  eventsTagged: aSymbol [ ^events select: [:e | e hasTag: aSymbol] ]
  "événements dont le titre, le lieu ou les notes contiennent le texte (sans casse)"
  search: aString [
    | k |
    k := aString asLowercase.
    ^events select: [:e | {e title. e location. e notes} anySatisfy: [:t | t notNil and: [t asLowercase includesSubstring: k]]]
  ]
  "--- éditions annulables (instantanés)"
  snapshot [ ^{name. color. (events collect: [:e | e copy]) asArray} ]
  restore: aSnapshot [
    name := aSnapshot first.
    color := aSnapshot at: 2.
    events := OrderedCollection new.
    (aSnapshot at: 3) do: [:e | | c | c := e copy. c calendar: self. events add: c].
    self changed
  ]
  edit: aBlock [
    | before r |
    before := self snapshot.
    r := aBlock value.
    history addLast: before.
    history size > EventCalendar maxHistory ifTrue: [history removeFirst].
    redoList := OrderedCollection new.
    self changed.
    ^r
  ]
  canUndo [ ^history notEmpty ]
  canRedo [ ^redoList notEmpty ]
  undo [ history isEmpty ifTrue: [^nil]. redoList addLast: self snapshot. self restore: history removeLast. ^true ]
  redo [ redoList isEmpty ifTrue: [^nil]. history addLast: self snapshot. self restore: redoList removeLast. ^true ]
  "opérations de l'outil (annulables) ; un événement d'une série change toute la série"
  addEvent: anEvent [ ^self edit: [self add: anEvent] ]
  removeEvent: anEvent [ ^self edit: [events remove: anEvent ifAbsent: [nil]] ]
  "décale le début (durée gardée)"
  moveEvent: anEvent by: aDuration [ ^self edit: [anEvent start: anEvent start + aDuration. anEvent] ]
  "allonge (ou raccourcit) la durée ; jamais en dessous de zéro"
  resizeEvent: anEvent by: aDuration [
    ^self edit: [anEvent duration: (anEvent duration + aDuration max: (anEvent isAllDay ifTrue: [1 day] ifFalse: [0 minutes])). anEvent]
  ]
  "remplace un événement par celui que décrit un texte « c event: … » (CalendarEvent>>dslString)"
  replaceEvent: anEvent withSource: aString [
    | c e i |
    c := CalendarReader new readEvents: aString into: EventCalendar new.
    c size = 1 ifFalse: [^CalendarError signal: 'exactly one event expected'].
    e := c events first.
    i := events indexOf: anEvent.
    i = 0 ifTrue: [^CalendarError signal: 'no such event'].
    ^self edit: [e calendar: self. events at: i put: e. e]
  ]
  "ajoute les événements d'un texte « c event: … » (une ou plusieurs instructions)"
  addSource: aString [
    | c |
    c := CalendarReader new readEvents: aString into: EventCalendar new.
    ^self edit: [c events do: [:e | self add: e]. c events asArray]
  ]
  "--- observateurs"
  onChange: aBlock [ listeners add: aBlock ]
  removeListener: aBlock [ listeners remove: aBlock ifAbsent: [nil] ]
  changed [ listeners do: [:b | b value: self] ]
  "--- écriture canonique, lecture, fichiers"
  dslString [
    | s |
    s := WriteStream on: String new.
    s nextPutAll: 'EventCalendar named: '; nextPutAll: name quotedLiteral.
    color == #blue ifFalse: [s nextPutAll: ' color: '; nextPutAll: color printString].
    s nextPutAll: ' do: [:c |'; nl.
    events do: [:e |
      s nextPutAll: '  c '; nextPutAll: e dslCreation.
      e hasBody ifTrue: [
        s nextPutAll: ' do: [:e |'; nl.
        e dslBodyOn: s indent: '    '.
        s nextPutAll: '  ]'].
      s nextPut: $.; nl].
    s nextPutAll: ']'; nl.
    ^s contents
  ]
  EventCalendar class >> fromString: aString [ ^CalendarReader new readCalendar: aString ]
  "un fichier .st du DSL, relu sans exécution (CalendarError si le texte n'est pas un calendrier)"
  EventCalendar class >> load: aPath [ ^self fromString: (self fs read: aPath) ]
  "seul accès aux fichiers du modèle"
  EventCalendar class >> fs [ ^Fs ]
  saveTo: aPath [ EventCalendar fs write: aPath with: self dslString ]
  "un fichier commence-t-il par « EventCalendar named: » ?"
  EventCalendar class >> isCalendarFile: aPath [
    | t |
    (self fs isDirectory: aPath) ifTrue: [^false].
    t := [self fs read: aPath] on: FileError do: [:e | nil].
    t isNil ifTrue: [^false].
    ^(t trimSeparators indexOfSubstring: 'EventCalendar named:') = 1
  ]
  printOn: aStream [ aStream nextPutAll: 'a EventCalendar('; print: name; nextPutAll: ', '; print: events size; nextPutAll: ' events)' ]
]

"lecture du DSL sans rien exécuter (comme DeckReader) : le texte est analysé (StParser) et seuls les
 messages de construction sont appliqués, sur des valeurs littérales (nombres, textes, symboles,
 tableaux littéraux et {…}, nil, true, false) et des durées « n minutes » ; toute autre forme, et
 toute erreur d'un constructeur, lève CalendarError."
Object subclass: CalendarReader [
  | env budget |
  CalendarReader class >> calendarBuilders [ ^#(#event:at:for: #event:at:for:do: #event:on: #event:on:do: #event:from:to: #event:from:to:do: #color:) ]
  CalendarReader class >> eventBuilders [ ^#(#every: #interval: #onDays: #until: #count: #except: #location: #notes: #tags: #remind: #object: #uid:) ]
  CalendarReader class >> durationUnits [ ^#(#second #seconds #minute #minutes #hour #hours #day #days #week #weeks) ]
  CalendarReader class >> new [ ^self basicNew setUp ]
  setUp [ env := Dictionary new. budget := 100000 ]
  fail: aString at: aNode [ ^CalendarError signal: 'line ' , ((aNode isNil or: [aNode line isNil]) ifTrue: [0] ifFalse: [aNode line]) printString , ': ' , aString ]
  spend [ budget := budget - 1. budget < 0 ifTrue: [CalendarError signal: 'text too large'] ]
  parse: aString [
    aString isString ifFalse: [^CalendarError signal: 'text expected'].
    ^[StParser parseDoIt: aString] on: StParseError do: [:e | CalendarError signal: 'line ' , e line printString , ': ' , e messageText]
  ]
  "un texte entier : EventCalendar named: '…' [color: #c] do: [:c | …]"
  readCalendar: aString [
    | stmts m c sel |
    stmts := (self parse: aString) body statements.
    stmts size = 1 ifFalse: [^self fail: 'one EventCalendar expected' at: nil].
    m := stmts first.
    sel := m isMessage ifTrue: [m selector] ifFalse: [nil].
    (m isMessage and: [m receiver isVariable and: [m receiver name asString = 'EventCalendar' and: [#(#named: #named:do: #named:color: #named:color:do:) includes: sel]]])
      ifFalse: [^self fail: 'EventCalendar named: … do: [:c | …] expected' at: m].
    c := EventCalendar new.
    self apply: [c name: (self valueOf: m arguments first depth: 0)] at: m.
    (sel == #named:color: or: [sel == #named:color:do:]) ifTrue: [self apply: [c color: (self valueOf: (m arguments at: 2) depth: 0)] at: m].
    (sel endsWith: 'do:') ifTrue: [self run: m arguments last on: c].
    ^c
  ]
  "les événements d'un texte « c event: … » (une ou plusieurs instructions), ajoutés à aCalendar"
  readEvents: aString into: aCalendar [
    | tree |
    tree := self parse: aString.
    tree body temporaries isEmpty ifFalse: [^self fail: 'no temporaries' at: nil].
    env at: 'c' put: aCalendar.
    tree body statements do: [:st | self statement: st].
    ^aCalendar
  ]
  "applique un constructeur : toute erreur devient une CalendarError avec la ligne"
  apply: aBlock at: aNode [ ^aBlock on: Error do: [:e | ((e isKindOf: CalendarError) and: [(e messageText indexOfSubstring: 'line ') = 1]) ifTrue: [e pass]. self fail: e messageText at: aNode] ]
  run: aBlockNode on: anObject [
    | name old |
    (aBlockNode isBlock and: [aBlockNode arguments size = 1]) ifFalse: [^self fail: 'block [:x | …] expected' at: aBlockNode].
    aBlockNode body temporaries isEmpty ifFalse: [^self fail: 'no temporaries' at: aBlockNode].
    name := aBlockNode arguments first.
    name isString ifFalse: [name := name name].
    name := name asString.
    old := env at: name ifAbsent: [nil].
    env at: name put: anObject.
    aBlockNode body statements do: [:st | self statement: st].
    old isNil ifTrue: [env removeKey: name] ifFalse: [env at: name put: old]
  ]
  statement: aNode [
    self spend.
    aNode isCascade ifTrue: [^aNode messages do: [:m | self send: m]].
    aNode isMessage ifFalse: [^self fail: 'message expected' at: aNode].
    ^self send: aNode
  ]
  send: aMessage [
    | r sel args allowed blockAt |
    (aMessage receiver isVariable and: [env includesKey: aMessage receiver name asString]) ifFalse: [^self fail: 'unknown receiver' at: aMessage].
    r := env at: aMessage receiver name asString.
    sel := aMessage selector.
    allowed := (r isKindOf: EventCalendar) ifTrue: [CalendarReader calendarBuilders] ifFalse: [CalendarReader eventBuilders].
    (allowed includes: sel) ifFalse: [^self fail: 'not allowed: ' , sel printString at: aMessage].
    blockAt := (sel endsWith: 'do:') ifTrue: [aMessage arguments size] ifFalse: [0].
    args := ((1 to: aMessage arguments size) collect: [:i |
      i = blockAt ifTrue: [nil] ifFalse: [self valueOf: (aMessage arguments at: i) depth: 0]]) asArray.
    blockAt = 0 ifTrue: [^self apply: [r perform: sel withArguments: args] at: aMessage].
    ^self run: (aMessage arguments at: blockAt) on: (self apply: [r perform: sel withArguments: args] at: aMessage)
  ]
  valueOf: aNode depth: n [
    | sel v |
    self spend.
    n > 32 ifTrue: [^self fail: 'too deep' at: aNode].
    aNode isLiteralArray ifTrue: [^aNode literalArrayValue].
    aNode isLiteral ifTrue: [^aNode value].
    aNode isBrace ifTrue: [^(aNode elements collect: [:e | self valueOf: e depth: n + 1]) asArray].
    aNode isVariable ifTrue: [
      aNode name asString = 'nil' ifTrue: [^nil].
      aNode name asString = 'true' ifTrue: [^true].
      aNode name asString = 'false' ifTrue: [^false].
      ^self fail: 'unknown name ' , aNode name asString at: aNode].
    aNode isMessage ifFalse: [^self fail: 'value expected' at: aNode].
    sel := aNode selector.
    (aNode arguments isEmpty and: [CalendarReader durationUnits includes: sel]) ifTrue: [
      v := self valueOf: aNode receiver depth: n + 1.
      ((v isKindOf: Integer) and: [v abs <= 1000000000]) ifFalse: [^self fail: 'integer expected before ' , sel at: aNode].
      ^v perform: sel].
    ^self fail: 'value expected' at: aNode
  ]
]

"requires: Array Date DateTime Dictionary Duration Error FileError Float Fraction Fs Integer Object
  OrderedCollection StParseError StParser String Time WriteStream"
