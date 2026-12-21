"Agenda (étapes 2 et 3) : calendriers, événements, récurrences, annulation, DSL relu sans exécution
 (99-calendar.st)"
TestCase subclass: CalendarModelTest [
  | c |
  setUp [ c := EventCalendar named: 'Perso' ]
  d: aString [ ^Date fromString: aString ]
  dates: occs [ ^(occs collect: [:o | o date isoString]) asArray ]

  testSingleEvent [
    | e os |
    e := c event: 'Réunion' at: '2026-12-17 10:00' for: 90 minutes.
    (self expect: e calendar) to beIdenticalTo: c.
    (self expect: e end displayString) to equal: '2026-12-17 11:30'.
    (self expect: e timeString) to equal: '10:00–11:30'.
    os := c occurrencesFrom: (self d: '2026-12-01') to: (self d: '2026-12-31').
    (self expect: os size) to equal: 1.
    (self expect: os first title) to equal: 'Réunion'.
    (self expect: (c occurrencesOn: (self d: '2026-12-18')) isEmpty) to beTrue
  ]
  testAllDay [
    | e |
    e := c event: 'Vacances' from: '2026-12-24' to: '2026-12-26'.
    (self expect: e isAllDay) to beTrue.
    (self expect: e duration) to equal: 3 days.
    (self expect: (c occurrencesOn: (self d: '2026-12-26')) size) to equal: 1.
    (self expect: (c occurrencesOn: (self d: '2026-12-27')) isEmpty) to beTrue.
    (self expect: (c occurrencesOn: (self d: '2026-12-23')) isEmpty) to beTrue.
    (self expect: (c event: 'Noël' on: '2026-12-25') timeString) to equal: 'toute la journée'
  ]
  testOvernight [
    c event: 'Nuit' at: '2026-12-17 22:00' for: 4 hours.
    (self expect: (c occurrencesOn: (self d: '2026-12-18')) size) to equal: 1.
    "une fin à minuit pile ne touche pas le lendemain"
    c event: 'Soir' at: '2026-12-20 22:00' for: 2 hours.
    (self expect: (c occurrencesOn: (self d: '2026-12-21')) isEmpty) to beTrue
  ]
  testSorted [
    c event: 'B' at: '2026-12-17 14:00' for: 1 hour.
    c event: 'A' at: '2026-12-17 09:00' for: 1 hour.
    c event: 'Jour' on: '2026-12-17'.
    (self expect: ((c occurrencesOn: (self d: '2026-12-17')) collect: [:o | o title]) asArray) to equal: #('Jour' 'A' 'B')
  ]
  testDaily [
    | e |
    e := c event: 'Café' at: '2026-12-01 08:00' for: 15 minutes.
    e every: #day; interval: 2.
    (self expect: (self dates: (c occurrencesFrom: (self d: '2026-12-01') to: (self d: '2026-12-07')))) to equal: #('2026-12-01' '2026-12-03' '2026-12-05' '2026-12-07').
    (self expect: (self dates: (c occurrencesFrom: (self d: '2027-01-01') to: (self d: '2027-01-03')))) to equal: #('2027-01-02')
  ]
  testWeeklyDays [
    | e |
    e := c event: 'Stand-up' at: '2026-12-02 09:30' for: 15 minutes.
    e every: #week; onDays: #(5 1 3).
    "le 2 est un mercredi : le lundi 30 novembre n'en fait pas partie"
    (self expect: (self dates: (c occurrencesFrom: (self d: '2026-11-30') to: (self d: '2026-12-08')))) to equal: #('2026-12-02' '2026-12-04' '2026-12-07').
    (self expect: e recurrence days) to equal: #(1 3 5).
    (self expect: e recurrence displayString) to equal: 'chaque semaine (lun, mer, ven)'
  ]
  testBiweeklyFarAway [
    | e os |
    e := c event: 'Revue' at: '2026-01-05 10:00' for: 1 hour.
    e every: #week; interval: 2.
    os := c occurrencesFrom: (self d: '2030-01-01') to: (self d: '2030-01-31').
    (self expect: (os allSatisfy: [:o | (o date - (self d: '2026-01-05')) \\ 14 = 0])) to beTrue.
    (self expect: os size) to equal: 2
  ]
  testMonthlySkipsShortMonths [
    | e |
    e := c event: 'Fin de mois' on: '2026-01-31'.
    e every: #month.
    (self expect: (self dates: (c occurrencesFrom: (self d: '2026-01-01') to: (self d: '2026-05-31')))) to equal: #('2026-01-31' '2026-03-31' '2026-05-31')
  ]
  testYearlyLeapDay [
    | e |
    e := c event: 'Bissextile' on: '2024-02-29'.
    e every: #year.
    (self expect: (self dates: (c occurrencesFrom: (self d: '2024-01-01') to: (self d: '2032-12-31')))) to equal: #('2024-02-29' '2028-02-29' '2032-02-29')
  ]
  testUntilCountExceptions [
    | e f |
    e := c event: 'Cours' at: '2026-12-01 18:00' for: 1 hour.
    e every: #week; until: '2026-12-22'; except: '2026-12-15'.
    (self expect: (self dates: (c occurrencesFrom: (self d: '2026-12-01') to: (self d: '2027-12-31')))) to equal: #('2026-12-01' '2026-12-08' '2026-12-22').
    f := c event: 'Séance' at: '2027-01-04 18:00' for: 1 hour.
    f every: #day; count: 3; except: '2027-01-05'.
    "une exception compte dans count (comme iCalendar)"
    (self expect: (self dates: ((c occurrencesFrom: (self d: '2027-01-01') to: (self d: '2027-12-31')) select: [:o | o title = 'Séance']))) to equal: #('2027-01-04' '2027-01-06')
  ]
  testRecurringMultiDay [
    | e |
    e := c event: 'Week-end' from: '2026-12-05' to: '2026-12-06'.
    e every: #week.
    "l'occurrence du samedi 12 couvre le dimanche 13"
    (self expect: (self dates: (c occurrencesOn: (self d: '2026-12-13')))) to equal: #('2026-12-12')
  ]
  testBadInput [
    (self expect: [c event: 'x' at: 'demain' for: 1 hour]) to raise: CalendarError.
    (self expect: [c event: 'x' at: '2026-12-17 10:00' for: 500 days]) to raise: CalendarError.
    (self expect: [c event: 3 on: '2026-12-17']) to raise: CalendarError.
    (self expect: [(c event: 'x' on: '2026-12-17') interval: 2]) to raise: CalendarError.
    (self expect: [(c event: 'x' on: '2026-12-17') every: #fortnight]) to raise: CalendarError.
    (self expect: [(c event: 'x' on: '2026-12-17') every: #day; onDays: #(1)]) to raise: CalendarError.
    (self expect: [c color: #pink]) to raise: CalendarError.
    (self expect: [c event: 'x' from: '2026-12-17' to: '2026-12-16']) to raise: CalendarError
  ]
  testUndoRedo [
    | e n |
    n := 0.
    c onChange: [:x | n := n + 1].
    e := c addEvent: (CalendarEvent title: 'A' at: '2026-12-17 10:00' for: 1 hour).
    c moveEvent: e by: 2 hours.
    (self expect: (c events first start) displayString) to equal: '2026-12-17 12:00'.
    c resizeEvent: c events first by: 30 minutes.
    (self expect: c events first duration) to equal: 90 minutes.
    c undo.
    (self expect: c events first duration) to equal: 1 hour.
    c undo.
    (self expect: c events first start displayString) to equal: '2026-12-17 10:00'.
    c redo.
    (self expect: c events first start displayString) to equal: '2026-12-17 12:00'.
    c removeEvent: c events first.
    (self expect: c isEmpty) to beTrue.
    c undo.
    (self expect: c events first calendar) to beIdenticalTo: c.
    (self expect: n) to equal: 8
  ]
  testUndoKeepsRecurrence [
    | e |
    e := c addEvent: (CalendarEvent title: 'A' at: '2026-12-17 10:00' for: 1 hour).
    c edit: [e every: #week].
    c edit: [e except: '2026-12-24'].
    c undo.
    (self expect: c events first recurrence exceptions isEmpty) to beTrue
  ]
  testSearch [
    (c event: 'Dentiste' at: '2026-12-17 10:00' for: 1 hour) location: 'Rue Haute'.
    c event: 'Réunion' at: '2026-12-17 14:00' for: 1 hour.
    (self expect: ((c search: 'haute') collect: [:e | e title]) asArray) to equal: #('Dentiste').
    (self expect: (c search: 'zzz') isEmpty) to beTrue
  ]
  testTags [
    (c event: 'A' on: '2026-12-17') tags: #(#travail #urgent).
    c event: 'B' on: '2026-12-17'.
    (self expect: ((c eventsTagged: #travail) collect: [:e | e title]) asArray) to equal: #('A')
  ]
]

TestCase subclass: CalendarDslTest [
  sample [
    ^EventCalendar named: 'Travail' color: #green do: [:c |
      c event: 'Réunion' at: '2026-12-17 10:00' for: 90 minutes.
      c event: 'Noël' on: '2026-12-25'.
      c event: 'Congés' from: '2026-12-28' to: '2027-01-01'.
      c event: 'Stand-up' at: '2026-12-01 09:30' for: 15 minutes do: [:e |
        e every: #week. e interval: 2. e onDays: #(1 3). e until: '2027-06-30'. e except: '2026-12-16'.
        e location: 'Salle 2'. e notes: 'Dire ''bonjour'''. e tags: #('équipe'). e remind: 10 minutes.
        e object: #(1 2 3). e uid: 'abc@ici']]
  ]
  testDslString [
    (self expect: self sample dslString) to equal: 'EventCalendar named: ''Travail'' color: #green do: [:c |
  c event: ''Réunion'' at: ''2026-12-17 10:00'' for: 90 minutes.
  c event: ''Noël'' on: ''2026-12-25''.
  c event: ''Congés'' from: ''2026-12-28'' to: ''2027-01-01''.
  c event: ''Stand-up'' at: ''2026-12-01 09:30'' for: 15 minutes do: [:e |
    e every: #week.
    e interval: 2.
    e onDays: {1. 3}.
    e until: ''2027-06-30''.
    e except: ''2026-12-16''.
    e location: ''Salle 2''.
    e notes: ''Dire ''''bonjour''''''.
    e tags: {#''équipe''}.
    e remind: 10 minutes.
    e object: {1. 2. 3}.
    e uid: ''abc@ici''.
  ].
]
'
  ]
  testRoundTrip [
    | s c |
    s := self sample dslString.
    c := EventCalendar fromString: s.
    (self expect: c dslString) to equal: s.
    (self expect: c name) to equal: 'Travail'.
    (self expect: c color) to equal: #green.
    (self expect: c events last recurrence interval) to equal: 2.
    (self expect: c events last alarm) to equal: 10 minutes
  ]
  testOtherOffsetKept [
    | c |
    c := EventCalendar named: 'X' do: [:x | x event: 'Appel' at: '2026-12-17T10:00-05:00' for: 1 hour].
    (self expect: c dslString) to equal: 'EventCalendar named: ''X'' do: [:c |
  c event: ''Appel'' at: ''2026-12-17T10:00:00-05:00'' for: 1 hour.
]
'.
    (self expect: (EventCalendar fromString: c dslString) events first start) to equal: c events first start
  ]
  testNothingExecuted [
    #('EventCalendar named: ''x'' do: [:c | Smalltalk at: #Pwn put: 1]'
      'EventCalendar named: ''x'' do: [:c | c event: ''a'' on: (Smalltalk at: #y)]'
      'EventCalendar named: ''x'' do: [:c | c instVarAt: 1 put: 2]'
      'EventCalendar named: ''x'' do: [:c | c event: ''a'' on: ''2026-01-01'' do: [:e | e calendar: nil]]'
      'EventCalendar named: ''x'' do: [:c | c event: ''a'' on: ''2026-01-01'' do: [:e | e object: Smalltalk]]'
      'EventCalendar named: ''x'' do: [:c | c event: ''a'' at: ''2026-01-01 10:00'' for: 1 printNl hours]'
      'EventCalendar named: ''x'' do: [:c | | t | c event: ''a'' on: ''2026-01-01'']'
      'EventCalendar named: ''x''. EventCalendar named: ''y'''
      'Smalltalk halt'
      'EventCalendar named: ''x'' do: [:c | c event: ''a'' on: ''2026-02-30'']'
      'EventCalendar named: ''x'' do: [:c | c event: ''a'' at: ''2026-01-01 10:00'' for: 99999999999 hours]'
      'EventCalendar named: ''x'' do: [:c | c event: ''a'' on: ''2026-01-01'' do: [:e | e count: 0]]'
      'EventCalendar named: ''x'' do: [:c | c event: ''a'' on: ''2026-01-01'' do: [:e | e every: #week. e onDays: #(8)]]'
      'EventCalendar named: ''x'' color: #pink'
      'EventCalendar named: 3'
      'EventCalendar named: ''x'' do: [:c | c event:'
      '') do: [:t |
      (self expect: [EventCalendar fromString: t]) to raise: CalendarError].
    (self expect: (Smalltalk includesKey: #Pwn)) to beFalse
  ]
  testErrorLine [
    | m |
    m := [EventCalendar fromString: 'EventCalendar named: ''x'' do: [:c |
  c event: ''a'' on: ''2026-01-01''.
  c event: ''b'' on: ''nope'']'. nil] on: CalendarError do: [:e | e messageText].
    (self expect: m) to equal: 'line 3: bad date ''nope'''
  ]
  testEventSource [
    | c e |
    c := self sample.
    e := c events first.
    (self expect: e dslString) to equal: 'c event: ''Réunion'' at: ''2026-12-17 10:00'' for: 90 minutes.
'.
    c replaceEvent: e withSource: 'c event: ''Réunion'' at: ''2026-12-17 11:00'' for: 1 hour do: [:e | e location: ''Ici'']'.
    (self expect: c events first location) to equal: 'Ici'.
    (self expect: c events first calendar) to beIdenticalTo: c.
    c undo.
    (self expect: c events first location) to beNil.
    (self expect: [c replaceEvent: c events first withSource: 'c event: ''a'' on: ''2026-01-01''. c event: ''b'' on: ''2026-01-02''']) to raise: CalendarError.
    (self expect: (c addSource: 'c event: ''a'' on: ''2026-01-01''. c event: ''b'' on: ''2026-01-02''') size) to equal: 2.
    (self expect: c size) to equal: 6
  ]
  testFiles [
    | c |
    Fs write: 'cal.st' with: self sample dslString.
    (self expect: (EventCalendar isCalendarFile: 'cal.st')) to beTrue.
    c := EventCalendar load: 'cal.st'.
    (self expect: c size) to equal: 4.
    Fs write: 'autre.st' with: 'Transcript show: 1'.
    (self expect: (EventCalendar isCalendarFile: 'autre.st')) to beFalse
  ]
]

"--- étape 4 : calendriers et tâches des plans (Planner, 99-planner.st) ; aujourd'hui : 2026-11-11"
TestCase subclass: PlannerTest [
  | p work home |
  setUp [
    | o today |
    today := Date today.
    o := Outline title: 'Projet' do: [:n1 |
      n1 task: 'Corriger' do: [:n2 | n2 due: today - 3].
      n1 task: 'Relire' do: [:n2 | n2 due: today + 2].
      n1 task: 'Fini' do: [:n2 | n2 state: #done; due: today + 2].
      n1 task: 'Sans date' do: [:n2 | n2 priority: 1]].
    work := EventCalendar named: 'Travail' color: #green do: [:c |
      c event: 'Réunion' at: '2026-11-13 10:00' for: 1 hour.
      c event: 'Revue' on: '2026-11-13'].
    home := EventCalendar named: 'Maison' do: [:c | c event: 'Dentiste' at: '2026-11-13 08:00' for: 30 minutes].
    p := Planner calendars: {work. home}.
    p tasks: (Agenda on: o)
  ]
  planner [ ^p ]
  titles: occs [ ^(occs collect: [:o | o title]) asArray ]
  testMerged [
    | os |
    os := p occurrencesOn: (Date fromString: '2026-11-13').
    (self expect: (self titles: os)) to equal: #('Relire' 'Revue' 'Dentiste' 'Réunion').
    (self expect: os first kind) to equal: #due.
    (self expect: os first color) to equal: #yellow.
    (self expect: (os at: 2) color) to equal: #green.
    (self expect: (os at: 3) color) to equal: #blue
  ]
  testOverdueShownToday [
    | os |
    os := p occurrencesOn: Date today.
    (self expect: (self titles: os)) to equal: #('Corriger').
    (self expect: os first isOverdue) to beTrue.
    (self expect: os first timeString) to equal: 'échéance dépassée'.
    "et à sa date"
    (self expect: (self titles: (p occurrencesOn: Date today - 3))) to equal: #('Corriger')
  ]
  testTaskQuery [
    p taskQuery: OutlineQuery all.
    (self expect: (self titles: (p occurrencesOn: (Date fromString: '2026-11-13')))) to equal: #('Fini' 'Relire' 'Revue' 'Dentiste' 'Réunion').
    p taskQuery: nil.
    (self expect: (self titles: (p occurrencesOn: (Date fromString: '2026-11-13')))) to equal: #('Revue' 'Dentiste' 'Réunion')
  ]
  testHide [
    p hide: work.
    (self expect: (self titles: (p occurrencesOn: (Date fromString: '2026-11-13')))) to equal: #('Relire' 'Dentiste').
    p toggle: work.
    (self expect: (p isShown: work)) to beTrue
  ]
  testRange [
    (self expect: (p occurrencesFrom: (Date fromString: '2026-11-01') to: (Date fromString: '2026-11-30')) size) to equal: 6
  ]
  testSearch [
    (self expect: ((p search: 're') collect: [:x | x title]) asArray) to equal: #('Revue' 'Relire')
  ]
  testUpcoming [
    | os |
    os := p upcoming: 2 from: (DateTime fromString: '2026-11-13 09:00').
    (self expect: (self titles: os)) to equal: #('Relire' 'Revue' 'Réunion')
  ]
]

"--- étape 5 : rendu en cellules (PlannerView, 99-plannerview.st)"
TestCase subclass: PlannerViewTest [
  | screen view |
  setUp [
    | p |
    screen := Screen width: 120 height: 30.
    p := PlannerTest new setUp; planner.
    view := PlannerView new planner: p; yourself.
    view bounds: screen bounds
  ]
  render [
    screen clear.
    view drawOn: (Canvas on: screen).
    ^screen lines inject: '' into: [:a :l | a , l , (String new: 1 withAll: (Character value: 10))]
  ]
  has: aString [ ^(self render indexOfSubstring: aString) > 0 ]
  "écran natif : chaque bloc de la semaine est une décoration #eventblock ; au terminal, aucune"
  testWeekBlocksAreDecorations [
    | decos |
    view mode: #week.
    self render.
    (self expect: screen isDecorating) to beFalse.
    screen collectDecorations.
    self render.
    decos := screen decorations select: [:e | e first == #eventblock].
    (self expect: decos isEmpty) to beFalse.
    (self expect: (decos allSatisfy: [:e | PixelLook isValid: #eventblock data: (e at: 4)])) to beTrue.
    (self expect: (decos anySatisfy: [:e | (e at: 4) first = 'Réunion'])) to beTrue
  ]
  testEventBlockDataIsChecked [
    (self expect: (PixelLook isValid: #eventblock data: #('a' '10:00' #blue false))) to beTrue.
    (self expect: (PixelLook isValid: #eventblock data: #('a' '10:00' #pink false))) to beFalse.
    (self expect: (PixelLook isValid: #eventblock data: #('a' 3 #blue false))) to beFalse.
    (self expect: (PixelLook isValid: #eventblock data: {String new: 1001 withAll: $a. ''. #red. true})) to beFalse.
    (self expect: (PixelLook isValid: #eventblock data: #('a' '' #red))) to beFalse
  ]
  testEventBlockIsPaintedInPixels [
    | paint a |
    paint := [:data | | s p |
      s := Screen width: 30 height: 6. s collectDecorations.
      (Canvas on: s) fill: s bounds attr: Attr plain.
      (Canvas on: s) decorate: #eventblock rect: (Rect x: 1 y: 1 width: 20 height: 4) data: data.
      p := CellPainter theme: MonolitheTheme default.
      p paint: s.
      (p form copyRect: (p pixelsOf: (Rect x: 1 y: 1 width: 20 height: 4))) bits].
    a := paint value: #('Réunion' '10:00 – 11:30' #blue false).
    (self expect: (paint value: #('Réunion' '10:00 – 11:30' #red false)) = a) to beFalse.
    (self expect: (paint value: #('Réunion' '10:00 – 11:30' #blue true)) = a) to beFalse.
    (self expect: (paint value: #('Autre' '10:00 – 11:30' #blue false)) = a) to beFalse
  ]
  testMonth [
    | t |
    t := self render.
    (self expect: (t indexOfSubstring: 'novembre 2026')) to beGreaterThan: 0.
    (self expect: (t indexOfSubstring: 'lun')) to beGreaterThan: 0.
    (self expect: (t indexOfSubstring: '⚑ Relire')) to beGreaterThan: 0.
    "le 13 a quatre occurrences pour trois lignes"
    (self expect: (t indexOfSubstring: '+2')) to beGreaterThan: 0.
    (self expect: (t indexOfSubstring: 'Dentiste')) to equal: 0.
    (self expect: (t indexOfSubstring: '⚑ Corriger')) to beGreaterThan: 0.
    (self expect: view rangeStart) to equal: (Date fromString: '2026-10-26').
    (self expect: view rangeEnd) to equal: (Date fromString: '2026-12-06')
  ]
  testMonthOverflow [
    | c |
    c := view planner calendars first.
    1 to: 8 do: [:i | c event: 'E' , i printString at: '2026-11-20 0' , i printString , ':00' for: 1 hour].
    (self expect: (self has: '+')) to beTrue.
    (self expect: (self has: 'E8')) to beFalse
  ]
  testWeek [
    view mode: #week; date: (Date fromString: '2026-11-13').
    (self expect: (self has: 'ven 13')) to beTrue.
    (self expect: (self has: '10:00')) to beTrue.
    (self expect: (self has: 'Réunion')) to beTrue.
    (self expect: (self has: '10:00–11:00')) to beTrue.
    "jours entiers et échéances sur la ligne 1"
    (self expect: ((screen lines at: 2) indexOfSubstring: '⚑ Relire +1')) to beGreaterThan: 0.
    view firstHour: 11.
    (self expect: (self has: 'Réunion')) to beFalse
  ]
  testOverlapLanes [
    | c ls |
    c := view planner calendars first.
    c event: 'A' at: '2026-11-16 09:00' for: 2 hours.
    c event: 'B' at: '2026-11-16 10:00' for: 2 hours.
    c event: 'C' at: '2026-11-16 11:00' for: 1 hour.
    ls := view lanesOf: ((view planner occurrencesOn: (Date fromString: '2026-11-16')) asArray).
    (self expect: (ls collect: [:a | a at: 2]) asArray) to equal: #(1 2 1).
    (self expect: (ls collect: [:a | a at: 3]) asArray) to equal: #(2 2 2)
  ]
  testDayAndSelection [
    | opened |
    view mode: #day; date: (Date fromString: '2026-11-13').
    (self expect: (self has: 'vendredi 13 novembre 2026')) to beTrue.
    view onOpen: [:o | opened := o].
    view handleKey: Key tab.
    (self expect: view selectedOccurrence title) to equal: 'Relire'.
    view handleKey: Key tab; handleKey: Key tab; handleKey: Key tab.
    (self expect: view selectedOccurrence title) to equal: 'Réunion'.
    view handleKey: Key enter.
    (self expect: opened title) to equal: 'Réunion'.
    view handleKey: Key tab.
    (self expect: view selectedOccurrence title) to equal: 'Relire'.
    view handleKey: Key right.
    (self expect: view selectedOccurrence) to beNil.
    (self expect: view date) to equal: (Date fromString: '2026-11-14')
  ]
  testNavigation [
    view handleKey: Key pageDown.
    (self expect: view date) to equal: (Date fromString: '2026-12-11').
    view handleKey: Key down.
    (self expect: view date) to equal: (Date fromString: '2026-12-18').
    view handleKey: Key home.
    (self expect: view date) to equal: Date today.
    view mode: #week.
    view handleKey: Key pageUp.
    (self expect: view date) to equal: Date today - 7.
    view handleKey: Key down.
    (self expect: view firstHour) to equal: 9
  ]
  testList [
    view mode: #list; date: (Date fromString: '2026-11-13').
    (self expect: (self has: 'vendredi 13 novembre 2026')) to beTrue.
    (self expect: (self has: '10:00–11:00  Réunion · Travail')) to beTrue.
    (self expect: (self has: 'échéance  Relire')) to beTrue
  ]
  testSmall [
    view bounds: (Rect x: 0 y: 0 width: 10 height: 3).
    (self expect: [self render]) not to raise: Error
  ]
]

"--- étape 6 : l'application Agenda avec ses calendriers (99-plannertool.st)"
TestCase subclass: AgendaToolTest [
  | screen desktop app dir |
  "le premier test paie l ouverture de l outil (4,3 s virtuelles sur 5) : sous les variantes du GC
   il dépassait le délai, et son arrêt en plein travail faisait échouer les suivants"
  AgendaToolTest class >> defaultTimeoutMs [ ^30000 ]
  setUp [
    dir := AgendaTool calendarDirectory.
    self cleanUp.
    PlanBase ensureDirectory: dir.
    (EventCalendar named: 'Travail' color: #green do: [:x |
      x event: 'Réunion' at: '2026-11-13 10:00' for: 1 hour.
      x event: 'Revue' on: '2026-11-13']) saveTo: dir , '/Travail.st'.
    Fs write: dir , '/casse.st' with: 'EventCalendar named: 1'.
    PlanBase ensureDirectory: '/plans'.
    Fs write: '/plans/p.st' with: (Outline title: 'Projet' do: [:o | o task: 'Relire' do: [:t | t due: (Date fromString: '2026-11-13')]]) dslString.
    screen := Screen width: 120 height: 40.
    desktop := Desktop on: screen.
    app := AgendaTool openIn: desktop directory: '/plans'
  ]
  tearDown [ app quit. self cleanUp ]
  cleanUp [ (Fs exists: dir) ifTrue: [(Fs names: dir) do: [:n | Fs unlink: dir , '/' , n]] ]
  ctrl: aCharacter [ ^aCharacter value + 67108864 ]
  key: aCharacter [ desktop handleEvent: aCharacter value ]
  screenText [ desktop draw. ^screen lines inject: '' into: [:a :l | a , l , (String new: 1 withAll: (Character value: 10))] ]
  shows: aString [ ^(self screenText indexOfSubstring: aString) > 0 ]
  onFriday [ app plannerView date: (Date fromString: '2026-11-13') ]
  selectReunion [ self onFriday. 3 timesRepeat: [desktop handleEvent: Key tab] ]
  work [ ^app planner calendarNamed: 'Travail' ]
  saved [ ^Fs read: dir , '/Travail.st' ]
  testOpensOnTheMonthWithCalendarsAndTasks [
    (self expect: app viewLabels) to equal: '1:Semaine 2:À faire 3:Fait 4:Étiquettes [5:Mois] 6:Heures 7:Jour 8:À venir'.
    "le fichier illisible est passé"
    (self expect: (app planner calendars collect: [:c | c name]) asArray) to equal: #('Travail').
    (self expect: (self shows: 'novembre 2026')) to beTrue.
    (self expect: ((app planner occurrencesOn: (Date fromString: '2026-11-13')) collect: [:o | o title]) asArray) to equal: #('Relire' 'Revue' 'Réunion').
    (self expect: app statusRight) to equal: 'mercredi 11 novembre 2026 · Travail · tâches'
  ]
  testViewsSwitchTheContent [
    self key: $6.
    (self expect: app plannerView mode) to equal: #week.
    self key: $1.
    (self expect: app contentView) to beIdenticalTo: app list.
    (self expect: (self shows: 'Relire')) to beTrue.
    self key: $8.
    (self expect: app plannerView mode) to equal: #list.
    (self expect: (self shows: '10:00–11:00  Réunion · Travail')) to beTrue
  ]
  testMoveResizeUndoRedo [
    | e |
    self selectReunion.
    (self expect: app selectedOccurrence title) to equal: 'Réunion'.
    self key: $>.
    e := self work events first.
    (self expect: e start displayString) to equal: '2026-11-13 10:15'.
    (self expect: (self saved indexOfSubstring: '10:15')) to beGreaterThan: 0.
    (self expect: app selectedOccurrence title) to equal: 'Réunion'.
    self key: $+.
    (self expect: self work events first duration) to equal: 75 minutes.
    desktop handleEvent: (self ctrl: $z).
    (self expect: self work events first duration) to equal: 1 hour.
    desktop handleEvent: (self ctrl: $z).
    (self expect: self work events first start displayString) to equal: '2026-11-13 10:00'.
    (self expect: (self saved indexOfSubstring: '10:00')) to beGreaterThan: 0.
    desktop handleEvent: (self ctrl: $y).
    (self expect: self work events first start displayString) to equal: '2026-11-13 10:15'
  ]
  testDeleteAndUndo [
    self selectReunion.
    desktop handleEvent: Key delete.
    (self expect: self work size) to equal: 1.
    desktop handleEvent: (self ctrl: $z).
    (self expect: self work size) to equal: 2
  ]
  testFormCreatesAndEditsEvents [
    | v e |
    self onFriday.
    v := (app formFor: nil title: 'x') values.
    (self expect: (v at: #start)) to equal: '2026-11-13 09:00'.
    (self expect: (v at: #calendar)) to equal: 'Travail'.
    v at: #title put: 'Dentiste'; at: #duration put: '45 min'; at: #location put: 'Rue Haute'; at: #repeat put: 'chaque semaine'; at: #remind put: '15'.
    app applyForm: v to: nil.
    e := self work events last.
    (self expect: {e title. e duration. e location. e recurrence frequency. e alarm}) to equal: {'Dentiste'. 45 minutes. 'Rue Haute'. #week. 15 minutes}.
    (self expect: app selectedOccurrence title) to equal: 'Dentiste'.
    (self expect: (self saved indexOfSubstring: 'Dentiste')) to beGreaterThan: 0.
    v := (app formFor: e title: 'x') values.
    (self expect: (v at: #duration)) to equal: '45 min'.
    (self expect: (v at: #repeat)) to equal: 'chaque semaine'.
    v at: #allDay put: true; at: #start put: '2026-11-20'; at: #duration put: '2 j'; at: #repeat put: 'aucune'.
    app applyForm: v to: e.
    (self expect: {e isAllDay. e duration. e recurrence. e start date isoString}) to equal: {true. 2 days. nil. '2026-11-20'}.
    "un texte invalide ne change rien"
    v at: #duration put: 'longtemps'.
    app applyForm: v to: e.
    (self expect: e duration) to equal: 2 days
  ]
  testFormCreatesAllDayEvent [
    | v e |
    self onFriday.
    v := (app formFor: nil title: 'x') values.
    "une date et heure donne son jour"
    v at: #title put: 'Congé'; at: #allDay put: true; at: #start put: '2026-11-23 14:00'; at: #duration put: '1 j'.
    app applyForm: v to: nil.
    e := self work events last.
    (self expect: {e title. e isAllDay. e start date isoString. e start time asSeconds}) to equal: {'Congé'. true. '2026-11-23'. 0}
  ]
  testMoveToAnotherCalendar [
    | v sport |
    sport := app addCalendarNamed: 'Sport'.
    (self expect: sport color) to equal: #blue.
    (self expect: (Fs exists: dir , '/Sport.st')) to beTrue.
    self selectReunion.
    v := (app formFor: app selectedEvent title: 'x') values.
    v at: #calendar put: 'Sport'.
    app applyForm: v to: app selectedEvent.
    (self expect: self work size) to equal: 1.
    (self expect: (sport events collect: [:e | e title]) asArray) to equal: #('Réunion')
  ]
  testHideSearchAndReload [
    app toggleCalendar: self work.
    (self expect: (app planner occurrencesOn: (Date fromString: '2026-11-13')) size) to equal: 1.
    app toggleCalendar: self work.
    app showResultsFor: 'réu'.
    desktop handleEvent: Key enter.
    (self expect: app selectedOccurrence title) to equal: 'Réunion'.
    Fs write: dir , '/Autre.st' with: (EventCalendar named: 'Autre') dslString.
    self key: $r.
    (self expect: (app planner calendars collect: [:c | c name]) asArray) to equal: #('Autre' 'Travail')
  ]
  testImportIcsAndExports [
    | c |
    Fs write: '/club.ics' with: (EventCalendar named: 'Club' do: [:x | x event: 'Match' at: '2026-11-14 15:00' for: 2 hours]) asICalendar.
    Fs write: '/sans-nom.ics' with: 'BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART:20261115
END:VEVENT
END:VCALENDAR'.
    c := app importCalendarFile: '/club.ics'.
    (self expect: c name) to equal: 'Club'.
    (self expect: (Fs exists: dir , '/Club.st')) to beTrue.
    (self expect: (app importCalendarFile: '/sans-nom.ics') name) to equal: 'sans-nom'.
    (self expect: (app importCalendarFile: '/club.ics')) to beNil.
    app write: c asICalendar to: '/club2.ics'.
    (self expect: (EventCalendar fromICalendar: (Fs read: '/club2.ics')) events first title) to equal: 'Match'.
    self onFriday.
    app write: (PlannerHtml month: app plannerView date of: app planner) to: '/m.html'.
    (self expect: ((Fs read: '/m.html') indexOfSubstring: 'Match')) to beGreaterThan: 0
  ]
  testEnterOnATaskOpensItsOutline [
    | t |
    self onFriday.
    desktop handleEvent: Key tab.
    (self expect: app selectedOccurrence isTask) to beTrue.
    desktop handleEvent: Key enter.
    t := OutlineTool openTools last.
    (self expect: t path) to equal: '/plans/p.st'.
    desktop close: t window
  ]
]

"--- étape 6 : la commande agenda des shells"
TestCase subclass: AgendaCommandTest [
  | dir |
  setUp [
    dir := AgendaTool calendarDirectory.
    self cleanUp.
    PlanBase ensureDirectory: dir.
    (EventCalendar named: 'Travail' do: [:x | x event: 'Réunion' at: '2026-11-13 10:00' for: 1 hour]) saveTo: dir , '/Travail.st'
  ]
  tearDown [ self cleanUp ]
  cleanUp [ (Fs exists: dir) ifTrue: [(Fs names: dir) do: [:n | Fs unlink: dir , '/' , n]] ]
  testCalendarsEventsOnAdd [
    | a |
    a := AgendaCommand new.
    (self expect: (a calendars collect: [:c | c name]) asArray) to equal: #('Travail').
    (self expect: (a events collect: [:o | o title]) asArray) to equal: #('Réunion').
    (self expect: ((a on: '2026-11-13') collect: [:o | o title]) asArray) to equal: #('Réunion').
    (self expect: (a on: '2026-11-14') isEmpty) to beTrue.
    a add: 'Dentiste' at: '2026-11-14 08:00' for: 30 minutes.
    (self expect: ((a on: '2026-11-14') collect: [:o | o title]) asArray) to equal: #('Dentiste').
    (self expect: [a on: 'demain']) to raise: CalendarError
  ]
]

"--- étape 7 : rappels (Reminders, 99-planner.st ; AgendaTool checkReminders)"
TestCase subclass: RemindersTest [
  | now cal r |
  setUp [
    cal := EventCalendar named: 'Travail' do: [:c |
      (c event: 'Réunion' at: '2026-11-11 10:00' for: 1 hour) remind: 15 minutes; location: 'Salle 2'.
      (c event: 'Café' at: '2026-11-11 08:00' for: 15 minutes) every: #day; remind: 5 minutes.
      c event: 'Sans rappel' at: '2026-11-11 09:30' for: 1 hour].
    now := DateTime fromString: '2026-11-11 09:00'.
    r := Reminders on: (Planner calendars: {cal}).
    r clock: [now]
  ]
  at: aString [ now := DateTime fromString: aString. ^(r check collect: [:o | o title]) asArray ]
  testFiresOnceAtItsTime [
    (self expect: r check) to equal: #().
    (self expect: (self at: '2026-11-11 09:44')) to equal: #().
    (self expect: (self at: '2026-11-11 09:46')) to equal: #('Réunion').
    (self expect: (self at: '2026-11-11 09:50')) to equal: #()
  ]
  testRecurringFiresEachDay [
    (self expect: (self at: '2026-11-12 07:55')) to equal: #('Réunion' 'Café').
    (self expect: (self at: '2026-11-13 07:56')) to equal: #('Café')
  ]
  testSnooze [
    | o |
    now := DateTime fromString: '2026-11-11 09:45'.
    o := r check first.
    r snooze: o for: 5 minutes.
    (self expect: r pending) to equal: 1.
    (self expect: (self at: '2026-11-11 09:49')) to equal: #().
    (self expect: (self at: '2026-11-11 09:50')) to equal: #('Réunion').
    (self expect: r pending) to equal: 0
  ]
  testMessage [
    now := DateTime fromString: '2026-11-11 09:45'.
    (self expect: (r messageFor: r check first)) to equal: '10:00 Réunion (dans 15 min) · Salle 2'
  ]
  testPastAlarmsAreNotReplayed [
    now := DateTime fromString: '2026-11-11 11:00'.
    r := Reminders on: (Planner calendars: {cal}).
    r clock: [now].
    (self expect: r check) to equal: #()
  ]
  testDefaultClockFollowsTheVirtualClock [
    | q t0 |
    q := Reminders on: (Planner calendars: {cal}).
    t0 := q now.
    (Delay forMilliseconds: 2000) wait.
    (self expect: (q now - t0) asSeconds) to beAtLeast: 2
  ]
]

TestCase subclass: AgendaReminderToolTest [
  | screen desktop app dir now |
  setUp [
    dir := AgendaTool calendarDirectory.
    self cleanUp.
    PlanBase ensureDirectory: dir.
    (EventCalendar named: 'Travail' do: [:x |
      (x event: 'Réunion' at: '2026-11-11 10:00' for: 1 hour) remind: 15 minutes]) saveTo: dir , '/Travail.st'.
    screen := Screen width: 120 height: 40.
    desktop := Desktop on: screen.
    app := AgendaTool openIn: desktop directory: '/'.
    now := DateTime fromString: '2026-11-11 09:00'.
    app reminders clock: [now]
  ]
  tearDown [ app quit. self cleanUp ]
  cleanUp [ (Fs exists: dir) ifTrue: [(Fs names: dir) do: [:n | Fs unlink: dir , '/' , n]] ]
  testNotifiesAndSnoozes [
    (self expect: app checkReminders) to equal: #().
    now := DateTime fromString: '2026-11-11 09:46'.
    (self expect: app checkReminders size) to equal: 1.
    (self expect: (desktop toasts anySatisfy: [:t | t printString includesSubstring: '10:00 Réunion'])) to beTrue.
    "le dialogue : Entrée choisit Reporter"
    desktop handleEvent: Key enter.
    (self expect: app reminders pending) to equal: 1
  ]
]

"--- étape 8 : iCalendar et HTML (99-calendarics.st)"
TestCase subclass: ICalendarTest [
  crlf [ ^String with: (Character value: 13) with: (Character value: 10) ]
  lines: aString [ ^(ICalendar unfold: aString) asArray ]
  testWrite [
    | t ls |
    t := CalendarDslTest new sample asICalendar.
    ls := self lines: t.
    (self expect: ls first) to equal: 'BEGIN:VCALENDAR'.
    (self expect: (ls includes: 'X-WR-CALNAME:Travail')) to beTrue.
    (self expect: (ls includes: 'SUMMARY:Réunion')) to beTrue.
    (self expect: (ls includes: 'DTSTART:20261217T090000Z')) to beTrue.
    (self expect: (ls includes: 'DTEND:20261217T103000Z')) to beTrue.
    (self expect: (ls includes: 'DTSTART;VALUE=DATE:20261228')) to beTrue.
    (self expect: (ls includes: 'DTEND;VALUE=DATE:20270102')) to beTrue.
    (self expect: (ls includes: 'RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;UNTIL=20270630')) to beTrue.
    (self expect: (ls includes: 'EXDATE:20261216T083000Z')) to beTrue.
    (self expect: (ls includes: 'DESCRIPTION:Dire ''bonjour''')) to beTrue.
    (self expect: (ls includes: 'TRIGGER:-PT10M')) to beTrue.
    (self expect: (ls includes: 'UID:abc@ici')) to beTrue.
    (self expect: ((t splitOn: (Character value: 10)) allSatisfy: [:l | l isEmpty or: [l last value = 13]])) to beTrue
  ]
  testEscapeAndFold [
    | c t |
    c := EventCalendar named: 'X' do: [:x |
      (x event: 'a;b,c\d' on: '2026-01-01') notes: 'ligne 1
ligne 2 ' , (String new: 100 withAll: $é)].
    t := c asICalendar.
    (self expect: ((t splitOn: (Character value: 10)) allSatisfy: [:l | l size <= 76])) to beTrue.
    (self expect: ((self lines: t) includes: 'SUMMARY:a\;b\,c\\d')) to beTrue.
    (self expect: (EventCalendar fromICalendar: t) events first notes) to equal: c events first notes.
    (self expect: (EventCalendar fromICalendar: t) events first title) to equal: 'a;b,c\d'
  ]
  testRoundTrip [
    | c d |
    c := CalendarDslTest new sample.
    d := EventCalendar fromICalendar: c asICalendar.
    (self expect: d name) to equal: 'Travail'.
    (self expect: d asICalendar) to equal: c asICalendar.
    (self expect: (d occurrencesFrom: (Date fromString: '2026-12-01') to: (Date fromString: '2027-01-31')) size)
      to equal: (c occurrencesFrom: (Date fromString: '2026-12-01') to: (Date fromString: '2027-01-31')) size
  ]
  testReadOtherForms [
    | c e |
    c := EventCalendar fromICalendar: 'BEGIN:VCALENDAR
BEGIN:VEVENT
SUMMARY:Long titre
  qui continue
DTSTART;TZID=Europe/Paris:20261217T100000
DURATION:PT1H30M
RRULE:FREQ=MONTHLY;BYMONTHDAY=17;COUNT=3
BEGIN:VALARM
TRIGGER:-P1D
END:VALARM
END:VEVENT
BEGIN:VEVENT
DTSTART:20261218
END:VEVENT
BEGIN:VTODO
SUMMARY:ignoré
END:VTODO
END:VCALENDAR
'.
    e := c events first.
    (self expect: e title) to equal: 'Long titre qui continue'.
    (self expect: e start displayString) to equal: '2026-12-17 10:00'.
    (self expect: e duration) to equal: 90 minutes.
    (self expect: e recurrence count) to equal: 3.
    (self expect: e alarm) to equal: 1 day.
    (self expect: c events last isAllDay) to beTrue.
    (self expect: c size) to equal: 2
  ]
  testRefused [
    #('BEGIN:VCALENDAR
BEGIN:VEVENT
END:VEVENT
END:VCALENDAR'
      'BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART:2026XX17T100000Z
END:VEVENT
END:VCALENDAR'
      'BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART:20261217T100000Z
DURATION:PXYZ
END:VEVENT
END:VCALENDAR'
      'BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART:20261217
DTEND:20261217T100000Z
END:VEVENT
END:VCALENDAR'
      'BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART:20261217
END:VCALENDAR'
      'END:VEVENT'
      'BEGIN:VCALENDAR
BEGIN:VEVENT
DTSTART:20261217T100000Z
RRULE:FREQ=DAILY;INTERVAL=0
END:VEVENT
END:VCALENDAR') do: [:t |
      (self expect: [EventCalendar fromICalendar: t]) to raise: CalendarError]
  ]
  testHtml [
    | p h |
    p := PlannerTest new setUp; planner.
    (p calendars first event: '<script>' on: '2026-11-20') location: 'A & B'.
    h := PlannerHtml month: (Date fromString: '2026-11-13') of: p.
    (self expect: (h indexOfSubstring: '<h1>novembre 2026</h1>')) to beGreaterThan: 0.
    (self expect: (h indexOfSubstring: '&lt;script&gt;')) to beGreaterThan: 0.
    (self expect: (h indexOfSubstring: '<script>')) to equal: 0.
    (self expect: (h indexOfSubstring: 'A &amp; B')) to beGreaterThan: 0.
    (self expect: (h indexOfSubstring: '10:00 Réunion')) to beGreaterThan: 0.
    (self expect: (h indexOfSubstring: '⚑ Relire')) to beGreaterThan: 0
  ]
]
