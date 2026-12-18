"Base objet serveur, étape 3 (#287) : mémoire et débit des gems (DbGemPool). $ODB_DIR : la base
 (créée, puis retirée par l'appelant) ; $ODB_OBJECTS : objets préchauffés (20000) ; $ODB_GEMS :
 gems (4). Compare un groupe dont le modèle a tout préchargé (versions partagées par les gems) à
 un groupe sans préchauffage dont chaque gem charge tout elle-même (session isolée) : mémoire
 privée (Anonymous de /proc/self/smaps_rollup) ajoutée par le groupe, puis requêtes par seconde.
 Chaque ligne : « clé valeur unité »."
Object subclass: GemBenchItem [ | n label | n [ ^n ] n: x [ n := x. label := 'élément ' , x printString ] ]
Object subclass: GemBench [
  GemBench class >> anonKb [
    | s |
    s := [Fs read: '/proc/self/smaps_rollup'] on: Error do: [:e | ^0].
    s splitLines do: [:l | | i |
      (l startsWith: 'Anonymous:') ifTrue: [
        i := (l copyFrom: 11 to: l size) trimSeparators.
        ^(i copyFrom: 1 to: (i indexOf: $ ) - 1) asNumber]].
    ^0
  ]
  GemBench class >> env: name default: n [ ^((Fs getenv: name) ifNil: [n printString]) asNumber ]
  GemBench class >> line: key value: v unit: u [ Transcript showCr: key , ' ' , v printString , ' ' , u ]
  GemBench class >> run [
    | stone db n k sum load pools |
    n := self env: 'ODB_OBJECTS' default: 20000.
    k := self env: 'ODB_GEMS' default: 4.
    VmWorld makeTemplate.
    stone := DbStone on: (Fs getenv: 'ODB_DIR').
    db := ObjectDB connect: stone access.
    db transaction: [db at: #items put: ((1 to: n) collect: [:i | GemBenchItem new n: i; yourself]) asOrderedCollection].
    sum := '[:db | (db at: #items) inject: 0 into: [:s :x | s + x n]]'.
    pools := OrderedCollection new.
    {{'partagé'. true}. {'isolé'. false}} do: [:c | | a0 pool t r |
      Smalltalk gc.
      a0 := self anonKb.
      pool := DbGemPool on: stone size: k warm: ((c at: 2) ifTrue: [sum] ifFalse: [nil]).
      "chaque gem lit tout une fois (préchauffée : rien à charger)"
      t := Delay clock.
      pool gems do: [:g | g evaluate: 'DbGem read: ' , sum printString].
      self line: (c at: 1) , ' : première lecture par gem' value: (Delay clock - t) // k // 1000 unit: 'ms'.
      Smalltalk gc.
      self line: (c at: 1) , ' : mémoire privée de ' , k printString , ' gems' value: self anonKb - a0 // 1024 unit: 'Mo'.
      t := Delay clock.
      r := 0.
      (1 to: k * 2) collect: [:i | [20 timesRepeat: [pool read: '[:db | (db at: #items) first n]'. r := r + 1]] fork].
      [r < (k * 40)] whileTrue: [(Delay forMilliseconds: 5) wait].
      self line: (c at: 1) , ' : petites requêtes' value: r * 1000000 // (Delay clock - t) unit: 'requêtes/s'.
      pools add: pool].
    pools do: [:p | p close].
    db close. stone close
  ]
]
Eval [ GemBench run ]
