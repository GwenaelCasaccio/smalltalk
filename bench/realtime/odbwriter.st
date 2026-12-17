"Base objet serveur, étape 0 (#284) : un processus écrivain (lancé par bench/odbwriters.sh, plusieurs
 à la fois sur la même base). $ODB_DIR : la base ; $ODB_ID : numéro de l'écrivain ; $ODB_TX : objets
 par transaction (10) ; $ODB_COUNT : transactions (200) ; $ODB_MODE : disjoint (par défaut : chaque
 écrivain change seulement sa boîte, rangée sous #w<numéro>) ou shared (tous rangent sous la racine :
 conflits de commit, la transaction recommencée). Écrit une ligne : numéro, transactions, durée
 totale, plus longue transaction (ms), conflits."

Object subclass: OdbWriterBox [
  | last |
  last: o [ last := o ]
]

Object subclass: OdbWriterItem [
  | n next |
  n: i [ n := i ]
  next: o [ next := o ]
]

Eval [
  | dir id tx count db t0 worst shared conflicts box retry |
  dir := Fs getenv: 'ODB_DIR'.
  id := ((Fs getenv: 'ODB_ID') ifNil: ['0']) asNumber.
  tx := ((Fs getenv: 'ODB_TX') ifNil: ['10']) asNumber.
  count := ((Fs getenv: 'ODB_COUNT') ifNil: ['200']) asNumber.
  shared := (Fs getenv: 'ODB_MODE') = 'shared'.
  "$ODB_STONE=hôte:port : par le coordinateur (bench/realtime/odbstone.st), sinon le répertoire"
  db := (Fs getenv: 'ODB_STONE') isNil
    ifTrue: [ObjectDB open: dir]
    ifFalse: [ObjectDB connect: ((Node named: 'client') connect: (Fs getenv: 'ODB_STONE')) root].
  conflicts := 0.
  "une transaction recommencée tant qu'elle est en conflit"
  retry := [:block | | done |
    done := false.
    [done] whileFalse: [
      [db transaction: block. done := true] on: CommitConflict do: [:e | conflicts := conflicts + 1. e return: nil]]].
  shared ifFalse: [
    retry value: [db at: ('w' , id printString) asSymbol put: (box := OdbWriterBox new)].
    box := db at: ('w' , id printString) asSymbol].
  worst := 0.
  t0 := Delay clock.
  1 to: count do: [:t | | ti |
    ti := Delay clock.
    retry value: [| head x |
      head := x := OdbWriterItem new n: t.
      2 to: tx do: [:i | | y | y := OdbWriterItem new n: i. x next: y. x := y].
      shared ifTrue: [db at: id * 1000000 + t put: head] ifFalse: [box last: head]].
    worst := worst max: Delay clock - ti].
  Transcript showCr: 'écrivain ' , id printString , ' : ' , count printString , ' tx en ' , (Delay clock - t0 // 1000) printString
    , ' ms, la plus longue ' , (worst // 1000) printString , ' ms, ' , conflicts printString , ' conflit(s)'.
  db close
]
