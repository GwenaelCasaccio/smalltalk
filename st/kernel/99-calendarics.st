"Agenda (étape 8) : échanges.
 - iCalendar (RFC 5545, sous-ensemble) : EventCalendar>>asICalendar écrit VCALENDAR / VEVENT (UID,
   DTSTAMP, SUMMARY, DTSTART et DTEND en UTC, ou en dates pour un jour entier, LOCATION, DESCRIPTION,
   CATEGORIES, RRULE FREQ INTERVAL BYDAY UNTIL COUNT, EXDATE, VALARM DISPLAY TRIGGER) ; lignes
   repliées à 75 octets (sans couper un caractère UTF-8), fins CRLF, textes échappés (\\ \; \, \n).
   EventCalendar class>>fromICalendar: lit ce sous-ensemble : lignes dépliées ; DTSTART en date,
   en UTC (Z) ou flottant (TZID ignoré : décalage local, choix documenté) ; DTEND ou DURATION ;
   RRULE réduite à FREQ INTERVAL COUNT UNTIL BYDAY (jours simples, hebdomadaire) — les autres
   parties sont ignorées ; EXDATE ; le premier VALARM à TRIGGER négatif relatif au début. Octets non
   fiables : tailles bornées par le texte, au plus 100000 événements ; seule CalendarError en sort.
 - HTML : PlannerHtml month: aDate of: aPlanner (page autonome : grille du mois, liste des
   occurrences), textes échappés."

Object subclass: ICalendar [
  ICalendar class >> dayCodes [ ^#('MO' 'TU' 'WE' 'TH' 'FR' 'SA' 'SU') ]
  ICalendar class >> freqs [ ^#(#(#day 'DAILY') #(#week 'WEEKLY') #(#month 'MONTHLY') #(#year 'YEARLY')) ]
  ICalendar class >> crlf [ ^String with: (Character value: 13) with: (Character value: 10) ]
  "--- écriture"
  ICalendar class >> escape: aString [
    | s |
    s := WriteStream on: (String new: aString size + 8).
    aString do: [:ch |
      ch = $\ ifTrue: [s nextPutAll: '\\'] ifFalse: [
      ch = $; ifTrue: [s nextPutAll: '\;'] ifFalse: [
      ch = $, ifTrue: [s nextPutAll: '\,'] ifFalse: [
      ch value = 10 ifTrue: [s nextPutAll: '\n'] ifFalse: [
      ch value = 13 ifFalse: [s nextPut: ch]]]]]].
    ^s contents
  ]
  "ligne repliée : au plus 75 octets, puis CRLF et une espace (sans couper un caractère UTF-8)"
  ICalendar class >> fold: aLine on: aStream [
    | start n |
    start := 1. n := 75.
    [aLine size - start + 1 > n] whileTrue: [| e |
      e := start + n - 1.
      [e > start and: [((aLine at: e + 1) value bitAnd: 16rC0) = 16r80]] whileTrue: [e := e - 1].
      aStream nextPutAll: (aLine copyFrom: start to: e); nextPutAll: self crlf; nextPut: $ .
      start := e + 1. n := 74].
    aStream nextPutAll: (aLine copyFrom: start to: aLine size); nextPutAll: self crlf
  ]
  ICalendar class >> dateString: aDate [ ^aDate isoString reject: [:ch | ch = $-] ]
  ICalendar class >> utcString: aDateTime [
    | u t |
    u := aDateTime asUTC.
    t := u time.
    ^(self dateString: u date) , 'T' , (Time pad: t hour) , (Time pad: t minute) , (Time pad: t second) , 'Z'
  ]
  "durée d'un rappel : -PT15M, -P1D, -PT1H30M"
  ICalendar class >> durationString: aDuration [
    | s d |
    d := aDuration abs.
    s := WriteStream on: (String new: 16).
    aDuration negative ifTrue: [s nextPut: $-].
    s nextPut: $P.
    d days > 0 ifTrue: [s print: d days; nextPut: $D].
    (d hours > 0 or: [d minutes > 0 or: [d seconds > 0 or: [d days = 0]]]) ifTrue: [
      s nextPut: $T.
      d hours > 0 ifTrue: [s print: d hours; nextPut: $H].
      d minutes > 0 ifTrue: [s print: d minutes; nextPut: $M].
      (d seconds > 0 or: [d asSeconds = 0]) ifTrue: [s print: d seconds; nextPut: $S]].
    ^s contents
  ]
  ICalendar class >> write: aCalendar [
    | s line |
    s := WriteStream on: String new.
    line := [:t | self fold: t on: s].
    line value: 'BEGIN:VCALENDAR'.
    line value: 'VERSION:2.0'.
    line value: 'PRODID:-//vm//agenda//FR'.
    line value: 'X-WR-CALNAME:' , (self escape: aCalendar name).
    aCalendar events doWithIndex: [:e :i | self writeEvent: e index: i calendar: aCalendar with: line].
    line value: 'END:VCALENDAR'.
    ^s contents
  ]
  ICalendar class >> writeEvent: e index: i calendar: aCalendar with: line [
    | r |
    line value: 'BEGIN:VEVENT'.
    line value: 'UID:' , (self escape: (e uid ifNil: [i printString , '-' , (self utcString: e start) , '@agenda'])).
    line value: 'DTSTAMP:' , (self utcString: e start).
    line value: 'SUMMARY:' , (self escape: e title).
    e isAllDay
      ifTrue: [
        line value: 'DTSTART;VALUE=DATE:' , (self dateString: e start date).
        line value: 'DTEND;VALUE=DATE:' , (self dateString: e start date + e duration asDays)]
      ifFalse: [
        line value: 'DTSTART:' , (self utcString: e start).
        line value: 'DTEND:' , (self utcString: e end)].
    e location isNil ifFalse: [line value: 'LOCATION:' , (self escape: e location)].
    e notes isNil ifFalse: [line value: 'DESCRIPTION:' , (self escape: e notes)].
    e tags isEmpty ifFalse: [line value: 'CATEGORIES:' , ((e tags collect: [:t | self escape: t asString]) inject: '' into: [:a :b | a isEmpty ifTrue: [b] ifFalse: [a , ',' , b]])].
    r := e recurrence.
    r isNil ifFalse: [| t |
      t := WriteStream on: (String new: 60).
      t nextPutAll: 'RRULE:FREQ='; nextPutAll: ((self freqs detect: [:f | f first == r frequency]) at: 2).
      r interval = 1 ifFalse: [t nextPutAll: ';INTERVAL='; print: r interval].
      r days isNil ifFalse: [
        t nextPutAll: ';BYDAY='.
        r days do: [:d | t nextPutAll: (self dayCodes at: d)] separatedBy: [t nextPut: $,]].
      r until isNil ifFalse: [t nextPutAll: ';UNTIL='; nextPutAll: (self dateString: r until)].
      r count isNil ifFalse: [t nextPutAll: ';COUNT='; print: r count].
      line value: t contents.
      r exceptions do: [:d |
        e isAllDay
          ifTrue: [line value: 'EXDATE;VALUE=DATE:' , (self dateString: d)]
          ifFalse: [line value: 'EXDATE:' , (self utcString: (e start atTime: e start time) + (Duration days: d - e start date))]]].
    e alarm isNil ifFalse: [
      line value: 'BEGIN:VALARM'.
      line value: 'ACTION:DISPLAY'.
      line value: 'DESCRIPTION:' , (self escape: e title).
      line value: 'TRIGGER:' , (self durationString: e alarm negated).
      line value: 'END:VALARM'].
    line value: 'END:VEVENT'
  ]
  "--- lecture"
  ICalendar class >> fail: aString [ ^CalendarError signal: 'iCalendar: ' , aString ]
  "lignes logiques : CRLF ou LF, une ligne qui commence par une espace ou une tabulation continue
   la précédente"
  ICalendar class >> unfold: aString [
    | lines cur |
    lines := OrderedCollection new.
    cur := nil.
    (aString splitOn: (Character value: 10)) do: [:l0 | | l |
      l := (l0 notEmpty and: [l0 last value = 13]) ifTrue: [l0 copyFrom: 1 to: l0 size - 1] ifFalse: [l0].
      (l notEmpty and: [(l first = $ ) or: [l first value = 9]])
        ifTrue: [cur isNil ifFalse: [cur := cur , (l copyFrom: 2 to: l size)]]
        ifFalse: [cur isNil ifFalse: [lines add: cur]. cur := l]].
    (cur notNil and: [cur notEmpty]) ifTrue: [lines add: cur].
    ^lines
  ]
  "nom, paramètres (Dictionary, noms en majuscules), valeur ; nil si la ligne n'a pas de :"
  ICalendar class >> property: aLine [
    | i head value parts params q |
    "le premier : hors des guillemets des paramètres"
    q := false. i := 0.
    1 to: aLine size do: [:k | (i = 0) ifTrue: [| ch |
      ch := aLine at: k.
      ch = $" ifTrue: [q := q not].
      (ch = $: and: [q not]) ifTrue: [i := k]]].
    i = 0 ifTrue: [^nil].
    head := aLine copyFrom: 1 to: i - 1.
    value := aLine copyFrom: i + 1 to: aLine size.
    parts := head splitOn: $;.
    params := Dictionary new.
    (parts copyFrom: 2 to: parts size) do: [:p | | j |
      j := p indexOf: $=.
      j > 0 ifTrue: [params at: (p copyFrom: 1 to: j - 1) asUppercase put: (p copyFrom: j + 1 to: p size)]].
    ^Array with: parts first asUppercase with: params with: value
  ]
  ICalendar class >> unescape: aString [
    | s i |
    s := WriteStream on: (String new: aString size).
    i := 1.
    [i <= aString size] whileTrue: [| ch |
      ch := aString at: i.
      (ch = $\ and: [i < aString size])
        ifTrue: [| n |
          n := aString at: i + 1.
          s nextPutAll: ((n = $n or: [n = $N]) ifTrue: [String with: (Character value: 10)] ifFalse: [String with: n]).
          i := i + 2]
        ifFalse: [s nextPut: ch. i := i + 1]].
    ^s contents
  ]
  ICalendar class >> digits: aString [ ^aString notEmpty and: [aString allSatisfy: [:ch | ch isDigit]] ]
  "AAAAMMJJ → Date"
  ICalendar class >> dateFrom: aString [
    | y m d |
    (aString size = 8 and: [self digits: aString]) ifFalse: [^self fail: 'bad date ' , aString].
    y := (aString copyFrom: 1 to: 4) asInteger. m := (aString copyFrom: 5 to: 6) asInteger. d := (aString copyFrom: 7 to: 8) asInteger.
    ((m between: 1 and: 12) and: [y >= 1 and: [d between: 1 and: (Date daysInMonth: m year: y)]]) ifFalse: [^self fail: 'bad date ' , aString].
    ^Date year: y month: m day: d
  ]
  "valeur d'un DTSTART, DTEND, EXDATE, UNTIL : Date (jour entier) ou DateTime"
  ICalendar class >> timeFrom: aString params: params [
    | v date t utc h mi se |
    v := aString trimSeparators.
    ((params at: 'VALUE' ifAbsent: ['']) asUppercase = 'DATE' or: [v size = 8]) ifTrue: [^self dateFrom: v].
    utc := v notEmpty and: [v last = $Z or: [v last = $z]].
    utc ifTrue: [v := v copyFrom: 1 to: v size - 1].
    (v size = 15 and: [(v at: 9) = $T or: [(v at: 9) = $t]]) ifFalse: [^self fail: 'bad date-time ' , aString].
    date := self dateFrom: (v copyFrom: 1 to: 8).
    t := v copyFrom: 10 to: 15.
    (self digits: t) ifFalse: [^self fail: 'bad time ' , aString].
    h := (t copyFrom: 1 to: 2) asInteger ifNil: [^self fail: 'bad time ' , aString].
    mi := (t copyFrom: 3 to: 4) asInteger ifNil: [^self fail: 'bad time ' , aString].
    se := (t copyFrom: 5 to: 6) asInteger ifNil: [^self fail: 'bad time ' , aString].
    (h <= 23 and: [mi <= 59 and: [se <= 60]]) ifFalse: [^self fail: 'bad time ' , aString].
    "(une seconde intercalaire devient 59)"
    utc ifTrue: [^(DateTime date: date time: (Time hour: h minute: mi second: (se min: 59)) offset: 0) asLocal].
    ^DateTime date: date time: (Time hour: h minute: mi second: (se min: 59))
  ]
  "durée : [+-]P[nW][nD][T[nH][nM][nS]]"
  ICalendar class >> durationFrom: aString [
    | s sign i total n inTime seen |
    s := aString trimSeparators asUppercase.
    sign := 1.
    (s notEmpty and: [s first = $- or: [s first = $+]]) ifTrue: [s first = $- ifTrue: [sign := -1]. s := s copyFrom: 2 to: s size].
    (s notEmpty and: [s first = $P]) ifFalse: [^self fail: 'bad duration ' , aString].
    total := 0. n := nil. inTime := false. seen := false.
    i := 2.
    [i <= s size] whileTrue: [| ch |
      ch := s at: i.
      ch isDigit
        ifTrue: [n := (n ifNil: [0]) * 10 + (ch value - 48). n > 100000000 ifTrue: [^self fail: 'duration too long']]
        ifFalse: [
          ch = $T ifTrue: [inTime := true] ifFalse: [| unit |
            n isNil ifTrue: [^self fail: 'bad duration ' , aString].
            unit := inTime
              ifTrue: [ch = $H ifTrue: [3600] ifFalse: [ch = $M ifTrue: [60] ifFalse: [ch = $S ifTrue: [1] ifFalse: [nil]]]]
              ifFalse: [ch = $W ifTrue: [604800] ifFalse: [ch = $D ifTrue: [86400] ifFalse: [nil]]].
            unit isNil ifTrue: [^self fail: 'bad duration ' , aString].
            total := total + (n * unit). n := nil. seen := true]].
      i := i + 1].
    (seen and: [n isNil]) ifFalse: [^self fail: 'bad duration ' , aString].
    ^Duration seconds: sign * total
  ]
  ICalendar class >> read: aString [
    ^[self basicRead: aString] on: Error do: [:e |
      (e isKindOf: CalendarError) ifTrue: [e pass].
      self fail: (e messageText ifNil: ['error'])]
  ]
  ICalendar class >> basicRead: aString [
    | lines cal stack ev |
    aString isString ifFalse: [^self fail: 'text expected'].
    lines := self unfold: aString.
    cal := EventCalendar named: 'Importé'.
    stack := OrderedCollection new.
    ev := nil.
    lines do: [:l | | p name |
      p := self property: l.
      p isNil ifFalse: [
        name := p first.
        name = 'BEGIN' ifTrue: [
          stack size >= 16 ifTrue: [^self fail: 'nesting too deep'].
          stack addLast: p last asUppercase.
          p last asUppercase = 'VEVENT' ifTrue: [ev := Dictionary new. ev at: #exdates put: OrderedCollection new]].
        name = 'END' ifTrue: [
          (stack notEmpty and: [stack last = p last asUppercase]) ifFalse: [^self fail: 'unbalanced END:' , p last].
          stack removeLast.
          (p last asUppercase = 'VEVENT' and: [ev notNil]) ifTrue: [self addEvent: ev to: cal. ev := nil]].
        (name ~= 'BEGIN' and: [name ~= 'END']) ifTrue: [
          (stack size = 1 and: [stack last = 'VCALENDAR' and: [name = 'X-WR-CALNAME']]) ifTrue: [| n |
            n := (self unescape: p last) trimSeparators.
            n isEmpty ifFalse: [cal name: n]].
          (ev notNil and: [stack notEmpty]) ifTrue: [
            stack last = 'VEVENT' ifTrue: [self note: p in: ev].
            (stack last = 'VALARM' and: [name = 'TRIGGER' and: [(ev includesKey: #alarm) not]]) ifTrue: [ev at: #alarm put: p]]]]].
    stack isEmpty ifFalse: [^self fail: 'missing END:' , stack last].
    ^cal
  ]
  ICalendar class >> note: p in: ev [
    | name |
    name := p first.
    name = 'EXDATE'
      ifTrue: [
        ((ev at: #exdates) size + ((p last splitOn: $,) size)) > 1000 ifTrue: [^self fail: 'too many exceptions'].
        (p last splitOn: $,) do: [:v | (ev at: #exdates) add: (Array with: v with: (p at: 2))]]
      ifFalse: [(#('SUMMARY' 'DTSTART' 'DTEND' 'DURATION' 'LOCATION' 'DESCRIPTION' 'CATEGORIES' 'RRULE' 'UID') includes: name) ifTrue: [ev at: name put: p]]
  ]
  ICalendar class >> addEvent: ev to: cal [
    | start end e title allDay dur r |
    (ev includesKey: 'DTSTART') ifFalse: [^self fail: 'VEVENT without DTSTART'].
    start := self timeFrom: (ev at: 'DTSTART') last params: ((ev at: 'DTSTART') at: 2).
    allDay := start isKindOf: Date.
    title := (ev includesKey: 'SUMMARY') ifTrue: [self unescape: (ev at: 'SUMMARY') last] ifFalse: [''].
    (ev includesKey: 'DTEND')
      ifTrue: [
        end := self timeFrom: (ev at: 'DTEND') last params: ((ev at: 'DTEND') at: 2).
        (end isKindOf: Date) = allDay ifFalse: [^self fail: 'DTSTART and DTEND of different kinds'].
        dur := allDay ifTrue: [(end - start) days] ifFalse: [end - start]]
      ifFalse: [
        dur := (ev includesKey: 'DURATION')
          ifTrue: [self durationFrom: (ev at: 'DURATION') last]
          ifFalse: [allDay ifTrue: [1 day] ifFalse: [0 minutes]]].
    allDay ifTrue: [
      (dur asSeconds \\ 86400 = 0 and: [dur asSeconds between: 86400 and: 400 * 86400]) ifFalse: [^self fail: 'bad all-day duration'].
      e := CalendarEvent title: title on: start days: dur asDays]
    ifFalse: [e := CalendarEvent title: title at: start for: dur].
    (ev includesKey: 'LOCATION') ifTrue: [e location: (self unescape: (ev at: 'LOCATION') last)].
    (ev includesKey: 'DESCRIPTION') ifTrue: [e notes: (self unescape: (ev at: 'DESCRIPTION') last)].
    "(texte échappé comme les autres : sinon chaque réécriture double les \ de \; et \,)"
    (ev includesKey: 'UID') ifTrue: [[:u | e uid: (u copyFrom: 1 to: (u size min: 255))] value: (self unescape: (ev at: 'UID') last)].
    (ev includesKey: 'CATEGORIES') ifTrue: [| ts |
      ts := ((self unescape: (ev at: 'CATEGORIES') last) splitOn: $,) collect: [:t | t trimSeparators].
      ts := (ts reject: [:t | t isEmpty]) asArray.
      ts size > 100 ifTrue: [ts := ts copyFrom: 1 to: 100].
      e tags: ts].
    (ev includesKey: 'RRULE') ifTrue: [self rule: (ev at: 'RRULE') last on: e].
    (ev at: #exdates) do: [:x | | d |
      e isRecurring ifTrue: [
        d := self timeFrom: (x at: 1) params: (x at: 2).
        e except: ((d isKindOf: Date) ifTrue: [d] ifFalse: [(d offset: e start offset) date])]].
    (ev includesKey: #alarm) ifTrue: [| p d |
      p := ev at: #alarm.
      ((p at: 2) at: 'RELATED' ifAbsent: ['START']) asUppercase = 'START' ifTrue: [
        d := [self durationFrom: p last] on: CalendarError do: [:x | nil].
        (d notNil and: [d asSeconds <= 0]) ifTrue: [e remind: d negated]]].
    cal add: e
  ]
  ICalendar class >> rule: aString on: e [
    | parts freq |
    parts := Dictionary new.
    (aString splitOn: $;) do: [:p | | j |
      j := p indexOf: $=.
      j > 0 ifTrue: [parts at: (p copyFrom: 1 to: j - 1) asUppercase put: (p copyFrom: j + 1 to: p size)]].
    freq := self freqs detect: [:f | (f at: 2) = (parts at: 'FREQ' ifAbsent: [''])] ifNone: [nil].
    freq isNil ifTrue: [^self].
    e every: freq first.
    (parts includesKey: 'INTERVAL') ifTrue: [| n |
      n := parts at: 'INTERVAL'.
      ((self digits: n) and: [n size <= 4]) ifFalse: [^self fail: 'bad INTERVAL'].
      e interval: n asInteger].
    (parts includesKey: 'COUNT') ifTrue: [| n |
      n := parts at: 'COUNT'.
      ((self digits: n) and: [n size <= 6]) ifFalse: [^self fail: 'bad COUNT'].
      e count: n asInteger].
    (parts includesKey: 'UNTIL') ifTrue: [| u |
      u := self timeFrom: (parts at: 'UNTIL') params: Dictionary new.
      e until: ((u isKindOf: Date) ifTrue: [u] ifFalse: [(u offset: e start offset) date])].
    ((parts includesKey: 'BYDAY') and: [freq first == #week]) ifTrue: [| ds |
      ds := ((parts at: 'BYDAY') splitOn: $,) collect: [:c | self dayCodes indexOf: c asUppercase].
      (ds includes: 0) ifFalse: [e onDays: ds asArray]]
  ]
]

EventCalendar extend [
  asICalendar [ ^ICalendar write: self ]
]
EventCalendar class extend [
  "un calendrier lu d'un texte iCalendar (CalendarError si le texte n'en est pas un)"
  fromICalendar: aString [ ^ICalendar read: aString ]
]

"--- page HTML autonome d'un mois"
Object subclass: PlannerHtml [
  PlannerHtml class >> esc: aString [
    | s |
    s := WriteStream on: (String new: aString size + 8).
    aString do: [:ch |
      ch = $< ifTrue: [s nextPutAll: '&lt;'] ifFalse: [
      ch = $> ifTrue: [s nextPutAll: '&gt;'] ifFalse: [
      ch = $& ifTrue: [s nextPutAll: '&amp;'] ifFalse: [
      ch = $" ifTrue: [s nextPutAll: '&quot;'] ifFalse: [s nextPut: ch]]]]].
    ^s contents
  ]
  PlannerHtml class >> cssColor: aSymbol [
    ^#(#red '#d9534f' #green '#5cb85c' #yellow '#e0b020' #blue '#4a7fd4' #magenta '#b05cc8' #cyan '#3aa8b8')
      at: (#(#red '#d9534f' #green '#5cb85c' #yellow '#e0b020' #blue '#4a7fd4' #magenta '#b05cc8' #cyan '#3aa8b8') indexOf: aSymbol) + 1
  ]
  PlannerHtml class >> month: aDate of: aPlanner [
    | s first last occs title |
    first := aDate firstOfMonth startOfWeek.
    last := aDate lastOfMonth startOfWeek + 6.
    occs := aPlanner occurrencesFrom: first to: last.
    title := aDate monthName , ' ' , aDate year printString.
    s := WriteStream on: String new.
    s nextPutAll: '<!DOCTYPE html>'; nl; nextPutAll: '<html lang="fr"><head><meta charset="utf-8"><title>'; nextPutAll: (self esc: title); nextPutAll: '</title>'; nl.
    s nextPutAll: '<style>body{font-family:sans-serif;margin:1em}table{border-collapse:collapse;width:100%;table-layout:fixed}th,td{border:1px solid #ccc;vertical-align:top;padding:4px;height:6em}td.other{color:#999}td.today{background:#fff6d0}.ev{display:block;margin:2px 0;padding:1px 4px;border-radius:3px;color:#fff;font-size:85%;overflow:hidden;white-space:nowrap}.due{color:#333;border:1px solid #c00}</style></head><body>'; nl.
    s nextPutAll: '<h1>'; nextPutAll: (self esc: title); nextPutAll: '</h1>'; nl; nextPutAll: '<table><tr>'.
    1 to: 7 do: [:i | s nextPutAll: '<th>'; nextPutAll: (Date dayNames at: i); nextPutAll: '</th>'].
    s nextPutAll: '</tr>'; nl.
    0 to: (last days - first days) // 7 do: [:w |
      s nextPutAll: '<tr>'.
      0 to: 6 do: [:d | | day |
        day := first + (w * 7) + d.
        s nextPutAll: '<td class="'; nextPutAll: (day month = aDate month ifTrue: [''] ifFalse: ['other']); nextPutAll: (day = aPlanner today ifTrue: [' today'] ifFalse: ['']); nextPutAll: '"><b>'; print: day day; nextPutAll: '</b>'.
        (occs select: [:o | o covers: day]) do: [:o |
          o isTask
            ifTrue: [s nextPutAll: '<span class="ev due">⚑ ']
            ifFalse: [s nextPutAll: '<span class="ev" style="background:'; nextPutAll: (self cssColor: o color); nextPutAll: '">'].
          (o isAllDay or: [o isTask]) ifFalse: [s nextPutAll: o start time isoString; space].
          s nextPutAll: (self esc: o title); nextPutAll: '</span>'].
        s nextPutAll: '</td>'].
      s nextPutAll: '</tr>'; nl].
    s nextPutAll: '</table>'; nl; nextPutAll: '<ul>'; nl.
    (occs select: [:o | o date month = aDate month]) do: [:o |
      s nextPutAll: '<li>'; nextPutAll: o date isoString; space; nextPutAll: (self esc: o timeString); nextPutAll: ' — '; nextPutAll: (self esc: o title).
      o location isNil ifFalse: [s nextPutAll: ' · '; nextPutAll: (self esc: o location)].
      s nextPutAll: '</li>'; nl].
    s nextPutAll: '</ul></body></html>'; nl.
    ^s contents
  ]
]

"requires: Array CalendarError CalendarEvent Character Date DateTime Dictionary Duration Error EventCalendar
  Object OrderedCollection String Time WriteStream"
