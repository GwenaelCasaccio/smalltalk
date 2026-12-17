"Heures et instants (agenda, étape 1) : à côté de Date (86-date.st), immuables, Magnitude.
 - Duration : durée en secondes (négative possible) ; 90 minutes, 2 hours, 1 day, 3 weeks
   (Number>>seconds minutes hours days weeks et leurs singuliers) ; + - * // ; dslString écrit la
   forme la plus courte (« 90 minutes », « 1 hour »), relue par le lecteur de l'agenda.
 - Time : heure du jour (secondes depuis minuit, 0 à 86399) ; hour:minute:, fromString: '10:30'
   (ou '10:30:15'), now ; + d'une durée : modulo un jour.
 - DateTime : instant = secondes locales depuis 1970 et décalage fixe en secondes (celui de
   l'heure murale par défaut : Fs wallClock) ; date, time ; fromString: '2026-12-17 10:00'
   (T ou espace, secondes facultatives, Z ou ±HH:MM facultatifs) ; + - avec une durée ;
   DateTime - DateTime = Duration ; égalité et ordre sur l'instant (UTC). Pas de fuseau nommé ni
   d'heure d'été : un décalage fixe (choix de l'agenda, docs/agenda.md).
 Sous MemFs l'heure murale est fixe (2026-11-11 08:00 UTC, décalage 1 h)."

Magnitude subclass: Duration [
  | seconds |
  Duration class >> seconds: n [ ^self basicNew setSeconds: n ]
  Duration class >> minutes: n [ ^self seconds: n * 60 ]
  Duration class >> hours: n [ ^self seconds: n * 3600 ]
  Duration class >> days: n [ ^self seconds: n * 86400 ]
  Duration class >> weeks: n [ ^self seconds: n * 604800 ]
  Duration class >> zero [ ^self seconds: 0 ]
  "unités de dslString, de la plus grande à la plus petite : #(secondes singulier pluriel)"
  Duration class >> units [ ^#(#(604800 'week' 'weeks') #(86400 'day' 'days') #(3600 'hour' 'hours') #(60 'minute' 'minutes') #(1 'second' 'seconds')) ]
  "texte d'une durée : « 90 » (minutes), « 1h30 », « 1 h 30 », « 2h », « 45 min », « 2 j »,
   « 90 minutes », « 2 days », « 1 hour » ; nil si le texte n'en est pas une"
  Duration class >> fromString: aString [
    | s parts n unit h k |
    s := aString trimSeparators.
    s isEmpty ifTrue: [^nil].
    (s allSatisfy: [:c | c isDigit]) ifTrue: [^s size <= 9 ifTrue: [self minutes: s asInteger] ifFalse: [nil]].
    "1h30, 1 h 30, 2h"
    k := s indexOf: $h.
    (k > 1 and: [((s copyFrom: 1 to: k - 1) trimSeparators allSatisfy: [:c | c isDigit])
        and: [((s copyFrom: k + 1 to: s size) trimSeparators allSatisfy: [:c | c isDigit])]]) ifTrue: [
      h := (s copyFrom: 1 to: k - 1) trimSeparators.
      n := (s copyFrom: k + 1 to: s size) trimSeparators.
      (h isEmpty or: [h size > 6 or: [n size > 2]]) ifTrue: [^nil].
      ^self seconds: (h asInteger ifNil: [^nil]) * 3600 + ((n isEmpty ifTrue: [0] ifFalse: [n asInteger ifNil: [^nil]]) * 60)].
    parts := s substrings.
    parts size = 2 ifFalse: [^nil].
    n := parts first.
    ((n allSatisfy: [:c | c isDigit]) and: [n size between: 1 and: 9]) ifFalse: [^nil].
    n := n asInteger ifNil: [^nil].
    unit := parts last.
    (#('min' 'minute' 'minutes' 'mn') includes: unit) ifTrue: [^self minutes: n].
    (#('h' 'hour' 'hours' 'heure' 'heures') includes: unit) ifTrue: [^self hours: n].
    (#('j' 'd' 'day' 'days' 'jour' 'jours') includes: unit) ifTrue: [^self days: n].
    (#('week' 'weeks' 'semaine' 'semaines') includes: unit) ifTrue: [^self weeks: n].
    (#('s' 'second' 'seconds' 'seconde' 'secondes') includes: unit) ifTrue: [^self seconds: n].
    ^nil
  ]
  setSeconds: n [
    n isInteger ifFalse: [^self error: 'Duration: integer seconds expected'].
    seconds := n
  ]
  asSeconds [ ^seconds ]
  asMinutes [ ^seconds // 60 ]
  asHours [ ^seconds // 3600 ]
  asDays [ ^seconds // 86400 ]
  "parties : jours, heures (0-23), minutes (0-59), secondes (0-59) d'une durée positive"
  days [ ^seconds abs // 86400 ]
  hours [ ^seconds abs \\ 86400 // 3600 ]
  minutes [ ^seconds abs \\ 3600 // 60 ]
  seconds [ ^seconds abs \\ 60 ]
  isZero [ ^seconds = 0 ]
  negative [ ^seconds < 0 ]
  abs [ ^Duration seconds: seconds abs ]
  negated [ ^Duration seconds: seconds negated ]
  + other [
    (other isKindOf: Duration) ifTrue: [^Duration seconds: seconds + other asSeconds].
    "durée + instant ou heure"
    ^other + self
  ]
  - other [ ^Duration seconds: seconds - other asSeconds ]
  * n [ ^Duration seconds: (seconds * n) truncated ]
  "durée // durée : nombre entier de fois ; durée // n : durée"
  // other [ ^(other isKindOf: Duration) ifTrue: [seconds // other asSeconds] ifFalse: [Duration seconds: seconds // other] ]
  < other [ ^seconds < other asSeconds ]
  = other [ ^(other isKindOf: Duration) and: [seconds = other asSeconds] ]
  hash [ ^seconds hash ]
  "« 90 minutes », « 1 hour », « -2 days » : relu par CalendarReader (et évaluable)"
  dslString [
    | u n |
    seconds = 0 ifTrue: [^'0 minutes'].
    u := Duration units detect: [:x | seconds \\ (x at: 1) = 0].
    n := seconds // (u at: 1).
    ^n printString , ' ' , (n abs = 1 ifTrue: [u at: 2] ifFalse: [u at: 3])
  ]
  "« 1 h 30 », « 45 min », « 2 j », « 1 j 2 h », « 30 s »"
  displayString [
    | s parts |
    seconds = 0 ifTrue: [^'0 min'].
    s := WriteStream on: (String new: 16).
    seconds < 0 ifTrue: [s nextPut: $-].
    parts := OrderedCollection new.
    self days > 0 ifTrue: [parts add: self days printString , ' j'].
    self hours > 0 ifTrue: [
      parts add: self hours printString , ' h' ,
        ((self minutes > 0 and: [self days = 0]) ifTrue: [' ' , (Time pad: self minutes)] ifFalse: [''])].
    (self minutes > 0 and: [self hours = 0 or: [self days > 0]]) ifTrue: [parts add: self minutes printString , ' min'].
    (self seconds > 0 and: [parts isEmpty]) ifTrue: [parts add: self seconds printString , ' s'].
    parts do: [:p | s nextPutAll: p] separatedBy: [s space].
    ^s contents
  ]
  printOn: aStream [ aStream nextPutAll: self dslString ]
]

Number extend [
  seconds [ ^Duration seconds: self ]
  second [ ^Duration seconds: self ]
  minutes [ ^Duration minutes: self ]
  minute [ ^Duration minutes: self ]
  hours [ ^Duration hours: self ]
  hour [ ^Duration hours: self ]
  days [ ^Duration days: self ]
  day [ ^Duration days: self ]
  weeks [ ^Duration weeks: self ]
  week [ ^Duration weeks: self ]
]

Magnitude subclass: Time [
  | seconds |
  Time class >> fromSeconds: n [ ^self basicNew setSeconds: n \\ 86400 ]
  Time class >> hour: h minute: m [ ^self hour: h minute: m second: 0 ]
  Time class >> hour: h minute: m second: s [
    ((h isInteger and: [h between: 0 and: 23]) and: [(m isInteger and: [m between: 0 and: 59]) and: [s isInteger and: [s between: 0 and: 59]]])
      ifFalse: [^self error: 'bad time ' , h printString , ':' , m printString , ':' , s printString].
    ^self fromSeconds: h * 3600 + (m * 60) + s
  ]
  Time class >> midnight [ ^self fromSeconds: 0 ]
  Time class >> noon [ ^self fromSeconds: 43200 ]
  "heure locale"
  Time class >> now [ ^DateTime now time ]
  "HH:MM ou HH:MM:SS (heure sur un ou deux chiffres) ; nil si le texte n'est pas une heure valide"
  Time class >> fromString: aString [
    | parts n |
    parts := aString trimSeparators splitOn: $:.
    (parts size between: 2 and: 3) ifFalse: [^nil].
    n := parts collect: [:p | (p notEmpty and: [p size <= 2 and: [p allSatisfy: [:c | c isDigit]]]) ifTrue: [p asInteger ifNil: [^nil]] ifFalse: [^nil]].
    ((parts at: 2) size = 2 and: [parts size = 2 or: [(parts at: 3) size = 2]]) ifFalse: [^nil].
    ((n at: 1) <= 23 and: [(n at: 2) <= 59 and: [n size = 2 or: [(n at: 3) <= 59]]]) ifFalse: [^nil].
    ^self hour: (n at: 1) minute: (n at: 2) second: (n size = 3 ifTrue: [n at: 3] ifFalse: [0])
  ]
  "nombre sur deux chiffres"
  Time class >> pad: n [ ^n < 10 ifTrue: ['0' , n printString] ifFalse: [n printString] ]
  setSeconds: n [ seconds := n ]
  asSeconds [ ^seconds ]
  hour [ ^seconds // 3600 ]
  minute [ ^seconds \\ 3600 // 60 ]
  second [ ^seconds \\ 60 ]
  "minutes depuis minuit"
  minutesOfDay [ ^seconds // 60 ]
  "heure + durée (modulo un jour)"
  + aDuration [ ^Time fromSeconds: seconds + aDuration asSeconds ]
  "heure - durée, ou durée entre deux heures du même jour"
  - other [ ^(other isKindOf: Time) ifTrue: [Duration seconds: seconds - other asSeconds] ifFalse: [Time fromSeconds: seconds - other asSeconds] ]
  < other [ ^seconds < other asSeconds ]
  = other [ ^(other isKindOf: Time) and: [seconds = other asSeconds] ]
  hash [ ^seconds hash ]
  "HH:MM, ou HH:MM:SS si les secondes ne sont pas nulles"
  isoString [
    ^(Time pad: self hour) , ':' , (Time pad: self minute) ,
      (self second = 0 ifTrue: [''] ifFalse: [':' , (Time pad: self second)])
  ]
  displayString [ ^self isoString ]
  printOn: aStream [ aStream nextPutAll: self isoString ]
]

Magnitude subclass: DateTime [
  | seconds offset |
  "décalage local de l'heure murale (secondes)"
  DateTime class >> localOffset [ ^self wallClock at: 3 ]
  "seul accès à l'heure murale : #(secondes UTC, microsecondes, décalage)"
  DateTime class >> wallClock [ ^Fs wallClock ]
  "secondes locales depuis 1970, décalage"
  DateTime class >> localSeconds: n offset: off [ ^self basicNew setSeconds: n offset: off ]
  "secondes UTC depuis 1970, décalage"
  DateTime class >> unixSeconds: n offset: off [ ^self localSeconds: n + off offset: off ]
  DateTime class >> now [ | w | w := self wallClock. ^self unixSeconds: (w at: 1) offset: (w at: 3) ]
  DateTime class >> date: aDate time: aTime offset: off [ ^self localSeconds: aDate days * 86400 + aTime asSeconds offset: off ]
  DateTime class >> date: aDate time: aTime [ ^self date: aDate time: aTime offset: self localOffset ]
  DateTime class >> year: y month: mo day: d hour: h minute: mi [
    ^self date: (Date year: y month: mo day: d) time: (Time hour: h minute: mi)
  ]
  "AAAA-MM-JJ, puis T ou espace et HH:MM[:SS], puis Z ou ±HH:MM facultatifs (sinon le décalage
   local) ; une date seule vaut minuit ; nil si le texte n'est pas valide"
  DateTime class >> fromString: aString [
    | s i date rest time off |
    s := aString trimSeparators.
    i := s indexOf: $T.
    i = 0 ifTrue: [i := s indexOf: $ ].
    i = 0 ifTrue: [
      date := Date fromString: s.
      ^date isNil ifTrue: [nil] ifFalse: [self date: date time: Time midnight]].
    date := Date fromString: (s copyFrom: 1 to: i - 1).
    date isNil ifTrue: [^nil].
    rest := (s copyFrom: i + 1 to: s size) trimSeparators.
    off := nil.
    (rest notEmpty and: [rest last = $Z]) ifTrue: [off := 0. rest := rest copyFrom: 1 to: rest size - 1].
    off isNil ifTrue: [
      i := rest indexOf: $+.
      i = 0 ifTrue: [i := rest indexOf: $-].
      i > 0 ifTrue: [
        off := self offsetFromString: (rest copyFrom: i to: rest size).
        off isNil ifTrue: [^nil].
        rest := rest copyFrom: 1 to: i - 1]].
    time := Time fromString: rest.
    time isNil ifTrue: [^nil].
    ^self date: date time: time offset: (off ifNil: [self localOffset])
  ]
  "±HH:MM ou ±HHMM → secondes (nil si invalide ; au plus 18 h)"
  DateTime class >> offsetFromString: aString [
    | sign digits h m |
    aString size < 2 ifTrue: [^nil].
    sign := (aString at: 1) = $- ifTrue: [-1] ifFalse: [(aString at: 1) = $+ ifTrue: [1] ifFalse: [^nil]].
    digits := (aString copyFrom: 2 to: aString size) inject: '' into: [:a :c | c = $: ifTrue: [a] ifFalse: [a , (String with: c)]].
    (digits size = 4 and: [digits allSatisfy: [:c | c isDigit]]) ifFalse: [^nil].
    h := (digits copyFrom: 1 to: 2) asInteger. m := (digits copyFrom: 3 to: 4) asInteger.
    (h <= 18 and: [m <= 59]) ifFalse: [^nil].
    ^sign * (h * 3600 + (m * 60))
  ]
  DateTime class >> offsetString: off [
    | a |
    a := off abs.
    ^(off < 0 ifTrue: ['-'] ifFalse: ['+']) , (Time pad: a // 3600) , ':' , (Time pad: a \\ 3600 // 60)
  ]
  setSeconds: n offset: off [
    (n isInteger and: [off isInteger]) ifFalse: [^self error: 'DateTime: integer seconds expected'].
    seconds := n. offset := off
  ]
  "secondes locales depuis 1970"
  localSeconds [ ^seconds ]
  asUnixSeconds [ ^seconds - offset ]
  offset [ ^offset ]
  date [ ^Date fromDays: seconds // 86400 ]
  time [ ^Time fromSeconds: seconds \\ 86400 ]
  year [ ^self date year ]
  month [ ^self date month ]
  day [ ^self date day ]
  dayOfWeek [ ^self date dayOfWeek ]
  hour [ ^self time hour ]
  minute [ ^self time minute ]
  second [ ^self time second ]
  "même instant vu avec un autre décalage"
  offset: off [ ^DateTime unixSeconds: self asUnixSeconds offset: off ]
  asLocal [ ^self offset: DateTime localOffset ]
  asUTC [ ^self offset: 0 ]
  "même jour à une autre heure (même décalage)"
  atTime: aTime [ ^DateTime date: self date time: aTime offset: offset ]
  + aDuration [ ^DateTime localSeconds: seconds + aDuration asSeconds offset: offset ]
  - other [
    ^(other isKindOf: DateTime)
      ifTrue: [Duration seconds: self asUnixSeconds - other asUnixSeconds]
      ifFalse: [DateTime localSeconds: seconds - other asSeconds offset: offset]
  ]
  < other [ ^self asUnixSeconds < other asUnixSeconds ]
  = other [ ^(other isKindOf: DateTime) and: [self asUnixSeconds = other asUnixSeconds] ]
  hash [ ^self asUnixSeconds hash ]
  "« 2026-12-17 10:00 » (heure locale de l'instant, sans décalage)"
  displayString [ ^self date isoString , ' ' , self time isoString ]
  "« 2026-12-17T10:00:00+01:00 »"
  isoString [
    | t |
    t := self time.
    ^self date isoString , 'T' , (Time pad: t hour) , ':' , (Time pad: t minute) , ':' , (Time pad: t second) , (DateTime offsetString: offset)
  ]
  printOn: aStream [ aStream nextPutAll: self displayString ]
]

Date extend [
  "cet instant à cette heure du jour (décalage local)"
  atTime: aTime [ ^DateTime date: self time: aTime ]
  asDateTime [ ^DateTime date: self time: Time midnight ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Date Fs Magnitude Number OrderedCollection String WriteStream"
