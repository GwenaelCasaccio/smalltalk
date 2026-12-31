"avec rt"
"Cycle incrémental de l'ancien tas : barrière pendant le marquage, allocations pendant le cycle,
 marquage par tranches entrelacé avec des mutations. Vivant ou mort se lit par une cellule faible
 (vidée, st-nil, quand l'objet meurt). Un objet ancien ne bouge plus (marquage et balayage, sans
 compactage ici) : son adresse se garde en mot à travers les collectes ; un jeune se relit par sa
 racine."
SysModule subclass: RtGcIncremental [
  RtGcIncremental class >> setUp [
    Lisp call: 'om-init!' with: 65536.
    ^0
  ]
  "objet enraciné rendu ancien (recopié dans un survivant, puis promu), son adresse"
  RtGcIncremental class >> aged: r [
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    ^(Lisp call: 'root-get' with: r) as: 'Word'
  ]
  RtGcIncremental class >> weak: w [ ^(Lisp call: 'vec-get' with: (Lisp at: 'weak-cells') with: w) as: 'Word' ]
  RtGcIncremental class >> alive: w [ ^(self weak: w) ~= ((Lisp at: 'st-nil') as: 'Word') ]
  RtGcIncremental class >> unroot: r [ ^Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: r with: (Lisp at: 'st-nil') ]
  RtGcIncremental class >> rootOf: r [ ^(Lisp call: 'root-get' with: r) as: 'Word' ]
  RtGcIncremental class >> at: o i: i [ ^(Lisp call: 'oop-at' with: o with: i) as: 'Word' ]
  RtGcIncremental class >> nilWord [ ^(Lisp at: 'st-nil') as: 'Word' ]
  RtGcIncremental class >> marked: o [ ^((Memory at: o + 16) bitAnd: (Lisp at: 'meta-mark')) ~= 0 ]
  RtGcIncremental class >> stackSize [ ^Memory at: (Lisp at: 'gc-stack') + 8 ]
  "tout ce qui est gris parcouru : les objets atteignables sont noirs, le cycle reste en marquage"
  RtGcIncremental class >> drain [
    [self stackSize > 0] whileTrue: [Lisp call: 'gc-mark-fields!' with: (Lisp call: 'vec-pop!' with: (Lisp at: 'gc-stack'))].
    ^0
  ]
  "ancien objet que seule une cellule faible désigne : rend la cellule"
  RtGcIncremental class >> oldWeak: text [
    | r s w |
    r := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    s := Lisp call: 'st-string' with: text.
    Lisp call: 'oop-at-put!' with: (Lisp call: 'root-get' with: r) with: 0 with: s.
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    w := Lisp call: 'weak-new!' with: (Lisp call: 'root-get' with: r).
    self unroot: r.
    ^w
  ]
  RtGcIncremental class >> testHelpers [
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (Lisp at: 'gc-phase') to: 0.
    ^0
  ]
  RtGcIncremental class >> testBlackAndWhites [
    | br b wd wx x wg g wr cxr cx wi s wy |
    br := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 4).
    b := self aged: br.
    "un blanc inaccessible au début du cycle meurt"
    wd := self oldWeak: 'inaccessible'.
    Lisp call: 'gc-start-cycle!'.
    self drain.
    Rt eq: (self marked: (self weak: wd)) to: 0.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wd) to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    "barrière d'une case : un blanc (lu sans griser) écrit dans un noir est grisé et survit"
    wx := self oldWeak: 'par la barrière'.
    Lisp call: 'gc-start-cycle!'.
    self drain.
    Rt eq: (self marked: b) to: 1.
    x := self weak: wx.
    Rt eq: (self marked: x) to: 0.
    Lisp call: 'oop-at-put!' with: b with: 0 with: x.
    Rt eq: (self marked: x) to: 1.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wx) to: 1.
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self at: b i: 0) i: 0) with: 'par la barrière') to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp call: 'oop-at-put!' with: b with: 0 with: (Lisp at: 'st-nil').
    "lecture d'une cellule faible pendant le marquage : la valeur est grisée (elle pourrait finir dans
     un contexte, sans barrière)"
    wg := self oldWeak: 'lu pendant le marquage'.
    Lisp call: 'gc-start-cycle!'.
    self drain.
    Rt eq: (self marked: (self weak: wg)) to: 0.
    g := (Lisp call: 'weak-get' with: wg) as: 'Word'.
    Rt eq: (self marked: g) to: 1.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wg) to: 1.
    "hors marquage, la lecture ne marque rien"
    Rt eq: (self marked: ((Lisp call: 'weak-get' with: wg) as: 'Word')) to: 0.
    "copie en bloc sans barrière (prim 96) : l'objet est regrisé et reparcouru"
    wr := self oldWeak: 'copié en bloc'.
    Lisp call: 'gc-start-cycle!'.
    self drain.
    Memory at: b + 32 put: (self weak: wr).
    Lisp call: 'gc-regray!' with: b.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wr) to: 1.
    Rt eq: (self at: b i: 1) to: (self weak: wr).
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self at: b i: 1) i: 0) with: 'copié en bloc') to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp call: 'oop-at-put!' with: b with: 1 with: (Lisp at: 'st-nil').
    "contexte ancien (mémorisé quand il devient actif : ctx-touch!) déjà parcouru, qui reçoit sans
     barrière une valeur blanche (empilement, ctx-at-put!) : la remarque relit les objets mémorisés
     déjà marqués"
    cxr := Lisp call: 'root-add!' with: (Lisp call: 'oop-alloc' with: (Lisp at: 'cls-context') with: (Lisp at: 'fmt-ptr') with: 12).
    cx := self aged: cxr.
    Rt eq: (Lisp call: 'young?' with: cx) to: 0.
    wi := self oldWeak: 'empilé sans barrière'.
    "contexte qui devient actif (les collectes mineures de oldWeak: ont oublié le contexte propre)"
    Lisp call: 'ctx-touch!' with: cx.
    Rt eq: (Lisp call: 'remembered?' with: cx) to: 1.
    Lisp call: 'gc-start-cycle!'.
    self drain.
    Rt eq: (self marked: cx) to: 1.
    Lisp call: 'ctx-at-put!' with: cx with: 10 with: (self weak: wi).
    Rt eq: (self marked: (self weak: wi)) to: 0.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wi) to: 1.
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self at: cx i: 10) i: 0) with: 'empilé sans barrière') to: 1.
    Lisp call: 'ctx-at-put!' with: cx with: 10 with: (Lisp at: 'st-nil').
    self unroot: cxr.
    "un jeune écrit dans un noir pendant le marquage : mémorisé, gardé par la remarque"
    Lisp call: 'gc-start-cycle!'.
    self drain.
    s := Lisp call: 'st-string' with: 'jeune dans un noir'.
    Lisp call: 'oop-at-put!' with: b with: 2 with: s.
    Rt eq: (Lisp call: 'remembered?' with: b) to: 1.
    wy := Lisp call: 'weak-new!' with: (self at: b i: 2).
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wy) to: 1.
    Rt eq: (self at: b i: 2) to: (self weak: wy).
    Rt eq: (Lisp call: 'st-str=' with: (self at: b i: 2) with: 'jeune dans un noir') to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp call: 'oop-at-put!' with: b with: 2 with: (Lisp at: 'st-nil').
    ^0
  ]
  "marqué puis détaché pendant le cycle : survit à ce cycle (déchet flottant), meurt au suivant"
  RtGcIncremental class >> testFloatingGarbage [
    | fr a s wf |
    fr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 1).
    a := self aged: fr.
    s := Lisp call: 'st-string' with: 'flottant'.
    Lisp call: 'oop-at-put!' with: a with: 0 with: s.
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    wf := Lisp call: 'weak-new!' with: (Lisp call: 'root-get' with: fr).
    Lisp call: 'gc-start-cycle!'.
    self drain.
    self unroot: fr.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wf) to: 1.
    Lisp call: 'gc-start-cycle!'.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wf) to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "allocation dans l'ancien tas pendant le cycle (gros objet) : grise pendant le marquage, noire
   devant le curseur du balayage ; elle survit à ce cycle même sans référence, meurt au suivant"
  RtGcIncremental class >> testOldAllocationDuringCycle [
    | n g1 wg1 g2 wg2 |
    n := ((Lisp at: 'young-max') quo: 8) + 1.
    Lisp call: 'gc-start-cycle!'.
    self drain.
    g1 := (Lisp call: 'array-new' with: n) as: 'Word'.
    Rt eq: (Lisp call: 'young?' with: g1) to: 0.
    Rt eq: (self marked: g1) to: 1.
    wg1 := Lisp call: 'weak-new!' with: g1.
    Lisp call: 'gc-remark!'.
    Rt eq: (Lisp at: 'gc-phase') to: 2.
    g2 := (Lisp call: 'array-new' with: n) as: 'Word'.
    Rt eq: (Lisp call: 'young?' with: g2) to: 0.
    Rt eq: (self marked: g2) to: g2 >= (Lisp at: 'sw-pos').
    wg2 := Lisp call: 'weak-new!' with: g2.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wg1) to: 1.
    Rt eq: (self alive: wg2) to: 1.
    "balayé : plus aucune marque"
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Lisp call: 'gc-start-cycle!'.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: wg1) to: 0.
    Rt eq: (self alive: wg2) to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "maillon (v, suite) en tête de la liste de la racine r"
  RtGcIncremental class >> link: v root: r [
    | l |
    l := Lisp call: 'array-new' with: 2.
    Lisp call: 'oop-at-put!' with: l with: 0 with: (Lisp call: 'st-int' with: v).
    Lisp call: 'oop-at-put!' with: l with: 1 with: (Lisp call: 'root-get' with: r).
    ^Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: r with: l
  ]
  RtGcIncremental class >> valueOf: l [ ^Lisp call: 'int-val' with: (Lisp call: 'oop-at' with: l with: 0) ]
  "retire les maillons d'indice pair de la liste ancienne l ; leurs cellules faibles dans dead"
  RtGcIncremental class >> stripEven: l0 into: dead [
    | l nx |
    l := l0.
    [l ~= self nilWord and: [(self at: l i: 1) ~= self nilWord]] whileTrue: [
      nx := self at: l i: 1.
      ((self valueOf: nx) bitAnd: 1) = 0
        ifTrue: [
          Lisp call: 'vec-push!' with: dead with: (Lisp call: 'weak-new!' with: nx).
          Lisp call: 'oop-at-put!' with: l with: 1 with: (self at: nx i: 1)]
        ifFalse: [l := nx]].
    ^0
  ]
  RtGcIncremental class >> lengthOf: l0 [
    | l k |
    l := l0.
    k := 0.
    [l ~= self nilWord] whileTrue: [k := k + 1. l := self at: l i: 1].
    ^k
  ]
  RtGcIncremental class >> allOdd: l0 [
    | l ok |
    l := l0.
    ok := 1.
    [l ~= self nilWord] whileTrue: [((self valueOf: l) bitAnd: 1) = 0 ifTrue: [ok := 0]. l := self at: l i: 1].
    ^ok
  ]
  "marquage par tranches d'un objet, entrelacé avec des mutations : deux listes anciennes, des
   maillons passent de l'une à l'autre, d'autres sont détachés ; au bout, les listes sont intactes
   et les maillons détachés avant le cycle sont morts"
  RtGcIncremental class >> testSlicedMarking [
    | lr mr i dead total moved h j |
    lr := Lisp call: 'root-add!' with: (Lisp at: 'st-nil').
    mr := Lisp call: 'root-add!' with: (Lisp at: 'st-nil').
    i := 0.
    [i < 60] whileTrue: [self link: i root: lr. i := i + 1].
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp call: 'young?' with: (self rootOf: lr)) to: 0.
    "maillons d'indice pair retirés de la première liste avant le cycle : morts (cellules faibles)"
    dead := Lisp call: 'vec-new'.
    self stripEven: (self rootOf: lr) into: dead.
    "pendant le marquage : une tranche d'un objet, puis un maillon déplacé de tête de la première
     liste en tête de la seconde (écritures par la barrière), jusqu'à épuisement"
    total := (self lengthOf: (self rootOf: lr)) + (self lengthOf: (self rootOf: mr)).
    Lisp call: 'gc-start-cycle!'.
    moved := 0.
    [(Lisp at: 'gc-phase') = 1] whileTrue: [
      Lisp call: 'gc-mark-step!' with: 1.
      ((Lisp at: 'gc-phase') = 1 and: [(self rootOf: lr) ~= self nilWord]) ifTrue: [
        h := self rootOf: lr.
        Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: lr with: (self at: h i: 1).
        Lisp call: 'oop-at-put!' with: h with: 1 with: (Lisp call: 'root-get' with: mr).
        Lisp call: 'vec-set!' with: (Lisp at: 'st-roots') with: mr with: h.
        moved := moved + 1]].
    Rt true: moved > 10.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    Rt eq: (self lengthOf: (self rootOf: lr)) + (self lengthOf: (self rootOf: mr)) to: total.
    "aucun maillon gardé n'est d'indice pair, tous les retirés sont morts"
    Rt eq: (self allOdd: (self rootOf: lr)) to: 1.
    Rt eq: (self allOdd: (self rootOf: mr)) to: 1.
    j := 0.
    [j < (Memory at: dead + 8)] whileTrue: [
      Rt eq: (self alive: (Lisp call: 'vec-get' with: dead with: j)) to: 0.
      j := j + 1].
    Rt true: (Memory at: dead + 8) > 20.
    ^0
  ]
  "étape 8.3 : contexte ancien actif pendant le marquage, qui reçoit sans barrière une valeur
   blanche, puis devient appelant (plus le contexte actif) avant une collecte mineure : the minor
   collection forgets it (a long marking made every minor read every such context again), but it
   goes to the remark list (ctx-remark), and the remark reads it. Hors du marquage, propre et
   inactif, une collecte mineure l'oublie"
  RtGcIncremental class >> testOldActiveContext [
    | cyr cy wj |
    Lisp call: 'gc-finish-cycle!'.
    cyr := Lisp call: 'root-add!' with: (Lisp call: 'oop-alloc' with: (Lisp at: 'cls-context') with: (Lisp at: 'fmt-ptr') with: 12).
    cy := self aged: cyr.
    Rt eq: (Lisp call: 'remembered?' with: cy) to: 0.
    wj := self oldWeak: 'empilé puis appelant'.
    Lisp call: 'ctx-touch!' with: cy.
    Lisp call: 'gc-start-cycle!'.
    self drain.
    Lisp call: 'ctx-at-put!' with: cy with: 10 with: (self weak: wj).
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp call: 'remembered?' with: cy) to: 0.
    Rt eq: (Memory at: (Lisp at: 'ctx-remark') + 8) to: 1.
    Rt eq: (Lisp call: 'vec-get' with: (Lisp at: 'ctx-remark') with: 0) to: cy.
    "more minor collections: nothing read again, nothing added"
    Lisp call: 'gc-minor!'.
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp call: 'remembered?' with: cy) to: 0.
    Rt eq: (Memory at: (Lisp at: 'ctx-remark') + 8) to: 1.
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (Memory at: (Lisp at: 'ctx-remark') + 8) to: 0.
    Rt eq: (self alive: wj) to: 1.
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self at: cy i: 10) i: 0) with: 'empilé puis appelant') to: 1.
    Lisp call: 'gc-finish-cycle!'.
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp call: 'remembered?' with: cy) to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  RtGcIncremental class >> youngEntries [
    | j n |
    j := 0.
    n := 0.
    [j < self stackSize] whileTrue: [
      (Lisp call: 'young?' with: (Lisp call: 'vec-get' with: (Lisp at: 'gc-stack') with: j)) = 1 ifTrue: [n := n + 1].
      j := j + 1].
    ^n
  ]
  "survivant jeune plus grand qu'une tranche de marquage : parcouru d'un bloc. Découpé, sa suite
   restait sur la pile du marquage avec son adresse jeune ; la collecte mineure suivante le
   déplaçait, et la fin du marquage lisait son ancienne place, réutilisée (faux pointeurs). Tranche
   réduite à 16 champs pour un petit tableau"
  RtGcIncremental class >> testYoungSurvivorMarkedAtOnce [
    | chunk sjr i s young |
    Lisp call: 'gc-finish-cycle!'.
    chunk := Lisp at: 'gc-mark-chunk'.
    Lisp at: 'gc-mark-chunk' put: 16.
    sjr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: 40).
    i := 0.
    [i < 40] whileTrue: [
      s := Lisp call: 'st-string' with: 'champ jeune'.
      Lisp call: 'oop-at-put!' with: (Lisp call: 'root-get' with: sjr) with: i with: s.
      i := i + 1].
    Lisp call: 'gc-minor!'.
    Rt eq: (Lisp call: 'young?' with: (self rootOf: sjr)) to: 1.
    Lisp call: 'gc-start-cycle!'.
    "aucune entrée jeune sur la pile (ni objet gris, ni suite d'un objet découpé)"
    Rt eq: self youngEntries to: 0.
    "le tableau bouge, son ancienne place est réutilisée par d'autres jeunes"
    young := self rootOf: sjr.
    Lisp call: 'gc-minor!'.
    Rt ne: (self rootOf: sjr) to: young.
    i := 0.
    [i < 200] whileTrue: [Lisp call: 'array-new' with: 8. i := i + 1].
    Lisp call: 'gc-finish-cycle!'.
    Lisp at: 'gc-mark-chunk' put: chunk.
    Rt eq: (Lisp call: 'st-str=' with: (self at: (self rootOf: sjr) i: 39) with: 'champ jeune') to: 1.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  "the symbol table is an old heap object reached from the root sym-table: a symbol is old as soon
   as it is made, and one that only the table designates survives a cycle marked in small steps"
  RtGcIncremental class >> testSymbolTableMarkedInSlices [
    | sy w |
    Lisp call: 'gc-finish-cycle!'.
    sy := (Lisp call: 'st-symbol' with: 'symbolOnlyInTheTable') as: 'Word'.
    Rt eq: (Lisp call: 'young?' with: sy) to: 0.
    Rt eq: (Lisp call: 'young?' with: ((Lisp at: 'sym-table') as: 'Word')) to: 0.
    w := Lisp call: 'weak-new!' with: sy.
    Lisp call: 'gc-start-cycle!'.
    Rt eq: (self marked: sy) to: 0.
    Lisp call: 'gc-mark-step!' with: 16.
    Rt eq: (Lisp at: 'gc-phase') to: 1.
    [(Lisp at: 'gc-phase') = 1] whileTrue: [Lisp call: 'gc-mark-step!' with: 16].
    Lisp call: 'gc-finish-cycle!'.
    Rt eq: (self alive: w) to: 1.
    Rt eq: ((Lisp call: 'st-symbol' with: 'symbolOnlyInTheTable') as: 'Word') to: sy.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    ^0
  ]
  RtGcIncremental class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 8. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testHelpers].
      [1] -> [self testBlackAndWhites].
      [2] -> [self testFloatingGarbage].
      [3] -> [self testOldAllocationDuringCycle].
      [4] -> [self testSlicedMarking].
      [5] -> [self testOldActiveContext].
      [6] -> [self testYoungSurvivorMarkedAtOnce].
      [7] -> [self testSymbolTableMarkedInSlices]} otherwise: [Sys trap: 7].
    ^0
  ]
]
