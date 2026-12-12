"Distribution, étape 1 : CapTP sur un transport de messages entiers (VatTransportChannel) — deux
 bouts en mémoire, puis par une socket (réseau simulé de MemFs) : envois, références passées dans
 les deux sens, pipelining, erreurs lointaines, rien d'offert, messages illisibles ignorés, trame
 invalide et fermeture (références rompues)"
Object subclass: VnCounter [
  | n |
  add: k [ n := (n ifNil: [0]) + k. ^n ]
  value [ ^n ifNil: [0] ]
  echo: x [ ^x ]
  child [ ^VnCounter new ]
  fail [ ^self error: 'boum' ]
  never [ ^PromiseResolver new promise ]
  "un objet de l'autre bout, appelé en retour"
  call: aRef with: x [ ^aRef add: x ]
]
Eval [
  | pair a b r c local p ok srv server client sa sb raw done |
  Processor timeSlice: 0.
  #(#memoire #socket) do: [:kind |
    Transcript showCr: '--- ' , kind.
    kind = #memoire
      ifTrue: [
        pair := RpcMemoryTransport pair.
        a := VatTransportChannel on: (pair at: 1).
        b := VatTransportChannel on: (pair at: 2)]
      ifFalse: [
        srv := ServerSocket listenOn: 47500.
        done := Semaphore new.
        [server := srv accept. done signal] fork.
        client := (Socket connectTo: 'localhost' port: 47500) waitConnected; yourself.
        done wait.
        a := VatTransportChannel onSocket: client.
        b := VatTransportChannel onSocket: server].
    (a id < 0) printNl.
    b offer: VnCounter new.
    r := a remoteRoot.
    (FarRef isFarRef: r) printNl.
    (r add: 3) wait printNl.
    (r add: 4) wait printNl.
    r value wait printNl.
    "valeurs copiées"
    (r echo: {1. $a. 'b'. #c. nil. true. #[1 2]. 1/3. 2.5. {2. {3}}}) wait printNl.
    "un objet local revient tel quel (identité)"
    local := VnCounter new.
    ((r echo: local) wait == local) printNl.
    "objet exporté par l'autre bout"
    c := r child wait.
    (FarRef isFarRef: c) printNl.
    (c add: 10) wait printNl.
    "pipelining : message à la réponse avant son arrivée"
    ((r child) add: 7) wait printNl.
    "appel en retour : l'autre bout envoie à notre objet"
    (r call: local with: 5) wait printNl.
    local value printNl.
    "erreur lointaine"
    p := r fail.
    ok := [p wait. #tenue] on: BrokenPromise do: [:e | e reason class name , ' ' , e reason messageText].
    ok printNl.
    "rien d'offert de ce côté : l'autre bout reçoit une erreur"
    ok := [b remoteRoot value wait. #tenue] on: BrokenPromise do: [:e | e reason messageText].
    ok printNl.
    "un message illisible est ignoré, le lien continue"
    a transport send: 'V' , (String new: 3 withAll: (Character value: 200)).
    a transport send: 'Xinconnu'.
    (r add: 1) wait printNl.
    "fermeture : questions en attente rompues, références rompues"
    p := r never.
    (r add: 0) wait printNl.
    b close.
    ok := [p wait. #tenue] on: BrokenPromise do: [:e | e reason class name].
    ok printNl.
    a isGone printNl.
    r isBroken printNl.
    ok := [(r add: 1) wait. #tenue] on: BrokenPromise do: [:e | e reason class name].
    ok printNl.
    kind = #socket ifTrue: [srv close]].

  "--- trame invalide (longueur au-delà de Framing limit) : le canal se ferme"
  srv := ServerSocket listenOn: 47501.
  done := Semaphore new.
  [server := srv accept. done signal] fork.
  raw := (Socket connectTo: 'localhost' port: 47501) waitConnected; yourself.
  done wait.
  sb := VatTransportChannel onSocket: server.
  sb offer: VnCounter new.
  sa := sb vatConnection.
  raw send: (String new: 4 withAll: (Character value: 255)).
  ok := false.
  50 timesRepeat: [ok ifFalse: [(Delay forMilliseconds: 10) wait. ok := sb isGone]].
  ok printNl.
  sa isGone printNl.
  raw close.
  srv close.

  "--- message trop grand : refusé à l'envoi, le lien reste"
  pair := RpcMemoryTransport pair.
  a := VatTransportChannel on: (pair at: 1).
  b := VatTransportChannel on: (pair at: 2).
  b offer: VnCounter new.
  r := a remoteRoot.
  ok := [(r echo: (String new: Framing limit withAll: $x)) wait. #envoye] on: BrokenPromise do: [:e | e reason class name].
  ok printNl.
  (r add: 2) wait printNl.
  a close.
  ok := false.
  50 timesRepeat: [ok ifFalse: [(Delay forMilliseconds: 10) wait. ok := b isGone]].
  ok printNl.
  Transcript showCr: 'fin'
]
