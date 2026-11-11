"Dates : calendrier grégorien (jours depuis 1970), heure murale (MemFs : 2026-11-11 08:00 UTC,
 décalage 1 h), arithmétique, affichage, échéances des tâches et DSL"
Eval [
  | d ok prev n c o t again r |
  "--- heure murale et aujourd'hui"
  Fs wallClock printNl.
  Fs localSeconds printNl.
  Date today printNl.
  Date today isToday printNl.
  "--- repères"
  (Date fromDays: 0) printNl.
  (Date fromDays: -1) printNl.
  (Date year: 2000 month: 3 day: 1) days printNl.
  (Date year: 2000 month: 1 day: 1) dayName printNl.
  (Date year: 1970 month: 1 day: 1) dayOfWeek printNl.
  d := Date year: 2026 month: 11 day: 11.
  d days printNl. d dayOfWeek printNl. d longString displayNl.
  d dayOfYear printNl. d year printNl. d month printNl. d day printNl.
  (Date year: -1 month: 12 day: 31) printNl.
  (Date year: 33 month: 4 day: 3) printNl.
  "--- années bissextiles"
  ((#(1900 2000 2024 2025 2100 2400) collect: [:y | Date isLeapYear: y]) asArray) printNl.
  ((Date year: 2024 month: 2 day: 1) daysInMonth) printNl.
  ((Date year: 1900 month: 2 day: 1) daysInMonth) printNl.
  "--- aller-retour jours ↔ calendrier sur ±2200 ans, et jours consécutifs"
  ok := true.
  -800000 to: 800000 by: 997 do: [:k |
    c := (Date fromDays: k) civil.
    (Date year: (c at: 1) month: (c at: 2) day: (c at: 3)) days = k ifFalse: [ok := false]].
  ok printNl.
  ok := true. n := 0.
  #(1899 1999 2099) do: [:y |
    prev := Date year: y month: 12 day: 25.
    1 to: 800 do: [:k |
      d := prev + 1.
      ((d day = (prev day + 1)) or: [d day = 1 and: [prev day = prev daysInMonth]]) ifFalse: [ok := false].
      d dayOfWeek = (prev dayOfWeek \\ 7 + 1) ifFalse: [ok := false].
      d day = 29 & (d month = 2) ifTrue: [n := n + 1].
      prev := d]].
  ok printNl.
  "29 février sur 1900-1902, 2000-2002, 2100-2102 : seulement 2000"
  n printNl.
  "--- arithmétique"
  d := Date year: 2026 month: 1 day: 31.
  (d addMonths: 1) printNl.
  (d addMonths: 13) printNl.
  (d addMonths: -2) printNl.
  ((Date year: 2024 month: 2 day: 29) addYears: 1) printNl.
  (d + 30) printNl.
  (d - 31) printNl.
  ((Date year: 2026 month: 12 day: 25) - (Date year: 2026 month: 11 day: 11)) printNl.
  ((Date year: 2026 month: 11 day: 11) daysUntil: (Date year: 2027 month: 1 day: 1)) printNl.
  (d addWeeks: 2) printNl.
  (Date year: 2026 month: 11 day: 11) startOfWeek printNl.
  (Date year: 2026 month: 11 day: 11) firstOfMonth printNl.
  (Date year: 2026 month: 2 day: 11) lastOfMonth printNl.
  (Date year: 2026 month: 11 day: 14) isWeekend printNl.
  "--- comparaisons"
  ((Date year: 2026 month: 1 day: 1) < (Date year: 2026 month: 1 day: 2)) printNl.
  ((Date year: 2026 month: 1 day: 1) = (Date fromString: '2026-01-01')) printNl.
  ((Date year: 2026 month: 1 day: 1) max: (Date year: 2025 month: 6 day: 1)) printNl.
  ((Set new add: (Date year: 2026 month: 1 day: 1); add: (Date fromDays: 20454); yourself) size) printNl.
  ((Date year: 2026 month: 1 day: 1) = 20454) printNl.
  "--- lecture d'une date"
  (Date fromString: '2024-02-29') printNl.
  (Date fromString: ' 2026-11-11 ') printNl.
  (Date fromString: '-0001-12-31') printNl.
  ((#('2023-02-29' '2026-13-01' '2026-11' '2026-11-11-1' 'abc' '' '2026--11') collect: [:s | Date fromString: s]) asArray) printNl.
  "--- erreurs"
  r := [Date year: 2026 month: 2 day: 30] on: Error do: [:e | e messageText].
  r printNl.
  r := [Date year: 2026 month: 0 day: 1] on: Error do: [:e | e messageText].
  r printNl.
  "--- échéances : tâches et DSL"
  o := Outline title: 'agenda' do: [:n1 |
    t := n1 task: 'rendre le rapport' do: [:n2 | n2 due: Date today + 3].
    n1 task: 'sans date'].
  o dslString displayNl.
  again := Outline fromString: o dslString.
  (again tasks first due = (Date today + 3)) printNl.
  ((again tasks select: [:x | x due notNil and: [x due - Date today <= 7]]) collect: [:x | x title]) printNl
]
