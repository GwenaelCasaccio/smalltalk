"Distribution, étape 3 : VM lancées à distance (NodeService, RemoteVm) — copie du modèle, scellée,
 évaluation, objet d'amorce joint par relais, erreur, code envoyé seulement s'il diffère puis
 vérifié, nombre de VM borné, VM tuée, VM tuées quand le pair est perdu"
Object subclass: NsGreeter [
  hello [ ^'salut' ]
]
Object subclass: NsSame [
  same [ ^#same ]
]
Eval [
  | alpha beta p vm vm2 ok services waitFor r |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 200]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  "le modèle d'abord : avant toute donnée de la session"
  VmWorld makeTemplate.
  services := OrderedCollection new.
  beta := Node named: 'beta'.
  beta service: [:peer | | s | s := NodeService forPeer: peer. s maxVms: 2. services add: s. s].
  beta listenOn: 47520.
  alpha := Node named: 'alpha'.
  p := alpha connect: 'localhost:47520'.
  vm := p root spawn wait.
  (FarRef isFarRef: vm) printNl.
  (vm evaluate: '3 + 4') wait printNl.
  (vm evaluate: '{1. #a. ''b''}') wait printNl.
  vm state wait printNl.
  vm isAlive wait printNl.
  "scellée : pas de conteneur à l'intérieur"
  (vm evaluate: '[VmWorld new. #cree] on: Error do: [:e | #refuse]') wait printNl.
  "objet d'amorce de la VM, joint par relais à travers beta"
  vm root ping wait printNl.
  (vm root evaluate: '6 * 7') wait printNl.
  "erreur dans la VM"
  ok := [(vm evaluate: '1/0') wait. #tenue] on: BrokenPromise do: [:e | e reason class name].
  ok printNl.
  ok := [(vm evaluate: '1 +') wait. #tenue] on: BrokenPromise do: [:e | e reason class name].
  ok printNl.
  ok := [(vm evaluate: 42) wait. #tenue] on: BrokenPromise do: [:e | e reason messageText].
  ok printNl.

  "--- code : une classe connue du modèle (#same), une classe changée depuis (#sent), une nouvelle"
  NsGreeter compile: 'hello ^''bonjour'''.
  Object subclass: #NsLate instanceVariableNames: 'x' classVariableNames: '' package: 'Tests'.
  NsLate compile: 'x ^x ifNil: [0]'.
  NsLate compile: 'bump x := self x + 1. ^x'.
  vm2 := (p spawnWith: {NsLate. NsGreeter. NsSame}) wait.
  vm2 codeReport wait printNl.
  (vm2 evaluate: 'NsGreeter new hello') wait printNl.
  (vm2 evaluate: 'NsLate new bump; bump') wait printNl.
  "la première VM, lancée avant le changement, garde l'ancienne méthode"
  (vm evaluate: 'NsGreeter new hello') wait printNl.

  "--- au plus deux VM pour ce pair"
  ok := [p root spawn wait. #lancee] on: BrokenPromise do: [:e | e reason messageText].
  ok printNl.
  vm2 kill wait printNl.
  vm2 isAlive wait printNl.
  ok := [(vm2 evaluate: '1') wait. #tenue] on: BrokenPromise do: [:e | e reason class name].
  ok printNl.
  "une place s'est libérée"
  r := p root spawn wait.
  (r evaluate: '1 + 1') wait printNl.

  "--- le pair est perdu : ses VM sont tuées"
  services size printNl.
  services first liveWorlds size printNl.
  p close.
  (waitFor value: [services first liveWorlds isEmpty]) printNl.
  beta close.
  Transcript showCr: 'fin'
]
