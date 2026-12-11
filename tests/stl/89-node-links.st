"Distribution, étape 4 : moniteurs et liens entre VM locales et VM lancées chez un pair — mort
 tuée, mort par erreur fatale, VM déjà morte, nœud perdu (#nodedown), lien qui tue l'autre côté,
 lien qui prévient (trapExit), lien et moniteur annulés"
Eval [
  | alpha beta p vm vm2 local local2 log m l waitFor |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  VmWorld makeTemplate.
  beta := Node named: 'beta'.
  beta service: [:peer | NodeService forPeer: peer].
  beta listenOn: 47530.
  alpha := Node named: 'alpha'.
  p := alpha connect: 'localhost:47530'.
  log := OrderedCollection new.

  "--- moniteur d'une VM distante tuée"
  vm := p root spawn wait.
  m := VmMonitor on: vm do: [:r | log add: 'vm : ' , r printString].
  (vm evaluate: '1') wait printNl.
  vm kill.
  (waitFor value: [log size = 1]) printNl.
  log removeFirst printNl.
  m hasFired printNl.

  "--- mort par erreur fatale dans la VM"
  vm := p root spawn wait.
  VmMonitor on: vm do: [:r | log add: 'fatale : ' , r printString].
  vm evaluate: 'VmWorld primDie: 5'.
  (waitFor value: [log size = 1]) printNl.
  log removeFirst printNl.

  "--- VM déjà morte : tout de suite"
  VmMonitor on: vm do: [:r | log add: 'déjà : ' , r printString].
  (waitFor value: [log size = 1]) printNl.
  log removeFirst printNl.

  "--- VM locale"
  local := VmWorld fromTemplate.
  VmMonitor on: local do: [:r | log add: 'locale : ' , r printString].
  local kill.
  (waitFor value: [log size = 1]) printNl.
  log removeFirst printNl.

  "--- lien : la mort de la VM distante tue la VM locale, et inversement"
  vm := p root spawn wait.
  local := VmWorld fromTemplate.
  VmLink link: vm with: local.
  vm kill.
  (waitFor value: [local isAlive not]) printNl.
  vm := p root spawn wait.
  local := VmWorld fromTemplate.
  VmLink link: local with: vm.
  local kill.
  (waitFor value: [[vm isAlive wait not] on: BrokenPromise do: [:e | true]]) printNl.

  "--- trapExit : prévenu au lieu d'être tué"
  vm := p root spawn wait.
  local := VmWorld fromTemplate.
  VmLink link: local with: vm trapExit: [:dead :r | log add: {dead == vm. r}].
  vm kill.
  (waitFor value: [log size = 1]) printNl.
  log removeFirst printNl.
  local isAlive printNl.
  local kill.

  "--- lien annulé : rien ne se passe"
  vm := p root spawn wait.
  local := VmWorld fromTemplate.
  l := VmLink link: vm with: local.
  l unlink.
  vm kill.
  (Delay forMilliseconds: 200) wait.
  local isAlive printNl.
  local kill.

  "--- nœud perdu : #nodedown pour le moniteur, la VM locale liée meurt, le nœud tue ses VM"
  vm := p root spawn wait.
  vm2 := p root spawn wait.
  local2 := VmWorld fromTemplate.
  VmMonitor on: vm do: [:r | log add: 'nœud : ' , r printString].
  VmLink link: vm2 with: local2.
  (beta peerNamed: 'alpha') close.
  (waitFor value: [log size = 1]) printNl.
  log removeFirst printNl.
  (waitFor value: [local2 isAlive not]) printNl.
  p isAlive printNl.
  beta close.
  Transcript showCr: 'fin'
]
