"Serveur de discussion : les changements de présence sont regroupés (presenceDelay) — 20 arrivées
 puis 20 départs d'un coup ne donnent que quelques trames à un observateur (avant : une par
 changement), et sa liste des connectés reste juste"
Eval [
  | srv login obs others frames online upTo t0 apply |
  srv := ChatServer new directory: '/presence'; port: 7450; tls: false; openRegistration: true; iterations: 2; rateLimit: 0; yourself.
  srv startInBackground.
  login := [:nick | | c |
    c := ChatProtocol channel: ((Socket connectTo: 'localhost' port: 7450) waitConnected; yourself).
    c send: (CLogin new nick: nick; password: 'motdepasse'; create: true; yourself).
    c].
  upTo := [:c :cls | | x | [(x := c receive) isNil or: [x isKindOf: cls]] whileFalse. x].
  obs := login value: 'obs'.
  online := (upTo value: obs value: SPresence) online asOrderedCollection.
  online asArray printNl.
  apply := [:p |
    p departed do: [:x | online remove: x ifAbsent: [nil]].
    p arrived do: [:x | (online includes: x) ifFalse: [online add: x]]].
  others := (1 to: 20) collect: [:i | login value: 'u' , i printString].
  others do: [:c | upTo value: c value: SWelcome].
  "arrivées : l'observateur les voit toutes, en peu de trames"
  frames := 0.
  t0 := Delay millisecondClock.
  [online size < 21 and: [Delay millisecondClock - t0 < 10000]] whileTrue: [
    apply value: (upTo value: obs value: SPresence). frames := frames + 1].
  online size printNl.
  "(sans regroupement : 20 ; avec, quelques-unes selon le rythme des connexions)"
  (frames < 10) printNl.
  "départs d'un coup : idem"
  others do: [:c | c close].
  frames := 0.
  t0 := Delay millisecondClock.
  [online size > 1 and: [Delay millisecondClock - t0 < 10000]] whileTrue: [
    apply value: (upTo value: obs value: SPresence). frames := frames + 1].
  online asArray printNl.
  "(sans regroupement : 20 ; avec, quelques-unes selon le rythme des connexions)"
  (frames < 10) printNl.
  srv online printNl.
  obs close.
  srv stop
]
