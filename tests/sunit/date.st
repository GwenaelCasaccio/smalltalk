"Dates : calendrier grégorien (jours depuis 1970), heure murale (MemFs : 2026-11-11 08:00 UTC,
 décalage 1 h), arithmétique, affichage, échéances des tâches et DSL (migré de tests/stl/47-date.st)"
TestCase subclass: DateTest [
  date: y month: m day: d [ ^Date year: y month: m day: d ]

  "--- heure murale et aujourd'hui"
  testWallClock [
    (self expect: Fs wallClock) to equal: #(1794384000 0 3600).
    (self expect: Fs localSeconds) to equal: 1794387600.
    (self expect: Date today) to equal: (self date: 2026 month: 11 day: 11).
    (self expect: Date today isToday) to beTrue
  ]

  "--- repères"
  testEpoch [
    (self expect: (Date fromDays: 0) printString) to equal: '1970-01-01'.
    (self expect: (Date fromDays: -1) printString) to equal: '1969-12-31'.
    (self expect: (self date: 2000 month: 3 day: 1) days) to equal: 11017.
    (self expect: (self date: 2000 month: 1 day: 1) dayName) to equal: 'samedi'.
    (self expect: (self date: 1970 month: 1 day: 1) dayOfWeek) to equal: 4
  ]
  testFields [
    | d |
    d := self date: 2026 month: 11 day: 11.
    (self expect: d days) to equal: 20768.
    (self expect: d dayOfWeek) to equal: 3.
    (self expect: d longString) to equal: 'mercredi 11 novembre 2026'.
    (self expect: d dayOfYear) to equal: 315.
    (self expect: {d year. d month. d day}) to equal: #(2026 11 11)
  ]
  testFarYears [
    (self expect: (self date: -1 month: 12 day: 31) printString) to equal: '-0001-12-31'.
    (self expect: (self date: 33 month: 4 day: 3) printString) to equal: '0033-04-03'
  ]

  "--- années bissextiles"
  leapYears [ ^#(#(1900 false) #(2000 true) #(2024 true) #(2025 false) #(2100 false) #(2400 true)) ]
  testLeapYear: pair [ <data: #leapYears> (self expect: (Date isLeapYear: pair first)) to equal: pair last ]
  testDaysInFebruary [
    (self expect: (self date: 2024 month: 2 day: 1) daysInMonth) to equal: 29.
    (self expect: (self date: 1900 month: 2 day: 1) daysInMonth) to equal: 28
  ]

  "--- aller-retour jours ↔ calendrier sur ±2200 ans, et jours consécutifs"
  testRoundTrip [
    -800000 to: 800000 by: 997 do: [:k | | c |
      c := (Date fromDays: k) civil.
      (self expect: (self date: (c at: 1) month: (c at: 2) day: (c at: 3)) days) to equal: k]
  ]
  testConsecutiveDays [
    "2400 jours, deux attentes chacun : ≈ 2,6 s virtuelles, mais 10 à 20 s sous ST_GC_VERIFY=1
     ST_GC_YOUNG=65536 (chaque collecte mineure vérifie tout l'ancien tas)"
    <timeout: 40000>
    | n |
    n := 0.
    #(1899 1999 2099) do: [:y | | prev |
      prev := self date: y month: 12 day: 25.
      1 to: 800 do: [:k | | d |
        d := prev + 1.
        (self expect: d day) to satisfy: [:x | x = (prev day + 1) or: [x = 1 and: [prev day = prev daysInMonth]]] description: 'le jour suivant'.
        (self expect: d dayOfWeek) to equal: prev dayOfWeek \\ 7 + 1.
        (d day = 29 and: [d month = 2]) ifTrue: [n := n + 1].
        prev := d]].
    "29 février sur 1900-1902, 2000-2002, 2100-2102 : seulement 2000"
    (self expect: n) to equal: 1
  ]

  "--- arithmétique"
  testMonthsAndYears [
    | d |
    d := self date: 2026 month: 1 day: 31.
    (self expect: (d addMonths: 1) printString) to equal: '2026-02-28'.
    (self expect: (d addMonths: 13) printString) to equal: '2027-02-28'.
    (self expect: (d addMonths: -2) printString) to equal: '2025-11-30'.
    (self expect: ((self date: 2024 month: 2 day: 29) addYears: 1) printString) to equal: '2025-02-28'
  ]
  testDays [
    | d |
    d := self date: 2026 month: 1 day: 31.
    (self expect: (d + 30) printString) to equal: '2026-03-02'.
    (self expect: (d - 31) printString) to equal: '2025-12-31'.
    (self expect: (d addWeeks: 2) printString) to equal: '2026-02-14'.
    (self expect: (self date: 2026 month: 12 day: 25) - (self date: 2026 month: 11 day: 11)) to equal: 44.
    (self expect: ((self date: 2026 month: 11 day: 11) daysUntil: (self date: 2027 month: 1 day: 1))) to equal: 51
  ]
  testBoundaries [
    (self expect: (self date: 2026 month: 11 day: 11) startOfWeek printString) to equal: '2026-11-09'.
    (self expect: (self date: 2026 month: 11 day: 11) firstOfMonth printString) to equal: '2026-11-01'.
    (self expect: (self date: 2026 month: 2 day: 11) lastOfMonth printString) to equal: '2026-02-28'.
    (self expect: (self date: 2026 month: 11 day: 14) isWeekend) to beTrue
  ]

  "--- comparaisons"
  testComparisons [
    (self expect: (self date: 2026 month: 1 day: 1)) to beLessThan: (self date: 2026 month: 1 day: 2).
    (self expect: (self date: 2026 month: 1 day: 1)) to equal: (Date fromString: '2026-01-01').
    (self expect: ((self date: 2026 month: 1 day: 1) max: (self date: 2025 month: 6 day: 1)) printString) to equal: '2026-01-01'.
    (self expect: (Set new add: (self date: 2026 month: 1 day: 1); add: (Date fromDays: 20454); yourself)) to haveSize: 1.
    (self expect: (self date: 2026 month: 1 day: 1)) not to equal: 20454
  ]

  "--- lecture d'une date"
  testFromString [
    (self expect: (Date fromString: '2024-02-29') printString) to equal: '2024-02-29'.
    (self expect: (Date fromString: ' 2026-11-11 ') printString) to equal: '2026-11-11'.
    (self expect: (Date fromString: '-0001-12-31') printString) to equal: '-0001-12-31'
  ]
  badDates [ ^#('2023-02-29' '2026-13-01' '2026-11' '2026-11-11-1' 'abc' '' '2026--11') ]
  testInvalidString: aString [ <data: #badDates> (self expect: (Date fromString: aString)) to beNil ]

  "--- erreurs"
  testInvalidDates [
    (self expect: [self date: 2026 month: 2 day: 30]) to raise: Error withMessage: 'bad day 30 for 2026-2'.
    (self expect: [self date: 2026 month: 0 day: 1]) to raise: Error withMessage: 'bad month 0'
  ]

  "--- échéances : tâches et DSL"
  testDueDatesInTheDsl [
    | o again |
    o := Outline title: 'agenda' do: [:n1 |
      n1 task: 'rendre le rapport' do: [:n2 | n2 due: Date today + 3].
      n1 task: 'sans date'].
    (self expect: o dslString) to containText: 'n2 due: (Date year: 2026 month: 11 day: 14)'.
    again := Outline fromString: o dslString.
    (self expect: again tasks first due) to equal: Date today + 3.
    (self expect: ((again tasks select: [:x | x due notNil and: [x due - Date today <= 7]]) collect: [:x | x title]) asArray)
      to equal: #('rendre le rapport')
  ]
]
