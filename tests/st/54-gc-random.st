"avec rt"
"Test différentiel du GC : un mutateur pseudo-aléatoire (déterministe) alloue, relie, déplace et
 détache des objets (de taille variable), entrelacé avec des collectes mineures, des tranches du
 cycle incrémental et des collectes complètes ; à côté, un modèle du graphe (identifiants). Vérifié :
 toujours, le graphe atteignable dans le tas est celui du modèle (identifiants, arêtes), et la
 cellule faible de chaque objet atteignable le désigne ; après une collecte complète, les objets
 morts sont exactement ceux que le modèle n'atteint pas (ni fuite, ni objet vivant libéré),
 heap-verify."
SysModule subclass: RtGcRandom [
  Seed := 1.
  "le tas : NSlots racines, cases d'un tableau enraciné (gros objet à cartes : la remarque ne le
   relit pas, seule la barrière y protège une valeur écrite pendant le marquage) ; objet = [id][a][b]"
  NSlots := 16.
  Rr := 0.
  "le modèle (vecteurs hors du tas) : racines et arêtes par identifiant (-1 = nil), cellule faible
   de chaque objet, objets déjà comptés morts ; marques par numéro de passe"
  MaxIds := 40000.
  MRoot := 0.
  MEdge := 0.
  MWeak := 0.
  MGone := 0.
  Seen := 0.
  Stack := 0.
  HStack := 0.
  NIds := 0.
  Pass := 0.
  NDead := 0.
  NMinor := 0.
  NFull := 0.
  "hasard déterministe (31 bits : le produit tient dans un mot)"
  RtGcRandom class >> rnd: n [
    Seed := (Seed * 1103515245) + 12345 bitAnd: 2147483647.
    ^(Seed >> 8) rem: n
  ]
  RtGcRandom class >> r [
    <returns: 'Oop'>
    ^Lisp call: 'root-get' with: Rr
  ]
  RtGcRandom class >> slot: s [
    <returns: 'Oop'>
    ^Lisp call: 'oop-at' with: self r with: s
  ]
  RtGcRandom class >> nilWord [ ^(Lisp at: 'st-nil') as: 'Word' ]
  RtGcRandom class >> isNilSlot: s [ ^((self slot: s) as: 'Word') = self nilWord ]
  RtGcRandom class >> get: v at: i [ ^Lisp call: 'vec-get' with: v with: i ]
  RtGcRandom class >> set: v at: i to: x [
    Lisp call: 'vec-set!' with: v with: i with: x.
    ^0
  ]
  RtGcRandom class >> push: x on: v [
    Lisp call: 'vec-push!' with: v with: x.
    ^0
  ]
  RtGcRandom class >> vecLen: v [ ^Memory at: v + 8 ]
  RtGcRandom class >> edge: id f: f [ ^self get: MEdge at: (2 * id) + (f - 1) ]
  RtGcRandom class >> setEdge: id f: f to: v [ ^self set: MEdge at: (2 * id) + (f - 1) to: v ]
  RtGcRandom class >> weakOf: id [ ^Lisp call: 'vec-get' with: (Lisp at: 'weak-cells') with: (self get: MWeak at: id) ]
  "atteignabilité dans le modèle"
  RtGcRandom class >> mReach [
    | s id |
    Pass := Pass + 1.
    Memory at: Stack + 8 put: 0.
    s := 0.
    [s < NSlots] whileTrue: [
      (self get: MRoot at: s) >= 0 ifTrue: [self push: (self get: MRoot at: s) on: Stack].
      s := s + 1].
    [(self vecLen: Stack) > 0] whileTrue: [
      id := Lisp call: 'vec-pop!' with: Stack.
      (self get: Seen at: id) ~= Pass ifTrue: [
        self set: Seen at: id to: Pass.
        (self edge: id f: 1) >= 0 ifTrue: [self push: (self edge: id f: 1) on: Stack].
        (self edge: id f: 2) >= 0 ifTrue: [self push: (self edge: id f: 2) on: Stack]]].
    ^0
  ]
  "le tas comparé au modèle, depuis chaque racine (parcours en profondeur, chaque objet une fois) ;
   aucune allocation pendant le parcours : les objets peuvent attendre sur la pile du parcours"
  RtGcRandom class >> hCompare [
    | s id o |
    self mReach.
    Pass := Pass + 1.
    Memory at: HStack + 8 put: 0.
    s := 0.
    [s < NSlots] whileTrue: [
      self push: ((self slot: s) as: 'Word') on: HStack.
      self push: (self get: MRoot at: s) on: HStack.
      s := s + 1].
    [(self vecLen: HStack) > 0] whileTrue: [
      id := Lisp call: 'vec-pop!' with: HStack.
      o := Lisp call: 'vec-pop!' with: HStack.
      id < 0
        ifTrue: [Rt eq: o to: self nilWord]
        ifFalse: [
          Rt eq: (Lisp call: 'ptr?' with: o) to: 1.
          Rt eq: (Lisp call: 'int-val' with: (Lisp call: 'oop-at' with: o with: 0)) to: id.
          (self get: Seen at: id) ~= Pass ifTrue: [
            self set: Seen at: id to: Pass.
            Rt eq: (self weakOf: id) to: o.
            self push: ((Lisp call: 'oop-at' with: o with: 1) as: 'Word') on: HStack.
            self push: (self edge: id f: 1) on: HStack.
            self push: ((Lisp call: 'oop-at' with: o with: 2) as: 'Word') on: HStack.
            self push: (self edge: id f: 2) on: HStack]]].
    ^0
  ]
  "après une collecte complète : morts exactement les inatteignables ; leurs cellules rendues"
  RtGcRandom class >> exactCheck [
    | id alive |
    Rt eq: (Lisp at: 'gc-phase') to: 0.
    Rt eq: (Lisp call: 'heap-verify') to: 0.
    self mReach.
    id := 0.
    [id < NIds] whileTrue: [
      (self get: MGone at: id) = 0 ifTrue: [
        alive := (self weakOf: id) ~= self nilWord.
        Rt eq: alive to: (self get: Seen at: id) = Pass.
        alive ifFalse: [
          Lisp call: 'weak-free!' with: (self get: MWeak at: id).
          self set: MGone at: id to: 1.
          NDead := NDead + 1]].
      id := id + 1].
    ^self hCompare
  ]
  "point sûr, comme gc-check! : collecte mineure et tranche du cycle quand l'eden est presque plein"
  RtGcRandom class >> safePoint [
    (Lisp at: 'om-free') > (Lisp at: 'om-mark') ifTrue: [
      Lisp call: 'gc-minor!'.
      Lisp call: 'gc-incremental-work!'.
      NMinor := NMinor + 1].
    ^0
  ]
  "opérations du mutateur"
  RtGcRandom class >> opAlloc [
    | s o id s2 n |
    self safePoint.
    s := self rnd: NSlots.
    n := 3 + (self rnd: 24).
    o := Lisp call: 'array-new' with: n.
    id := NIds.
    Lisp call: 'ctx-at-put!' with: o with: 0 with: (Lisp call: 'st-int' with: id).
    self push: -1 on: MEdge.
    self push: -1 on: MEdge.
    self push: (Lisp call: 'weak-new!' with: o) on: MWeak.
    self push: 0 on: MGone.
    self push: 0 on: Seen.
    NIds := NIds + 1.
    "parfois directement relié à l'objet d'une racine"
    ((self rnd: 2) = 0 and: [(self isNilSlot: (self rnd: NSlots)) not]) ifTrue: [
      s2 := self rnd: NSlots.
      (self isNilSlot: s2) ifFalse: [
        Lisp call: 'oop-at-put!' with: o with: 1 with: (self slot: s2).
        self setEdge: id f: 1 to: (self get: MRoot at: s2)]].
    Lisp call: 'oop-at-put!' with: self r with: s with: o.
    ^self set: MRoot at: s to: id
  ]
  "src.f := objet de la racine s2 (ou nil)"
  RtGcRandom class >> opLink [
    | s1 f s2 cut |
    s1 := self rnd: NSlots.
    f := 1 + (self rnd: 2).
    s2 := self rnd: NSlots.
    cut := (self rnd: 5) = 0.
    (self get: MRoot at: s1) >= 0 ifTrue: [
      cut
        ifTrue: [
          Lisp call: 'oop-at-put!' with: (self slot: s1) with: f with: (Lisp at: 'st-nil').
          self setEdge: (self get: MRoot at: s1) f: f to: -1]
        ifFalse: [
          Lisp call: 'oop-at-put!' with: (self slot: s1) with: f with: (self slot: s2).
          self setEdge: (self get: MRoot at: s1) f: f to: (self get: MRoot at: s2)]].
    ^0
  ]
  "racine s2 := src.f (descente dans le graphe)"
  RtGcRandom class >> opWalk [
    | s1 f s2 id |
    s1 := self rnd: NSlots.
    f := 1 + (self rnd: 2).
    s2 := self rnd: NSlots.
    (self get: MRoot at: s1) >= 0 ifTrue: [
      id := self edge: (self get: MRoot at: s1) f: f.
      Lisp call: 'oop-at-put!' with: self r with: s2 with: (Lisp call: 'oop-at' with: (self slot: s1) with: f).
      self set: MRoot at: s2 to: id].
    ^0
  ]
  RtGcRandom class >> opClear [
    | s |
    s := self rnd: NSlots.
    Lisp call: 'oop-at-put!' with: self r with: s with: (Lisp at: 'st-nil').
    ^self set: MRoot at: s to: -1
  ]
  RtGcRandom class >> step [
    | r |
    r := self rnd: 1000.
    r < 350 ifTrue: [^self opAlloc].
    r < 600 ifTrue: [^self opLink].
    r < 780 ifTrue: [^self opWalk].
    r < 850 ifTrue: [^self opClear].
    r < 855 ifTrue: [Lisp call: 'gc-minor!'. Lisp call: 'gc-incremental-work!'. ^0].
    r < 965 ifTrue: [Lisp call: 'gc-incremental-work!'. ^0].
    r < 980 ifTrue: [Lisp call: 'gc!'. NFull := NFull + 1. ^self exactCheck].
    ^self hCompare
  ]
  RtGcRandom class >> runSeed: sd steps: n [
    | i |
    Seed := sd.
    i := 0.
    [i < n] whileTrue: [self step. i := i + 1].
    Lisp call: 'gc!'.
    ^self exactCheck
  ]
  RtGcRandom class >> setUp [
    | k |
    Lisp call: 'om-init!' with: 1048576.
    "petite nursery (beaucoup de collectes mineures), petites tranches, cycles enchaînés"
    Lisp call: 'gc-configure!' with: 0 with: 8192 with: 4.
    Rr := Lisp call: 'root-add!' with: (Lisp call: 'array-new' with: (Lisp at: 'ct-min')).
    MRoot := Lisp call: 'vec-new'.
    MEdge := Lisp call: 'vec-new'.
    MWeak := Lisp call: 'vec-new'.
    MGone := Lisp call: 'vec-new'.
    Seen := Lisp call: 'vec-new'.
    Stack := Lisp call: 'vec-new'.
    HStack := Lisp call: 'vec-new'.
    k := 0.
    [k < NSlots] whileTrue: [self push: -1 on: MRoot. k := k + 1].
    ^0
  ]
  RtGcRandom class >> testRacineDescenteDansLeGraphe [
    self runSeed: 1 steps: 10000.
    self runSeed: 2 steps: 10000.
    self runSeed: 12345 steps: 10000.
    Rt true: NIds < MaxIds.
    "le test a bien travaillé : des collectes de chaque sorte, des morts, des cycles finis"
    Rt true: NFull > 30.
    Rt true: (Lisp at: 'gc-cycles') > 30.
    Rt true: NDead > 1000.
    Rt true: NMinor > 10.
    ^0
  ]
  RtGcRandom class >> main [
    <lisp: 'rt-test!'>
    | k |
    k := Rt requested.
    k < 0 ifTrue: [Sys print: 1. ^0].
    self setUp.
    k caseOf: {
      [0] -> [self testRacineDescenteDansLeGraphe]} otherwise: [Sys trap: 7].
    ^0
  ]
]
