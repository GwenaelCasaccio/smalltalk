"Base objet, étape 3 : journal (trames de commit, SHA-256, segments, reprise après coupure)"
Eval [
  | log f g r frames dir total ok n bad seen d2 data mk raw |
  "frame de test : une forme, deux versions, une méta"
  mk := [:tag | | fr |
    fr := DbFrame new.
    fr infos: {DbClassInfo id: 1 className: 'Foo' fieldNames: #('a' 'b') format: 0}.
    fr addOid: 1 prev: 0 bytes: 'premier ' , tag.
    fr addOid: 2 prev: 0 bytes: 'second ' , tag.
    fr meta: 'meta ' , tag.
    fr].

  "--- écriture et relecture"
  log := DbLog open: '/db'.
  {log lastCommit. log segments. log endSize} printNl.
  f := log append: (mk value: 'A').
  {f commit. f segment. f position. f size} printNl.
  (log bytesOf: f records first) printNl.
  (log bytesOf: f records last) printNl.
  g := log append: (mk value: 'B').
  {g commit. g position = (f position + f size)} printNl.
  log := DbLog open: '/db'.
  log lastCommit printNl.
  frames := OrderedCollection new.
  log framesDo: [:x | frames add: x].
  (frames collect: [:x | {x commit. x meta. x infos first className. x infos first fieldNames. (x records collect: [:y | y oid]) asArray}]) asArray printNl.
  (frames collect: [:x | log bytesOf: x records last]) asArray printNl.
  ((Fs names: '/db') asArray) printNl.

  "--- coupure à chaque octet de la trame d'un commit non synchronisé"
  total := nil. n := 0. bad := OrderedCollection new.
  seen := Set new.
  0 to: 1000 do: [:k |
    (total isNil or: [k <= total]) ifTrue: [
      dir := '/cut' , k printString.
      log := DbLog open: dir.
      log append: (mk value: 'A').
      log sync: false.
      total := (log append: (mk value: 'B')) size.
      Fs simulateCrash: k.
      log := DbLog open: dir.
      r := log lastCommit.
      seen add: r.
      ok := r = (k >= total ifTrue: [2] ifFalse: [1]).
      "le journal repris accepte de nouveaux commits, relus intacts"
      log append: (mk value: 'C').
      log := DbLog open: dir.
      frames := OrderedCollection new.
      log framesDo: [:x | frames add: x].
      ok := ok and: [(frames collect: [:x | x commit]) asArray = (1 to: r + 1) asArray
        and: [(log bytesOf: frames last records first) = 'premier C'
        and: [(log bytesOf: frames first records last) = 'second A']]].
      ok ifFalse: [bad add: k].
      n := n + 1]].
  {n. total. bad asArray. seen asArray sort: [:a :b | a <= b]; yourself} printNl.

  "--- corruption : une trame fausse suivie de trames valides n'est pas une coupure"
  log := DbLog open: '/cor'.
  f := log append: (mk value: 'A').
  log append: (mk value: 'B').
  raw := Fs read: '/cor/log-000001'.
  raw at: f position + 20 put: (Character value: ((raw at: f position + 20) value bitXor: 1)).
  Fs write: '/cor/log-000001' with: raw.
  Fs fsync: '/cor/log-000001'.
  r := [DbLog open: '/cor'. #ouvert] on: DbError do: [:e | e messageText].
  r printNl.
  "rien n'a été modifié"
  ((Fs size: '/cor/log-000001') = raw size) printNl.
  "la dernière trame fausse : traitée comme une écriture interrompue"
  log := DbLog open: '/cor2'.
  log append: (mk value: 'A').
  g := log append: (mk value: 'B').
  raw := Fs read: '/cor2/log-000001'.
  raw at: g position + 20 put: (Character value: ((raw at: g position + 20) value bitXor: 1)).
  Fs write: '/cor2/log-000001' with: raw.
  log := DbLog open: '/cor2'.
  {log lastCommit. (Fs size: '/cor2/log-000001') = g position} printNl.

  "--- segments"
  log := DbLog open: '/seg'.
  log segmentLimit: 200.
  1 to: 5 do: [:i | log append: (mk value: i printString)].
  log segments printNl.
  (Fs names: '/seg') asArray printNl.
  log := DbLog open: '/seg'.
  log segmentLimit: 200.
  {log lastCommit. (log append: (mk value: 'x')) commit} printNl.
  frames := OrderedCollection new.
  log framesDo: [:x | frames add: {x commit. x segment}].
  frames asArray printNl.
  frames := OrderedCollection new.
  log framesFrom: 3 do: [:x | frames add: x commit].
  frames asArray printNl.
  Fs unlink: '/seg/log-000002'.
  ([DbLog open: '/seg'] on: DbError do: [:e | e messageText]) printNl.

  "--- en-tête déchiré : segment refait vide ; en-tête faux : refusé"
  Fs mkdir: '/hdr'.
  Fs write: '/hdr/log-000001' with: 'ODB'.
  log := DbLog open: '/hdr'.
  {log lastCommit. Fs read: '/hdr/log-000001'} printNl.
  Fs write: '/hdr/log-000001' with: 'NOTALOG!'.
  ([DbLog open: '/hdr'] on: DbError do: [:e | e messageText]) printNl.

  "--- deux journaux sur le même répertoire (deux processus) : rattrapage"
  log := DbLog open: '/two'.
  d2 := DbLog open: '/two'.
  frames := OrderedCollection new.
  d2 listener: [:x | frames add: x commit].
  log append: (mk value: 'A').
  {d2 catchUp. d2 lastCommit. frames asArray} printNl.
  "un ajout rattrape d'abord ce que les autres ont écrit"
  log append: (mk value: 'B').
  (d2 append: (mk value: 'C')) commit printNl.
  frames asArray printNl.
  {log catchUp. log lastCommit} printNl.
  (DbLog open: '/two') lastCommit printNl.
  "le verrou est rendu après chaque ajout"
  (Fs tryLock: '/two/lock' exclusive: true) release; isHeld.
  "une trame en cours d'écriture (ou déchirée) arrête la lecture sans rien couper ; l'écrivain suivant la coupe"
  Fs append: '/two/log-000001' with: 'ODBC' , (String new: 3 withAll: (Character value: 0)).
  {log catchUp. log lastCommit} printNl.
  (log append: (mk value: 'D')) commit printNl.
  {d2 catchUp. d2 lastCommit. (DbLog open: '/two') lastCommit} printNl.
  "nouveau segment créé par l'autre : suivi"
  log segmentLimit: 100.
  log append: (mk value: 'E').
  {d2 catchUp. d2 segments. d2 lastCommit} printNl.
  (log bytesOf: (d2 append: (mk value: 'F')) records first) printNl.
  {log catchUp. log lastCommit} printNl
]
