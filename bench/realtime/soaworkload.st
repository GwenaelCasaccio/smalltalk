"Research track #101: application data kept alive for the census (st bench/realtime/soaworkload.st
 bench/realtime/soacensus.st): a spreadsheet of 2 000 cells (values and formulas), a calendar of 300
 events with a year of occurrences, and the deck of the presentation bench."
Eval [
  | s c |
  s := Sheet named: 'census'.
  1 to: 1000 do: [:i | s at: {i. 1} put: i].
  s batch: [1 to: 1000 do: [:i | s at: {i. 2} formula: 'A' , i printString , ' * 2']].
  s at: 'B1000'.
  c := EventCalendar named: 'Census' do: [:k |
    1 to: 300 do: [:i | | ev |
      ev := k event: 'Event ' , i printString at: (DateTime fromString: '2026-01-01 08:00') + (Duration hours: i * 29) for: (Duration minutes: 30).
      i \\ 5 = 0 ifTrue: [ev every: #week]]].
  Smalltalk at: #SoaKeep put: {s. c. c occurrencesFrom: (Date fromString: '2026-01-01') to: (Date fromString: '2026-12-31')}
]
