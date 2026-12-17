"Base objet serveur, étape 8 (#292) : utilisateurs, droits par objet et audit au coordinateur.
 Authentification, politiques (propriétaire, lecteurs, écrivains, tous), politique par défaut des
 objets créés, lecture et écriture refusées même à un client hostile (trames forgées, lectures par
 emplacement), audit par la méta des trames, droits relus après un redémarrage, connexion par un
 nœud."
Object subclass: SecBox [ | v | v [ ^v ] v: x [ v := x ] ]

Eval [
  | stone sec admin alice bob acc r body v secretOid sharedOid pubOid node peer far |
  Processor timeSlice: 0.
  stone := DbStone on: '/sec'.
  admin := ObjectDB connect: stone access.
  admin transaction: [admin at: #pub put: (SecBox new v: 1). admin at: #secret put: nil. admin at: #shared put: nil].
  sec := stone enableSecurity.
  sec addUser: 'alice' password: 'pa' groups: #('staff').
  sec addUser: 'bob' password: 'pb' groups: #('guests').
  sec addPolicy: 'secret' owner: 'alice' readers: #() writers: #() world: #none.
  sec addPolicy: 'shared' owner: 'alice' readers: #('guests') writers: #('staff') world: #none.
  sec user: 'alice' defaultPolicy: 'secret'.
  "authentification"
  ([stone accessFor: 'alice' password: 'wrong'] on: DbError do: [:e | e messageText]) printNl.
  ([stone accessFor: 'carol' password: 'pa'] on: DbError do: [:e | e messageText]) printNl.
  alice := ObjectDB connect: (stone accessFor: 'alice' password: 'pa').
  bob := ObjectDB connect: (stone accessFor: 'bob' password: 'pb').
  "objets créés par alice : dans sa politique par défaut"
  alice transaction: [alice at: #secret put: (SecBox new v: 42). alice at: #shared put: (SecBox new v: 7)].
  admin begin.
  secretOid := admin oidOf: (admin at: #secret). sharedOid := admin oidOf: (admin at: #shared). pubOid := admin oidOf: (admin at: #pub).
  admin abort.
  {(sec policyOf: secretOid) name. (sec policyOf: sharedOid) name. sec policyOf: pubOid} printNl.
  sec assign: {sharedOid} policy: 'shared'.
  alice begin. {(alice at: #secret) v. (alice at: #shared) v} printNl. alice abort.
  "bob : public et partagé lisibles, secret non"
  bob begin.
  {(bob at: #pub) v. (bob at: #shared) v} printNl.
  ([(bob at: #secret) v] on: DbError do: [:e | e messageText]) printNl.
  bob abort.
  "bob : partagé en lecture seulement, public modifiable"
  ([bob transaction: [(bob at: #shared) v: 8]] on: DbError do: [:e | e messageText]) printNl.
  bob transaction: [(bob at: #pub) v: 2].
  alice begin. {(alice at: #shared) v. (alice at: #pub) v} printNl. alice abort.

  "client hostile : trame forgée, lectures directes"
  acc := stone accessFor: 'bob' password: 'pb'.
  r := acc acquire.
  body := (DbFrame new addOid: secretOid prev: 0 bytes: 'forged'; commit: 1; time: 0; yourself) payload key.
  ([acc append: (r at: 1) frame: body] on: DbError do: [:e | e messageText]) printNl.
  acc release: (r at: 1).
  ([acc record: secretOid at: 1000000] on: DbError do: [:e | e messageText]) printNl.
  "lecture groupée : rien de ce qui n'est pas lisible"
  (acc fetch: {secretOid} at: 1000000) isEmpty printNl.
  ((acc fetch: {1} at: 1000000) anySatisfy: [:e | (e at: 1) = secretOid]) printNl.
  v := stone database latestRecord: secretOid.
  ([acc bytesAt: {v segment. v offset. v size}] on: DbError do: [:e | e messageText]) printNl.
  ([acc bytesAt: {v segment. v offset. v size. secretOid}] on: DbError do: [:e | e messageText]) printNl.
  ([acc bytesAt: {v segment. v offset. v size. pubOid}] on: DbError do: [:e | e messageText]) printNl.
  acc detach.

  "audit : auteur de chaque version"
  ((stone auditOf: pubOid) collect: [:e | e at: 3]) printNl.
  ((stone auditOf: sharedOid) collect: [:e | e at: 3]) printNl.

  "après un redémarrage : utilisateurs, politiques et objets rangés relus"
  alice close. bob close. admin close.
  stone close.
  stone := DbStone on: '/sec'.
  stone enableSecurity.
  bob := ObjectDB connect: (stone accessFor: 'bob' password: 'pb').
  bob begin.
  {(bob at: #pub) v. (bob at: #shared) v} printNl.
  ([(bob at: #secret) v] on: DbError do: [:e | e messageText]) printNl.
  bob abort. bob close.

  "par un nœud : une facette de connexion seulement"
  node := Node named: 'secdb'.
  node service: [:p | stone serviceFor: p].
  node listenOn: 47541.
  peer := (Node named: 'secclient') connect: 'localhost:47541'.
  ([(peer root login: 'bob' password: 'nope') wait] on: Error do: [:e | e messageText]) printNl.
  far := ObjectDB connect: (peer root login: 'bob' password: 'pb') wait.
  far begin.
  (far at: #pub) v printNl.
  ([(far at: #secret) v] on: DbError do: [:e | e messageText]) printNl.
  far abort. far close.
  peer close. node close.
  stone close
]
