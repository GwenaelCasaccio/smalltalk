"unités: 100 — agenda : une unité = un événement d'un calendrier de 100 (20 récurrents, hebdomadaires ou mensuels, avec exceptions) écrit en DSL puis relu par CalendarReader (sans rien exécuter), ses occurrences d'une année, puis la grille du mois et la semaine de chacun des douze mois rendues en cellules (120 × 40) ; deux fois"
Eval [
  | c e p v scr n |
  c := EventCalendar named: 'Banc' do: [:k |
    1 to: 100 do: [:i | | ev |
      ev := k event: 'Événement ' , i printString at: (DateTime fromString: '2026-01-01 08:00') + (Duration hours: i * 37) for: (Duration minutes: 30 + (i \\ 4 * 15)).
      i \\ 5 = 0 ifTrue: [
        i \\ 10 = 0
          ifTrue: [ev every: #month]
          ifFalse: [ev every: #week. ev onDays: #(1 3 5). ev except: ev start date + 7]]]].
  scr := Screen width: 120 height: 40.
  n := 0.
  2 timesRepeat: [
    e := EventCalendar fromString: c dslString.
    n := n + (e occurrencesFrom: (Date fromString: '2026-01-01') to: (Date fromString: '2026-12-31')) size.
    p := Planner calendars: {e}.
    v := PlannerView new planner: p; yourself.
    v bounds: scr bounds.
    1 to: 12 do: [:m |
      v date: (Date year: 2026 month: m day: 15).
      #(#month #week) do: [:md | v mode: md. v drawOn: (Canvas on: scr)]]].
  n < 2000 ifTrue: [self error: 'banc de l''agenda faux']
]
