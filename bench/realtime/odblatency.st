"Base objet serveur, étape 0 (#284) : latence entre le commit d'un processus et sa visibilité dans
 un autre (lancé par bench/odblatency.sh). $ODB_ROLE : writer (range l'heure murale, en µs, sous
 #stamp, $ODB_COUNT fois, toutes les $ODB_PERIOD ms) ou reader (rattrape le journal, catchUp, sans
 attendre, et note l'écart entre l'heure murale à la lecture et celle rangée). $ODB_POLL : attente
 du lecteur entre deux rattrapages, en ms (0 : aucune)."

Eval [
  | dir role count period poll db now seen lat |
  dir := Fs getenv: 'ODB_DIR'.
  role := Fs getenv: 'ODB_ROLE'.
  count := ((Fs getenv: 'ODB_COUNT') ifNil: ['100']) asNumber.
  period := ((Fs getenv: 'ODB_PERIOD') ifNil: ['20']) asNumber.
  poll := ((Fs getenv: 'ODB_POLL') ifNil: ['0']) asNumber.
  now := [| w | w := Fs wallClock. (w at: 1) * 1000000 + (w at: 2)].
  "$ODB_STONE=hôte:port : par le coordinateur (bench/realtime/odbstone.st), sinon le répertoire"
  db := (Fs getenv: 'ODB_STONE') isNil
    ifTrue: [ObjectDB open: dir]
    ifFalse: [ObjectDB connect: ((Node named: 'client') connect: (Fs getenv: 'ODB_STONE')) root].
  role = 'init' ifTrue: [db transaction: [db at: #seq put: 0]. ^db close].
  role = 'writer'
    ifTrue: [
      1 to: count do: [:i |
        db transaction: [db at: #stamp put: now value. db at: #seq put: i].
        (Delay forMilliseconds: period) wait].
      db transaction: [db at: #seq put: -1]]
    ifFalse: [
      lat := OrderedCollection new.
      seen := 0.
      [seen = -1] whileFalse: [| s |
        db catchUp.
        s := db transaction: [db at: #seq ifAbsent: [0]].
        (s ~= seen and: [s > 0]) ifTrue: [lat add: now value - (db transaction: [db at: #stamp])].
        seen := s.
        poll > 0 ifTrue: [(Delay forMilliseconds: poll) wait]].
      lat := lat asSortedCollection asArray.
      lat isEmpty ifTrue: [Transcript showCr: 'lecteur : aucun commit vu'. ^db close].
      Transcript showCr: 'lecteur : ' , lat size printString , ' commits vus ; latence (µs) médiane '
        , (lat at: lat size + 1 // 2) printString , ', 90 % ' , (lat at: (lat size * 9 // 10 max: 1)) printString
        , ', max ' , lat last printString].
  db close
]
