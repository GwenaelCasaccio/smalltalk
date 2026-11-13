"Base objet, étape 13 : outils (stats, verify, backup, commande odb, outil du bureau)"
Object subclass: DbThing [ | v link | v [ ^v ] v: x [ v := x ] link: l [ link := l ] ]

Eval [
  | db r v codec lg frame d s tool before |
  ObjectDB checkpointEvery: 3.
  db := ObjectDB open: '/tools'.
  db transaction: [db at: #a put: (DbThing new v: 1; yourself). db at: #b put: 'texte'].
  1 to: 4 do: [:i | db transaction: [(db at: #a) v: i]].
  db transaction: [db at: #tmp put: (DbThing new v: #jetable; yourself)].
  db transaction: [db removeKey: #tmp].
  ObjectDB checkpointEvery: 100.

  "--- statistiques et vérification d'une base saine"
  r := ObjectDB stats: '/tools'.
  {r statAt: 'commits'. r statAt: 'segments'. r statAt: 'point de reprise'} printNl.
  r := ObjectDB verify: '/tools'.
  {r isOk. r statAt: 'objets atteignables'. r statAt: 'objets inatteignables'. r notes size} printNl.
  (r shellString splitLines first) printNl.
  (ObjectDB verify: '/absente') problems printNl.

  "--- une référence pendante (écrite à la main dans le journal) est signalée"
  db close.
  codec := DbCodec on: DbSchema new.
  v := ObjectDB read: '/tools'.
  codec := DbCodec on: v schema.
  frame := DbFrame new.
  frame addOid: 50 prev: 0 bytes: (codec encode: (DbThing new v: 0; link: (Array new: 1); yourself) refs: [:o | 999]).
  frame infos: v schema pending.
  v close.
  lg := DbLog open: '/tools' lockPath: '/tools/lock' after: nil.
  lg append: frame.
  "(l'oid 50 n'est atteint par personne : la référence pendante n'est vue qu'en le rendant atteignable)"
  db := ObjectDB open: '/tools'.
  db transaction: [db at: #pendant put: (db objectAt: 50)].
  r := ObjectDB verify: '/tools'.
  {r isOk. r problems size. (r problems first indexOfSubstring: '999') > 0} printNl.
  db transaction: [db removeKey: #pendant].
  (ObjectDB verify: '/tools') isOk printNl.

  "--- un journal abîmé au milieu"
  db close.
  ObjectDB backup: '/tools' to: '/abime'.
  before := Fs read: '/abime/log-000001'.
  before at: 40 put: (Character value: ((before at: 40) value bitXor: 1)).
  Fs write: '/abime/log-000001' with: before.
  ((Fs names: '/abime') select: [:n | n startsWith: 'index-']) do: [:n | Fs unlink: '/abime/' , n].
  r := ObjectDB verify: '/abime'.
  {r isOk. (r problems first indexOfSubstring: 'corrupt') > 0} printNl.

  "--- sauvegarde : une base relisible, destination existante refusée"
  r := ObjectDB backup: '/tools' to: '/copie'.
  {r statAt: 'fichiers'. r statAt: 'commits'} printNl.
  ((ObjectDB read: '/copie') at: #a) v printNl.
  (ObjectDB verify: '/copie') isOk printNl.
  ([ObjectDB backup: '/tools' to: '/copie'] on: DbError do: [:e | e messageText]) printNl.
  "après compactage (génération) : la copie suit CURRENT"
  ObjectDB compact: '/tools'.
  ObjectDB backup: '/tools' to: '/copie2'.
  {(Fs names: '/copie2') asArray. ((ObjectDB read: '/copie2') at: #b)} printNl.

  "--- commande odb"
  (odb help splitLines first: 2) asArray printNl.
  ((odb stats: '/tools') shellString splitLines first) printNl.
  ((odb verify: '/tools') isOk) printNl.
  ((odb compact: '/tools') statAt: 'objets gardés') printNl.
  ((odb backup: '/tools' to: '/copie3') statAt: 'commits') printNl.
  ((odb open: '/tools') at: #a) v printNl.

  "--- outil du bureau"
  s := Screen width: 70 height: 16.
  d := Desktop on: s.
  tool := DbTool openIn: d dir: '/tools'.
  tool keys printNl.
  tool window title printNl.
  (tool labelOf: #a) printNl.
  tool statusText printNl.
  d draw.
  (((s text splitLines detect: [:l | (l indexOfSubstring: '#b') > 0] ifNone: ['']) indexOfSubstring: 'texte') > 0) printNl.
  ((s text indexOfSubstring: 'commits') > 0) printNl.
  ((odb open: '/tools') transaction: [(odb open: '/tools') at: #c put: 3]) printNl.
  tool handleKey: $r value.
  tool keys printNl.
  (tool menuEntries collect: [:a | a key]) asArray printNl.
  (d windows collect: [:w | w title]) asArray printNl.
  tool verify.
  (d windows collect: [:w | w title]) asArray printNl.
  ((Desktop tools collect: [:a | a key]) includes: 'Objets (base)') printNl
]
