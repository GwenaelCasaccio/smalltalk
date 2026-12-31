"avec rt"
"GC : le graphe d'objets survit aux collectes (partage, cycles, octets, entiers), symboles et
 classes restent cohérents, une méthode qui alloue en boucle, compactage, cycle incrémental de
 l'ancien tas, cartes des gros objets, cache des méthodes, compactage de l'ancien tas seul. Un objet
 ancien ne bouge plus hors des compactages : son adresse se garde en mot ; un jeune se relit par sa
 racine ; une adresse gardée en mot avant une collecte sert à voir qu'un objet a bougé."
SysModule subclass: RtGc [
  RtGc class >> setUp [
    Lisp call: 'om-init!' with: 65536.
    ^0
  ]
  RtGc class >> rootOf: r [ ^(Lisp call: 'root-get' with: r) as: 'Word' ]
  RtGc class >> at: o i: i [ ^(Lisp call: 'oop-at' with: o with: i) as: 'Word' ]
  RtGc class >> w: o [
    <args: #('Oop')>
    ^o as: 'Word'
  ]
  RtGc class >> sym: s [ ^(Lisp call: 'st-symbol' with: s) as: 'Word' ]
  RtGc class >> int: v [ ^Lisp call: 'st-int' with: v ]
  RtGc class >> nilWord [ ^(Lisp at: 'st-nil') as: 'Word' ]
  RtGc class >> stackSize [ ^Memory at: (Lisp at: 'gc-stack') + 8 ]
  RtGc class >> drain [
    [self stackSize > 0] whileTrue: [Lisp call: 'gc-mark-fields!' with: (Lisp call: 'vec-pop!' with: (Lisp at: 'gc-stack'))].
    ^0
  ]
  RtGc class >> mark: o [ ^(Memory at: o + 16) bitAnd: (Lisp at: 'meta-mark') ]
  "carte de la case i du gros objet ancien a"
  RtGc class >> card: a i: i [ ^Memory u8At: (Lisp at: 'ct-base') + ((a + 24 + (8 * i) - (Lisp at: 'sth-base')) >> 9) ]
  "3 + 4 envoyé au SmallInteger"
  RtGc class >> threePlusFour [ ^(Lisp call: 'st-send1' with: (self int: 3) with: (self sym: '+') with: (self int: 4)) as: 'Word' ]
  RtGc class >> a [ ^(Lisp call: 'find-class' with: 'A') as: 'Word' ]
  RtGc class >> lit: a o: o [ ^Lisp call: 'asm-lit!' with: a with: o ]
  RtGc class >> op: a o: op x: x y: y [ ^Lisp call: 'asm-op!' with: a with: op with: x with: y ]
  "fait pointer le saut dont l'opérande est en pos vers la position courante"
  RtGc class >> patch: a at: pos [
    | here d |
    here := Lisp call: 'asm-pc' with: a.
    d := Memory at: (Memory at: a + 16).
    Memory u8At: d + pos put: (here bitAnd: 255).
    Memory u8At: d + pos + 1 put: here >> 8.
    ^here
  ]
  "A>>id: x ^x"
  RtGc class >> installId [
    | id |
    id := Lisp call: 'asm-new' with: 1 with: 0.
    self op: id o: (Lisp at: 'op-push-temp') x: 0 y: 0.
    self op: id o: (Lisp at: 'op-return-top') x: 0 y: 0.
    Lisp call: 'method-install!' with: self a with: (self sym: 'id:') with: (Lisp call: 'asm-finish!' with: id with: (self sym: 'id:') with: self a).
    ^0
  ]
  "A>>churn: n | k first last | first := Array basicNew: 3. k := n.
     [k > 0] whileTrue: [last := Array basicNew: 20. last basicAt: 1 put: k. first basicAt: 1 put: last.
       self id: k. k := k - 1]. ^first basicAt: 1"
  RtGc class >> installChurn [
    | ch loop done |
    ch := Lisp call: 'asm-new' with: 1 with: 3.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self w: (Lisp at: 'cls-array'))) y: 0.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self int: 3)) y: 0.
    self op: ch o: (Lisp at: 'op-send') x: (self lit: ch o: (self sym: 'basicNew:')) y: 1.
    self op: ch o: (Lisp at: 'op-store-temp') x: 2 y: 0.
    self op: ch o: (Lisp at: 'op-pop') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-push-temp') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-store-temp') x: 1 y: 0.
    self op: ch o: (Lisp at: 'op-pop') x: 0 y: 0.
    loop := Lisp call: 'asm-pc' with: ch.
    self op: ch o: (Lisp at: 'op-push-temp') x: 1 y: 0.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self int: 0)) y: 0.
    self op: ch o: (Lisp at: 'op-send') x: (self lit: ch o: (self sym: '>')) y: 1.
    done := self op: ch o: (Lisp at: 'op-jump-false') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self w: (Lisp at: 'cls-array'))) y: 0.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self int: 20)) y: 0.
    self op: ch o: (Lisp at: 'op-send') x: (self lit: ch o: (self sym: 'basicNew:')) y: 1.
    self op: ch o: (Lisp at: 'op-store-temp') x: 3 y: 0.
    self op: ch o: (Lisp at: 'op-pop') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-push-temp') x: 3 y: 0.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self int: 1)) y: 0.
    self op: ch o: (Lisp at: 'op-push-temp') x: 1 y: 0.
    self op: ch o: (Lisp at: 'op-send') x: (self lit: ch o: (self sym: 'basicAt:put:')) y: 2.
    self op: ch o: (Lisp at: 'op-pop') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-push-temp') x: 2 y: 0.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self int: 1)) y: 0.
    self op: ch o: (Lisp at: 'op-push-temp') x: 3 y: 0.
    self op: ch o: (Lisp at: 'op-send') x: (self lit: ch o: (self sym: 'basicAt:put:')) y: 2.
    self op: ch o: (Lisp at: 'op-pop') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-push-self') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-push-temp') x: 1 y: 0.
    self op: ch o: (Lisp at: 'op-send') x: (self lit: ch o: (self sym: 'id:')) y: 1.
    self op: ch o: (Lisp at: 'op-pop') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-push-temp') x: 1 y: 0.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self int: 1)) y: 0.
    self op: ch o: (Lisp at: 'op-send') x: (self lit: ch o: (self sym: '-')) y: 1.
    self op: ch o: (Lisp at: 'op-store-temp') x: 1 y: 0.
    self op: ch o: (Lisp at: 'op-pop') x: 0 y: 0.
    self op: ch o: (Lisp at: 'op-jump') x: loop y: 0.
    self patch: ch at: done.
    self op: ch o: (Lisp at: 'op-push-temp') x: 2 y: 0.
    self op: ch o: (Lisp at: 'op-push-lit') x: (self lit: ch o: (self int: 1)) y: 0.
    self op: ch o: (Lisp at: 'op-send') x: (self lit: ch o: (self sym: 'basicAt:')) y: 1.
    self op: ch o: (Lisp at: 'op-return-top') x: 0 y: 0.
    Lisp call: 'method-install!' with: self a with: (self sym: 'churn:') with: (Lisp call: 'asm-finish!' with: ch with: (self sym: 'churn:') with: self a).
    ^0
  ]
  "le tas amorcé est cohérent : tous les pointeurs visent un début d'objet"
  RtGc class >> testBootHeapIsConsistent [
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  RtGc class >> testGraphSurvives [
    | shared arr ar old i before a2 a3 sy n last keep keepAddr xr x kr big big2 n8 cr ca s ep dead tgt tgtAddr sv nc |
    "le graphe d'objets survit, en conservant partage, cycles, octets et entiers"
    shared := Lisp call: 'st-string' with: 'shared'.
    arr := Lisp call: 'array-new' with: 4.
    Lisp call: 'oop-at-put!' with: arr with: 0 with: shared.
    Lisp call: 'oop-at-put!' with: arr with: 1 with: shared.
    Lisp call: 'oop-at-put!' with: arr with: 2 with: (self int: 123).
    Lisp call: 'oop-at-put!' with: arr with: 3 with: arr.
    ar := Lisp call: 'root-add!' with: arr.
    old := self w: arr.
    i := 0.
    [i < 100] whileTrue: [Lisp call: 'array-new' with: 10. i := i + 1].
    before := Lisp call: 'gc-free-bytes'.
    Lisp call: 'gc!'.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Rt eq: (Lisp at: 'gc-count') to: 1.
    Rt true: (Lisp call: 'gc-free-bytes') > before.
    a2 := self rootOf: ar.
    "l'objet était jeune : la collecte complète fait deux collectes mineures (avant le marquage et à
     la remarque) : recopié dans un espace survivant, puis promu dans l'ancien tas"
    Rt ne: a2 to: old.
    Rt true: a2 < (Lisp at: 'nur-lo').
    Rt eq: (self at: a2 i: 0) to: (self at: a2 i: 1).
    Rt eq: (Lisp call: 'st-str=' with: (self at: a2 i: 0) with: 'shared') to: 1.
    Rt eq: (self w: (Lisp call: 'oop-class' with: (self at: a2 i: 0))) to: (self w: (Lisp at: 'cls-string')).
    Rt eq: (Lisp call: 'int-val' with: (self at: a2 i: 2)) to: 123.
    Rt eq: (self at: a2 i: 3) to: a2.
    Rt eq: (self w: (Lisp call: 'oop-class' with: a2)) to: (self w: (Lisp at: 'cls-array')).
    "symboles, classes et lookup restent cohérents"
    Rt eq: (self sym: 'printOn:') to: (self sym: 'printOn:').
    Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'class-name' with: (Lisp at: 'cls-symbol')) with: 'Symbol') to: 1.
    Rt eq: (self w: (Lisp call: 'class-super' with: (Lisp at: 'cls-symbol'))) to: (self w: (Lisp at: 'cls-string')).
    Rt eq: (self w: (Lisp call: 'oop-class' with: (Lisp call: 'oop-class' with: (Lisp at: 'cls-object')))) to: (self w: (Lisp at: 'cls-metaclass')).
    Rt eq: (self w: (Lisp call: 'oop-class' with: (Lisp at: 'st-nil'))) to: (self w: (Lisp at: 'cls-undefined')).
    Rt eq: self threePlusFour to: (self int: 7).
    "deux collectes de suite : tout reste valide ; promu dans l'ancien tas, il n'y bouge plus"
    Lisp call: 'gc!'.
    Lisp call: 'gc!'.
    Rt true: (self rootOf: ar) < (Lisp at: 'nur-lo').
    a3 := self rootOf: ar.
    Lisp call: 'gc!'.
    Rt eq: (self rootOf: ar) to: a3.
    Rt eq: (self at: (self rootOf: ar) i: 3) to: (self rootOf: ar).
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self rootOf: ar) i: 1) with: 'shared') to: 1.
    "les symboles ne sont pas dupliqués par la copie"
    sy := Lisp call: 'root-add!' with: (Lisp call: 'st-symbol' with: 'zork').
    Lisp call: 'gc!'.
    Rt eq: (self rootOf: sy) to: (self sym: 'zork').
    "stress : méthode qui alloue en boucle pendant que des contextes se succèdent"
    Lisp call: 'make-class' with: 'A' with: (Lisp at: 'cls-object') with: (Lisp at: 'fmt-ptr') with: 0.
    self installId.
    self installChurn.
    n := Lisp at: 'gc-count'.
    last := (Lisp call: 'st-send1' with: (Lisp call: 'new-instance' with: self a) with: (self sym: 'churn:') with: (self int: 3000)) as: 'Word'.
    Rt true: (Lisp at: 'gc-count') > (n + 3).
    Rt eq: (self w: (Lisp call: 'oop-class' with: last)) to: (self w: (Lisp at: 'cls-array')).
    Rt eq: (Lisp call: 'int-val' with: (self at: last i: 0)) to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "le graphe enraciné a survécu à toutes ces collectes"
    Rt eq: (self at: (self rootOf: ar) i: 3) to: (self rootOf: ar).
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self rootOf: ar) i: 0) with: 'shared') to: 1.
    "compactage : les objets vivants reculent, le graphe et les racines suivent"
    Lisp call: 'array-new' with: 50.
    keep := Lisp call: 'root-add!' with: (Lisp call: 'st-string' with: 'après les déchets').
    keepAddr := self rootOf: keep.
    Lisp call: 'gc!'.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp call: 'gc-compact!'.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Rt true: (self rootOf: keep) < keepAddr.
    Rt eq: (Lisp call: 'st-str=' with: (self rootOf: keep) with: 'après les déchets') to: 1.
    Rt eq: (self at: (self rootOf: ar) i: 3) to: (self rootOf: ar).
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self rootOf: ar) i: 0) with: 'shared') to: 1.
    "après le compactage, tout est dans [heap-lo, heap-hi) et la place libre suit d'un seul tenant"
    Rt eq: (Lisp call: 'old-free-bytes') to: (Lisp at: 'ol-limit') - (Lisp at: 'ol-free').
    Rt eq: (Lisp call: 'heap-hi') to: (Lisp at: 'ol-free').
    "la classe A a bougé : relue par son nom"
    Rt eq: self threePlusFour to: (self int: 7).
    Rt eq: ((Lisp call: 'st-send1' with: (Lisp call: 'new-instance' with: self a) with: (self sym: 'id:') with: (self int: 5)) as: 'Word') to: (self int: 5).
    "blocs libres réutilisés : après une collecte, l'allocation reprend la place des morts"
    i := 0.
    [i < 5] whileTrue: [
      Lisp call: 'st-send1' with: (Lisp call: 'new-instance' with: self a) with: (self sym: 'churn:') with: (self int: 500).
      i := i + 1].
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "cycle incrémental de l'ancien tas ; un objet ancien (promu) que plus rien ne désigne"
    xr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 2).
    s := Lisp call: 'st-string' with: 'seulement par la barrière'.
    Lisp call: 'oop-at-put!' with: (Lisp call: 'root-get' with: xr) with: 0 with: s.
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    x := self rootOf: xr.
    Rt true: x < (Lisp at: 'nur-lo').
    Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: xr with: (Lisp at: 'st-nil').
    "un tableau ancien enraciné"
    kr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 3).
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    Rt true: (self rootOf: kr) < (Lisp at: 'nur-lo').
    Lisp call: 'gc-start-cycle!'.
    Rt eq: (Lisp at: 'gc-phase') to: 1.
    "tout ce qui est atteignable est parcouru (noir), le cycle reste en marquage"
    self drain.
    Rt eq: (self mark: (self rootOf: kr)) to: (Lisp at: 'meta-mark').
    Rt eq: (self mark: x) to: 0.
    "x (blanc) écrit dans un objet noir : la barrière le grise, il n'est pas libéré"
    Lisp call: 'oop-at-put!' with: (self rootOf: kr) with: 0 with: x.
    Rt eq: (self mark: x) to: (Lisp at: 'meta-mark').
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (Lisp at: 'gc-phase') to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self at: (self rootOf: kr) i: 0) i: 0) with: 'seulement par la barrière') to: 1.
    "balayage par tranches pendant qu'on alloue dans l'ancien tas (gros objets)"
    Lisp call: 'gc-start-cycle!'.
    self drain.
    Lisp call: 'gc-remark!'.
    Rt eq: (Lisp at: 'gc-phase') to: 2.
    n8 := ((Lisp at: 'young-max') quo: 8) + 1.
    big := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: n8).
    Rt true: (self rootOf: big) < (Lisp at: 'nur-lo').
    Lisp call: 'gc-sweep-step!' with: 4096.
    big2 := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: n8).
    [(Lisp at: 'gc-phase') = 2] whileTrue: [Lisp call: 'gc-sweep-step!' with: 4096].
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Rt eq: (Lisp call: 'oop-size' with: (self rootOf: big)) to: n8.
    Rt eq: (Lisp call: 'oop-size' with: (self rootOf: big2)) to: n8.
    "cartes : un gros objet ancien mémorisé n'est relu que dans ses cartes marquées"
    cr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 400).
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    ca := self rootOf: cr.
    Rt true: ca < (Lisp at: 'nur-lo').
    Rt eq: (Lisp call: 'ct-big?' with: ca) to: 1.
    "promu : mémorisé, cartes toutes marquées ; la collecte suivante n'y trouve aucun jeune et l'oublie"
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp call: 'remembered?' with: ca) to: 0.
    Rt eq: (self card: ca i: 200) to: 0.
    "un jeune écrit en case 300 : seule sa carte est marquée"
    s := Lisp call: 'st-string' with: 'dans une carte'.
    Lisp call: 'oop-at-put!' with: ca with: 300 with: s.
    Rt eq: (Lisp call: 'remembered?' with: ca) to: 1.
    Rt eq: (self card: ca i: 300) to: 1.
    Rt eq: (self card: ca i: 100) to: 0.
    Lisp call: 'gc-minor!'.
    "recopié dans un espace survivant : la case suit, l'objet reste mémorisé"
    Rt eq: (Lisp call: 'young?' with: (self at: ca i: 300)) to: 1.
    Rt eq: (Lisp call: 'st-str=' with: (self at: ca i: 300) with: 'dans une carte') to: 1.
    Rt eq: (Lisp call: 'remembered?' with: ca) to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp call: 'gc-minor!'.
    "promu : plus de jeune, la carte effacée et l'objet oublié"
    Rt eq: (Lisp call: 'young?' with: (self at: ca i: 300)) to: 0.
    Rt eq: (Lisp call: 'st-str=' with: (self at: ca i: 300) with: 'dans une carte') to: 1.
    Rt eq: (Lisp call: 'remembered?' with: ca) to: 0.
    Rt eq: (self card: ca i: 300) to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "cache de méthodes : une collecte mineure ne le vide que s'il désigne un jeune"
    self threePlusFour.
    Lisp call: 'gc-minor!'.
    ep := Lisp at: 'mc-epoch'.
    self threePlusFour.
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp at: 'mc-epoch') to: ep.
    s := Lisp call: 'st-string' with: 'jeune'.
    Lisp call: 'mc-store!' with: (Lisp at: 'cls-smallint') with: (Lisp call: 'st-symbol' with: '+') with: s.
    Rt eq: (Lisp at: 'mc-young') to: 1.
    Lisp call: 'gc-minor!'.
    Rt true: (Lisp at: 'mc-epoch') > ep.
    Rt eq: (Lisp at: 'mc-young') to: 0.
    "compactage de l'ancien tas seul : les survivants restent jeunes, leurs références suivent"
    dead := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 60).
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    tgt := Lisp call: 'root-add!' with: (Lisp call: 'st-string' with: 'visé par un survivant').
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    tgtAddr := self rootOf: tgt.
    Rt true: tgtAddr < (Lisp at: 'nur-lo').
    Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: dead with: (Lisp at: 'st-nil').
    Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: tgt with: (Lisp at: 'st-nil').
    sv := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    Lisp call: 'oop-at-put!' with: (Lisp call: 'root-get' with: sv) with: 0 with: tgtAddr.
    nc := Lisp at: 'gc-compactions'.
    Lisp call: 'gc-compact-old!'.
    Rt eq: (Lisp at: 'gc-compactions') to: nc + 1.
    Rt eq: (Lisp call: 'young?' with: (self rootOf: sv)) to: 1.
    Rt true: (self at: (self rootOf: sv) i: 0) < tgtAddr.
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self rootOf: sv) i: 0) with: 'visé par un survivant') to: 1.
    Rt eq: (Lisp call: 'old-free-bytes') to: (Lisp at: 'ol-limit') - (Lisp at: 'ol-free').
    Rt eq: (Lisp call: 'fl-largest') to: (Lisp at: 'ol-limit') - (Lisp at: 'ol-free').
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Rt eq: ((Lisp call: 'st-send1' with: (Lisp call: 'new-instance' with: self a) with: (self sym: 'id:') with: (self int: 6)) as: 'Word') to: (self int: 6).
    ^0
  ]
  "a minor collection promotes into an old space at its maximum whose free space is in pieces smaller
   than a young object, during a marking (the trap 2 of the glitches suite, gc-heap-full! in mn-copy):
   the old space is compacted first, without a minor collection, and the marking dropped"
  RtGc class >> testPromotionIntoFragmentedOldSpace [
    | n sz k first last ya big small nc a i |
    "all the free space in the allocation region"
    Lisp call: 'gc-compact-old!'.
    n := (Lisp at: 'young-max') + 24.
    sz := n quo: 4.
    Lisp at: 'sth-max' put: (Lisp at: 'sth-end').
    "the old space filled with byte objects of n / 4 bytes, one kept in two, the byte 0 numbering them"
    k := 0.
    first := -1.
    [(Lisp call: 'old-free-bytes') >= ((2 * sz) + 64)] whileTrue: [
      a := Lisp call: 'oop-alloc-old' with: (Lisp at: 'cls-bytearray') with: (Lisp at: 'fmt-bytes') with: sz - 24.
      (k bitAnd: 1) = 0 ifTrue: [Memory u8At: (self w: a) + 24 put: ((k quo: 2) bitAnd: 255). last := Lisp call: 'root-add!' with: a. first < 0 ifTrue: [first := last]].
      k := k + 1].
    Lisp call: 'gc!'.
    Rt true: (Lisp call: 'fl-largest') < n.
    Rt true: (Lisp call: 'old-free-bytes') >= n.
    Lisp call: 'gc-start-cycle!'.
    Rt eq: (Lisp at: 'gc-phase') to: 1.
    "in the eden: an array pointing to the last kept object, which the compaction moves, a small object,
     then the largest young one: to-space takes the first two, the last one must be promoted"
    ya := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    Lisp call: 'oop-at-put!' with: (Lisp call: 'root-get' with: ya) with: 0 with: (self rootOf: last).
    small := Lisp call: 'root-add!' with: (Lisp call: 'st-string' with: 'petit').
    big := Lisp call: 'root-add!' with: (Lisp call: 'oop-alloc' with: (Lisp at: 'cls-bytearray') with: (Lisp at: 'fmt-bytes') with: (Lisp at: 'young-max') - 24).
    Rt eq: (Lisp call: 'young?' with: (self rootOf: big)) to: 1.
    Memory u8At: (self rootOf: big) + (Lisp at: 'young-max') - 1 put: 77.
    nc := Lisp at: 'gc-compactions'.
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp at: 'gc-compactions') to: nc + 1.
    Rt eq: (Lisp at: 'gc-phase') to: 0.
    Rt eq: (Memory u8At: (self rootOf: big) + (Lisp at: 'young-max') - 1) to: 77.
    Rt eq: (Lisp call: 'st-str=' with: (self rootOf: small) with: 'petit') to: 1.
    Rt eq: (self at: (self rootOf: ya) i: 0) to: (self rootOf: last).
    i := first.
    k := 0.
    [i <= last] whileTrue: [Rt eq: (Memory u8At: (self rootOf: i) + 24) to: (k bitAnd: 255). k := k + 1. i := i + 1].
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "the next marking cycle runs to its end"
    Lisp call: 'gc!'.
    Rt eq: (Memory u8At: (self rootOf: big) + (Lisp at: 'young-max') - 1) to: 77.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "the old space at its maximum and full of garbage, the eden holding more live objects than the
   to-space takes: gc! (and its minor collection, which promotes them) reclaims the old space first,
   without a minor collection, instead of stopping on a full heap (trap 2 in mn-copy)"
  RtGc class >> testPromotionIntoFullOldSpace [
    | sz k first last a ys yn nr |
    Lisp call: 'gc!'.
    Lisp at: 'sth-max' put: (Lisp at: 'sth-end').
    sz := 1024.
    "the old space filled with byte objects of 1 KB, one kept in 64, the byte 0 numbering them"
    k := 0.
    first := -1.
    [(Lisp call: 'old-free-bytes') >= sz] whileTrue: [
      a := Lisp call: 'oop-alloc-old' with: (Lisp at: 'cls-bytearray') with: (Lisp at: 'fmt-bytes') with: sz - 24.
      (k bitAnd: 63) = 0 ifTrue: [Memory u8At: (self w: a) + 24 put: ((k quo: 64) bitAnd: 255). last := Lisp call: 'root-add!' with: a. first < 0 ifTrue: [first := last]].
      k := k + 1].
    Rt true: (Lisp call: 'old-free-bytes') < sz.
    Rt eq: (Lisp at: 'gc-phase') to: 0.
    "the eden: live byte objects of 4 KB, numbered, up to twice the to-space"
    ys := -1.
    yn := 0.
    [((Lisp at: 'om-free') - (Lisp at: 'eden-base')) < (2 * (Lisp at: 'surv-size')) and: [((Lisp at: 'om-free') + 4096) <= (Lisp at: 'om-limit')]] whileTrue: [
      a := Lisp call: 'oop-alloc' with: (Lisp at: 'cls-bytearray') with: (Lisp at: 'fmt-bytes') with: 4096 - 24.
      Memory u8At: (self w: a) + 24 put: (yn bitAnd: 255).
      a := Lisp call: 'root-add!' with: a.
      ys < 0 ifTrue: [ys := a].
      yn := yn + 1].
    Rt true: (((Lisp at: 'om-free') - (Lisp at: 'eden-base')) - (Lisp at: 'surv-size')) > (Lisp call: 'old-free-bytes').
    nr := Lisp at: 'gc-cycles'.
    Lisp call: 'gc!'.
    "two cycles: the reclaim, then the one of gc!"
    Rt eq: (Lisp at: 'gc-cycles') to: nr + 2.
    Rt eq: (Lisp at: 'gc-phase') to: 0.
    k := 0.
    a := first.
    [a <= last] whileTrue: [Rt eq: (Memory u8At: (self rootOf: a) + 24) to: (k bitAnd: 255). k := k + 1. a := a + 1].
    k := 0.
    [k < yn] whileTrue: [Rt eq: (Memory u8At: (self rootOf: ys + k) + 24) to: (k bitAnd: 255). k := k + 1].
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  RtGc class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 4. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testBootHeapIsConsistent].
      [1] -> [self testGraphSurvives].
      [2] -> [self testPromotionIntoFragmentedOldSpace].
      [3] -> [self testPromotionIntoFullOldSpace]} otherwise: [Sys trap: 7].
    ^0
  ]
]
