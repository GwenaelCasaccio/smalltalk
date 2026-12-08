"Dates (étape 3 des plans) : Date = jour du calendrier grégorien proleptique, compté en jours
 depuis le 1970-01-01 (immuable ; Magnitude). Heure murale par l'op système TIME (43) :
 Fs wallClock → Array (secondes UTC depuis 1970, microsecondes, décalage local en secondes) ;
 MemFs : heure fixe (2026-11-11 08:00 UTC, décalage 1 h). Conversions par les algorithmes
 « days from civil » / « civil from days » (H. Hinnant), divisions entières par défaut (//).
 Typé (pragmas <args:returns:>, classTypes) : TypeChecker checkClass: Date ne signale rien."

String extend [
  "morceaux entre les occurrences de aCharacter (morceaux vides compris)"
  splitOn: aCharacter [ <args: #('Character') returns: 'OrderedCollection<String>'>
    | parts start |
    parts := OrderedCollection new.
    start := 1.
    1 to: self size do: [:i |
      (self at: i) = aCharacter ifTrue: [parts add: (self copyFrom: start to: i - 1). start := i + 1]].
    parts add: (self copyFrom: start to: self size).
    ^parts
  ]
  "entier éventuellement précédé de -, nil sinon"
  asSignedInteger [ <returns: 'Integer | nil'>
    | n |
    self isEmpty ifTrue: [^nil].
    (self at: 1) = $- ifFalse: [^self asInteger].
    n := (self copyFrom: 2 to: self size) asInteger.
    ^n isNil ifTrue: [nil] ifFalse: [n negated]
  ]
]

Magnitude subclass: Date [
  | days |
  "types (vérificateur : 84-typesverify.st) ; les méthodes portent les leurs dans des pragmas"
  Date class >> classTypes [ <ivar: #days type: 'Integer'> ]
  DayNames := #('lundi' 'mardi' 'mercredi' 'jeudi' 'vendredi' 'samedi' 'dimanche').
  MonthNames := #('janvier' 'février' 'mars' 'avril' 'mai' 'juin' 'juillet' 'août' 'septembre'
    'octobre' 'novembre' 'décembre').

  "--- création"
  Date class >> fromDays: n [ <args: #('Integer') returns: 'Date'> ^self basicNew setDays: n ]
  Date class >> year: y month: m day: d [ <args: #('Integer' 'Integer' 'Integer') returns: 'Date'>
    (m isInteger and: [m between: 1 and: 12]) ifFalse: [^self error: 'bad month ' , m printString].
    (d isInteger and: [d between: 1 and: (self daysInMonth: m year: y)])
      ifFalse: [^self error: 'bad day ' , d printString , ' for ' , y printString , '-' , m printString].
    ^self fromDays: (self daysFromYear: y month: m day: d)
  ]
  "aujourd'hui, en heure locale"
  Date class >> today [ <returns: 'Date'> ^self fromDays: Fs localSeconds // 86400 ]
  "AAAA-MM-JJ (année éventuellement négative) ; nil si le texte n'est pas une date valide"
  Date class >> fromString: aString [ <args: #('String') returns: 'Date | nil'>
    | s neg parts y m d |
    s := aString trimSeparators.
    neg := s notEmpty and: [(s at: 1) = $-].
    neg ifTrue: [s := s copyFrom: 2 to: s size].
    (s count: [:c | c = $-]) = 2 ifFalse: [^nil].
    parts := s splitOn: $-.
    parts size = 3 ifFalse: [^nil].
    y := (parts at: 1) asInteger. m := (parts at: 2) asInteger. d := (parts at: 3) asInteger.
    (y isNil or: [m isNil or: [d isNil]]) ifTrue: [^nil].
    neg ifTrue: [y := y negated].
    (m between: 1 and: 12) ifFalse: [^nil].
    (d between: 1 and: (self daysInMonth: m year: y)) ifFalse: [^nil].
    ^self year: y month: m day: d
  ]
  Date class >> isLeapYear: y [ <args: #('Integer') returns: 'Boolean'> ^(y \\ 4 = 0 and: [y \\ 100 ~= 0]) or: [y \\ 400 = 0] ]
  Date class >> daysInMonth: m year: y [ <args: #('Integer' 'Integer') returns: 'Integer'>
    m = 2 ifTrue: [^(self isLeapYear: y) ifTrue: [29] ifFalse: [28]].
    ^#(31 28 31 30 31 30 31 31 30 31 30 31) at: m
  ]
  Date class >> dayNames [ <returns: 'Array<String>'> ^DayNames ]
  Date class >> dayNames: anArray [ <args: #('Array<String>')> DayNames := anArray ]
  Date class >> monthNames [ <returns: 'Array<String>'> ^MonthNames ]
  Date class >> monthNames: anArray [ <args: #('Array<String>')> MonthNames := anArray ]
  "jours depuis 1970-01-01"
  Date class >> daysFromYear: y0 month: m day: d [ <args: #('Integer' 'Integer' 'Integer') returns: 'Integer'>
    | y era yoe doy doe |
    y := m <= 2 ifTrue: [y0 - 1] ifFalse: [y0].
    era := y // 400.
    yoe := y - (era * 400).
    doy := (153 * (m > 2 ifTrue: [m - 3] ifFalse: [m + 9]) + 2) // 5 + d - 1.
    doe := yoe * 365 + (yoe // 4) - (yoe // 100) + doy.
    ^era * 146097 + doe - 719468
  ]

  setDays: n [ <args: #('Integer') returns: 'self'> days := n ]
  days [ <returns: 'Integer'> ^days ]

  "--- calendrier : #(année mois jour)"
  civil [ <returns: 'Array<Integer>'>
    | z era doe yoe y doy mp d m |
    z := days + 719468.
    era := z // 146097.
    doe := z - (era * 146097).
    yoe := (doe - (doe // 1460) + (doe // 36524) - (doe // 146096)) // 365.
    y := yoe + (era * 400).
    doy := doe - (365 * yoe + (yoe // 4) - (yoe // 100)).
    mp := (5 * doy + 2) // 153.
    d := doy - ((153 * mp + 2) // 5) + 1.
    m := mp < 10 ifTrue: [mp + 3] ifFalse: [mp - 9].
    ^Array with: (m <= 2 ifTrue: [y + 1] ifFalse: [y]) with: m with: d
  ]
  year [ <returns: 'Integer'> ^self civil at: 1 ]
  month [ <returns: 'Integer'> ^self civil at: 2 ]
  day [ <returns: 'Integer'> ^self civil at: 3 ]
  "1 = lundi … 7 = dimanche (le 1970-01-01 était un jeudi)"
  dayOfWeek [ <returns: 'Integer'> ^(days + 3) \\ 7 + 1 ]
  dayName [ <returns: 'String'> ^DayNames at: self dayOfWeek ]
  monthName [ <returns: 'String'> ^MonthNames at: self month ]
  dayOfYear [ <returns: 'Integer'> ^days - (Date daysFromYear: self year month: 1 day: 1) + 1 ]
  isLeapYear [ <returns: 'Boolean'> ^Date isLeapYear: self year ]
  daysInMonth [ <returns: 'Integer'> | c | c := self civil. ^Date daysInMonth: (c at: 2) year: (c at: 1) ]
  isWeekend [ <returns: 'Boolean'> ^self dayOfWeek >= 6 ]
  isToday [ <returns: 'Boolean'> ^self = Date today ]

  "--- arithmétique"
  addDays: n [ <args: #('Integer') returns: 'Date'> ^Date fromDays: days + n ]
  + n [ <args: #('Integer') returns: 'Date'> ^self addDays: n ]
  "date moins un nombre de jours, ou nombre de jours entre deux dates"
  - other [ <args: #('Date | Integer') returns: 'Integer | Date'> ^(other isKindOf: Date) ifTrue: [days - other days] ifFalse: [self addDays: other negated] ]
  addWeeks: n [ <args: #('Integer') returns: 'Date'> ^self addDays: n * 7 ]
  "mois et années : le jour est ramené au dernier jour du mois si besoin (31 janv. + 1 mois = 28/29 févr.)"
  addMonths: n [ <args: #('Integer') returns: 'Date'>
    | c total y m |
    c := self civil.
    total := (c at: 1) * 12 + (c at: 2) - 1 + n.
    y := total // 12.
    m := total \\ 12 + 1.
    ^Date year: y month: m day: ((c at: 3) min: (Date daysInMonth: m year: y))
  ]
  addYears: n [ <args: #('Integer') returns: 'Date'> ^self addMonths: n * 12 ]
  daysUntil: aDate [ <args: #('Date') returns: 'Integer'> ^aDate days - days ]
  firstOfMonth [ <returns: 'Date'> | c | c := self civil. ^Date year: (c at: 1) month: (c at: 2) day: 1 ]
  lastOfMonth [ <returns: 'Date'> ^self firstOfMonth addDays: self daysInMonth - 1 ]
  "lundi de la semaine"
  startOfWeek [ <returns: 'Date'> ^self addDays: 1 - self dayOfWeek ]

  "--- comparaison"
  < other [ <args: #('Date') returns: 'Boolean'> ^days < other days ]
  = other [ <args: #('any') returns: 'Boolean'> ^(other isKindOf: Date) and: [days = other days] ]
  hash [ <returns: 'Integer'> ^days hash ]

  "--- affichage : AAAA-MM-JJ"
  isoString [ <returns: 'String'>
    | c s |
    c := self civil.
    s := WriteStream on: (String new: 12).
    (c at: 1) < 0 ifTrue: [s nextPut: $-].
    s nextPutAll: (self pad: (c at: 1) abs to: 4); nextPut: $-;
      nextPutAll: (self pad: (c at: 2) to: 2); nextPut: $-;
      nextPutAll: (self pad: (c at: 3) to: 2).
    ^s contents
  ]
  pad: n to: width [ <args: #('Integer' 'Integer') returns: 'String'>
    | t |
    t := n printString.
    ^t size >= width ifTrue: [t] ifFalse: [(String new: width - t size withAll: $0) , t]
  ]
  "« mercredi 11 novembre 2026 »"
  longString [ <returns: 'String'> ^self dayName , ' ' , self day printString , ' ' , self monthName , ' ' , self year printString ]
  printOn: aStream [ <args: #('Stream')> aStream nextPutAll: self isoString ]
  displayString [ <returns: 'String'> ^self isoString ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Fs Magnitude OrderedCollection String WriteStream"
