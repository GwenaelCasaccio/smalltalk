"City Hall, step 16: a thousand generated terms played by the four bots on the multicore pool, and the
 bounds of the balance (CityBalance problems:). Launched by bench/cityhall.sh; $CITY_FROM, $CITY_TO:
 seeds; $CITY_VMS: child VMs; $CITY_TIER: one size, or any; $CITY_GAMES=1: a line per game."
Eval [
  | env b t0 bad |
  env := [:k :d | | v | v := Fs getenv: k. (v isNil or: [v isEmpty]) ifTrue: [d] ifFalse: [v]].
  t0 := Delay millisecondClock.
  b := CityBalance from: (env value: 'CITY_FROM' value: '1') asNumber to: (env value: 'CITY_TO' value: '1000') asNumber
    workers: (env value: 'CITY_VMS' value: '8') asNumber tier: (env value: 'CITY_TIER' value: 'any') asSymbol.
  Transcript nextPutAll: b report; cr.
  (env value: 'CITY_GAMES' value: '0') = '1' ifTrue: [b games do: [:g | Transcript showCr: g printString]].
  bad := b problems.
  bad do: [:p | Transcript showCr: 'OUT OF BOUNDS ' , p first , ' ' , (p at: 2) printString].
  Transcript showCr: b size printString , ' games, ' , bad size printString , ' bounds broken, ' , (Delay millisecondClock - t0 // 1000) printString , ' s'
]
