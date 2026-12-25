"IR SSA des méthodes (épique #437, étape 0) : format, vérificateur, interpréteur de référence et
 constructeur.

 Une IR (SsaCode) est un objet octets (code), ses littéraux, sa table de désoptimisation et la méthode
 d'origine. Le code est une suite de blocs de base ; un bloc a des paramètres typés (SSA sans phi : un
 saut passe leurs valeurs) et finit par une seule instruction de fin (saut, branchement, retour,
 désoptimisation). Chaque instruction qui produit une valeur lui donne le numéro suivant ; les
 paramètres des blocs sont numérotés avec les instructions, dans l'ordre des blocs.

 Types des valeurs : 0 objet, 1 entier (SmallInteger, brut dans le code natif), 2 booléen de
 condition (brut). Opérations au niveau objet : une lecture de champ n'est permise que si une garde de
 classe sur le même objet la domine (indice vérifié contre la classe gardée) ; un entier brut ne vient
 que d'une garde d'entier qui domine.

 Format (version 1), entiers sur deux octets en petit-boutiste :
   53 01 nblocs:u16 nvaleurs:u16
   par bloc : nparams:u8 types:u8* ninstr:u16 instructions
 Instructions (opcode u8, puis ses opérandes ; v = numéro de valeur u16, l = littéral u16, d = état
 de désoptimisation u16, b = bloc u16) :
    1 CONST l -> objet           2 SELF -> objet            3 ARG i:u8 -> objet
    4 INTK l -> entier (littéral SmallInteger)
    5 SEND l(sélecteur) n:u8 v(receveur) v*n d -> objet
    7 GUARDCLASS v l(classe) d   8 GUARDINT v d
    9 UNBOX v -> entier         10 BOX v(entier) -> objet
   11 FIELD v i:u8 -> objet     12 SETFIELD v i:u8 v
   13 IADD v v d -> entier      14 ISUB v v d -> entier      15 IMUL v v d -> entier
      (résultat hors des SmallInteger : désoptimisation)
   16 ILT v v -> booléen        17 ILE v v -> booléen        18 IEQ v v -> booléen
   20 IDENT v v -> booléen (==)
   21 TOBOOL v d -> booléen (true, false, sinon désoptimisation)
   22 BOOLOBJ v -> objet
   23 LOOPCHECK (point d'interruption d'un saut arrière)
   24 LOADSLOT k:u8 -> objet    25 STORESLOT k:u8 v  (case k de l'activation : arguments puis
      temporaires ; pour une case partagée avec un bloc)
   26 LOADIVAR i:u8 -> objet    27 STOREIVAR i:u8 v  (variable d'instance du receveur)
   28 LOADGLOBAL l -> objet     29 STOREGLOBAL l v   (l : association d'une globale)
   40 SUPERSEND l n:u8 v v*n d -> objet
   41 MAKEBLOCK l -> objet (fermeture d'une méthode de bloc littérale de la méthode)
   43 LOADOUTER p:u8 i:u8 -> objet   44 STOREOUTER p:u8 i:u8 v  (case i du contexte englobant de
      profondeur p, dans une méthode de bloc ; seulement les accès que la méthode d'origine fait)
   30 JUMP b n:u8 v*n           31 BRANCH v b b (blocs sans paramètre)
   32 RETURN v                  33 DEOPT d                34 RETURNHOME v (retour non local)

 Table de désoptimisation : un état par entrée, Array de cadres du plus extérieur au plus intérieur ;
 un cadre est #(méthode pc receveur cases pile), receveur, cases et pile étant des numéros de valeurs
 (objet ou entier) ; une case nil garde la case de l'activation (case partagée avec un bloc) ; au
 sommet de la pile du cadre le plus intérieur d'un état d'envoi, -1 désigne la valeur que l'envoi
 rend (désoptimisation pendant l'envoi) : les cadres d'origine reprennent par Optimizer mirror deoptimize:above:frames:.

 Une IR peut venir d'une image, donc de données non fiables : le vérificateur (SsaVerifier) est le
 juge, une erreur est une SsaError ; rien n'est interprété ni traduit sans lui."

Error subclass: SsaError [
]

Object subclass: SsaInstr [
  | op args value |
  SsaInstr class >> op: anInteger args: anArray value: aValueOrNil [ ^self new setOp: anInteger args: anArray value: aValueOrNil ]
  setOp: anInteger args: anArray value: aValueOrNil [ op := anInteger. args := anArray. value := aValueOrNil ]
  op [ ^op ]
  args [ ^args ]
  "numéro de la valeur produite, ou nil"
  value [ ^value ]
  isTerminator [ ^op between: 30 and: 39 ]
]

Object subclass: SsaBlock [
  | params types instrs |
  SsaBlock class >> params: valueArray types: typeArray instrs: instrArray [ ^self new setParams: valueArray types: typeArray instrs: instrArray ]
  setParams: valueArray types: typeArray instrs: instrArray [ params := valueArray. types := typeArray. instrs := instrArray ]
  params [ ^params ]
  types [ ^types ]
  instrs [ ^instrs ]
  terminator [ ^instrs last ]
  "blocs suivants (indices depuis 0)"
  successors [
    | t |
    t := self terminator.
    t op = 30 ifTrue: [^Array with: (t args at: 1)].
    t op = 31 ifTrue: [^Array with: (t args at: 2) with: (t args at: 3)].
    ^#()
  ]
]

Object subclass: SsaCode [
  | method code literals deopts blocks types |
  SsaCode class >> version [ ^1 ]
  SsaCode class >> method: aMethod code: aByteArray literals: anArray deopts: deoptArray [
    ^self new setMethod: aMethod code: aByteArray literals: anArray deopts: deoptArray
  ]
  setMethod: aMethod code: aByteArray literals: anArray deopts: deoptArray [
    method := aMethod. code := aByteArray. literals := anArray. deopts := deoptArray
  ]
  method [ ^method ]
  code [ ^code ]
  literals [ ^literals ]
  deopts [ ^deopts ]
  "blocs décodés et vérifiés (SsaVerifier) ; une IR jamais vérifiée ne s'interprète pas"
  blocks [ ^blocks ifNil: [self verify. blocks] ]
  types [ ^types ifNil: [self verify. types] ]
  verify [
    | v |
    v := SsaVerifier on: self.
    v verify.
    blocks := v blocks.
    types := v types
  ]
  "méthode tremplin, liée à la place de la méthode d'origine comme une version optimisée (même
   sélecteur, même classe, mêmes arguments) : elle passe son activation à l'interpréteur de référence,
   et une désoptimisation remplace cette activation en place par les cadres d'origine ; autant de
   temporaires que la méthode d'origine en a, plus sa pile (le cadre d'origine doit y tenir)"
  "les fermetures des blocs littéraux de la méthode sont créées par le tremplin (PUSH_BLOCK, contexte
   englobant : l'activation, qui a la disposition de la méthode d'origine) et rangées dans ses
   temporaires après la pile ; une par littéral : leur identité seule diffère de l'origine"
  blockLiterals [ ^method literals select: [:l | (l isKindOf: CompiledMethod) and: [l selector isNil]] ]
  firstBlockSlot [ ^method numArgs + method numTemps + (method instVarAt: 3) ]
  trampoline [
    | m bs code |
    bs := self blockLiterals.
    code := OrderedCollection new.
    bs doWithIndex: [:b :k | code add: 23; add: k + 1; add: 9; add: self firstBlockSlot + k - 1; add: 13].
    code addAll: #(4 0 32 15 1 1 17).
    m := CompiledMethod basicNew.
    m instVarAt: 1 put: method numArgs.
    m instVarAt: 2 put: method numTemps + (method instVarAt: 3) + bs size.
    m instVarAt: 3 put: 4.
    m instVarAt: 4 put: (Array with: self with: #runIn:) , bs.
    m instVarAt: 5 put: (ByteArray withAll: code).
    m instVarAt: 6 put: method selector.
    m instVarAt: 7 put: method methodClass.
    m instVarAt: 8 put: 0.
    m instVarAt: 9 put: nil.
    m instVarAt: 10 put: #().
    m instVarAt: 11 put: #().
    ^m
  ]
  "liée : les envois qui trouvent la méthode d'origine exécutent l'IR par l'interpréteur de référence"
  link [ Optimizer mirror linkOptimized: self trampoline for: method dependencies: #() ]
  unlink [ Optimizer mirror linkOptimized: nil for: method dependencies: #() ]
  "activation du tremplin : même résultat, mêmes erreurs que la méthode d'origine ; une
   désoptimisation reprend dans les cadres d'origine, à la place de cette activation"
  runIn: aContext [
    ^SsaInterpreter new run: self receiver: aContext receiver
      arguments: ((1 to: method numArgs) collect: [:k | aContext tempAt: k]) asArray context: aContext
  ]
  printOn: aStream [
    aStream nextPutAll: 'a SsaCode ('.
    method printOn: aStream.
    aStream nextPutAll: ', '; print: code size; nextPutAll: ' octets)'
  ]
  "texte lisible, une instruction par ligne"
  disassembly [
    | s |
    s := WriteStream on: String new.
    self blocks doWithIndex: [:b :k |
      s nextPutAll: 'b'; print: k - 1; nextPut: $(.
      b params doWithIndex: [:p :j | j > 1 ifTrue: [s nextPutAll: ', ']. s nextPutAll: 'v'; print: p; nextPut: $:; nextPutAll: (#('obj' 'int' 'bool') at: (b types at: j) + 1)].
      s nextPutAll: ')'; nl.
      b instrs do: [:i |
        s nextPutAll: '  '.
        i value notNil ifTrue: [s nextPutAll: 'v'; print: i value; nextPutAll: ' := '].
        s nextPutAll: (SsaVerifier nameOf: i op).
        i args do: [:a | s space; print: a].
        s nl]].
    ^s contents
  ]
]

"décodage et vérification d'une IR : tout ce qui est lu est borné par ce qui reste à lire ; une IR mal
 formée est refusée par une SsaError, jamais par une autre erreur"
Object subclass: SsaVerifier [
  | ssa code pos blocks types defBlock defPos guards dom depth literals deopts readers outers bcReaders |
  SsaVerifier class >> on: aSsaCode [ ^self new setSsa: aSsaCode ]
  SsaVerifier class >> nameOf: op [
    | t |
    t := #(1 'const' 2 'self' 3 'arg' 4 'intk' 5 'send' 7 'guardclass' 8 'guardint' 9 'unbox' 10 'box' 11 'field'
      12 'setfield' 13 'iadd' 14 'isub' 15 'imul' 16 'ilt' 17 'ile' 18 'ieq' 20 'ident' 21 'tobool' 22 'boolobj'
      23 'loopcheck' 24 'loadslot' 25 'storeslot' 26 'loadivar' 27 'storeivar' 28 'loadglobal' 29 'storeglobal'
      30 'jump' 31 'branch' 32 'return' 33 'deopt' 34 'returnhome' 40 'supersend' 41 'makeblock' 43 'loadouter'
      44 'storeouter').
    1 to: t size by: 2 do: [:k | (t at: k) = op ifTrue: [^t at: k + 1]].
    ^'?'
  ]
  setSsa: aSsaCode [ ssa := aSsaCode ]
  blocks [ ^blocks ]
  types [ ^types ]
  fail: aString [ ^SsaError new signal: 'IR refusée : ' , aString ]
  verify [
    code := ssa code.
    literals := ssa literals.
    deopts := ssa deopts.
    (code isKindOf: ByteArray) ifFalse: [^self fail: 'code qui n''est pas un ByteArray'].
    (literals isKindOf: Array) ifFalse: [^self fail: 'littéraux qui ne sont pas un Array'].
    (deopts isKindOf: Array) ifFalse: [^self fail: 'table de désoptimisation qui n''est pas un Array'].
    (ssa method isKindOf: CompiledMethod) ifFalse: [^self fail: 'méthode d''origine absente'].
    self decode.
    self computeDominators.
    self checkUses.
    self checkDeopts
  ]
  "--- lecture bornée"
  u8 [ pos >= code size ifTrue: [^self fail: 'fin du code']. pos := pos + 1. ^code at: pos ]
  u16 [ | lo | lo := self u8. ^lo + (self u8 * 256) ]
  decode [
    | nb nv next |
    pos := 0.
    (self u8 = 16r53 and: [self u8 = SsaCode version]) ifFalse: [^self fail: 'marque ou version'].
    nb := self u16. nv := self u16.
    nb = 0 ifTrue: [^self fail: 'aucun bloc'].
    "chaque bloc prend au moins 3 octets, chaque valeur au moins 1"
    (nb * 3 > (code size - pos) or: [nv > (code size - pos)]) ifTrue: [^self fail: 'nombres plus grands que le code'].
    types := Array new: nv.
    defBlock := Array new: nv.
    defPos := Array new: nv.
    guards := Array new: nv.
    blocks := Array new: nb.
    next := 0.
    1 to: nb do: [:k | | np ps ts ni ins |
      np := self u8.
      ps := Array new: np. ts := Array new: np.
      1 to: np do: [:j | | t |
        t := self u8.
        t > 2 ifTrue: [^self fail: 'type inconnu'].
        next >= nv ifTrue: [^self fail: 'plus de valeurs que déclaré'].
        ps at: j put: next. ts at: j put: t.
        types at: next + 1 put: t. defBlock at: next + 1 put: k. defPos at: next + 1 put: 0.
        next := next + 1].
      (k = 1 and: [np > 0]) ifTrue: [^self fail: 'bloc d''entrée avec des paramètres'].
      ni := self u16.
      ni = 0 ifTrue: [^self fail: 'bloc vide'].
      ni > (code size - pos) ifTrue: [^self fail: 'nombre d''instructions plus grand que le code'].
      ins := Array new: ni.
      1 to: ni do: [:j | | i |
        i := self instrAt: j block: k next: next limit: nv.
        i value notNil ifTrue: [next := next + 1].
        (i isTerminator = (j = ni)) ifFalse: [^self fail: 'instruction de fin absente ou au milieu d''un bloc'].
        ins at: j put: i].
      blocks at: k put: (SsaBlock params: ps types: ts instrs: ins)].
    next = nv ifFalse: [^self fail: 'moins de valeurs que déclaré'].
    pos = code size ifFalse: [^self fail: 'octets après le dernier bloc'].
    blocks do: [:b | b successors do: [:s | s >= nb ifTrue: [^self fail: 'saut vers un bloc inexistant']]]
  ]
  lit [ | l | l := self u16. l >= literals size ifTrue: [^self fail: 'littéral hors de la table']. ^l ]
  globalLit [ | l | l := self lit. ((literals at: l + 1) class == Association) ifFalse: [^self fail: 'globale qui n''est pas une association']. ^l ]
  "accès #(op profondeur indice) de la méthode d'origine aux contextes englobants (vérifiés par le
   vérificateur des méthodes)"
  outerAccesses [
    outers isNil ifTrue: [
      outers := Set new.
      (StBytecodeReader on: ssa method) instructions do: [:i |
        ((i at: 2) = 8 or: [(i at: 2) = 12]) ifTrue: [outers add: ((i at: 2) * 65536) + ((i at: 3) * 256) + (i at: 4)]]].
    ^outers
  ]
  slotCount [ ^ssa method numArgs + ssa method numTemps ]
  ivarCount [ ^ssa method methodClass allInstVarNames size ]
  dpt [ | d | d := self u16. d >= deopts size ifTrue: [^self fail: 'état de désoptimisation hors de la table']. ^d ]
  "une instruction ; ses opérandes valeurs sont lus ici, leur type et leur dominance vérifiés plus tard"
  instrAt: j block: k next: next limit: nv [
    | op args result |
    op := self u8.
    result := nil.
    args := OrderedCollection new.
    op = 1 ifTrue: [args add: self lit. result := 0].
    op = 2 ifTrue: [result := 0].
    op = 3 ifTrue: [| i | i := self u8. (i < 1 or: [i > ssa method numArgs]) ifTrue: [^self fail: 'argument inexistant']. args add: i. result := 0].
    op = 4 ifTrue: [| l | l := self lit. ((literals at: l + 1) class == SmallInteger) ifFalse: [^self fail: 'INTK d''un littéral qui n''est pas un SmallInteger']. args add: l. result := 1].
    op = 5 ifTrue: [| l n |
      l := self lit. ((literals at: l + 1) isSymbol) ifFalse: [^self fail: 'sélecteur qui n''est pas un symbole'].
      n := self u8.
      n = (literals at: l + 1) numArgs ifFalse: [^self fail: 'nombre d''arguments du sélecteur'].
      args add: l; add: n.
      n + 1 timesRepeat: [args add: self u16].
      args add: self dpt. result := 0].
    op = 7 ifTrue: [| v l | v := self u16. l := self lit. ((literals at: l + 1) isKindOf: Behavior) ifFalse: [^self fail: 'garde d''une classe qui n''en est pas une']. args add: v; add: l; add: self dpt].
    op = 8 ifTrue: [args add: self u16; add: self dpt].
    op = 9 ifTrue: [args add: self u16. result := 1].
    op = 10 ifTrue: [args add: self u16. result := 0].
    op = 11 ifTrue: [args add: self u16; add: self u8. result := 0].
    op = 12 ifTrue: [args add: self u16; add: self u8; add: self u16].
    (op between: 13 and: 15) ifTrue: [args add: self u16; add: self u16; add: self dpt. result := 1].
    ((op between: 16 and: 18) or: [op = 20]) ifTrue: [args add: self u16; add: self u16. result := 2].
    op = 21 ifTrue: [args add: self u16; add: self dpt. result := 2].
    op = 22 ifTrue: [args add: self u16. result := 0].
    op = 23 ifTrue: [].
    (op = 24 or: [op = 26]) ifTrue: [args add: self u8. result := 0].
    (op = 25 or: [op = 27]) ifTrue: [args add: self u8; add: self u16].
    op = 28 ifTrue: [args add: self globalLit. result := 0].
    op = 29 ifTrue: [args add: self globalLit; add: self u16].
    op = 40 ifTrue: [| l n |
      l := self lit. ((literals at: l + 1) isSymbol) ifFalse: [^self fail: 'sélecteur qui n''est pas un symbole'].
      n := self u8.
      n = (literals at: l + 1) numArgs ifFalse: [^self fail: 'nombre d''arguments du sélecteur'].
      args add: l; add: n.
      n + 1 timesRepeat: [args add: self u16].
      args add: self dpt. result := 0].
    op = 41 ifTrue: [| l | l := self lit. ((ssa method literals includes: (literals at: l + 1)) and: [(literals at: l + 1) isKindOf: CompiledMethod]) ifFalse: [^self fail: 'bloc qui n''est pas un littéral de la méthode']. args add: l. result := 0].
    (op = 43 or: [op = 44]) ifTrue: [| p i |
      p := self u8. i := self u8.
      (self outerAccesses includes: ((op = 43 ifTrue: [8] ifFalse: [12]) * 65536) + (p * 256) + i) ifFalse: [^self fail: 'accès à un contexte englobant que la méthode ne fait pas'].
      args add: p; add: i.
      op = 44 ifTrue: [args add: self u16] ifFalse: [result := 0]].
    op = 34 ifTrue: [ssa method selector isNil ifFalse: [^self fail: 'retour non local hors d''une méthode de bloc']. args add: self u16].
    op = 30 ifTrue: [| n | args add: self u16. n := self u8. args add: n. n timesRepeat: [args add: self u16]].
    op = 31 ifTrue: [args add: self u16; add: self u16; add: self u16].
    op = 32 ifTrue: [args add: self u16].
    op = 33 ifTrue: [args add: self dpt].
    ((#(1 2 3 4 5 7 8 9 10 11 12 13 14 15 16 17 18 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 40 41 43 44) includes: op)) ifFalse: [^self fail: 'opcode inconnu'].
    result notNil ifTrue: [
      next >= nv ifTrue: [^self fail: 'plus de valeurs que déclaré'].
      types at: next + 1 put: result. defBlock at: next + 1 put: k. defPos at: next + 1 put: j.
      ^SsaInstr op: op args: args asArray value: next].
    ^SsaInstr op: op args: args asArray value: nil
  ]
  "--- dominance : dominateurs immédiats sur l'ordre postfixe inverse (Cooper, Harvey et Kennedy) ;
   les blocs non atteints ne dominent ni ne sont dominés"
  computeDominators [
    | n preds order rpo changed |
    n := blocks size.
    preds := (1 to: n) collect: [:k | OrderedCollection new].
    blocks doWithIndex: [:b :k | b successors do: [:s | (preds at: s + 1) add: k]].
    order := self postorder.
    readers := Set withAll: order.
    rpo := Array new: n.
    order doWithIndex: [:b :k | rpo at: b put: k].
    dom := Array new: n.
    dom at: 1 put: 1.
    changed := true.
    [changed] whileTrue: [
      changed := false.
      order reverseDo: [:b | b = 1 ifFalse: [| new |
        new := nil.
        (preds at: b) do: [:p | (dom at: p) notNil ifTrue: [
          new := new isNil ifTrue: [p] ifFalse: [self intersect: p with: new rpo: rpo]]].
        (dom at: b) = new ifFalse: [dom at: b put: new. changed := true]]]].
    depth := Array new: n.
    order reverseDo: [:b | depth at: b put: (b = 1 ifTrue: [0] ifFalse: [(depth at: (dom at: b)) + 1])]
  ]
  intersect: a with: b rpo: rpo [
    | x y |
    x := a. y := b.
    [x = y] whileFalse: [
      [(rpo at: x) < (rpo at: y)] whileTrue: [x := dom at: x].
      [(rpo at: y) < (rpo at: x)] whileTrue: [y := dom at: y]].
    ^x
  ]
  "blocs atteints depuis l'entrée, en ordre postfixe (parcours en profondeur sans récursion)"
  postorder [
    | seen out work |
    seen := Set new. out := OrderedCollection new.
    work := OrderedCollection with: (Array with: 1 with: 0).
    seen add: 1.
    [work isEmpty] whileFalse: [| top succ |
      top := work last.
      succ := (blocks at: (top at: 1)) successors.
      (top at: 2) < succ size
        ifTrue: [| s |
          top at: 2 put: (top at: 2) + 1.
          s := (succ at: (top at: 2)) + 1.
          (seen includes: s) ifFalse: [seen add: s. work add: (Array with: s with: 0)]]
        ifFalse: [out add: (top at: 1). work removeLast]].
    ^out
  ]
  "le bloc a domine le bloc b (tous deux atteints)"
  block: a dominates: b [
    | x |
    ((readers includes: a) and: [readers includes: b]) ifFalse: [^false].
    x := b.
    [(depth at: x) > (depth at: a)] whileTrue: [x := dom at: x].
    ^x = a
  ]
  "la valeur v est définie avant la position j du bloc k, sur tout chemin"
  dominates: v at: k pos: j [
    | b |
    (v isInteger and: [v >= 0 and: [v < types size]]) ifFalse: [^false].
    b := defBlock at: v + 1.
    b = k ifTrue: [^(defPos at: v + 1) < j].
    ^self block: b dominates: k
  ]
  use: v type: t at: k pos: j [
    (self dominates: v at: k pos: j) ifFalse: [^self fail: 'valeur v' , v printString , ' utilisée sans être définie avant'].
    (t notNil and: [(types at: v + 1) ~= t]) ifTrue: [^self fail: 'valeur v' , v printString , ' de mauvais type']
  ]
  "une garde (classe ou #int) sur v, à la position (k, j), qui domine la position donnée"
  guarded: v by: aTest at: k pos: j [
    (guards at: v + 1) ifNil: [^false].
    ^(guards at: v + 1) anySatisfy: [:g |
      (aTest value: (g at: 1)) and: [(g at: 2) = k ifTrue: [(g at: 3) < j] ifFalse: [self block: (g at: 2) dominates: k]]]
  ]
  checkUses [
    "gardes notées d'abord (une garde domine une utilisation d'un autre bloc)"
    blocks doWithIndex: [:b :k | b instrs doWithIndex: [:i :j | | v |
      (i op = 7 or: [i op = 8]) ifTrue: [
        v := i args at: 1.
        (v isInteger and: [v >= 0 and: [v < types size]]) ifFalse: [^self fail: 'garde d''une valeur inexistante'].
        (guards at: v + 1) isNil ifTrue: [guards at: v + 1 put: OrderedCollection new].
        (guards at: v + 1) add: (Array with: (i op = 7 ifTrue: [literals at: (i args at: 2) + 1] ifFalse: [#int]) with: k with: j)]]].
    blocks doWithIndex: [:b :k | (readers includes: k) ifTrue: [
      b instrs doWithIndex: [:i :j | self check: i block: k pos: j]]]
  ]
  check: i block: k pos: j [
    | op a |
    op := i op. a := i args.
    op = 5 ifTrue: [3 to: a size - 1 do: [:x | self use: (a at: x) type: 0 at: k pos: j]].
    op = 7 ifTrue: [self use: (a at: 1) type: 0 at: k pos: j].
    op = 8 ifTrue: [self use: (a at: 1) type: 0 at: k pos: j].
    op = 9 ifTrue: [
      self use: (a at: 1) type: 0 at: k pos: j.
      (self guarded: (a at: 1) by: [:g | g == #int] at: k pos: j) ifFalse: [^self fail: 'UNBOX sans garde d''entier qui le domine']].
    op = 10 ifTrue: [self use: (a at: 1) type: 1 at: k pos: j].
    (op = 11 or: [op = 12]) ifTrue: [| f |
      self use: (a at: 1) type: 0 at: k pos: j.
      f := a at: 2.
      (self guarded: (a at: 1) by: [:g | g ~~ #int and: [f < g allInstVarNames size]] at: k pos: j)
        ifFalse: [^self fail: 'champ ' , f printString , ' sans garde de classe qui le domine'].
      op = 12 ifTrue: [self use: (a at: 3) type: 0 at: k pos: j]].
    (op between: 13 and: 18) ifTrue: [self use: (a at: 1) type: 1 at: k pos: j. self use: (a at: 2) type: 1 at: k pos: j].
    op = 20 ifTrue: [self use: (a at: 1) type: 0 at: k pos: j. self use: (a at: 2) type: 0 at: k pos: j].
    op = 21 ifTrue: [self use: (a at: 1) type: 0 at: k pos: j].
    op = 22 ifTrue: [self use: (a at: 1) type: 2 at: k pos: j].
    op = 30 ifTrue: [| t |
      t := blocks at: (a at: 1) + 1.
      (a at: 2) = t params size ifFalse: [^self fail: 'saut avec un nombre d''arguments différent des paramètres'].
      1 to: (a at: 2) do: [:x | self use: (a at: 2 + x) type: (t types at: x) at: k pos: j]].
    op = 31 ifTrue: [
      self use: (a at: 1) type: 2 at: k pos: j.
      ((blocks at: (a at: 2) + 1) params isEmpty and: [(blocks at: (a at: 3) + 1) params isEmpty])
        ifFalse: [^self fail: 'branchement vers un bloc à paramètres']].
    (op = 32 or: [op = 34]) ifTrue: [self use: (a at: 1) type: 0 at: k pos: j].
    (op = 24 or: [op = 25]) ifTrue: [
      (a at: 1) < self slotCount ifFalse: [^self fail: 'case hors de l''activation'].
      op = 25 ifTrue: [self use: (a at: 2) type: 0 at: k pos: j]].
    (op = 26 or: [op = 27]) ifTrue: [
      (a at: 1) < self ivarCount ifFalse: [^self fail: 'variable d''instance hors de la classe'].
      op = 27 ifTrue: [self use: (a at: 2) type: 0 at: k pos: j]].
    op = 29 ifTrue: [self use: (a at: 2) type: 0 at: k pos: j].
    op = 40 ifTrue: [3 to: a size - 1 do: [:x | self use: (a at: x) type: 0 at: k pos: j]].
    op = 44 ifTrue: [self use: (a at: 3) type: 0 at: k pos: j].
    "chaque état de désoptimisation : ses valeurs définies au point où il sert"
    (#(5 7 8 13 14 15 21 33 40) includes: op) ifTrue: [self checkDeopt: a last at: k pos: j inSend: (op = 5 or: [op = 40])]
  ]
  checkDeopt: d at: k pos: j inSend: aBoolean [
    | fs |
    fs := deopts at: d + 1.
    fs doWithIndex: [:f :n | | stk |
      self value: (f at: 3) at: k pos: j.
      (f at: 4) do: [:v | v isNil ifFalse: [self value: v at: k pos: j]].
      stk := f at: 5.
      stk doWithIndex: [:v :x |
        (v = -1 and: [aBoolean and: [n = fs size and: [x = stk size]]]) ifFalse: [self value: v at: k pos: j]]]
  ]
  value: v at: k pos: j [
    self use: v type: nil at: k pos: j.
    (types at: v + 1) = 2 ifTrue: [^self fail: 'booléen brut dans un état de désoptimisation']
  ]
  "forme des états : cadres #(méthode pc receveur cases pile), pc d'une instruction de la méthode,
   cases = arguments et temporaires, pile de la profondeur que le vérificateur des bytecodes y calcule"
  checkDeopts [
    deopts do: [:e |
      ((e isKindOf: Array) and: [e notEmpty]) ifFalse: [^self fail: 'état de désoptimisation vide'].
      e do: [:f | | m r d |
        ((f isKindOf: Array) and: [f size = 5]) ifFalse: [^self fail: 'cadre de désoptimisation mal formé'].
        m := f at: 1.
        (m isKindOf: CompiledMethod) ifFalse: [^self fail: 'cadre sans méthode'].
        ((f at: 2) class == SmallInteger and: [(f at: 3) class == SmallInteger]) ifFalse: [^self fail: 'cadre : pc ou receveur'].
        (((f at: 4) isKindOf: Array) and: [(f at: 5) isKindOf: Array]) ifFalse: [^self fail: 'cadre : cases ou pile'].
        (f at: 4) size = (m numArgs + m numTemps) ifFalse: [^self fail: 'cadre : nombre de cases'].
        ((f at: 4) , (f at: 5) allSatisfy: [:v | v isNil or: [v class == SmallInteger]]) ifFalse: [^self fail: 'cadre : valeurs'].
        bcReaders isNil ifTrue: [bcReaders := IdentityDictionary new].
        r := bcReaders at: m ifAbsentPut: [StBytecodeReader on: m].
        (r instructionAt: (f at: 2)) isNil ifTrue: [^self fail: 'cadre : pc qui n''est pas une instruction'].
        d := r depthAt: (f at: 2).
        d = (f at: 5) size ifFalse: [^self fail: 'cadre : profondeur de pile']]]
  ]
]

"interpréteur de référence : l'oracle des abaissements (étapes 1 à 4) ; entiers en SmallInteger,
 booléens de condition en true/false"
Object subclass: SsaInterpreter [
  | ssa values context receiver arguments |
  run: aSsaCode receiver: anObject arguments: anArray context: aContext [
    | blocks k |
    ssa := aSsaCode. receiver := anObject. arguments := anArray. context := aContext.
    blocks := ssa blocks.
    anArray size = ssa method numArgs ifFalse: [^SsaError new signal: 'nombre d''arguments'].
    values := Array new: ssa types size.
    k := 1.
    [true] whileTrue: [| b next |
      b := blocks at: k.
      next := nil.
      b instrs do: [:i | next := self step: i].
      (next at: 1) == #return ifTrue: [^next at: 2].
      k := (next at: 2) + 1]
  ]
  v: n [ ^values at: n + 1 ]
  set: i to: x [ values at: i value + 1 put: x ]
  "une instruction ; rend #(#jump bloc) ou #(#return valeur) pour une instruction de fin"
  step: i [
    | op a x y r |
    op := i op. a := i args.
    op = 1 ifTrue: [^self set: i to: (ssa literals at: (a at: 1) + 1)].
    op = 2 ifTrue: [^self set: i to: receiver].
    op = 3 ifTrue: [^self set: i to: (arguments at: (a at: 1))].
    op = 4 ifTrue: [^self set: i to: (ssa literals at: (a at: 1) + 1)].
    op = 5 ifTrue: [
      r := (self v: (a at: 3)) perform: (ssa literals at: (a at: 1) + 1)
        withArguments: ((4 to: a size - 1) collect: [:n | self v: (a at: n)]) asArray.
      ^self set: i to: r].
    op = 7 ifTrue: [(self v: (a at: 1)) class == (ssa literals at: (a at: 2) + 1) ifFalse: [self deopt: (a at: 3)]. ^nil].
    op = 8 ifTrue: [(self v: (a at: 1)) class == SmallInteger ifFalse: [self deopt: (a at: 2)]. ^nil].
    (op = 9 or: [op = 10]) ifTrue: [^self set: i to: (self v: (a at: 1))].
    op = 11 ifTrue: [^self set: i to: ((self v: (a at: 1)) instVarAt: (a at: 2) + 1)].
    op = 12 ifTrue: [(self v: (a at: 1)) instVarAt: (a at: 2) + 1 put: (self v: (a at: 3)). ^nil].
    (op between: 13 and: 15) ifTrue: [
      x := self v: (a at: 1). y := self v: (a at: 2).
      r := op = 13 ifTrue: [x + y] ifFalse: [op = 14 ifTrue: [x - y] ifFalse: [x * y]].
      r class == SmallInteger ifFalse: [self deopt: (a at: 3)].
      ^self set: i to: r].
    op = 16 ifTrue: [^self set: i to: (self v: (a at: 1)) < (self v: (a at: 2))].
    op = 17 ifTrue: [^self set: i to: (self v: (a at: 1)) <= (self v: (a at: 2))].
    op = 18 ifTrue: [^self set: i to: (self v: (a at: 1)) = (self v: (a at: 2))].
    op = 20 ifTrue: [^self set: i to: (self v: (a at: 1)) == (self v: (a at: 2))].
    op = 21 ifTrue: [
      x := self v: (a at: 1).
      (x == true or: [x == false]) ifFalse: [self deopt: (a at: 2)].
      ^self set: i to: x].
    op = 22 ifTrue: [^self set: i to: (self v: (a at: 1))].
    op = 23 ifTrue: [^nil].
    op = 24 ifTrue: [^self set: i to: (context tempAt: (a at: 1) + 1)].
    op = 25 ifTrue: [context tempAt: (a at: 1) + 1 put: (self v: (a at: 2)). ^nil].
    op = 26 ifTrue: [^self set: i to: (receiver instVarAt: (a at: 1) + 1)].
    op = 27 ifTrue: [receiver instVarAt: (a at: 1) + 1 put: (self v: (a at: 2)). ^nil].
    op = 28 ifTrue: [^self set: i to: (ssa literals at: (a at: 1) + 1) value].
    op = 29 ifTrue: [(ssa literals at: (a at: 1) + 1) value: (self v: (a at: 2)). ^nil].
    op = 40 ifTrue: [
      x := (ssa literals at: (a at: 1) + 1).
      y := ssa method methodClass superclass whichClassIncludesSelector: x.
      r := ((4 to: a size - 1) collect: [:n | self v: (a at: n)]) asArray.
      "(sans méthode trouvée : le doesNotUnderstand: de l'origine ; l'oracle ne le simule pas)"
      y isNil ifTrue: [^SsaError new signal: 'envoi à super sans méthode : pas d''interpréteur de référence'].
      r := (y compiledMethodAt: x) valueWithReceiver: (self v: (a at: 3)) arguments: r.
      ^self set: i to: r].
    op = 41 ifTrue: [^self set: i to: (context tempAt: ssa firstBlockSlot + (ssa blockLiterals indexOf: (ssa literals at: (a at: 1) + 1)))].
    (op = 43 or: [op = 44 or: [op = 34]]) ifTrue: [^SsaError new signal: 'méthode de bloc : pas d''interpréteur de référence'].
    op = 30 ifTrue: [| t |
      t := ssa blocks at: (a at: 1) + 1.
      r := (1 to: (a at: 2)) collect: [:n | self v: (a at: 2 + n)].
      t params doWithIndex: [:p :n | values at: p + 1 put: (r at: n)].
      ^Array with: #jump with: (a at: 1)].
    op = 31 ifTrue: [^Array with: #jump with: ((self v: (a at: 1)) ifTrue: [a at: 2] ifFalse: [a at: 3])].
    op = 32 ifTrue: [^Array with: #return with: (self v: (a at: 1))].
    op = 33 ifTrue: [^self deopt: (a at: 1)].
    ^SsaError new signal: 'opcode inconnu'
  ]
  "les cadres d'origine remplacent l'activation de valueWithReceiver:arguments: ; ne revient pas"
  deopt: d [
    | frames |
    frames := (ssa deopts at: d + 1) collect: [:f |
      {f at: 1. f at: 2. self v: (f at: 3).
       ((1 to: (f at: 4) size) collect: [:k | | n | n := (f at: 4) at: k. n isNil ifTrue: [context tempAt: k] ifFalse: [self v: n]]) asArray.
       (f at: 5) collect: [:n | self v: n]}].
    Optimizer mirror deoptimize: context above: nil frames: frames.
    ^SsaError new signal: 'la désoptimisation n''a pas repris'
  ]
]

"traduction générale des bytecodes d'une méthode (ou d'une méthode de bloc) en IR, sans profil ni
 spéculation : les temporaires deviennent des valeurs SSA passées en paramètres d'un bloc à l'autre,
 sauf les cases partagées avec un bloc (lues et écrites dans l'activation) ; chaque envoi a son état
 de désoptimisation pendant l'envoi, chaque saut conditionnel teste un booléen (sinon désoptimisation
 au saut : le mustBeBoolean de l'origine). Refus (SsaError) : bytecodes optimisés, thisContext"
Object subclass: SsaTranslator [
  | method reader builder recv captured leaders irBlocks nslots |
  SsaTranslator class >> translate: aMethod [ ^self new setMethod: aMethod; translate ]
  setMethod: aMethod [ method := aMethod ]
  fail: aString [ ^SsaError new signal: 'traduction refusée : ' , aString ]
  translate [
    | entry first |
    (method isKindOf: CompiledMethod) ifFalse: [^self fail: 'pas une méthode'].
    reader := StBytecodeReader on: method.
    reader instructions do: [:i |
      ((i at: 2) between: 29 and: 33) ifTrue: [^self fail: 'bytecode optimisé'].
      ((i at: 2) = 15 and: [(method literals at: (i at: 3) + 1) == #primContext]) ifTrue: [^self fail: 'thisContext']].
    nslots := method numArgs + method numTemps.
    self computeCaptured.
    self computeLeaders.
    builder := SsaBuilder for: method.
    "bloc 0 : prologue (receveur, arguments, temporaires à nil), puis le bloc du pc 0"
    recv := builder receiver.
    irBlocks := Dictionary new.
    leaders do: [:pc | irBlocks at: pc put: (builder block: ((1 to: (self paramCountAt: pc)) collect: [:k | #obj]))].
    entry := (1 to: nslots) collect: [:k | k <= method numArgs ifTrue: [builder arg: k] ifFalse: [nil]].
    first := builder const: nil.
    entry := entry collect: [:v | v isNil ifTrue: [first] ifFalse: [v]].
    builder jump: (irBlocks at: 0) with: (self argsFor: entry stack: #()).
    leaders do: [:pc | self translateBlockAt: pc].
    ^builder code
  ]
  "cases lues ou écrites par un bloc (accès d'un contexte englobant qui atteignent cette méthode)"
  computeCaptured [
    captured := Set new.
    method literals do: [:l | ((l isKindOf: CompiledMethod) and: [l selector isNil]) ifTrue: [self captureIn: l depth: 1]]
  ]
  captureIn: aBlockMethod depth: d [
    (StBytecodeReader on: aBlockMethod) instructions do: [:i |
      (((i at: 2) = 8 or: [(i at: 2) = 12]) and: [(i at: 3) = d]) ifTrue: [captured add: (i at: 4)].
      ((i at: 2) = 23) ifTrue: [self captureIn: (aBlockMethod literals at: (i at: 3) + 1) depth: d + 1]]
  ]
  isJump: op [ ^op between: 20 and: 22 ]
  isReturn: op [ ^(op between: 17 and: 19) or: [op = 27] ]
  computeLeaders [
    | set |
    set := Set with: 0.
    reader instructions do: [:i | | op next |
      op := i at: 2.
      next := (i at: 1) + (reader lengthOf: op).
      (self isJump: op) ifTrue: [set add: (i at: 3)].
      (((self isJump: op) or: [self isReturn: op]) and: [next < method bytecodes size]) ifTrue: [set add: next]].
    leaders := (set select: [:pc | (reader depthAt: pc) notNil]) asSortedCollection asArray
  ]
  "paramètres d'un bloc : les cases non partagées, puis la pile"
  paramCountAt: pc [ ^(nslots - captured size) + (reader depthAt: pc) ]
  argsFor: slots stack: stack [
    | r |
    r := OrderedCollection new.
    slots doWithIndex: [:v :k | (captured includes: k - 1) ifFalse: [r add: v]].
    r addAll: stack.
    ^r asArray
  ]
  jumpTo: pc slots: slots stack: stack from: here [
    pc <= here ifTrue: [builder loopCheck].
    builder jump: (irBlocks at: pc) with: (self argsFor: slots stack: stack)
  ]
  "cadre d'origine au pc, cases nil pour les cases partagées"
  frameAt: pc slots: slots stack: stack [
    ^{method. pc. recv.
      ((1 to: nslots) collect: [:k | (captured includes: k - 1) ifTrue: [nil] ifFalse: [slots at: k]]) asArray.
      stack asArray}
  ]
  translateBlockAt: start [
    | b ps slots stack pc |
    b := irBlocks at: start.
    builder at: b.
    ps := builder paramsOf: b.
    slots := Array new: nslots.
    pc := 0.
    1 to: nslots do: [:k | (captured includes: k - 1) ifFalse: [pc := pc + 1. slots at: k put: (ps at: pc)]].
    stack := OrderedCollection new.
    stack addAll: (ps copyFrom: pc + 1 to: ps size).
    pc := start.
    [true] whileTrue: [| i op x y next v |
      i := reader instructionAt: pc.
      op := i at: 2. x := i at: 3. y := i at: 4.
      next := pc + (reader lengthOf: op).
      op = 0 ifTrue: [stack add: recv].
      op = 1 ifTrue: [stack add: (builder const: nil)].
      op = 2 ifTrue: [stack add: (builder const: true)].
      op = 3 ifTrue: [stack add: (builder const: false)].
      op = 4 ifTrue: [stack add: (builder const: (method literals at: x + 1))].
      op = 5 ifTrue: [stack add: ((captured includes: x) ifTrue: [builder slot: x] ifFalse: [slots at: x + 1])].
      op = 6 ifTrue: [stack add: (builder ivar: x)].
      op = 7 ifTrue: [stack add: (builder global: (method literals at: x + 1))].
      op = 8 ifTrue: [stack add: (builder outer: x at: y)].
      op = 9 ifTrue: [(captured includes: x) ifTrue: [builder slot: x put: stack last] ifFalse: [slots at: x + 1 put: stack last]].
      op = 10 ifTrue: [builder ivar: x put: stack last].
      op = 11 ifTrue: [builder global: (method literals at: x + 1) put: stack last].
      op = 12 ifTrue: [builder outer: x at: y put: stack last].
      op = 13 ifTrue: [stack removeLast].
      op = 14 ifTrue: [stack add: stack last].
      ((op = 15 or: [op = 16]) or: [op = 26 or: [op = 28]]) ifTrue: [| n sel args r d |
        sel := method literals at: x + 1.
        n := op = 26 ifTrue: [1] ifFalse: [y].
        args := (stack copyFrom: stack size - n + 1 to: stack size) asArray.
        n timesRepeat: [stack removeLast].
        r := stack removeLast.
        d := builder deoptFrames: (Array with: (self frameAt: next slots: slots stack: (stack asArray , #(-1)))).
        v := op = 16
          ifTrue: [builder superSend: sel to: r with: args deopt: d]
          ifFalse: [builder send: sel to: r with: args deopt: d].
        stack add: v].
      op = 17 ifTrue: [^builder return: stack last].
      op = 18 ifTrue: [^builder return: recv].
      op = 19 ifTrue: [^builder return: stack last].
      op = 27 ifTrue: [^builder returnHome: stack last].
      op = 20 ifTrue: [^self jumpTo: x slots: slots stack: stack from: pc].
      (op = 21 or: [op = 22]) ifTrue: [| c d t f yes no |
        d := builder deoptFrames: (Array with: (self frameAt: pc slots: slots stack: stack)).
        c := builder toBool: stack last deopt: d.
        stack removeLast.
        t := builder block: #(). f := builder block: #().
        builder branch: c to: t else: f.
        "JumpFalse : le saut quand c est faux"
        yes := op = 22 ifTrue: [x] ifFalse: [next]. no := op = 22 ifTrue: [next] ifFalse: [x].
        builder at: t. self jumpTo: yes slots: slots stack: stack from: pc.
        builder at: f. ^self jumpTo: no slots: slots stack: stack from: pc].
      op = 23 ifTrue: [stack add: (builder makeBlock: (method literals at: x + 1))].
      pc := next.
      (leaders includes: pc) ifTrue: [^self jumpTo: pc slots: slots stack: stack from: pc - 1]]
  ]
]

"écriture d'une IR (à la main pour les tests ; par l'optimiseur à l'étape 1) : chaque méthode qui
 produit une valeur rend son numéro"
Object subclass: SsaBuilder [
  | method blocks current literals deopts next |
  SsaBuilder class >> for: aMethod [ ^self new setMethod: aMethod ]
  setMethod: aMethod [
    method := aMethod.
    blocks := OrderedCollection new.
    literals := OrderedCollection new.
    deopts := OrderedCollection new.
    next := 0.
    current := self block: #()
  ]
  "un bloc nouveau aux paramètres de ces types (#obj #int #bool) ; rend son indice ; ses paramètres :
   paramsOf:"
  block: typeArray [
    | ps |
    ps := typeArray collect: [:t | next := next + 1. next - 1].
    blocks add: (Array with: ps with: (typeArray collect: [:t | #(#obj #int #bool) indexOf: t]) with: OrderedCollection new).
    ^blocks size - 1
  ]
  paramsOf: b [ ^(blocks at: b + 1) at: 1 ]
  at: b [ current := b ]
  lit: x [
    | k |
    k := 0.
    literals doWithIndex: [:l :j | (k = 0 and: [l == x]) ifTrue: [k := j]].
    k = 0 ifTrue: [literals add: x. k := literals size].
    ^k - 1
  ]
  "état de désoptimisation : cadres #(méthode pc receveur cases pile) (numéros de valeurs)"
  deoptFrames: anArray [ deopts add: anArray. ^deopts size - 1 ]
  emit: op args: anArray value: aBoolean [
    ((blocks at: current + 1) at: 3) add: (Array with: op with: anArray with: aBoolean with: (aBoolean ifTrue: [next] ifFalse: [nil])).
    aBoolean ifFalse: [^nil].
    next := next + 1.
    ^next - 1
  ]
  const: x [ ^self emit: 1 args: (Array with: (self lit: x)) value: true ]
  receiver [ ^self emit: 2 args: #() value: true ]
  arg: i [ ^self emit: 3 args: (Array with: i) value: true ]
  intk: n [ ^self emit: 4 args: (Array with: (self lit: n)) value: true ]
  send: aSymbol to: v with: anArray deopt: d [
    ^self emit: 5 args: (Array with: (self lit: aSymbol) with: anArray size) , (Array with: v) , anArray , (Array with: d) value: true
  ]
  guard: v class: aClass deopt: d [ ^self emit: 7 args: (Array with: v with: (self lit: aClass) with: d) value: false ]
  guardInt: v deopt: d [ ^self emit: 8 args: (Array with: v with: d) value: false ]
  unbox: v [ ^self emit: 9 args: (Array with: v) value: true ]
  box: v [ ^self emit: 10 args: (Array with: v) value: true ]
  field: f of: v [ ^self emit: 11 args: (Array with: v with: f) value: true ]
  field: f of: v put: w [ ^self emit: 12 args: (Array with: v with: f with: w) value: false ]
  iadd: x with: y deopt: d [ ^self emit: 13 args: (Array with: x with: y with: d) value: true ]
  isub: x with: y deopt: d [ ^self emit: 14 args: (Array with: x with: y with: d) value: true ]
  imul: x with: y deopt: d [ ^self emit: 15 args: (Array with: x with: y with: d) value: true ]
  ilt: x with: y [ ^self emit: 16 args: (Array with: x with: y) value: true ]
  ile: x with: y [ ^self emit: 17 args: (Array with: x with: y) value: true ]
  ieq: x with: y [ ^self emit: 18 args: (Array with: x with: y) value: true ]
  ident: x with: y [ ^self emit: 20 args: (Array with: x with: y) value: true ]
  toBool: v deopt: d [ ^self emit: 21 args: (Array with: v with: d) value: true ]
  boolObj: v [ ^self emit: 22 args: (Array with: v) value: true ]
  loopCheck [ ^self emit: 23 args: #() value: false ]
  slot: k [ ^self emit: 24 args: (Array with: k) value: true ]
  slot: k put: v [ ^self emit: 25 args: (Array with: k with: v) value: false ]
  ivar: k [ ^self emit: 26 args: (Array with: k) value: true ]
  ivar: k put: v [ ^self emit: 27 args: (Array with: k with: v) value: false ]
  global: anAssociation [ ^self emit: 28 args: (Array with: (self lit: anAssociation)) value: true ]
  global: anAssociation put: v [ ^self emit: 29 args: (Array with: (self lit: anAssociation) with: v) value: false ]
  superSend: aSymbol to: v with: anArray deopt: d [
    ^self emit: 40 args: (Array with: (self lit: aSymbol) with: anArray size) , (Array with: v) , anArray , (Array with: d) value: true
  ]
  makeBlock: aMethod [ ^self emit: 41 args: (Array with: (self lit: aMethod)) value: true ]
  outer: p at: k [ ^self emit: 43 args: (Array with: p with: k) value: true ]
  outer: p at: k put: v [ ^self emit: 44 args: (Array with: p with: k with: v) value: false ]
  returnHome: v [ ^self emit: 34 args: (Array with: v) value: false ]
  jump: b with: anArray [ ^self emit: 30 args: (Array with: b with: anArray size) , anArray value: false ]
  branch: v to: t else: f [ ^self emit: 31 args: (Array with: v with: t with: f) value: false ]
  return: v [ ^self emit: 32 args: (Array with: v) value: false ]
  deopt: d [ ^self emit: 33 args: (Array with: d) value: false ]
  "octets de l'IR (format de SsaCode) ; opérandes u8 : ARG, nombre d'arguments, indice de champ"
  bytes [
    | s |
    s := OrderedCollection new.
    s add: 16r53; add: SsaCode version.
    self put16: blocks size on: s.
    self put16: next on: s.
    blocks do: [:b |
      s add: (b at: 2) size.
      (b at: 2) do: [:t | s add: t - 1].
      self put16: (b at: 3) size on: s.
      (b at: 3) do: [:i | | op a |
        op := i at: 1. a := i at: 2.
        s add: op.
        a doWithIndex: [:x :k | | small |
          small := ((#(3 24 25 26 27) includes: op) and: [k = 1]) or: [((#(5 30 40) includes: op) and: [k = 2])
            or: [((op = 11 or: [op = 12]) and: [k = 2]) or: [(op = 43 or: [op = 44]) and: [k <= 2]]]].
          small ifTrue: [s add: x] ifFalse: [self put16: x on: s]]]].
    ^ByteArray withAll: s
  ]
  put16: n on: s [ s add: (n bitAnd: 255); add: (n bitShift: -8) ]
  "indices des opérandes qui sont des valeurs"
  valueOperands: op size: n [
    (#(5 40) includes: op) ifTrue: [^3 to: n - 1].
    op = 30 ifTrue: [^3 to: n].
    (#(7 8 9 10 11 21 22 31 32 34) includes: op) ifTrue: [^#(1)].
    (#(13 14 15 16 17 18 20) includes: op) ifTrue: [^#(1 2)].
    op = 12 ifTrue: [^#(1 3)].
    (#(25 27 29) includes: op) ifTrue: [^#(2)].
    op = 44 ifTrue: [^#(3)].
    ^#()
  ]
  "les valeurs sont numérotées à leur création ; le format les numérote dans l'ordre des blocs
   (paramètres, puis instructions) : renumérotation des blocs et des états"
  renumber [
    | map k |
    map := Dictionary new. k := 0.
    blocks do: [:b |
      (b at: 1) do: [:p | map at: p put: k. k := k + 1].
      (b at: 3) do: [:i | (i at: 3) ifTrue: [map at: (i at: 4) put: k. k := k + 1]]].
    blocks do: [:b |
      b at: 1 put: ((b at: 1) collect: [:p | map at: p]).
      (b at: 3) do: [:i | | a |
        a := (i at: 2) copy.
        (self valueOperands: (i at: 1) size: a size) do: [:x | a at: x put: (map at: (a at: x))].
        i at: 2 put: a]].
    deopts := deopts collect: [:fs | fs collect: [:f |
      {f at: 1. f at: 2. map at: (f at: 3).
       (f at: 4) collect: [:v | v isNil ifTrue: [nil] ifFalse: [map at: v]].
       (f at: 5) collect: [:v | v = -1 ifTrue: [-1] ifFalse: [map at: v]]}]]
  ]
  code [
    self renumber.
    ^SsaCode method: method code: self bytes literals: literals asArray deopts: deopts asArray
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior ByteArray CompiledMethod Dictionary Error IdentityDictionary Object
  Optimizer OrderedCollection Set SmallInteger StBytecodeReader String WriteStream"
