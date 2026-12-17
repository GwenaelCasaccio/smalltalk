"Base objet serveur, étape 6 (#290) : GC de la base en ligne ($ODB_DIR : la base, créée puis
 retirée par l'appelant). 20 000 objets gardés, 20 000 rendus inatteignables, segments de 1 Mo ;
 un écrivain fait des commits sans arrêt pendant le GC : latence des commits avant et pendant,
 plus longue tenue du verrou par le GC, objets rendus, octets du journal avant et après."
Object subclass: GbNode [
  | value next |
  value: v next: n [ value := v. next := n ]
]
Object subclass: GbBench [
  GbBench class >> chain: n [ | c | c := nil. 1 to: n do: [:i | c := GbNode new value: i next: c]. ^c ]
  GbBench class >> stats: aCollection [
    | s |
    s := aCollection asSortedCollection asArray.
    s isEmpty ifTrue: [^'-'].
    ^'n ' , s size printString , ' médiane ' , (s at: s size + 1 // 2) printString , ' ms max ' , s last printString , ' ms'
  ]
  GbBench class >> run [
    | db before during stop done r writer t bytes0 |
    db := ObjectDB open: (Fs getenv: 'ODB_DIR').
    db log segmentLimit: 1048576.
    1 to: 20 do: [:k | db transaction: [db at: k put: (self chain: 1000). db at: 100 + k put: (self chain: 1000)]].
    db transaction: [1 to: 20 do: [:k | db removeKey: 100 + k]].
    db closeSession.
    before := OrderedCollection new. during := OrderedCollection new.
    stop := false. done := Semaphore new.
    writer := [| i |
      i := 0.
      [stop] whileFalse: [| t0 |
        i := i + 1.
        t0 := Delay clock.
        db transaction: [db at: #counter put: i].
        (r isNil ifTrue: [before] ifFalse: [during]) add: Delay clock - t0 // 1000].
      db closeSession.
      done signal] fork.
    (Delay forMilliseconds: 1000) wait.
    bytes0 := db logBytes.
    r := #running.
    t := Delay clock.
    r := db collectGarbage.
    Transcript showCr: 'GC ' , (Delay clock - t // 1000) printString , ' ms : marquage ' , r markMs printString , ' ms, '
      , r reached printString , ' atteints, ' , r freed printString , ' rendus, ' , r moved printString , ' relogés, '
      , r retired size printString , ' segments rendus, verrou au plus ' , r lockMs printString , ' ms'.
    stop := true. done wait.
    Transcript showCr: 'commits avant : ' , (self stats: before).
    Transcript showCr: 'commits pendant le GC : ' , (self stats: during).
    "second passage (segments relogés au premier) sans écrivain"
    r := db collectGarbage.
    Transcript showCr: 'second GC : ' , r moved printString , ' relogés, ' , r retired size printString , ' segments rendus ; journal ' , bytes0 printString , ' -> ' , db logBytes printString , ' octets'.
    db close.
    Transcript showCr: (ObjectDB verify: (Fs getenv: 'ODB_DIR')) problems size printString , ' problème(s)'
  ]
]
Eval [ GbBench run ]
