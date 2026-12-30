"avec rt"
"Cas limites du GC : ancien tas sans place pendant une collecte complète, ensemble mémorisé débordé,
 gros objet dans un ancien tas morcelé, replis d'une allocation refusée"
SysModule subclass: RtGcLimits [
  RtGcLimits class >> setUp [
    Lisp call: 'om-init!' with: 65536.
    ^0
  ]
  RtGcLimits class >> get: r [
    <returns: 'Oop'>
    ^Lisp call: 'root-get' with: r
  ]
  "vivant ou mort se lit par une cellule faible (vidée : nil quand l'objet meurt)"
  RtGcLimits class >> weak: w [ ^Lisp call: 'vec-get' with: (Lisp at: 'weak-cells') with: w ]
  RtGcLimits class >> isAlive: w [ ^(self weak: w) ~= ((Lisp at: 'st-nil') as: 'Word') ]
  RtGcLimits class >> unroot: r [
    Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: r with: (Lisp at: 'st-nil').
    ^0
  ]
  RtGcLimits class >> vecLen: v [ ^Memory at: v + 8 ]
  RtGcLimits class >> str: r is: s [ ^Lisp call: 'st-str=' with: (self get: r) with: s ]
  RtGcLimits class >> isYoung: r [ ^Lisp call: 'young?' with: (self get: r) ]
  "ancien tas plein : gc! (tenure 2) laisse jeune un survivant qui ne trouve pas de place, sans
   « tas plein » ; il est promu dès que la place revient"
  RtGcLimits class >> testAncienTasPleinGcTenure2 [
    | fillers saved n yr wy k |
    Lisp call: 'gc!'.
    "remplissage : objets enracinés alloués directement dans l'ancien tas (young-max à 0), jusqu'à
     ce qu'aucun bloc ne puisse plus recevoir le plus petit objet"
    fillers := Lisp call: 'vec-new'.
    saved := Lisp at: 'young-max'.
    Lisp at: 'young-max' put: 0.
    [(Lisp call: 'fl-largest') >= 24] whileTrue: [
      n := Lisp call: 'fl-largest'.
      n > 2048 ifTrue: [n := 2048].
      n := n - 24 quo: 8.
      Lisp call: 'vec-push!' with: fillers with: (Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: n))].
    Lisp at: 'young-max' put: saved.
    Rt true: (Lisp call: 'fl-largest') < 24.
    yr := Lisp call: 'root-add!' with: (Lisp call: 'st-string' with: 'sans place').
    wy := Lisp call: 'weak-new!' with: (self get: yr).
    Lisp call: 'gc!'.
    Rt true: (self isAlive: wy).
    Rt eq: (self isYoung: yr) to: 1.
    Rt eq: (self str: yr is: 'sans place') to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "une collecte mineure ne peut pas promouvoir non plus : il reste dans un espace survivant"
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    Rt eq: (self isYoung: yr) to: 1.
    Rt eq: (self str: yr is: 'sans place') to: 1.
    "place rendue par la collecte complète (la promotion, à son début, n'en profite pas encore) ;
     promu par la collecte mineure suivante"
    k := 0.
    [k < (self vecLen: fillers)] whileTrue: [self unroot: (Lisp call: 'vec-get' with: fillers with: k). k := k + 1].
    Lisp call: 'gc!'.
    Rt eq: (self isYoung: yr) to: 1.
    Rt true: (Lisp call: 'fl-largest') >= 2048.
    Lisp call: 'gc-minor!'.
    Rt eq: (self isYoung: yr) to: 0.
    Rt eq: (self weak: wy) to: ((self get: yr) as: 'Word').
    Rt eq: (self str: yr is: 'sans place') to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "ensemble mémorisé débordé (capacité réduite à 16) : la collecte mineure parcourt tout l'ancien
   tas et refait l'ensemble"
  RtGcLimits class >> testEnsembleMemoriseDeborde [
    | savedCap savedYoung nHolders holders wjs k h s bigWords bigBytes pieces odd r bg |
    savedCap := Lisp at: 'rs-cap'.
    savedYoung := Lisp at: 'young-max'.
    nHolders := 40.
    holders := Lisp call: 'vec-new'.
    wjs := Lisp call: 'vec-new'.
    k := 0.
    [k < nHolders] whileTrue: [
      Lisp call: 'vec-push!' with: holders with: (Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1)).
      k := k + 1].
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    "the capacity is set once the holders are old: before, the set also held the old symbols whose
     class was still young (fix-symbol-classes!), which the minor collections let go"
    Lisp at: 'rs-cap' put: (Lisp at: 'rs-len') + 16.
    k := 0.
    [k < nHolders] whileTrue: [
      Rt eq: (self isYoung: (Lisp call: 'vec-get' with: holders with: k)) to: 0.
      s := Lisp call: 'st-string' with: 'jeune d''un porteur'.
      h := self get: (Lisp call: 'vec-get' with: holders with: k).
      Lisp call: 'oop-at-put!' with: h with: 0 with: s.
      s := Lisp call: 'oop-at' with: (self get: (Lisp call: 'vec-get' with: holders with: k)) with: 0.
      Lisp call: 'vec-push!' with: wjs with: (Lisp call: 'weak-new!' with: s).
      k := k + 1].
    Rt eq: (Lisp at: 'rs-overflow') to: 1.
    "un porteur sur deux meurt : son jeune aussi, à la collecte complète"
    k := 0.
    [k < nHolders] whileTrue: [self unroot: (Lisp call: 'vec-get' with: holders with: k). k := k + 2].
    Lisp call: 'gc-minor!'.
    "tous les jeunes recopiés (les porteurs morts ne sont pas encore connus), cases à jour"
    k := 0.
    [k < nHolders] whileTrue: [
      Rt true: (self isAlive: (Lisp call: 'vec-get' with: wjs with: k)).
      Rt eq: (Lisp call: 'young?' with: (self weak: (Lisp call: 'vec-get' with: wjs with: k))) to: 1.
      k := k + 1].
    k := 1.
    [k < nHolders] whileTrue: [
      h := self get: (Lisp call: 'vec-get' with: holders with: k).
      Rt eq: ((Lisp call: 'oop-at' with: h with: 0) as: 'Word') to: (self weak: (Lisp call: 'vec-get' with: wjs with: k)).
      Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'oop-at' with: h with: 0) with: 'jeune d''un porteur') to: 1.
      k := k + 2].
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp call: 'gc!'.
    k := 0.
    [k < nHolders] whileTrue: [
      Rt eq: ((self isAlive: (Lisp call: 'vec-get' with: wjs with: k)) ifTrue: [1] ifFalse: [0]) to: (k bitAnd: 1).
      k := k + 1].
    k := 1.
    [k < nHolders] whileTrue: [
      Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'oop-at' with: (self get: (Lisp call: 'vec-get' with: holders with: k)) with: 0) with: 'jeune d''un porteur') to: 1.
      k := k + 2].
    "plus aucun jeune : l'ensemble refait tient, il ne déborde plus"
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp at: 'rs-overflow') to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "débordement pendant un cycle incrémental : la remarque reparcourt les contextes, le marquage finit"
    k := 1.
    Lisp call: 'gc-start-cycle!'.
    [k < nHolders] whileTrue: [
      s := Lisp call: 'st-string' with: 'écrit pendant le marquage'.
      Lisp call: 'oop-at-put!' with: (self get: (Lisp call: 'vec-get' with: holders with: k)) with: 0 with: s.
      k := k + 2].
    Rt eq: (Lisp at: 'rs-overflow') to: 1.
    Lisp call: 'gc-finish-cycle!'.
    k := 1.
    [k < nHolders] whileTrue: [
      Rt eq: (Lisp call: 'st-str=' with: (Lisp call: 'oop-at' with: (self get: (Lisp call: 'vec-get' with: holders with: k)) with: 0) with: 'écrit pendant le marquage') to: 1.
      k := k + 2].
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp at: 'rs-cap' put: savedCap.
    Lisp call: 'gc!'.
    Rt eq: (Lisp at: 'rs-overflow') to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "gros objet (plus de young-max : alloué dans l'ancien tas) quand l'eden a la place mais que
     l'ancien tas est morcelé (assez de place au total, aucun bloc assez grand) : gc-ensure! doit
     garantir un bloc d'un seul tenant (ici par compactage), sinon oop-alloc s'arrête (trap 2)"
    Lisp call: 'gc!'.
    bigWords := 600.
    bigBytes := 24 + (8 * bigWords).
    Rt true: bigBytes > (Lisp at: 'young-max').
    Rt true: bigBytes < ((Lisp at: 'eden-end') - (Lisp at: 'eden-base')).
    "ancien tas rempli de morceaux de 1624 octets, un sur deux enraciné"
    pieces := Lisp call: 'vec-new'.
    Lisp at: 'young-max' put: 0.
    odd := 0.
    [(Lisp call: 'fl-largest') >= 1624] whileTrue: [
      r := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 200).
      odd = 1 ifTrue: [Lisp call: 'vec-push!' with: pieces with: r] ifFalse: [self unroot: r].
      odd := 1 - odd].
    Lisp at: 'young-max' put: savedYoung.
    Lisp call: 'gc!'.
    Rt true: (Lisp call: 'fl-largest') < bigBytes.
    Rt true: (Lisp call: 'old-free-bytes') > bigBytes.
    Rt true: (Lisp at: 'om-free') + bigBytes <= (Lisp at: 'om-limit').
    Lisp call: 'gc-ensure!' with: bigBytes.
    bg := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: bigWords).
    Rt eq: (self isYoung: bg) to: 0.
    Rt eq: (Lisp call: 'oop-size' with: (self get: bg)) to: bigWords.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "les morceaux enracinés ont suivi le compactage"
    k := 0.
    [k < (self vecLen: pieces)] whileTrue: [
      Rt eq: (Lisp call: 'oop-size' with: (self get: (Lisp call: 'vec-get' with: pieces with: k))) to: 200.
      k := k + 1].
    ^0
  ]
  "repli d'une allocation refusée (Smalltalk primGcStep: -3) : le compte des essais n'est remis à 0
   que par la réussite du processus qui refait l'essai. Une allocation réussie d'un autre processus
   pendant la collecte du repli (préemptible) le remettait à 0 : collecte et essai sans fin"
  RtGcLimits class >> testRepliCompteDuProcessusQuiRefaitLEssai [
    | pa pb |
    pa := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 6).
    pb := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 6).
    Lisp call: 'oop-at-put!' with: (self get: pa) with: 4 with: (Lisp call: 'st-int' with: 1).
    Lisp call: 'oop-at-put!' with: (self get: pb) with: 4 with: (Lisp call: 'st-int' with: 2).
    Lisp at: 'gc-alloc-retries' put: 1.
    Lisp at: 'gc-alloc-seq' put: 1.
    "un autre processus alloue : le compte reste"
    Lisp at: 'ip-proc' put: (self get: pb).
    Rt eq: (Lisp call: 'gc-ensure-bounded!' with: 64) to: 1.
    Rt eq: (Lisp at: 'gc-alloc-retries') to: 1.
    "le processus du repli réussit : remis à 0"
    Lisp at: 'ip-proc' put: (self get: pa).
    Rt eq: (Lisp call: 'gc-ensure-bounded!' with: 64) to: 1.
    Rt eq: (Lisp at: 'gc-alloc-retries') to: 0.
    Lisp at: 'ip-proc' put: 0.
    ^0
  ]
  "la réserve de secours ne donne qu'un essai de plus : la collecte du repli la réarme, et un gros
   objet sans bloc d'un seul tenant la reprenait à chaque essai, sans fin. Essais épuisés : -1
   (erreur du repli) ; échec pour une autre raison : 0"
  RtGcLimits class >> testRepliReserveUneSeuleFois [
    | i |
    "tas qui grandit (un tas fixe n'a pas de réserve)"
    Lisp at: 'gc-heap-initial' put: 16777216.
    Rt true: (Lisp call: 'low-space-spare-size') > 0.
    Lisp at: 'ip-proc' put: 0.
    Lisp at: 'gc-alloc-retries' put: 0.
    Lisp at: 'low-space-spare-on' put: 1.
    i := 0.
    [i < 3] whileTrue: [
      Lisp at: 'gc-alloc-failed' put: 1.
      Rt eq: (Lisp call: 'gc-alloc-retry!') to: 1.
      i := i + 1].
    Rt eq: (Lisp at: 'low-space-spare-on') to: 0.
    "réserve réarmée par la collecte : pas d'essai de plus avec elle, mais un après compactage"
    Lisp at: 'low-space-spare-on' put: 1.
    Lisp at: 'gc-alloc-failed' put: 1.
    Rt eq: (Lisp call: 'gc-alloc-retry!') to: 2.
    "puis essais épuisés"
    Lisp at: 'gc-alloc-failed' put: 1.
    Rt eq: (Lisp call: 'gc-alloc-retry!') to: -1.
    Rt eq: (Lisp at: 'gc-alloc-retries') to: 0.
    Rt eq: (Lisp at: 'gc-alloc-failed') to: 0.
    Rt eq: (Lisp call: 'gc-alloc-retry!') to: 0.
    ^0
  ]
  RtGcLimits class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 4. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testAncienTasPleinGcTenure2].
      [1] -> [self testEnsembleMemoriseDeborde].
      [2] -> [self testRepliCompteDuProcessusQuiRefaitLEssai].
      [3] -> [self testRepliReserveUneSeuleFois]} otherwise: [Sys trap: 7].
    ^0
  ]
]
