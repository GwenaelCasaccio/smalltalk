"Croquet, étape 3 : réflecteur (réseau simulé de MemFs, horloge virtuelle) — trames (aller-retour,
 refus), salle : accueil, arrivées, entrées numérotées sans trou et dans le même ordre pour tous,
 heure qui ne recule pas, tops quand rien ne se passe, départs, salles séparées, refus (pas de J,
 trame invalide, salle pleine) ; deux répliques nourries par le réflecteur restent identiques"
Eval [
  | on1 waitFor r c1 c2 c3 ev1 ev2 ev3 msgs seqs times raw f bad rep1 rep2 pump d1 d2 t0 |
  Processor timeSlice: 0.
  waitFor := [:blk | | k | k := 0. [blk value or: [k >= 300]] whileFalse: [(Delay forMilliseconds: 10) wait. k := k + 1]. blk value].
  "--- trames"
  {#(#join 'salle'). #(#submit 'x'). #(#submit ''). #(#welcome 7 3 2 2 #(1 2)). #(#direct 3 'abc'). #(#direct 1 ''). #(#message 1 99 2 'abc'). #(#message 4294967296 1 1 '').
   #(#arrived 1 2 3). #(#departed 4 5 6). #(#tick 8 1234567). #(#error 'non')} do: [:e |
     ((ReflectorFrame decode: (ReflectorFrame encode: e)) = e) ifFalse: [('aller-retour : ' , e printString) displayNl]].
  bad := {''. 'J'. 'T12'. 'W1'. 'M1234567890'. 'Axx'. 'Z'. 'J' , (String new: 129 withAll: $a). 'P12'.
    'W' , (String new: 20 withAll: (Character value: 0)) , (ReflectorFrame u32: 2) , (ReflectorFrame u32: 1)} collect: [:s |
    [ReflectorFrame decode: s. #accepte] on: ReflectorError do: [:e | e messageText]].
  bad printNl.
  "--- une salle, trois participants"
  r := Reflector new.
  "(tops espacés : aucun ne tombe entre deux connexions, même quand chaque méthode est traduite au
   premier appel)"
  r tickMs: 500.
  r listenOn: 47600.
  ev1 := OrderedCollection new. ev2 := OrderedCollection new. ev3 := OrderedCollection new.
  c1 := ReflectorClient connect: 'localhost:47600' room: 'a'.
  {c1 id. c1 nextSeq} printNl.
  c1 onEvent: [:e | ev1 add: e].
  c2 := ReflectorClient connect: 'localhost:47600' room: 'a'.
  {c2 id. c2 nextSeq. c2 members} printNl.
  c2 onEvent: [:e | ev2 add: e].
  c3 := ReflectorClient connect: 'localhost:47600' room: 'b'.
  {c3 id. c3 nextSeq} printNl.
  c3 onEvent: [:e | ev3 add: e].
  1 to: 5 do: [:i | c1 submit: 'un' , i printString. c2 submit: 'deux' , i printString].
  (waitFor value: [(ev2 select: [:e | e first = #message]) size = 10]) printNl.
  c3 submit: 'ailleurs'.
  (waitFor value: [(ev3 select: [:e | e first = #message]) size = 1]) printNl.
  "c1 a vu l'arrivée de c2 ; à partir de là, les deux voient la même chose"
  msgs := [:ev | (ev reject: [:e | e first = #tick]) asArray].
  ((msgs value: ev1) first copy at: 3 put: #t; yourself) printNl.
  (((msgs value: ev1) copyFrom: 2 to: (msgs value: ev1) size) = (msgs value: ev2)) printNl.
  "tout le flot (tops compris) est numéroté sans trou"
  seqs := ev1 asArray collect: [:e | e at: 2].
  (seqs = (1 to: seqs size) asArray) printNl.
  times := (msgs value: ev1) collect: [:e | e at: 3].
  ((1 to: times size - 1) allSatisfy: [:i | (times at: i) <= (times at: i + 1)]) printNl.
  (((msgs value: ev2) select: [:e | e first = #message]) collect: [:e | (e at: 4) printString , ':' , (e at: 5)]) asArray printNl.
  ((msgs value: ev3) collect: [:e | e first]) printNl.
  ((ev3 asArray collect: [:e | e at: 2]) = (1 to: ev3 size) asArray) printNl.
  "--- tops quand rien ne se passe : l'heure avance"
  (Delay forMilliseconds: 2000) wait.
  "(les tops d'après le dernier message : un top peut tomber entre deux messages)"
  f := (ev1 select: [:e | e first = #tick and: [(e at: 2) > ((msgs value: ev1) last at: 2)]]) collect: [:e | e at: 3].
  (f size >= 3) printNl.
  (f first >= times last) printNl.
  ((1 to: f size - 1) allSatisfy: [:i | (f at: i) < (f at: i + 1)]) printNl.
  "--- envoi direct : au seul destinataire, ni numéroté ni daté ; perdu pour un absent"
  ev2 := OrderedCollection new. ev3 := OrderedCollection new.
  c2 send: 'pour un' to: c1 id.
  c2 send: 'personne' to: 99.
  (waitFor value: [ev1 anySatisfy: [:e | e first = #direct]]) printNl.
  (ev1 detect: [:e | e first = #direct]) printNl.
  ((ev2 , ev3) anySatisfy: [:e | e first = #direct]) printNl.
  "--- départ"
  c2 close.
  (waitFor value: [ev1 anySatisfy: [:e | e first = #departed]]) printNl.
  ((ev1 detect: [:e | e first = #departed]) at: 4) printNl.
  seqs := (ev1 reject: [:e | e first = #direct]) asArray collect: [:e | e at: 2].
  (seqs = (1 to: seqs size) asArray) printNl.
  (waitFor value: [c2 isEnded or: [ev2 last = #(#end)]]) printNl.
  "--- refus"
  raw := RpcStreamTransport on: ((Socket connectAddress: 'localhost:47600' options: '') waitConnectedMs: 1000).
  raw send: (ReflectorFrame submit: 'sans salle').
  (ReflectorFrame decode: raw receive) printNl.
  raw receive printNl.
  raw := RpcStreamTransport on: ((Socket connectAddress: 'localhost:47600' options: '') waitConnectedMs: 1000).
  raw send: 'Q'.
  (ReflectorFrame decode: raw receive) printNl.
  r maxMembers: 1.
  ([ReflectorClient connect: 'localhost:47600' room: 'a'. #entre] on: ReflectorError do: [:e | e messageText]) printNl.
  ([ReflectorClient connect: 'localhost:47600' room: ''. #entre] on: ReflectorError do: [:e | e messageText]) printNl.
  r refusedCount printNl.
  "un participant qui envoie une trame invalide est renvoyé, son départ est vu"
  r maxMembers: 64.
  c2 := ReflectorClient connect: 'localhost:47600' room: 'a'.
  c2 onEvent: [:e | ev2 add: e].
  waitFor value: [ev1 anySatisfy: [:e | e first = #arrived and: [(e at: 4) = c2 id]]].
  ev1 := OrderedCollection new.
  (c2 instVarNamed: 'transport') send: 'W'.
  (waitFor value: [ev1 anySatisfy: [:e | e first = #departed]]) printNl.
  ((ev1 reject: [:e | e first = #tick]) collect: [:e | e first]) asArray printNl.
  c1 close. c3 close.
  (waitFor value: [r rooms isEmpty]) printNl.
  "--- deux répliques nourries par le réflecteur"
  VmWorld makeTemplate.
  t0 := Delay clock.
  rep1 := ReplicaWorld at: t0 seed: 5.
  rep2 := ReplicaWorld at: t0 seed: 5.
  rep1 load: 'Object subclass: RfModel [ | items | replicaInput: m [ items := (items ifNil: [OrderedCollection new]) add: m; yourself. Replica publish: {Replica seq. m. Replica random between: 1 and: 100} ] ]' at: t0.
  rep2 load: 'Object subclass: RfModel [ | items | replicaInput: m [ items := (items ifNil: [OrderedCollection new]) add: m; yourself. Replica publish: {Replica seq. m. Replica random between: 1 and: 100} ] ]' at: t0.
  rep1 model: 'RfModel' at: t0. rep2 model: 'RfModel' at: t0.
  "chaque réplique suit son participant : une entrée par message, un top par top"
  pump := [:rep | [:e |
    e first = #message ifTrue: [rep input: (e at: 5) at: (e at: 3)].
    e first = #tick ifTrue: [rep tick: (e at: 3)]]].
  c1 := ReflectorClient connect: 'localhost:47600' room: 'r'.
  c2 := ReflectorClient connect: 'localhost:47600' room: 'r'.
  ev1 := OrderedCollection new.
  "c1, entré le premier, a pu recevoir un top avant l'arrivée de c2 : il ne suit le flot qu'à partir
   de cette arrivée, comme c2 depuis son accueil (le reste se rattrape par instantané : étape 5)"
  on1 := false.
  c1 onEvent: [:e | ev1 add: e.
    (e first = #arrived and: [(e at: 4) = c2 id]) ifTrue: [on1 := true].
    on1 ifTrue: [(pump value: rep1) value: e]].
  c2 onEvent: [:e | (pump value: rep2) value: e].
  1 to: 6 do: [:i | (i odd ifTrue: [c1] ifFalse: [c2]) submit: 'e' , i printString. (Delay forMilliseconds: 20 * i) wait].
  (waitFor value: [(ev1 select: [:e | e first = #message]) size = 6]) printNl.
  (Delay forMilliseconds: 200) wait.
  "fin des flots (réflecteur fermé) : les deux répliques ont reçu exactement les mêmes événements"
  r close.
  (waitFor value: [c1 isEnded and: [c2 isEnded]]) printNl.
  d1 := rep1 digest. d2 := rep2 digest.
  (d1 = d2) printNl.
  (rep1 outputs = rep2 outputs) printNl.
  rep1 eval: 'RfModel allInstances first instVarNamed: ''items''' at: Delay clock.
  (rep1 nextOutputTimeoutMs: 5000) printNl.
  rep1 kill. rep2 kill.
  'fin' displayNl
]
