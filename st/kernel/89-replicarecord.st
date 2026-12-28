"Outils réseau 3 (épique #149, #147) : voyage dans le temps d'une réplique. Une réplique est
 déterministe à partir de son flot : l'enregistrer (instantané de départ et événements) suffit pour
 la rejouer jusqu'à n'importe quel événement, à part.

   rec := session startRecording: 10000.     instantané de la réplique, puis chaque événement
   …  session stopRecording.                 (arrêté aussi quand la réplique est reprise)
   r := SessionReplay on: rec.
   r stepTo: 42.   r step.   r toTime: us.   position : événement 42 appliqué (0 : l'instantané)
   r digest.   r modelText.   r evaluate: 'ReplicaWorld model size'.   r close.
   SessionReplay firstDivergenceOf: recA and: recB    premier événement après lequel les deux
                                                      rejeux diffèrent (dichotomie), ou nil

 La réplique rejouée est une ReplicaWorld comme une autre (scellée : ni fichiers, ni réseau, ni
 horloge de l'hôte) ; elle ne parle qu'à l'outil, jamais à la session. Demander une empreinte ou
 évaluer y est une entrée (la mémoire change) : le rejeu est alors repris de l'instantané au pas
 suivant. Un enregistrement peut venir d'un pair (bytes, fromBytes:) : relu par Wire, chaque champ
 vérifié, et ses entrées sont relues par Wire au rejeu."

Object subclass: SessionRecording [
  | snapshot startSeq startTime events max stopped room participant |
  SessionRecording class >> snapshot: aString seq: n time: us max: m [ ^self new setSnapshot: aString seq: n time: us max: m ]
  setSnapshot: aString seq: n time: us max: m [
    snapshot := aString. startSeq := n. startTime := us. max := m. events := OrderedCollection new. stopped := nil
  ]
  room: aString participant: p [ room := aString. participant := p ]
  room [ ^room ]
  participant [ ^participant ]
  "instantané de la réplique (octets de la VM, compressés)"
  snapshot [ ^snapshot ]
  startSeq [ ^startSeq ]
  startTime [ ^startTime ]
  max [ ^max ]
  "événements : {numéro du flot. heure (µs). octets Wire de l'entrée {#in. x}, ou nil : un top}"
  events [ ^events ]
  size [ ^events size ]
  at: i [ ^events at: i ]
  "dans la session (sous son verrou) : un événement appliqué"
  note: seq at: us input: aStringOrNil [
    stopped isNil ifFalse: [^self].
    events size >= max ifTrue: [^self stop: 'plein'].
    events addLast: {seq. us. aStringOrNil}
  ]
  "copie arrêtée qui partage l'instantané (plusieurs Mo), l'entrée de l'événement i remplacée
   (octets Wire de {#in. x}, nil : un top) : « et si ce participant avait reçu autre chose ? »"
  withInput: aStringOrNil at: i [
    | r |
    r := SessionRecording snapshot: snapshot seq: startSeq time: startTime max: events size.
    r room: room participant: participant.
    events doWithIndex: [:e :j | r events addLast: (j = i ifTrue: [{e at: 1. e at: 2. aStringOrNil}] ifFalse: [e])].
    r stop: 'modifié'.
    ^r
  ]
  stop: aString [ stopped isNil ifTrue: [stopped := aString] ]
  isStopped [ ^stopped notNil ]
  "pourquoi l'enregistrement s'est arrêté (nil : en cours)"
  stopReason [ ^stopped ]
  "heure de l'événement i (0 : celle de l'instantané)"
  timeAt: i [ ^i = 0 ifTrue: [startTime] ifFalse: [(events at: i) at: 2] ]
  seqAt: i [ ^i = 0 ifTrue: [startSeq] ifFalse: [(events at: i) at: 1] ]
  "dernier événement à l'heure us ou avant (0 : aucun)"
  indexAtTime: us [
    | k |
    k := 0.
    events doWithIndex: [:e :i | (e at: 2) <= us ifTrue: [k := i]].
    ^k
  ]
  "--- persistance et pairs : Wire de {#recording1. salle. participant. numéro. heure. instantané. événements}"
  bytes [ ^Wire encode: {#recording1. room. participant. startSeq. startTime. snapshot. events asArray} ]
  "un enregistrement relu d'octets non fiables : chaque champ vérifié (SessionRecordingError sinon)"
  SessionRecording class >> fromBytes: aString [
    | v r prev |
    v := [Wire decode: aString] on: WireError do: [:e | ^SessionRecordingError signal: 'enregistrement illisible'].
    ((v isKindOf: Array) and: [v size = 7 and: [v first = #recording1]]) ifFalse: [^SessionRecordingError signal: 'pas un enregistrement'].
    (((v at: 4) isKindOf: Integer) and: [((v at: 5) isKindOf: Integer) and: [(v at: 6) isString and: [(v at: 7) isKindOf: Array]]])
      ifFalse: [^SessionRecordingError signal: 'enregistrement mal formé'].
    prev := v at: 4.
    (v at: 7) do: [:e |
      ((e isKindOf: Array) and: [e size = 3 and: [((e at: 1) isKindOf: Integer) and: [((e at: 2) isKindOf: Integer)
        and: [(e at: 3) isNil or: [(e at: 3) isString]]]]]) ifFalse: [^SessionRecordingError signal: 'événement mal formé'].
      (e at: 1) > prev ifFalse: [^SessionRecordingError signal: 'numéros du flot dans le désordre'].
      prev := e at: 1].
    r := self snapshot: (v at: 6) seq: (v at: 4) time: (v at: 5) max: (v at: 7) size.
    ((v at: 2) isNil or: [(v at: 2) isString]) ifTrue: [r room: (v at: 2) participant: (v at: 3)].
    (v at: 7) do: [:e | r events addLast: e].
    r stop: 'relu'.
    ^r
  ]
  printOn: aStream [
    aStream nextPutAll: 'un enregistrement ('; print: events size; nextPutAll: ' événement(s) depuis le n° '; print: startSeq.
    stopped isNil ifFalse: [aStream nextPutAll: ', '; nextPutAll: stopped].
    aStream nextPut: $)
  ]
]

Error subclass: SessionRecordingError [ ]

Object subclass: SessionReplay [
  | recording world at dirty |
  SessionReplay class >> on: aRecording [ ^self new setRecording: aRecording ]
  setRecording: aRecording [ recording := aRecording. at := nil. dirty := false ]
  recording [ ^recording ]
  "position : nombre d'événements appliqués depuis l'instantané (nil : pas encore de réplique)"
  position [ ^at ]
  world [ ^world ]
  "la réplique reprise de l'instantané (l'ancienne arrêtée)"
  reset [
    | k s off |
    self close.
    k := ReplicaWorld snapshotNew.
    s := recording snapshot.
    off := 1.
    "morceaux de 64 Ko, comme ceux d'une session (leurs copies meurent jeunes)"
    [off <= s size] whileTrue: [| e |
      e := off + 65535 min: s size.
      ReplicaWorld snapshotAppend: k data: (s copyFrom: off to: e).
      off := e + 1].
    world := ReplicaWorld fromSnapshot: k.
    at := 0.
    dirty := false
  ]
  "après l'événement i (0 : l'instantané) ; repris de l'instantané pour revenir en arrière ou après
   une empreinte ou une évaluation"
  stepTo: i [
    | n |
    n := (i max: 0) min: recording size.
    (world isNil or: [dirty or: [at > n]]) ifTrue: [self reset].
    [at < n] whileTrue: [
      at := at + 1.
      self apply: (recording at: at)].
    ^at
  ]
  step [ ^self stepTo: (at ifNil: [0]) + 1 ]
  "après le dernier événement à l'heure us ou avant"
  toTime: us [ ^self stepTo: (recording indexAtTime: us) ]
  "un événement enregistré : relu par Wire (il peut venir d'un pair), comme dans la session"
  apply: e [
    | m |
    m := (e at: 3) isNil ifTrue: [nil] ifFalse: [[Wire decode: (e at: 3)] on: WireError do: [:x | nil]].
    ((m isKindOf: Array) and: [m size = 2 and: [m first = #in]])
      ifTrue: [world input: (m at: 2) at: (e at: 2)]
      ifFalse: [world tick: (e at: 2)]
  ]
  "empreinte de la réplique rejouée à la position (le pas suivant repart de l'instantané)"
  digest [
    | d |
    world isNil ifTrue: [self stepTo: 0].
    d := world digest.
    dirty := true.
    ^d
  ]
  "évalue aString dans la réplique rejouée (inspecter le modèle : 'ReplicaWorld model') ;
   sa valeur imprimée, ou le texte de l'erreur"
  evaluate: aString [
    | r end |
    world isNil ifTrue: [self stepTo: 0].
    world outputs.
    world eval: aString at: (recording timeAt: at).
    dirty := true.
    end := Delay millisecondClock + 30000.
    [Delay millisecondClock < end] whileTrue: [
      r := world nextOutputTimeoutMs: 1000.
      (r notNil and: [r first = #result]) ifTrue: [^r at: 2].
      (r notNil and: [r first = #error]) ifTrue: [^'erreur : ' , (r at: 3) displayString]].
    ^'(pas de réponse de la réplique)'
  ]
  "le modèle imprimé (printString dans la réplique)"
  modelText [ ^self evaluate: 'ReplicaWorld model' ]
  close [
    world isNil ifFalse: [[world kill] on: Error do: [:e | nil]].
    world := nil.
    at := nil
  ]
  printOn: aStream [
    aStream nextPutAll: 'un rejeu ('; print: recording; nextPutAll: ' à la position '; print: at; nextPut: $)
  ]
  "--- divergence : premier événement i après lequel les rejeux de recA et recB diffèrent (0 : dès
   l'instantané), sur le plus long début où les deux ont les mêmes numéros du flot ; nil s'ils
   s'accordent jusqu'au bout. Dichotomie : chaque sonde rejoue les deux depuis l'instantané (une
   empreinte change la mémoire de la réplique)"
  SessionReplay class >> firstDivergenceOf: recA and: recB [
    | a b n lo hi same |
    recA startSeq = recB startSeq ifFalse: [^SessionRecordingError signal: 'enregistrements commencés à des numéros différents'].
    n := 0.
    [n < (recA size min: recB size) and: [(recA seqAt: n + 1) = (recB seqAt: n + 1)]] whileTrue: [n := n + 1].
    a := SessionReplay on: recA.
    b := SessionReplay on: recB.
    same := [:i | a stepTo: i. b stepTo: i. a digest = b digest].
    [(same value: 0) ifFalse: [^0].
     (same value: n) ifTrue: [^nil].
     lo := 0. hi := n.
     [hi - lo > 1] whileTrue: [| mid |
       mid := lo + hi quo: 2.
       (same value: mid) ifTrue: [lo := mid] ifFalse: [hi := mid]].
     ^hi] ensure: [a close. b close]
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Delay Error Integer Object OrderedCollection ReplicaWorld Wire WireError"
