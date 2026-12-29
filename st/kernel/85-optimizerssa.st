"IR SSA des méthodes (épique #437, étape 0) : format, vérificateur, interpréteur de référence et
 constructeur.

 Une IR (SsaMethod) est un objet octets (code), ses littéraux, sa table de désoptimisation et la méthode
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
    6 ISCLASS v l(classe) -> booléen (lu par un BRANCH : garde v dans le bloc vrai, s'il n'a pas
      d'autre prédécesseur)
    7 GUARDCLASS v l(classe) d   8 GUARDINT v d
    9 UNBOX v -> entier         10 BOX v(entier) -> objet
   11 FIELD v i:u8 -> objet     12 SETFIELD v i:u8 v
   13 IADD v v d -> entier      14 ISUB v v d -> entier      15 IMUL v v d -> entier
      (résultat hors des SmallInteger : désoptimisation)
   16 ILT v v -> booléen        17 ILE v v -> booléen        18 IEQ v v -> booléen
   20 IDENT v v -> booléen (==)
   21 TOBOOL v d -> booléen (true, false, sinon désoptimisation)
   22 BOOLOBJ v -> objet
   23 LOOPCHECK d (point d'interruption d'un saut arrière ; d : le cadre d'origine à la tête de boucle,
      pour rendre la main à l'interpréteur)
   24 LOADSLOT k:u8 -> objet    25 STORESLOT k:u8 v  (case k de l'activation : arguments puis
      temporaires ; pour une case partagée avec un bloc)
   26 LOADIVAR i:u8 -> objet    27 STOREIVAR i:u8 v  (variable d'instance du receveur)
   28 LOADGLOBAL l -> objet     29 STOREGLOBAL l v   (l : association d'une globale)
   40 SUPERSEND l n:u8 v v*n d -> objet
   41 MAKEBLOCK l -> objet (fermeture d'une méthode de bloc littérale de la méthode)
   43 LOADOUTER p:u8 i:u8 -> objet   44 STOREOUTER p:u8 i:u8 v  (case i du contexte englobant de
      profondeur p, dans une méthode de bloc ; seulement les accès que la méthode d'origine fait)
   45 ISIZE l v d -> entier   46 IAT l v v(entier) d -> objet   47 IATPUT l v v(entier) v d
      (épique #480, #473 : envoi de size, basicSize, at:, basicAt:, at:put:, basicAt:put: (sélecteur l) à un
      Array, gardé par une garde de classe qui domine ; d est l'état de l'envoi d'origine. Le code natif
      lit ou écrit directement, format, bornes et gel vérifiés, sinon reprend l'envoi dans les bytecodes,
      où l'instruction est l'envoi lui-même ; en cas de succès, aucun code n'est exécuté)
   48 NEW l k v d -> objet (#476 : envoi de new ou basicNew (sélecteur l) au receveur v, qu'une garde de
      sa métaclasse fixe : la classe k ; l'envoi atteint Class>>basicNew. Le code natif alloue dans l'eden
      un objet de pointeurs à nil, forme de la classe vérifiée, sinon reprend l'envoi dans les bytecodes)
   30 JUMP b n:u8 v*n           31 BRANCH v b b (blocs sans paramètre)
   32 RETURN v                  33 DEOPT d                34 RETURNHOME v (retour non local)
   35 DEOPTUNCOMMON d (la version liée est déliée, puis la reprise dans l'originale)

 Table de désoptimisation : un état par entrée, Array de cadres du plus extérieur au plus intérieur ;
 un cadre est #(méthode pc receveur cases pile [englobant]), receveur, cases et pile étant des
 références (SsaRef : valeurs, cases de l'activation, objets et fermetures recréés) ; une case nil du
 premier cadre garde la case de l'activation (case partagée avec un bloc) ; au
 sommet de la pile du cadre le plus intérieur d'un état d'envoi, -1 désigne la valeur que l'envoi
 rend (désoptimisation pendant l'envoi) : les cadres d'origine reprennent par Optimizer mirror deoptimize:above:frames:.

 Une IR peut venir d'une image, donc de données non fiables : le vérificateur (SsaVerifier) est le
 juge, une erreur est une SsaError ; rien n'est interprété ni traduit sans lui."

Error subclass: SsaError [
]

"références d'un état de désoptimisation (cases, pile et receveur d'un cadre) :
 - n >= 0 : la valeur SSA n ;
 - -1 : la valeur que rend l'envoi de l'état (dernier élément de la pile du cadre le plus intérieur) ;
 - nil : la case du même rang de l'activation (cases du premier cadre seulement) ;
 - #(#aslot k) : la case k de l'activation (case partagée avec un bloc, lue au moment de la reprise) ;
 - #(#closure méthodeDeBloc n) : fermeture recréée, de contexte englobant celui du cadre n (depuis 0) ;
 - #(#object id classe refs) : objet remplacé par ses cases, recréé une fois par reprise (même id :
   même objet), ses variables d'instance données par refs"
Object subclass: SsaRef [
  SsaRef class >> isValue: r [ ^r class == SmallInteger and: [r >= 0] ]
  SsaRef class >> kindOf: r [ ^(r isKindOf: Array) ifTrue: [r at: 1] ifFalse: [nil] ]
  "chaque valeur SSA désignée par r"
  SsaRef class >> valuesIn: r do: aBlock [
    (self isValue: r) ifTrue: [^aBlock value: r].
    (self kindOf: r) == #object ifTrue: [(r at: 4) do: [:x | self valuesIn: x do: aBlock]]
  ]
  "r où chaque valeur SSA n devient aBlock value: n"
  SsaRef class >> map: r with: aBlock [
    (self isValue: r) ifTrue: [^aBlock value: r].
    (self kindOf: r) == #object ifTrue: [^{#object. r at: 2. r at: 3. (r at: 4) collect: [:x | self map: x with: aBlock]}].
    ^r
  ]
  "l'état d (liste de cadres) où chaque valeur SSA n devient aBlock value: n"
  SsaRef class >> mapState: frames with: aBlock [
    ^frames collect: [:f | | g |
      g := f copy.
      g at: 3 put: (self map: (f at: 3) with: aBlock).
      g at: 4 put: ((f at: 4) collect: [:v | self map: v with: aBlock]).
      g at: 5 put: ((f at: 5) collect: [:v | self map: v with: aBlock]).
      g]
  ]
  SsaRef class >> valuesInState: frames do: aBlock [
    frames do: [:f |
      self valuesIn: (f at: 3) do: aBlock.
      (f at: 4) do: [:v | self valuesIn: v do: aBlock].
      (f at: 5) do: [:v | self valuesIn: v do: aBlock]]
  ]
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
  "indices (dans args) des opérandes qui sont des valeurs"
  SsaInstr class >> valueOperands: op size: n [
    | k |
    "(une table par opcode, en accès direct : appelé pour chaque instruction par toutes les passes)"
    (op class == SmallInteger and: [op between: 0 and: 48]) ifFalse: [^#()].
    k := #(0 0 0 0 0 1 3 3 3 3 3 3 5 4 4 4 4 4 4 0 4 3 3 0 0 6 0 6 0 6 2 3 3 0 3 0 0 0 0 0 1 0 0 0 7 6 8 9 7) at: op + 1.
    k = 0 ifTrue: [^#()].
    k = 1 ifTrue: [^3 to: n - 1].
    k = 2 ifTrue: [^3 to: n].
    k = 3 ifTrue: [^#(1)].
    k = 4 ifTrue: [^#(1 2)].
    k = 5 ifTrue: [^#(1 3)].
    k = 6 ifTrue: [^#(2)].
    k = 8 ifTrue: [^#(2 3)].
    k = 9 ifTrue: [^#(2 3 4)].
    ^#(3)
  ]
  "indice (dans args) de l'état de désoptimisation, ou 0"
  SsaInstr class >> deoptOperand: op size: n [
    | k |
    (op class == SmallInteger and: [op between: 0 and: 48]) ifFalse: [^0].
    k := #(0 0 0 0 0 1 0 2 3 0 0 0 0 2 2 2 0 0 0 0 0 3 0 4 0 0 0 0 0 0 0 0 0 4 0 4 0 0 0 0 1 0 0 0 0 1 1 1 1) at: op + 1.
    k = 0 ifTrue: [^0].
    k = 1 ifTrue: [^n].
    k = 2 ifTrue: [^3].
    k = 3 ifTrue: [^2].
    ^1
  ]
  valueOperands [ ^self class valueOperands: op size: args size ]
  deoptOperand [ ^self class deoptOperand: op size: args size ]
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

Object subclass: SsaMethod [
  | method code literals deopts blocks types layout dependencies placement |
  SsaMethod class >> version [ ^1 ]
  SsaMethod class >> method: aMethod code: aByteArray literals: anArray deopts: deoptArray [
    ^self new setMethod: aMethod code: aByteArray literals: anArray deopts: deoptArray
  ]
  setMethod: aMethod code: aByteArray literals: anArray deopts: deoptArray [
    method := aMethod. code := aByteArray. literals := anArray. deopts := deoptArray
  ]
  method [ ^method ]
  "méthode dont l'IR a la disposition des cases et les blocs littéraux : la méthode d'origine, ou la
   version optimisée qu'elle traduit (étape 1 : ses temporaires, ses blocs) ; les cadres des états
   et la liaison restent ceux de la méthode d'origine"
  layout [ ^layout ifNil: [method] ]
  setLayout: aMethod [ layout := aMethod ]
  "sélecteurs dont une redéfinition défait la version liée (ceux de la version de l'optimiseur)"
  "disposition dans la version abaissée (SsaPlacement), posée par l'abaissement ; nil avant"
  placement [ ^placement ]
  setPlacement: aPlacement [ placement := aPlacement ]
  dependencies [ ^dependencies ifNil: [#()] ]
  setDependencies: anArray [ dependencies := anArray ]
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
  blockLiterals [ ^self layout literals select: [:l | (l isKindOf: CompiledMethod) and: [l selector isNil]] ]
  firstBlockSlot [ ^method numArgs + ((self layout numTemps + (self layout instVarAt: 3)) max: method numTemps + (method instVarAt: 3)) ]
  trampoline [
    | m bs code |
    bs := self blockLiterals.
    code := OrderedCollection new.
    bs doWithIndex: [:b :k | code add: 23; add: k + 1; add: 9; add: self firstBlockSlot + k - 1; add: 13].
    code addAll: #(4 0 32 15 1 1 17).
    m := CompiledMethod basicNew.
    m instVarAt: 1 put: method numArgs.
    m instVarAt: 2 put: self firstBlockSlot + bs size - method numArgs.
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
  link [ Optimizer mirror linkOptimized: self trampoline for: method dependencies: self dependencies ]
  unlink [ Optimizer mirror linkOptimized: nil for: method dependencies: #() ]
  "activation du tremplin : même résultat, mêmes erreurs que la méthode d'origine ; une
   désoptimisation reprend dans les cadres d'origine, à la place de cette activation"
  "méthode optimisée abaissée, liée à l'originale à la place de toute autre version"
  "la version abaissée ; les blocs et les types décodés sont rendus ensuite (#440 : environ la moitié
   de ce qu'une version abaissée garde, 15 Ko pour une méthode de 100 octets) : le runtime ne lit que
   le code, les littéraux et la disposition, et ils se refont à la demande (verify)"
  lowered [ | low | low := SsaLowering lower: self. blocks := nil. types := nil. ^low ]
  linkLowered [ ^Optimizer mirror linkOptimized: self lowered for: method dependencies: self dependencies ]
  runIn: aContext [
    ^SsaInterpreter new run: self receiver: aContext receiver
      arguments: ((1 to: method numArgs) collect: [:k | aContext tempAt: k]) asArray context: aContext
  ]
  printOn: aStream [
    aStream nextPutAll: 'a SsaMethod ('.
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
  SsaVerifier class >> on: aSsaMethod [ ^self new setSsa: aSsaMethod ]
  SsaVerifier class >> nameOf: op [
    | t |
    t := #(1 'const' 2 'self' 3 'arg' 4 'intk' 5 'send' 6 'isclass' 7 'guardclass' 8 'guardint' 9 'unbox' 10 'box' 11 'field'
      12 'setfield' 13 'iadd' 14 'isub' 15 'imul' 16 'ilt' 17 'ile' 18 'ieq' 20 'ident' 21 'tobool' 22 'boolobj'
      23 'loopcheck' 24 'loadslot' 25 'storeslot' 26 'loadivar' 27 'storeivar' 28 'loadglobal' 29 'storeglobal'
      30 'jump' 31 'branch' 32 'return' 33 'deopt' 34 'returnhome' 35 'deoptuncommon' 40 'supersend' 41 'makeblock' 43 'loadouter'
      44 'storeouter' 45 'isize' 46 'iat' 47 'iatput' 48 'new').
    1 to: t size by: 2 do: [:k | (t at: k) = op ifTrue: [^t at: k + 1]].
    ^'?'
  ]
  setSsa: aSsaMethod [ ssa := aSsaMethod ]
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
    (self u8 = 16r53 and: [self u8 = SsaMethod version]) ifFalse: [^self fail: 'marque ou version'].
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
      (StBytecodeReader on: ssa layout) instructions do: [:i |
        ((i at: 2) = 8 or: [(i at: 2) = 12]) ifTrue: [outers add: ((i at: 2) * 65536) + ((i at: 3) * 256) + (i at: 4)]]].
    ^outers
  ]
  slotCount [ ^ssa layout numArgs + ssa layout numTemps ]
  ivarCount [ ^ssa method methodClass allInstVarNames size ]
  dpt [ | d | d := self u16. d >= deopts size ifTrue: [^self fail: 'état de désoptimisation hors de la table']. ^d ]
  "sélecteurs des accès indexés (ISIZE, IAT, IATPUT)"
  SsaVerifier class >> indexedSelectors [ ^#(#(#size #basicSize) #(#at: #basicAt:) #(#at:put: #basicAt:put:)) ]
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
    op = 6 ifTrue: [| v l | v := self u16. l := self lit. ((literals at: l + 1) isKindOf: Behavior) ifFalse: [^self fail: 'test d''une classe qui n''en est pas une']. args add: v; add: l. result := 2].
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
    op = 23 ifTrue: [args add: self dpt].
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
    op = 41 ifTrue: [| l | l := self lit. ((ssa layout literals includes: (literals at: l + 1)) and: [(literals at: l + 1) isKindOf: CompiledMethod]) ifFalse: [^self fail: 'bloc qui n''est pas un littéral de la méthode']. args add: l. result := 0].
    (op = 43 or: [op = 44]) ifTrue: [| p i |
      p := self u8. i := self u8.
      (self outerAccesses includes: ((op = 43 ifTrue: [8] ifFalse: [12]) * 65536) + (p * 256) + i) ifFalse: [^self fail: 'accès à un contexte englobant que la méthode ne fait pas'].
      args add: p; add: i.
      op = 44 ifTrue: [args add: self u16] ifFalse: [result := 0]].
    (op between: 45 and: 47) ifTrue: [| l |
      l := self lit.
      ((SsaVerifier indexedSelectors at: op - 44) includes: (literals at: l + 1)) ifFalse: [^self fail: 'accès indexé d''un sélecteur qui n''en est pas un'].
      args add: l.
      op - 44 timesRepeat: [args add: self u16].
      args add: self dpt.
      op < 47 ifTrue: [result := op = 45 ifTrue: [1] ifFalse: [0]]].
    op = 48 ifTrue: [| l c |
      l := self lit.
      ((literals at: l + 1) isSymbol and: [(literals at: l + 1) numArgs = 0]) ifFalse: [^self fail: 'allocation d''un sélecteur qui n''en est pas un'].
      c := self lit.
      (((literals at: c + 1) isKindOf: Behavior) and: [(literals at: c + 1) isMeta not]) ifFalse: [^self fail: 'allocation d''une classe qui n''en est pas une'].
      args add: l; add: c; add: self u16; add: self dpt.
      result := 0].
    op = 34 ifTrue: [ssa method selector isNil ifFalse: [^self fail: 'retour non local hors d''une méthode de bloc']. args add: self u16].
    op = 30 ifTrue: [| n | args add: self u16. n := self u8. args add: n. n timesRepeat: [args add: self u16]].
    op = 31 ifTrue: [args add: self u16; add: self u16; add: self u16].
    op = 32 ifTrue: [args add: self u16].
    (op = 33 or: [op = 35]) ifTrue: [args add: self dpt].
    ((#(1 2 3 4 5 6 35 7 8 9 10 11 12 13 14 15 16 17 18 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 40 41 43 44 45 46 47 48) includes: op)) ifFalse: [^self fail: 'opcode inconnu'].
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
  "v est-il le receveur (SELF) et f un de ses champs ? Le receveur est une instance de la classe de la
   méthode ou d'une sous-classe, qui ajoute ses champs après ceux de ses superclasses : un champ de la
   classe de la méthode se lit sans garde. Cas d'un accesseur envoyé à self que l'optimiseur inline sans
   garde (aucune sous-classe ne le redéfinit ; la version dépend de son sélecteur) ; un changement de
   forme délie la version. L'écriture (SETFIELD, setter envoyé à self) aussi (#478) : le code natif sort
   vers l'interpréteur pour un receveur gelé ou surveillé, comme avec une garde"
  isSelf: v field: f [
    | i |
    (v isInteger and: [v >= 0 and: [v < types size and: [(defPos at: v + 1) notNil and: [(defPos at: v + 1) > 0]]]]) ifFalse: [^false].
    i := (blocks at: (defBlock at: v + 1)) instrs at: (defPos at: v + 1).
    i op = 2 ifFalse: [^false].
    ^f >= 0 and: [f < ssa method methodClass allInstVarNames size]
  ]
  "garde d'arête : un BRANCH sur ISCLASS v l garde v dans son bloc vrai, s'il n'a pas d'autre
   prédécesseur (position 0 : avant sa première instruction)"
  noteEdgeGuards [
    | preds |
    preds := Array new: blocks size withAll: 0.
    blocks do: [:b | b successors do: [:x | preds at: x + 1 put: (preds at: x + 1) + 1]].
    blocks do: [:b | | t c i |
      t := b terminator.
      (t op = 31 and: [(c := t args at: 1) isInteger and: [c >= 0 and: [c < types size and: [(defPos at: c + 1) > 0]]]]) ifTrue: [
        i := (blocks at: (defBlock at: c + 1)) instrs at: (defPos at: c + 1).
        (i op = 6 and: [(preds at: (t args at: 2) + 1) = 1]) ifTrue: [| v |
          v := i args at: 1.
          (guards at: v + 1) isNil ifTrue: [guards at: v + 1 put: OrderedCollection new].
          (guards at: v + 1) add: (Array with: (literals at: (i args at: 2) + 1) with: (t args at: 2) + 1 with: 0)]]]
  ]
  checkUses [
    "gardes notées d'abord (une garde domine une utilisation d'un autre bloc)"
    blocks doWithIndex: [:b :k | b instrs doWithIndex: [:i :j | | v |
      (i op = 7 or: [i op = 8]) ifTrue: [
        v := i args at: 1.
        (v isInteger and: [v >= 0 and: [v < types size]]) ifFalse: [^self fail: 'garde d''une valeur inexistante'].
        (guards at: v + 1) isNil ifTrue: [guards at: v + 1 put: OrderedCollection new].
        (guards at: v + 1) add: (Array with: (i op = 7 ifTrue: [literals at: (i args at: 2) + 1] ifFalse: [#int]) with: k with: j)]]].
    "(#476 : l'objet que NEW alloue est une instance de sa classe, une garde en sa définition)"
    blocks doWithIndex: [:b :k | b instrs doWithIndex: [:i :j |
      (i op = 48 and: [i value notNil]) ifTrue: [
        (guards at: i value + 1) isNil ifTrue: [guards at: i value + 1 put: OrderedCollection new].
        (guards at: i value + 1) add: (Array with: (literals at: (i args at: 2) + 1) with: k with: j)]]].
    self noteEdgeGuards.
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
      (self guarded: (a at: 1) by: [:g | g == #int or: [g == SmallInteger]] at: k pos: j) ifFalse: [^self fail: 'UNBOX sans garde d''entier qui le domine']].
    (op between: 45 and: 47) ifTrue: [
      self use: (a at: 2) type: 0 at: k pos: j.
      op >= 46 ifTrue: [self use: (a at: 3) type: 1 at: k pos: j].
      op = 47 ifTrue: [self use: (a at: 4) type: 0 at: k pos: j].
      (self guarded: (a at: 2) by: [:g | g == Array] at: k pos: j) ifFalse: [^self fail: 'accès indexé sans garde d''Array qui le domine'].
      (SsaOptimizer indexedPrimitiveOf: (literals at: (a at: 1) + 1) in: Array) = (op - 23) ifFalse: [^self fail: 'accès indexé : le sélecteur n''atteint pas la primitive']].
    op = 48 ifTrue: [| c |
      c := literals at: (a at: 2) + 1.
      self use: (a at: 3) type: 0 at: k pos: j.
      (self guarded: (a at: 3) by: [:g | g == c class] at: k pos: j) ifFalse: [^self fail: 'allocation sans garde de la métaclasse qui la domine'].
      (SsaOptimizer isInlineAllocatable: c selector: (literals at: (a at: 1) + 1)) ifFalse: [^self fail: 'allocation : la classe ou le sélecteur ne s''y prête pas']].
    op = 10 ifTrue: [self use: (a at: 1) type: 1 at: k pos: j].
    (op = 11 or: [op = 12]) ifTrue: [| f |
      self use: (a at: 1) type: 0 at: k pos: j.
      f := a at: 2.
      ((self isSelf: (a at: 1) field: f) or: [self guarded: (a at: 1) by: [:g | g ~~ #int and: [f < g allInstVarNames size]] at: k pos: j])
        ifFalse: [^self fail: 'champ ' , f printString , ' sans garde de classe qui le domine'].
      op = 12 ifTrue: [self use: (a at: 3) type: 0 at: k pos: j]].
    (op between: 13 and: 18) ifTrue: [self use: (a at: 1) type: 1 at: k pos: j. self use: (a at: 2) type: 1 at: k pos: j].
    op = 20 ifTrue: [self use: (a at: 1) type: 0 at: k pos: j. self use: (a at: 2) type: 0 at: k pos: j].
    op = 6 ifTrue: [self use: (a at: 1) type: 0 at: k pos: j].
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
    (#(5 7 8 13 14 15 21 23 33 35 40 45 46 47 48) includes: op) ifTrue: [self checkDeopt: a last at: k pos: j inSend: (op = 5 or: [op = 40 or: [op >= 45]])]
  ]
  checkDeopt: d at: k pos: j inSend: aBoolean [
    | fs |
    fs := deopts at: d + 1.
    fs doWithIndex: [:f :n | | stk |
      self ref: (f at: 3) at: k pos: j frames: fs.
      (f at: 4) do: [:v | (v isNil and: [n = 1]) ifFalse: [self ref: v at: k pos: j frames: fs]].
      stk := f at: 5.
      stk doWithIndex: [:v :x |
        (v = -1 and: [aBoolean and: [n = fs size and: [x = stk size]]]) ifFalse: [self ref: v at: k pos: j frames: fs]]]
  ]
  "une référence d'état (SsaRef) : valeurs définies au point, cases dans l'activation, fermetures d'un bloc
   de contexte englobant connu, objets de classe connue et autant de variables que la classe"
  ref: r at: k pos: j frames: fs [
    | kind |
    (SsaRef isValue: r) ifTrue: [^self value: r at: k pos: j].
    kind := SsaRef kindOf: r.
    kind == #aslot ifTrue: [
      (r size = 2 and: [(r at: 2) class == SmallInteger and: [(r at: 2) between: 0 and: self slotCount - 1]])
        ifFalse: [^self fail: 'état : case hors de l''activation'].
      ^self].
    kind == #closure ifTrue: [
      (r size = 3 and: [((r at: 2) isKindOf: CompiledMethod) and: [(r at: 2) selector isNil
        and: [(r at: 3) class == SmallInteger and: [(r at: 3) between: 0 and: fs size - 1]]]])
        ifFalse: [^self fail: 'état : fermeture mal formée'].
      ^self].
    kind == #object ifTrue: [
      (r size = 4 and: [(r at: 2) class == SmallInteger and: [((r at: 3) isKindOf: Behavior) and: [(r at: 4) isKindOf: Array]]])
        ifFalse: [^self fail: 'état : objet mal formé'].
      (r at: 4) size = (r at: 3) allInstVarNames size ifFalse: [^self fail: 'état : objet, nombre de variables'].
      (r at: 4) do: [:x | self ref: x at: k pos: j frames: fs].
      ^self].
    ^self fail: 'état : référence inconnue'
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
      e doWithIndex: [:f :n | | m r d |
        ((f isKindOf: Array) and: [f size = 5 or: [f size = 6]]) ifFalse: [^self fail: 'cadre de désoptimisation mal formé'].
        m := f at: 1.
        (m isKindOf: CompiledMethod) ifFalse: [^self fail: 'cadre sans méthode'].
        (f at: 2) class == SmallInteger ifFalse: [^self fail: 'cadre : pc'].
        (((f at: 4) isKindOf: Array) and: [(f at: 5) isKindOf: Array]) ifFalse: [^self fail: 'cadre : cases ou pile'].
        (f at: 4) size = (m numArgs + m numTemps) ifFalse: [^self fail: 'cadre : nombre de cases'].
        "cadre d'un bloc : l'indice de son cadre englobant, plus extérieur"
        (f size = 6 and: [(f at: 6) notNil]) ifTrue: [
          ((f at: 6) class == SmallInteger and: [(f at: 6) between: 0 and: n - 2]) ifFalse: [^self fail: 'cadre : englobant']].
        bcReaders isNil ifTrue: [bcReaders := IdentityDictionary new].
        r := bcReaders at: m ifAbsentPut: [StBytecodeReader on: m].
        (r instructionAt: (f at: 2)) isNil ifTrue: [^self fail: 'cadre : pc qui n''est pas une instruction'].
        d := r depthAt: (f at: 2).
        "un cadre extérieur est arrêté dans l'envoi vers le suivant (pc après l'envoi) : sans sa valeur"
        n < e size ifTrue: [d := d - 1].
        d = (f at: 5) size ifFalse: [^self fail: 'cadre : profondeur de pile']]]
  ]
]

"interpréteur de référence : l'oracle des abaissements (étapes 1 à 4) ; entiers en SmallInteger,
 booléens de condition en true/false"
Object subclass: SsaInterpreter [
  | ssa values context receiver arguments |
  run: aSsaMethod receiver: anObject arguments: anArray context: aContext [
    | blocks k |
    ssa := aSsaMethod. receiver := anObject. arguments := anArray. context := aContext.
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
    op = 6 ifTrue: [^self set: i to: (self v: (a at: 1)) class == (ssa literals at: (a at: 2) + 1)].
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
    "(accès indexés : ce que fait le code natif, sinon l'envoi)"
    (op between: 45 and: 47) ifTrue: [
      x := self v: (a at: 2).
      y := op >= 46 ifTrue: [self v: (a at: 3)] ifFalse: [nil].
      op = 45 ifTrue: [^self set: i to: x basicSize].
      (op = 46 and: [y class == SmallInteger and: [y >= 1 and: [y <= x basicSize]]]) ifTrue: [^self set: i to: (x basicAt: y)].
      r := (self v: (a at: 2)) perform: (ssa literals at: (a at: 1) + 1)
        withArguments: ((3 to: a size - 1) collect: [:n | self v: (a at: n)]) asArray.
      op = 46 ifTrue: [^self set: i to: r].
      ^nil].
    op = 48 ifTrue: [^self set: i to: ((self v: (a at: 3)) perform: (ssa literals at: (a at: 1) + 1))].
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
    "(la version est déliée, puis l'activation reprend l'originale)"
    op = 35 ifTrue: [ssa unlink. ^self deopt: (a at: 1)].
    ^SsaError new signal: 'opcode inconnu'
  ]
  "les cadres d'origine remplacent l'activation de valueWithReceiver:arguments: ; ne revient pas"
  deopt: d [
    | frames memo |
    memo := Dictionary new.
    frames := (ssa deopts at: d + 1) collect: [:f | | r |
      r := {f at: 1. f at: 2. self ref: (f at: 3) memo: memo.
       ((1 to: (f at: 4) size) collect: [:k | | n | n := (f at: 4) at: k. n isNil ifTrue: [context tempAt: k] ifFalse: [self ref: n memo: memo]]) asArray.
       (f at: 5) collect: [:n | self ref: n memo: memo]}.
      (f size = 6 and: [(f at: 6) notNil]) ifTrue: [r := r , (Array with: (f at: 6))].
      r].
    Optimizer mirror deoptimize: context above: nil frames: frames.
    ^SsaError new signal: 'la désoptimisation n''a pas repris'
  ]
  "valeur d'une référence d'état (SsaRef) pour la primitive"
  ref: r memo: memo [
    | kind |
    (SsaRef isValue: r) ifTrue: [^self v: r].
    kind := SsaRef kindOf: r.
    kind == #aslot ifTrue: [^context tempAt: (r at: 2) + 1].
    kind == #closure ifTrue: [^DeoptClosure method: (r at: 2) outer: (r at: 3)].
    kind == #object ifTrue: [
      ^memo at: (r at: 2) ifAbsent: [| o |
        o := (r at: 3) basicNew.
        memo at: (r at: 2) put: o.
        (r at: 4) doWithIndex: [:x :k | o instVarAt: k put: (self ref: x memo: memo)].
        o]].
    ^SsaError new signal: 'référence d''état inconnue'
  ]
]

"traduction générale des bytecodes d'une méthode (ou d'une méthode de bloc) en IR, sans profil ni
 spéculation : les temporaires deviennent des valeurs SSA passées en paramètres d'un bloc à l'autre,
 sauf les cases partagées avec un bloc (lues et écrites dans l'activation) ; chaque envoi a son état
 de désoptimisation pendant l'envoi, chaque saut conditionnel teste un booléen (sinon désoptimisation
 au saut : le mustBeBoolean de l'origine). Refus (SsaError) : bytecodes optimisés, thisContext"
Object subclass: SsaTranslator [
  | method reader builder recv captured leaders irBlocks nslots map origin loopState single pending |
  SsaTranslator class >> translate: aMethod [ ^self new setMethod: aMethod; translate ]
  "l'IR de la version que l'optimiseur produirait pour aMethod (étape 1), avec ses dépendances ; nil :
   l'optimiseur n'en fait pas"
  SsaTranslator class >> translateVersionOf: aMethod [
    | o v ssa |
    o := Optimizer new.
    v := o build: aMethod.
    v isNil ifTrue: [^nil].
    ssa := self translate: v.
    ssa setDependencies: o dependencies.
    ^ssa
  ]
  setMethod: aMethod [ method := aMethod ]
  fail: aString [ ^SsaError new signal: 'traduction refusée : ' , aString ]
  translate [
    | entry first |
    (method isKindOf: CompiledMethod) ifFalse: [^self fail: 'pas une méthode'].
    reader := StBytecodeReader on: method.
    "une version optimisée (carte de désoptimisation) : ses états viennent de ses points, ses cadres
     sont ceux de la méthode d'origine, à laquelle l'IR se lie"
    map := Deoptimizer mapOf: method.
    origin := map isNil ifTrue: [method] ifFalse: [map scopes isEmpty ifTrue: [nil] ifFalse: [map scopes first first]].
    (origin isKindOf: CompiledMethod) ifFalse: [^self fail: 'version sans méthode d''origine'].
    reader instructions do: [:i |
      (map isNil and: [(i at: 2) between: 29 and: 33]) ifTrue: [^self fail: 'bytecode optimisé'].
      ((i at: 2) = 15 and: [(method literals at: (i at: 3) + 1) == #primContext]) ifTrue: [^self fail: 'thisContext']].
    nslots := method numArgs + method numTemps.
    self computeCaptured.
    self computeLeaders.
    builder := SsaBuilder for: origin.
    map notNil ifTrue: [builder layout: method].
    "bloc 0 : prologue (receveur, arguments, temporaires à nil), puis le bloc du pc 0"
    recv := builder receiver.
    irBlocks := Dictionary new.
    leaders do: [:pc | irBlocks at: pc put: (builder block: ((single includes: pc) ifTrue: [#()] ifFalse: [(1 to: (self paramCountAt: pc)) collect: [:k | #obj]]))].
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
    | set count from |
    set := Set with: 0.
    count := Dictionary new. from := Dictionary new.
    reader instructions do: [:i | | op next |
      op := i at: 2.
      next := (i at: 1) + (reader lengthOf: op).
      (self isJump: op) ifTrue: [set add: (i at: 3). count at: (i at: 3) put: (count at: (i at: 3) ifAbsent: [0]) + 1. from at: (i at: 3) put: (i at: 1)].
      (((self isJump: op) or: [self isReturn: op]) and: [next < method bytecodes size]) ifTrue: [set add: next].
      (op = 20 or: [(self isReturn: op) or: [op = 32]]) ifFalse: [count at: next put: (count at: next ifAbsent: [0]) + 1. from at: next put: (i at: 1)]].
    leaders := (set select: [:pc | (reader depthAt: pc) notNil]) asSortedCollection asArray.
    "un bloc qu'atteint une seule arête, venue d'avant lui, n'a pas de paramètres : il prend les valeurs
     de son prédécesseur, traduit avant lui (qui le domine) ; sinon la construction donnait un paramètre
     par case et par bloc, que simplifyParams retirait presque tous (le coût de toute la chaîne suivait)"
    single := Set new.
    leaders do: [:pc | (pc > 0 and: [(count at: pc ifAbsent: [0]) = 1 and: [(from at: pc) < pc]]) ifTrue: [single add: pc]].
    pending := Dictionary new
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
  "saut arrière : LOOPCHECK, avec le cadre d'origine à la tête de boucle (méthode) ou l'état de la
   lecture de validité qui précède le saut (version optimisée)"
  jumpTo: pc slots: slots stack: stack from: here [
    pc <= here ifTrue: [
      map isNil
        ifTrue: [builder loopCheck: (builder deoptFrames: (Array with: (self frameAt: pc slots: slots stack: stack)))]
        ifFalse: [
          loopState isNil ifTrue: [^self fail: 'saut arrière sans état'].
          builder loopCheck: loopState]].
    (single includes: pc) ifTrue: [
      "(une arête que le compte n'a pas vue : IR refusée, la version de l'optimiseur reste)"
      (pending includesKey: pc) ifTrue: [^self fail: 'bloc à une arête atteint deux fois'].
      pending at: pc put: (Array with: slots copy with: stack asArray).
      ^builder jump: (irBlocks at: pc) with: #()].
    builder jump: (irBlocks at: pc) with: (self argsFor: slots stack: stack)
  ]
  "cadre d'origine au pc, cases nil pour les cases partagées"
  frameAt: pc slots: slots stack: stack [
    ^{method. pc. recv.
      ((1 to: nslots) collect: [:k | (captured includes: k - 1) ifTrue: [nil] ifFalse: [slots at: k]]) asArray.
      stack asArray}
  ]
  "--- versions optimisées : états d'après les points de la carte (DeoptPoint, DeoptFrame)"
  "état de l'IR d'un point : sources lues dans les cases et la pile de la version ; inSend : la case de
   pile au-dessus de stack est la valeur que rend l'envoi (-1)"
  stateOf: aPoint slots: slots stack: stack inSend: aBoolean [
    aPoint isNil ifTrue: [^self fail: 'point de désoptimisation absent'].
    ^builder deoptFrames: (aPoint frames collect: [:f | | m r ss st |
      m := f method.
      ss := f slots == #identity
        ifTrue: [(0 to: m numArgs + m numTemps - 1) collect: [:k | self ref: (Array with: #slot with: k) slots: slots stack: stack inSend: aBoolean]]
        ifFalse: [f slots collect: [:x | self ref: x slots: slots stack: stack inSend: aBoolean]].
      st := f stack isInteger
        ifTrue: [(0 to: f stack - 1) collect: [:k | self ref: (Array with: #stack with: k) slots: slots stack: stack inSend: aBoolean]]
        ifFalse: [f stack collect: [:x | self ref: x slots: slots stack: stack inSend: aBoolean]].
      r := {m. f pc. self ref: f receiver slots: slots stack: stack inSend: aBoolean. ss asArray. st asArray}.
      f outer isNil ifTrue: [r] ifFalse: [r , (Array with: f outer)]]) asArray
  ]
  "état qui refait l'envoi arithmétique (receveur et argument au sommet de la pile) dans la méthode
   d'origine : le point qui suit l'envoi, le cadre de l'envoi ramené au pc du SEND_ARITH (3 octets),
   receveur et argument sur sa pile ; nil si ce cadre ne se retrouve pas"
  reexecAt: next selector: sel slots: slots stack: stack [
    | p k inner frames |
    p := map pointAt: next.
    p isNil ifTrue: [^nil].
    k := stack size - 2.
    k < 0 ifTrue: [^nil].
    frames := p frames.
    inner := frames detect: [:f | | st |
      st := f stack.
      st isInteger
        ifTrue: [st - 1 = k]
        ifFalse: [st notEmpty and: [st last = (Array with: #stack with: k)]]] ifNone: [nil].
    inner isNil ifTrue: [^nil].
    (frames select: [:f | f == inner]) size = 1 ifFalse: [^nil].
    (inner pc >= 3 and: [| bc | bc := inner method bytecodes.
      inner pc <= bc size and: [(bc at: inner pc - 2) = 26 and: [(inner method literals at: (bc at: inner pc - 1) + 1) == sel]]]) ifFalse: [^nil].
    ^builder deoptFrames: (frames collect: [:f | | m r ss st srcs |
      m := f method.
      ss := f slots == #identity
        ifTrue: [(0 to: m numArgs + m numTemps - 1) collect: [:j | self ref: (Array with: #slot with: j) slots: slots stack: stack inSend: false]]
        ifFalse: [f slots collect: [:x | self ref: x slots: slots stack: stack inSend: false]].
      srcs := f stack isInteger
        ifTrue: [(0 to: f stack - 1) collect: [:j | Array with: #stack with: j]]
        ifFalse: [f stack].
      f == inner ifTrue: [srcs := srcs asArray , (Array with: (Array with: #stack with: k + 1))].
      st := srcs collect: [:x | self ref: x slots: slots stack: stack inSend: false].
      r := {m. f == inner ifTrue: [f pc - 3] ifFalse: [f pc]. self ref: f receiver slots: slots stack: stack inSend: false. ss asArray. st asArray}.
      f outer isNil ifTrue: [r] ifFalse: [r , (Array with: f outer)]]) asArray
  ]
  ref: src slots: slots stack: stack inSend: aBoolean [
    | kind k |
    src == #self ifTrue: [^recv].
    kind := src at: 1.
    kind == #const ifTrue: [^builder const: (src at: 2)].
    kind == #slot ifTrue: [
      k := src at: 2.
      (k between: 0 and: nslots - 1) ifFalse: [^self fail: 'source hors des cases'].
      ^(captured includes: k) ifTrue: [Array with: #aslot with: k] ifFalse: [slots at: k + 1]].
    kind == #stack ifTrue: [
      k := src at: 2.
      k < stack size ifTrue: [^stack at: k + 1].
      (aBoolean and: [k = stack size]) ifTrue: [^-1].
      ^self fail: 'source hors de la pile'].
    kind == #closure ifTrue: [^src].
    kind == #object ifTrue: [^{#object. src at: 2. src at: 3. ((src at: 4) collect: [:x | self ref: x slots: slots stack: stack inSend: aBoolean]) asArray}].
    ^self fail: 'source inconnue'
  ]
  "valeur de la case k de la version"
  slot: k in: slots [ ^(captured includes: k) ifTrue: [builder slot: k] ifFalse: [slots at: k + 1] ]
  "PUSH_CONTEXT : la désoptimisation qui suit (PUSH_LIT point, SEND #deoptimize: ; SEND #deoptimize ;
   SEND #deoptimizeUncommon : point de la carte après l'envoi)"
  deoptAt: pc slots: slots stack: stack [
    | i sel j |
    i := reader instructionAt: pc + 1.
    ((i at: 2) = 4 and: [(method literals at: (i at: 3) + 1) class == DeoptPoint]) ifTrue: [
      j := reader instructionAt: pc + 3.
      ((j at: 2) = 15 and: [(method literals at: (j at: 3) + 1) == #deoptimize:]) ifFalse: [^self fail: 'PUSH_CONTEXT'].
      ^builder deopt: (self stateOf: (method literals at: (i at: 3) + 1) slots: slots stack: stack inSend: false)].
    (i at: 2) = 15 ifFalse: [^self fail: 'PUSH_CONTEXT'].
    sel := method literals at: (i at: 3) + 1.
    sel == #deoptimize ifTrue: [^builder deopt: (self stateOf: (map pointAt: pc + 4) slots: slots stack: stack inSend: false)].
    sel == #deoptimizeUncommon ifTrue: [^builder deoptUncommon: (self stateOf: (map pointAt: pc + 4) slots: slots stack: stack inSend: false)].
    ^self fail: 'PUSH_CONTEXT'
  ]
  "état d'un saut conditionnel : le point de la carte au pc (suite d'un envoi), sinon (lecture de la
   validité) celui de la désoptimisation qui suit"
  condStateAt: pc next: next slots: slots stack: stack [
    | p i |
    map isNil ifTrue: [^builder deoptFrames: (Array with: (self frameAt: pc slots: slots stack: stack))].
    p := map pointAt: pc.
    p notNil ifTrue: [^self stateOf: p slots: slots stack: stack inSend: false].
    i := reader instructionAt: next.
    (i notNil and: [(i at: 2) = 32]) ifFalse: [^self fail: 'saut conditionnel sans point (pc ' , pc printString , ')'].
    i := reader instructionAt: next + 1.
    ((i at: 2) = 4 and: [(method literals at: (i at: 3) + 1) class == DeoptPoint]) ifTrue: [
      "(lecture de validité : son état sert aussi au saut arrière qui suit)"
      ^loopState := self stateOf: (method literals at: (i at: 3) + 1) slots: slots stack: (stack copyFrom: 1 to: stack size - 1) inSend: false].
    ((i at: 2) = 15 and: [#(#deoptimize #deoptimizeUncommon) includes: (method literals at: (i at: 3) + 1)]) ifTrue: [
      ^loopState := self stateOf: (map pointAt: next + 4) slots: slots stack: (stack copyFrom: 1 to: stack size - 1) inSend: false].
    ^self fail: 'saut conditionnel sans point (pc ' , pc printString , ')'
  ]
  translateBlockAt: start [
    | b ps slots stack pc |
    b := irBlocks at: start.
    builder at: b.
    (single includes: start)
      ifTrue: [| e |
        e := pending at: start ifAbsent: [^self fail: 'bloc à une arête jamais atteint'].
        slots := (e at: 1) copy.
        stack := OrderedCollection new.
        stack addAll: (e at: 2)]
      ifFalse: [
        ps := builder paramsOf: b.
        slots := Array new: nslots.
        pc := 0.
        1 to: nslots do: [:k | (captured includes: k - 1) ifFalse: [pc := pc + 1. slots at: k put: (ps at: pc)]].
        stack := OrderedCollection new.
        stack addAll: (ps copyFrom: pc + 1 to: ps size)].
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
      op = 5 ifTrue: [stack add: (self slot: x in: slots)].
      op = 6 ifTrue: [stack add: (builder ivar: x)].
      op = 7 ifTrue: [stack add: (builder global: (method literals at: x + 1))].
      op = 8 ifTrue: [stack add: (builder outer: x at: y)].
      op = 9 ifTrue: [(captured includes: x) ifTrue: [builder slot: x put: stack last] ifFalse: [slots at: x + 1 put: stack last]].
      op = 10 ifTrue: [builder ivar: x put: stack last].
      op = 11 ifTrue: [builder global: (method literals at: x + 1) put: stack last].
      op = 12 ifTrue: [builder outer: x at: y put: stack last].
      op = 13 ifTrue: [stack removeLast].
      op = 14 ifTrue: [stack add: stack last].
      "== d'une version (scellé, sans point) : IDENT, et s'il est suivi d'un saut le booléen brut"
      (map notNil and: [(op = 26 or: [op = 33]) and: [(method literals at: x + 1) == #==]]) ifTrue: [| c j t f yes no w |
        w := stack removeLast.
        c := builder ident: stack removeLast with: w.
        j := reader instructionAt: next.
        ((j at: 2) = 21 or: [(j at: 2) = 22]) & (leaders includes: next) not ifFalse: [stack add: (builder boolObj: c)] ifTrue: [
          t := builder block: #(). f := builder block: #().
          builder branch: c to: t else: f.
          yes := (j at: 2) = 22 ifTrue: [j at: 3] ifFalse: [next + 3]. no := (j at: 2) = 22 ifTrue: [next + 3] ifFalse: [j at: 3].
          builder at: t. self jumpTo: yes slots: slots stack: stack from: pc.
          builder at: f. ^self jumpTo: no slots: slots stack: stack from: pc].
        op := -1].
      "INT_ARITH (entiers attendus, épique #467) : gardes d'entier et opération entière ; un débordement
       ou une garde qui échoue refait l'envoi dans la méthode d'origine (état au pc de l'envoi)"
      (map notNil and: [op = 33]) ifTrue: [| k d w r ur uw c |
        k := #(#+ #- #* #< #<= #> #>= #=) indexOf: (method literals at: x + 1).
        (k > 0 and: [(d := self reexecAt: next selector: (method literals at: x + 1) slots: slots stack: stack) notNil]) ifTrue: [
          w := stack removeLast. r := stack removeLast.
          builder guardInt: r deopt: d. builder guardInt: w deopt: d.
          ur := builder unbox: r. uw := builder unbox: w.
          k <= 3
            ifTrue: [stack add: (builder box: (k = 1
              ifTrue: [builder iadd: ur with: uw deopt: d]
              ifFalse: [k = 2 ifTrue: [builder isub: ur with: uw deopt: d] ifFalse: [builder imul: ur with: uw deopt: d]]))]
            ifFalse: [
              c := k = 4 ifTrue: [builder ilt: ur with: uw] ifFalse: [k = 5 ifTrue: [builder ile: ur with: uw] ifFalse: [
                k = 6 ifTrue: [builder ilt: uw with: ur] ifFalse: [k = 7 ifTrue: [builder ile: uw with: ur] ifFalse: [builder ieq: ur with: uw]]]].
              stack add: (builder boolObj: c)].
          op := -1]].
      ((op = 15 or: [op = 16]) or: [op = 26 or: [op = 28 or: [op = 33]]]) ifTrue: [| n sel args r d |
        sel := method literals at: x + 1.
        n := (op = 26 or: [op = 33]) ifTrue: [1] ifFalse: [y].
        args := (stack copyFrom: stack size - n + 1 to: stack size) asArray.
        n timesRepeat: [stack removeLast].
        r := stack removeLast.
        d := map isNil
          ifTrue: [builder deoptFrames: (Array with: (self frameAt: next slots: slots stack: (stack asArray , #(-1))))]
          ifFalse: [self stateOf: (map pointAt: next) slots: slots stack: stack inSend: true].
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
        d := self condStateAt: pc next: next slots: slots stack: stack.
        c := builder toBool: stack last deopt: d.
        stack removeLast.
        t := builder block: #(). f := builder block: #().
        builder branch: c to: t else: f.
        "JumpFalse : le saut quand c est faux"
        yes := op = 22 ifTrue: [x] ifFalse: [next]. no := op = 22 ifTrue: [next] ifFalse: [x].
        builder at: t. self jumpTo: yes slots: slots stack: stack from: pc.
        builder at: f. ^self jumpTo: no slots: slots stack: stack from: pc].
      op = 23 ifTrue: [stack add: (builder makeBlock: (method literals at: x + 1))].
      "bytecodes des versions optimisées"
      op = 29 ifTrue: [| c j t f yes no |
        c := builder isClass: stack last class: (method literals at: x + 1).
        j := reader instructionAt: next.
        (j notNil and: [((j at: 2) = 21 or: [(j at: 2) = 22]) and: [(leaders includes: next) not]])
          ifTrue: [
            "TEST_CLASS puis saut : le booléen brut, la valeur reste sur la pile"
            t := builder block: #(). f := builder block: #().
            builder branch: c to: t else: f.
            yes := (j at: 2) = 22 ifTrue: [j at: 3] ifFalse: [next + 3]. no := (j at: 2) = 22 ifTrue: [next + 3] ifFalse: [j at: 3].
            builder at: t. self jumpTo: yes slots: slots stack: stack from: pc.
            builder at: f. ^self jumpTo: no slots: slots stack: stack from: pc]
          ifFalse: [stack add: (builder boolObj: c)]].
      op = 30 ifTrue: [stack add: (builder field: y of: (self slot: x in: slots))].
      op = 31 ifTrue: [builder field: y of: (self slot: x in: slots) put: stack last].
      op = 32 ifTrue: [^self deoptAt: pc slots: slots stack: stack].
      pc := next.
      (leaders includes: pc) ifTrue: [^self jumpTo: pc slots: slots stack: stack from: pc - 1]]
  ]
]

"abaissement d'une IR en méthode optimisée (étape 2 de l'épique #437) : des bytecodes que
 l'interpréteur et le JIT de l'étage 2 exécutent, liés à l'originale comme une version de
 l'optimiseur (Optimizer mirror linkOptimized:for:dependencies:).
 - constantes, receveur et arguments sont repoussés à chaque usage ; les autres valeurs ont une case
   (après les cases de l'origine, gardées à leur place pour les blocs), attribuée par balayage linéaire
   sur la vivacité ;
 - les valeurs sans effet (déballage, emballage, booléen en objet) sont celles de leur opérande ;
 - un saut copie ses arguments dans les paramètres par la pile (copie parallèle) ;
 - une garde est TEST_CLASS puis JUMP_TRUE, et à l'échec PUSH_CONTEXT, PUSH_LIT point, SEND
   #deoptimize: ;
 - chaque envoi note son point de reprise dans la carte (DeoptMap, dernier littéral) ;
 - l'arithmétique entière passe par INT_ARITH : un débordement y donne le grand entier que l'origine
   calcule, ce qui vaut la désoptimisation que l'IR prévoit ;
 - un TOBOOL suivi du BRANCH qui le lit seul devient le saut conditionnel lui-même (sur une valeur qui
   n'est pas un booléen, le mustBeBoolean de l'origine).
 Refus (SsaError) : méthode de bloc, plus de 250 cases, de 255 littéraux ou de 65535 octets"
"ensemble de valeurs SSA (numéros denses de 0 à n-1) en octets : la vivacité et l'allocation en font
 beaucoup, qu'un Set d'entiers (table de hachage) rendait coûteux"
Object subclass: SsaValueSet [
  | words size |
  "ensemble de numéros de valeurs dans [0, n) : 60 valeurs par mot (des SmallIntegers), pour que les
   unions de la vivacité soient quelques bitOr: et non un parcours de chaque valeur"
  SsaValueSet class >> new: n [ ^self new setWords: (Array new: n + 59 // 60 withAll: 0) size: 0 ]
  setWords: anArray size: n [ words := anArray. size := n ]
  words [ ^words ]
  add: v [
    | i m w |
    i := v // 60 + 1. m := 1 bitShift: v \\ 60. w := words at: i.
    (w bitAnd: m) = 0 ifTrue: [words at: i put: (w bitOr: m). size := size + 1].
    ^v
  ]
  addAll: aCollection [ aCollection do: [:v | self add: v]. ^aCollection ]
  remove: v ifAbsent: aBlock [
    | i m w |
    (self includes: v) ifFalse: [^aBlock value].
    i := v // 60 + 1. m := 1 bitShift: v \\ 60. w := words at: i.
    words at: i put: (w bitAnd: (m bitXor: -1)). size := size - 1.
    ^v
  ]
  includes: v [ ^v >= 0 and: [v // 60 < words size and: [((words at: v // 60 + 1) bitAnd: (1 bitShift: v \\ 60)) ~= 0]] ]
  size [ ^size ]
  isEmpty [ ^size = 0 ]
  do: aBlock [
    words doWithIndex: [:w :k | w = 0 ifFalse: [| x b |
      x := w. b := (k - 1) * 60.
      [x = 0] whileFalse: [(x bitAnd: 1) = 1 ifTrue: [aBlock value: b]. x := x bitShift: -1. b := b + 1]]]
  ]
  "ajoute les valeurs de aSet qui ne sont pas dans exceptOrNil ; rend vrai si l'ensemble a grandi"
  addAllOf: aSet except: exceptOrNil [
    | ws xs grew |
    ws := aSet words. xs := exceptOrNil isNil ifTrue: [nil] ifFalse: [exceptOrNil words]. grew := false.
    1 to: words size do: [:k | | w n |
      w := words at: k.
      n := xs isNil ifTrue: [ws at: k] ifFalse: [(ws at: k) bitAnd: ((xs at: k) bitXor: -1)].
      (n bitAnd: (w bitXor: -1)) = 0 ifFalse: [| added |
        added := n bitAnd: (w bitXor: -1).
        words at: k put: (w bitOr: n). grew := true.
        [added = 0] whileFalse: [size := size + 1. added := added bitAnd: added - 1]]].
    ^grew
  ]
  copy [ ^self class new setWords: words copy size: size ]
  reject: aBlock [ | r | r := self copy. self do: [:v | (aBlock value: v) ifTrue: [r remove: v ifAbsent: [nil]]]. ^r ]
  allSatisfy: aBlock [ self do: [:v | (aBlock value: v) ifFalse: [^false]]. ^true ]
  printOn: aStream [ aStream nextPutAll: 'a SsaValueSet ('. self do: [:v | aStream print: v; space]. aStream nextPut: $) ]
]

"disposition d'une SsaMethod dans sa version abaissée, ce que la traduction en code de la VM en lit
 (étape 3, #432) ; des tableaux d'entiers, -1 pour rien :
   frame     nombre de cases de la version (arguments, temporaires, registres) ;
   slots     par valeur, sa case (-1 : sans case) ;  reps : par valeur, sa valeur de base ;
   labels    par bloc, le pc de son code dans la version (-1 : bloc sans code) ;
   liveIn    par bloc, les valeurs vivantes à son entrée ;
   starts    par instruction (ordre de l'IR), le pc où commence son code ;
   tops      par instruction, la valeur laissée sur la pile à ce pc (-1 : pile vide) ;
   resumes   par instruction, le pc de reprise d'un envoi (-1 sinon) ;
   lives     par instruction, les valeurs vivantes (après un envoi, sans son résultat ; avant elle sinon) ;
   literals  par littéral de l'IR, son indice dans la version (-1 : objet immédiat ou inutilisé) ;
 et la forme de la traduction, calculée ici pour que le runtime n'ait qu'à émettre :
   exprs     par valeur, son expression : -1 un local, -2 le receveur, -3 - k l'argument k (depuis 0),
             n >= 0 le littéral n de l'IR ;
   segs      par bloc, son segment (numéro de la répartition ; un relais vide a celui de sa cible,
             -1 : bloc sans code) ;  emits : par bloc, 1 si son code est émis (ni relais ni sans code) ;
   rsegs     par instruction, le segment de sa reprise (-1 : pas un envoi) ;
   opens     par bloc, les fins (dernier segment) des boucles qui commencent à lui, de la plus grande
             à la plus petite ;  closes : par bloc, le nombre de boucles qui finissent avec lui ;
   entries   les entrées : #(pc segment vivants résultat genres) (résultat : la valeur relue au sommet de la
             pile à la reprise d'un envoi, -1 pour l'entrée d'un bloc) ;
   fasts     par instruction, le chemin rapide d'un envoi à un argument : 1 + 2 - 3 * 4 < 5 <= 6 > 7 >=
             8 = 9 ~= (0 : aucun) ;
   params    par bloc, ses paramètres qu'un saut pose (-1 : paramètre confondu avec une autre valeur) ;
   fuses     par instruction (épique #467, étape 3) : 1 pour une comparaison entière ou un tobool dont la
             valeur ne sert qu'au branch qui la suit (le runtime saute directement, sans booléen),
             2 pour ce branch (rien à émettre), 3 pour un envoi de comparaison à chemin rapide dont la
             valeur ne sert qu'au tobool fusionné qui le suit (le chemin rapide saute directement), 4 pour
             la lecture de validité, son tobool et son branch dans une version sans envoi (contrôle laissé
             aux bytecodes, omis du code natif ; revérifié par le runtime), 0 sinon"
Object subclass: SsaPlacement [
  | frame slots reps labels liveIn starts tops resumes lives literals exprs segs emits rsegs opens closes entries
    fasts params fuses |
  setFrame: n slots: s reps: r labels: l liveIn: li starts: st tops: t resumes: rs lives: lv literals: lt [
    frame := n. slots := s. reps := r. labels := l. liveIn := li. starts := st. tops := t. resumes := rs.
    lives := lv. literals := lt
  ]
  setExprs: e segs: sg emits: em rsegs: rs opens: o closes: c entries: en fasts: f params: p [
    exprs := e. segs := sg. emits := em. rsegs := rs. opens := o. closes := c. entries := en. fasts := f. params := p
  ]
  fasts [ ^fasts ]
  params [ ^params ]
  fuses [ ^fuses ]
  fuses: anArray [ fuses := anArray ]
  exprs [ ^exprs ]
  segs [ ^segs ]
  emits [ ^emits ]
  rsegs [ ^rsegs ]
  opens [ ^opens ]
  closes [ ^closes ]
  entries [ ^entries ]
  frame [ ^frame ]
  slots [ ^slots ]
  reps [ ^reps ]
  labels [ ^labels ]
  liveIn [ ^liveIn ]
  starts [ ^starts ]
  tops [ ^tops ]
  resumes [ ^resumes ]
  lives [ ^lives ]
  literals [ ^literals ]
]

"forme de la traduction d'une SsaMethod par le runtime (SysRtJit ssaTranslate:opt:), calculée à
 l'abaissement et rangée dans son placement (étape 3, #432) : expressions des valeurs, segments des
 blocs et des reprises, boucles, entrées. Le runtime émet ses jetons d'après la SsaMethod et le placement
 seulement ; aucun texte n'est écrit (épique #437, étape 6 : l'ancien texte VM en Smalltalk, gardé pour la
 mise au point, est retiré ; le runtime écrit le sien sous stjit-dump)"
Object subclass: SsaPlan [
  | ssa pl blocks defs ords |
  setSsa: aSsaMethod [ ssa := aSsaMethod. pl := aSsaMethod placement ]
  fail: aString [ ^SsaError new signal: 'placement refusé : ' , aString ]
  rep: v [ ^pl reps at: v + 1 ]
  slotOf: v [ ^pl slots at: v + 1 ]
  ord: i [ ^ords at: i ]
  isRemat: v [ | i | i := defs at: (self rep: v) + 1. ^(i isKindOf: SsaInstr) and: [i op between: 1 and: 4] ]
  "relit les valeurs vivantes ; false : une valeur sans case (l'entrée n'est pas offerte)"
  vmCanLoad: live [ ^live allSatisfy: [:v | (self slotOf: v) >= 0 or: [self isRemat: v]] ]
  "genre de chaque valeur relue (0 objet, 1 entier, 2 booléen) : le runtime vérifie à l'entrée qu'une
   valeur entière est un SmallInteger, une booléenne true ou false, sinon l'entrée est sautée
   (l'interpréteur, qui y entre aussi avec un contexte désoptimisé, a pu y ranger un grand entier ou un
   objet quelconque)"
  kindsOf: loaded [ ^loaded collect: [:v | ssa types at: v + 1] ]
  label: k [ ^pl labels at: k ]
  isResume: i [ ^(pl resumes at: (self ord: i)) >= 0 ]
  "décodage commun : blocs, définitions, ordre des instructions"
  decode [
    | n |
    blocks := ssa blocks.
    defs := Array new: pl reps size.
    ords := IdentityDictionary new.
    n := 0.
    blocks do: [:b |
      b params do: [:p | defs at: p + 1 put: #param].
      b instrs do: [:i | n := n + 1. ords at: i put: n. i value notNil ifTrue: [defs at: i value + 1 put: i]]]
  ]
  "forme de la traduction, rangée dans le placement : expressions des valeurs, segments, boucles, entrées"
  plan [
    | segs rsegs order last opens closes entries exprs emits ents |
    pl isNil ifTrue: [^self fail: 'sans placement'].
    self decode.
    exprs := (1 to: defs size) collect: [:k | | i |
      i := defs at: (self rep: k - 1) + 1.
      ((i isKindOf: SsaInstr) and: [i op between: 1 and: 4])
        ifTrue: [(i op = 1 or: [i op = 4]) ifTrue: [i args at: 1] ifFalse: [i op = 2 ifTrue: [-2] ifFalse: [-3 - ((i args at: 1) - 1)]]]
        ifFalse: [-1]].
    segs := Array new: blocks size withAll: -1.
    emits := Array new: blocks size withAll: 0.
    rsegs := Array new: ords size withAll: -1.
    last := Dictionary new.
    order := 0.
    blocks doWithIndex: [:b :k | ((self label: k) >= 0 and: [(self vmRelay: k) isNil]) ifTrue: [
      segs at: k put: order. emits at: k put: 1. order := order + 1.
      b instrs do: [:i | (self isResume: i) ifTrue: [rsegs at: (self ord: i) put: order. order := order + 1]].
      last at: k put: order - 1]].
    "(un relais vide prend le segment de sa cible)"
    blocks doWithIndex: [:b :k | ((self label: k) >= 0 and: [(self vmRelay: k) notNil]) ifTrue: [segs at: k put: (segs at: (self vmRelay: k))]].
    "boucles : de la tête au dernier bloc qui y revient, un while sur l'intervalle de leurs segments"
    opens := Dictionary new. closes := Dictionary new.
    self vmLoopsIn: segs last: last do: [:lo :hi |
      (opens at: lo ifAbsentPut: [OrderedCollection new]) add: hi.
      closes at: hi put: (closes at: hi ifAbsent: [0]) + 1].
    "entrées : début des blocs, reprise des envois (un pc une fois)"
    ents := OrderedCollection new.
    entries := Set new.
    blocks doWithIndex: [:b :k |
      (self label: k) >= 0 ifTrue: [
        ((entries includes: (self label: k)) not and: [self vmCanLoad: (pl liveIn at: k)]) ifTrue: [
          entries add: (self label: k).
          ents add: {self label: k. segs at: k. self loadable: (pl liveIn at: k). -1. self kindsOf: (self loadable: (pl liveIn at: k))}].
        b instrs do: [:i | | after pc |
          (self isResume: i) ifTrue: [
            pc := pl resumes at: (self ord: i).
            after := pl lives at: (self ord: i).
            ((entries includes: pc) not and: [self vmCanLoad: after]) ifTrue: [
              entries add: pc.
              ents add: {pc. rsegs at: (self ord: i). self loadable: after. self rep: i value. self kindsOf: (self loadable: after)}]]]]].
    pl setExprs: exprs segs: segs emits: emits rsegs: rsegs
      opens: ((1 to: blocks size) collect: [:k | (emits at: k) = 0
        ifTrue: [#()]
        ifFalse: [((opens at: (segs at: k) ifAbsent: [#()]) asSortedCollection: [:x :y | x >= y]) asArray]])
      closes: ((1 to: blocks size) collect: [:k | (emits at: k) = 0 ifTrue: [0] ifFalse: [closes at: (last at: k) ifAbsent: [0]]])
      entries: ents asArray
      fasts: (self instrsCollect: [:i | ((i op = 5) and: [(i args at: 2) = 1])
        ifTrue: [#(#+ #- #* #< #<= #> #>= #= #~=) indexOf: (ssa literals at: (i args at: 1) + 1)]
        ifFalse: [0]])
      params: (blocks collect: [:b | (b params collect: [:p | (self rep: p) = p ifTrue: [p] ifFalse: [-1]]) asArray]) asArray.
    pl fuses: self fuses
  ]
  "comparaisons et tobool suivis du branch qui est le seul usage de leur valeur (opérandes et états de
   désoptimisation comptés)"
  fuses [
    | uses r |
    uses := Dictionary new.
    blocks do: [:b | b instrs do: [:i | | k |
      (SsaInstr valueOperands: i op size: i args size) do: [:j | | v |
        v := i args at: j. uses at: v put: (uses at: v ifAbsent: [0]) + 1].
      k := SsaInstr deoptOperand: i op size: i args size.
      k > 0 ifTrue: [SsaRef mapState: (ssa deopts at: (i args at: k) + 1) with: [:v | uses at: v put: (uses at: v ifAbsent: [0]) + 1. v]]]].
    r := OrderedCollection new.
    blocks do: [:b | | is fused |
      is := b instrs.
      fused := [:k | | i nx |
        i := is at: k.
        k < is size and: [
          nx := is at: k + 1.
          (#(16 17 18 21) includes: i op) and: [nx op = 31 and: [(nx args at: 1) = i value and: [(uses at: i value ifAbsent: [0]) = 1]]]]].
      is doWithIndex: [:i :k | | f nx own |
        f := 0.
        (fused value: k) ifTrue: [f := 1].
        (k > 1 and: [i op = 31 and: [r last = 1]]) ifTrue: [f := 2].
        ((i op = 5 and: [(i args at: 2) = 1 and: [k < is size and: [(#(#< #<= #> #>= #= #~=) includes: (ssa literals at: (i args at: 1) + 1))]]])
          and: [(nx := is at: k + 1) op = 21 and: [(nx args at: 1) = i value and: [fused value: k + 1]]]) ifTrue: [
            "(usages de la valeur par le tobool : son opérande et son état de désoptimisation)"
            own := 1.
            SsaRef mapState: (ssa deopts at: (nx args at: 2) + 1) with: [:v | v = i value ifTrue: [own := own + 1]. v].
            (uses at: i value ifAbsent: [0]) = own ifTrue: [f := 3]].
        r add: f]].
    self fuseValidityIn: r uses: uses.
    ^r asArray
  ]
  "4 : lecture de la validité, son tobool et sa branch, dans un bloc qu'aucun envoi n'atteint, laissés au
   code de l'IR (bytecodes) et retirés du code natif. La validité ne change que par un autre processus ou
   par du code appelé ; au point d'interruption, le code natif rend la main à l'interpréteur dès que le
   contexte change, et une version déliée a son code natif mort : l'interpréteur exécute alors ses
   bytecodes, qui ont gardé le contrôle et désoptimisent. Un envoi (et IATPUT, qui peut écrire dans un
   objet surveillé par ses bytecodes) revient dans le code natif : les blocs qu'il atteint gardent la
   lecture (#474 ; avant, une version qui avait un envoi n'importe où la gardait partout). ISIZE et IAT
   sortent vers les bytecodes sans revenir"
  fuseValidityIn: r uses: uses [
    | pos tainted |
    tainted := self blocksReachedBySends.
    pos := 0.
    blocks doWithIndex: [:b :bi | | is |
      is := b instrs.
      (tainted includes: bi) ifFalse: [1 to: is size - 2 do: [:k | | g t br lit own |
        g := is at: k. t := is at: k + 1. br := is at: k + 2.
        (g op = 28 and: [t op = 21 and: [br op = 31 and: [(t args at: 1) = g value and: [(br args at: 1) = t value]]]]) ifTrue: [
          lit := ssa literals at: (g args at: 1) + 1.
          own := 1.
          SsaRef mapState: (ssa deopts at: (t args at: 2) + 1) with: [:v | v = g value ifTrue: [own := own + 1]. v].
          ((lit isKindOf: Association) and: [(lit key isKindOf: CompiledMethod) and: [lit value == true
              and: [(uses at: g value ifAbsent: [0]) = own and: [(uses at: t value ifAbsent: [0]) = 1]]]]) ifTrue: [
            r at: pos + k put: 4. r at: pos + k + 1 put: 4. r at: pos + k + 2 put: 4]]]].
      pos := pos + is size]
  ]
  "indices (depuis 1) des blocs qui ont un envoi (SEND, SUPERSEND, IATPUT) et de ceux qu'ils atteignent"
  blocksReachedBySends [
    | seen work |
    seen := Set new.
    work := OrderedCollection new.
    blocks doWithIndex: [:b :bi | (b instrs anySatisfy: [:i | i op = 5 or: [i op = 40 or: [i op = 47]]]) ifTrue: [work add: bi]].
    [work isEmpty] whileFalse: [| bi last |
      bi := work removeFirst.
      (seen includes: bi) ifFalse: [
        seen add: bi.
        last := (blocks at: bi) instrs last.
        last op = 30 ifTrue: [work add: (last args at: 1) + 1].
        last op = 31 ifTrue: [work add: (last args at: 2) + 1; add: (last args at: 3) + 1]]].
    ^seen
  ]
  instrsCollect: aBlock [ | r | r := OrderedCollection new. blocks do: [:b | b instrs do: [:i | r add: (aBlock value: i)]]. ^r asArray ]
  "valeurs à relire dans leurs cases à une entrée"
  loadable: live [ ^(live select: [:v | (self slotOf: v) >= 0]) asArray ]
  "bloc relais : sans paramètre, un seul saut sans valeur (cible, 0) ; rend sa cible finale (indice depuis 1), ou nil"
  vmRelay: k [
    | t n |
    t := k. n := 0.
    [| b | b := blocks at: t.
     (b params isEmpty and: [b instrs size = 1 and: [b instrs first op = 30 and: [b instrs first args size = 2]]]) and: [n < blocks size]]
      whileTrue: [t := (blocks at: t) instrs first args first + 1. n := n + 1].
    ^t = k ifTrue: [nil] ifFalse: [t]
  ]
  "intervalles [tête, dernier segment] des boucles, emboîtés ou disjoints (une boucle qui en chevauche
   une autre est laissée à la répartition de la fonction)"
  vmLoopsIn: segs last: last do: aBlock [
    | loops kept |
    loops := Dictionary new.
    blocks doWithIndex: [:b :k | | t |
      ((self label: k) >= 0 and: [(self vmRelay: k) isNil]) ifTrue: [
        t := b instrs last.
        (t op = 30 ifTrue: [Array with: (t args at: 1)] ifFalse: [t op = 31 ifTrue: [Array with: (t args at: 2) with: (t args at: 3)] ifFalse: [#()]]) do: [:x | | h |
          h := segs at: x + 1.
          h <= (segs at: k) ifTrue: [loops at: h put: ((loops at: h ifAbsent: [h]) max: (last at: k))]]]].
    kept := OrderedCollection new.
    (loops keys asSortedCollection: [:x :y | x <= y]) do: [:lo | | hi |
      hi := loops at: lo.
      (kept allSatisfy: [:r | hi < (r at: 1) or: [lo > (r at: 2) or: [(lo >= (r at: 1) and: [hi <= (r at: 2)]) or: [lo <= (r at: 1) and: [hi >= (r at: 2)]]]]])
        ifTrue: [kept add: (Array with: lo with: hi)]].
    kept do: [:r | aBlock value: (r at: 1) value: (r at: 2)]
  ]
]

Object subclass: SsaLowering [
  | ssa method blocks defs reps nslots regOf nregs scratch code lits fixups labels map uses fused stacked stackTop hints
    starts resumes blockLiveIn blockLiveOut vmLive origins scopes scopeIds |
  SsaLowering class >> lower: aSsaMethod [ ^self new setSsa: aSsaMethod; lower ]
  setSsa: aSsaMethod [ ssa := aSsaMethod ]
  fail: aString [ ^SsaError new signal: 'abaissement refusé : ' , aString ]
  lower [
    method := ssa method.
    method selector isNil ifTrue: [^self fail: 'méthode de bloc'].
    blocks := ssa blocks.
    nslots := ssa layout numArgs + ssa layout numTemps.
    self noteDefs.
    self allocate.
    self emitAll.
    ^self build
  ]
  "--- valeurs"
  noteDefs [
    defs := Array new: ssa types size.
    reps := Array new: ssa types size.
    blocks do: [:b |
      b params do: [:p | defs at: p + 1 put: #param].
      b instrs do: [:i | i value notNil ifTrue: [defs at: i value + 1 put: i]]].
    "lecteurs de chaque valeur sous son propre numéro (pas celui de sa base)"
    uses := Array new: ssa types size withAll: 0.
    fused := Set new.
    blocks do: [:b |
      b instrs do: [:i | self rawUsesOf: i do: [:v | uses at: v + 1 put: (uses at: v + 1) + 1]]].
    blocks do: [:b | | is |
      is := b instrs.
      1 to: is size - 1 do: [:k | | t br |
        t := is at: k. br := is at: k + 1.
        ((t op = 21 or: [t op = 6]) and: [br op = 31 and: [(br args at: 1) = t value and: [(uses at: t value + 1) = 1]]])
          ifTrue: [fused add: t value]]].
    self noteStacked.
    self noteHints
  ]
  "valeurs laissées sur la pile : un seul lecteur (états compris), la première valeur que pousse
   l'instruction suivante qui émet du code"
  noteStacked [
    | repUses |
    repUses := Array new: defs size withAll: 0.
    blocks do: [:b | b instrs do: [:i | self usesOf: i do: [:v | repUses at: v + 1 put: (repUses at: v + 1) + 1]]].
    stacked := Set new.
    blocks do: [:b | | is |
      is := b instrs.
      is doWithIndex: [:i :k | | v j |
        v := i value.
        (v notNil and: [(self rep: v) = v and: [(self isRemat: v) not and: [(repUses at: v + 1) = 1]]]) ifTrue: [
          j := k + 1.
          [j <= is size and: [self emitsNothing: (is at: j)]] whileTrue: [j := j + 1].
          (j <= is size and: [(self firstPushOf: (is at: j)) = v]) ifTrue: [stacked add: v]]]]
  ]
  emitsNothing: i [ ^(#(1 2 3 4 9 10 22 23) includes: i op) or: [(i op = 21 or: [i op = 6]) and: [fused includes: i value]] ]
  "valeur (de base) que l'instruction pousse en premier, ou nil"
  firstPushOf: i [
    | a op c |
    op := i op. a := i args.
    (op = 5 or: [op = 40]) ifTrue: [^self rep: (a at: 3)].
    (op between: 45 and: 47) ifTrue: [^self rep: (a at: 2)].
    op = 48 ifTrue: [^self rep: (a at: 3)].
    ((op between: 13 and: 18) or: [op = 20 or: [op = 7 or: [op = 8 or: [op = 21 or: [op = 32]]]]]) ifTrue: [^self rep: (a at: 1)].
    (#(25 27 29) includes: op) ifTrue: [^self rep: (a at: 2)].
    op = 31 ifTrue: [
      c := defs at: (a at: 1) + 1.
      ^((c isKindOf: SsaInstr) and: [fused includes: c value]) ifTrue: [self rep: (c args at: 1)] ifFalse: [self rep: (a at: 1)]].
    op = 6 ifTrue: [^self rep: (a at: 1)].
    ^nil
  ]
  "case préférée d'un paramètre : celles des valeurs que les sauts lui passent (copie évitée)"
  noteHints [
    hints := Dictionary new.
    blocks do: [:b | | t |
      t := b terminator.
      t op = 30 ifTrue: [
        (blocks at: (t args at: 1) + 1) params doWithIndex: [:p :n |
          (hints at: p ifAbsentPut: [OrderedCollection new]) add: (self rep: (t args at: 2 + n)).
          (hints at: (self rep: (t args at: 2 + n)) ifAbsentPut: [OrderedCollection new]) add: p]]]
  ]
  "la valeur dont v n'est qu'un autre nom"
  rep: v [
    | i r |
    (r := reps at: v + 1) notNil ifTrue: [^r].
    i := defs at: v + 1.
    r := ((i isKindOf: SsaInstr) and: [#(9 10 21 22) includes: i op]) ifTrue: [self rep: (i args at: 1)] ifFalse: [v].
    reps at: v + 1 put: r.
    ^r
  ]
  "constante, receveur ou argument : repoussé, sans case"
  isRemat: v [ | i | i := defs at: (self rep: v) + 1. ^(i isKindOf: SsaInstr) and: [i op between: 1 and: 4] ]
  "valeurs lues par l'instruction (opérandes et états de désoptimisation), sous leur nom de base"
  usesOf: i do: aBlock [
    "(un TOBOOL fusionné à son saut n'émet rien : son état n'est pas lu, son opérande l'est par le saut)"
    (i op = 21 and: [fused includes: i value]) ifTrue: [^self].
    "(LOOPCHECK n'émet rien en bytecodes : son état n'est pas lu)"
    i op = 23 ifTrue: [^self].
    self rawUsesOf: i do: [:v | aBlock value: (self rep: v)]
  ]
  rawUsesOf: i do: aBlock [
    | d |
    i valueOperands do: [:k | aBlock value: (i args at: k)].
    d := i deoptOperand.
    d > 0 ifTrue: [SsaRef valuesInState: (ssa deopts at: (i args at: d) + 1) do: aBlock]
  ]
  "--- cases : vivacité par blocs, intervalles en enveloppe sur l'ordre des blocs, balayage linéaire"
  allocate [
    | n liveIn liveOut gen kill starts ends pos lo hi order active free preds work queued |
    n := blocks size.
    gen := (1 to: n) collect: [:k | SsaValueSet new: defs size].
    kill := (1 to: n) collect: [:k | SsaValueSet new: defs size].
    blocks doWithIndex: [:b :k |
      b params do: [:p | (kill at: k) add: p].
      b instrs do: [:i |
        self usesOf: i do: [:v | ((kill at: k) includes: v) ifFalse: [(gen at: k) add: v]].
        i value notNil ifTrue: [(kill at: k) add: i value]]].
    "vivacité par liste de travail : un bloc n'est revu que si l'entrée d'un successeur a grandi (les
     ensembles ne font que grandir)"
    liveIn := (1 to: n) collect: [:k | (gen at: k) copy].
    liveOut := (1 to: n) collect: [:k | SsaValueSet new: defs size].
    preds := (1 to: n) collect: [:k | OrderedCollection new].
    blocks doWithIndex: [:b :k | b successors do: [:s | (preds at: s + 1) add: k]].
    work := OrderedCollection new. queued := Array new: n withAll: true.
    n to: 1 by: -1 do: [:k | work add: k].
    [work isEmpty] whileFalse: [| k out |
      k := work removeFirst.
      queued at: k put: false.
      out := liveOut at: k.
      (blocks at: k) successors do: [:s | out addAllOf: (liveIn at: s + 1) except: nil].
      ((liveIn at: k) addAllOf: out except: (kill at: k)) ifTrue: [
        (preds at: k) do: [:q | (queued at: q) ifFalse: [queued at: q put: true. work add: q]]]].
    blockLiveIn := liveIn. blockLiveOut := liveOut.
    lo := Array new: defs size. hi := Array new: defs size.
    pos := 0.
    starts := Array new: n. ends := Array new: n.
    blocks doWithIndex: [:b :k |
      starts at: k put: pos.
      b params do: [:p | self extend: p at: pos lo: lo hi: hi].
      b instrs do: [:i |
        pos := pos + 1.
        self usesOf: i do: [:v | self extend: v at: pos lo: lo hi: hi].
        i value notNil ifTrue: [self extend: i value at: pos lo: lo hi: hi]].
      ends at: k put: pos.
      pos := pos + 1].
    1 to: n do: [:k |
      (liveIn at: k) do: [:v | self extend: v at: (starts at: k) lo: lo hi: hi].
      (liveOut at: k) do: [:v | self extend: v at: (ends at: k) lo: lo hi: hi]].
    "une valeur sans lecteur n'a pas de case"
    regOf := Array new: defs size.
    nregs := 0.
    order := ((1 to: defs size) select: [:k | (lo at: k) notNil and: [(hi at: k) > (lo at: k)
      and: [(self rep: k - 1) = (k - 1) and: [(self isRemat: k - 1) not and: [(stacked includes: k - 1) not and: [(fused includes: k - 1) not]]]]]])
      asSortedCollection: [:a :b | (lo at: a) < (lo at: b) or: [(lo at: a) = (lo at: b) and: [a <= b]]].
    active := OrderedCollection new.
    free := OrderedCollection new.
    "(une valeur qui meurt à l'instruction qui en définit une autre lui laisse sa case : l'instruction
     pousse ses opérandes avant de ranger son résultat, et un état de désoptimisation est lu avant)"
    order do: [:k | | r want |
      (active select: [:a | (hi at: a) <= (lo at: k)]) do: [:a | active remove: a. free add: (regOf at: a)].
      want := ((hints at: k - 1 ifAbsent: [#()]) collect: [:v | regOf at: v + 1]) reject: [:x | x isNil].
      r := free detect: [:x | want includes: x] ifNone: [nil].
      r notNil ifTrue: [free remove: r] ifFalse: [
        free isEmpty
          ifTrue: [r := nslots + nregs. nregs := nregs + 1]
          ifFalse: [r := free removeFirst]].
      regOf at: k put: r.
      active add: k].
    nslots + nregs > 250 ifTrue: [^self fail: 'trop de cases']
  ]
  extend: v at: p lo: lo hi: hi [
    ((lo at: v + 1) isNil or: [p < (lo at: v + 1)]) ifTrue: [lo at: v + 1 put: p].
    ((hi at: v + 1) isNil or: [p > (hi at: v + 1)]) ifTrue: [hi at: v + 1 put: p]
  ]
  "case de la valeur (nil : sans lecteur)"
  regOf: v [ ^regOf at: (self rep: v) + 1 ]
  "case qui contient v (argument, ou sa case), pour PUSH_IVAR_OF : sinon une case de travail"
  slotHolding: v [
    | i r |
    r := self rep: v.
    i := defs at: r + 1.
    ((i isKindOf: SsaInstr) and: [i op = 3]) ifTrue: [^(i args at: 1) - 1].
    (self isRemat: r) ifFalse: [^self regOf: r].
    scratch isNil ifTrue: [scratch := nslots + nregs. nregs := nregs + 1].
    self push: r.
    self op: 9 x: scratch.
    self op: 13.
    ^scratch
  ]
  "--- émission"
  op: o [ (StBytecodeReader new lengthOf: o) = 1 ifFalse: [^self fail: 'longueur']. code add: o ]
  op: o x: x [
    (StBytecodeReader new lengthOf: o) = 2 ifFalse: [^self fail: 'longueur'].
    (x between: 0 and: 255) ifFalse: [^self fail: 'opérande hors bornes'].
    code add: o; add: x
  ]
  op: o x: x y: y [
    (StBytecodeReader new lengthOf: o) = 3 ifFalse: [^self fail: 'longueur'].
    ((x between: 0 and: 255) and: [y between: 0 and: 255]) ifFalse: [^self fail: 'opérande hors bornes'].
    code add: o; add: x; add: y
  ]
  jump: o to: k [ code add: o. fixups add: (Array with: code size with: k). code add: 0; add: 0 ]
  lit: x [
    lits doWithIndex: [:l :k | (l == x and: [l class == x class]) ifTrue: [^k - 1]].
    lits add: x.
    lits size > 254 ifTrue: [^self fail: 'trop de littéraux'].
    ^lits size - 1
  ]
  pushLiteral: x [
    x isNil ifTrue: [^self op: 1].
    x == true ifTrue: [^self op: 2].
    x == false ifTrue: [^self op: 3].
    ^self op: 4 x: (self lit: x)
  ]
  push: v [
    | r i |
    r := self rep: v.
    (stackTop notNil and: [stackTop = r]) ifTrue: [stackTop := nil. ^self].
    i := defs at: r + 1.
    (i isKindOf: SsaInstr) ifTrue: [
      (i op = 1 or: [i op = 4]) ifTrue: [^self pushLiteral: (ssa literals at: (i args at: 1) + 1)].
      i op = 2 ifTrue: [^self op: 0].
      i op = 3 ifTrue: [^self op: 5 x: (i args at: 1) - 1]].
    (regOf at: r + 1) isNil ifTrue: [^self fail: 'valeur sans case'].
    ^self op: 5 x: (regOf at: r + 1)
  ]
  "la valeur au sommet devient celle de i (ou disparaît sans lecteur)"
  result: i [
    | r |
    (stacked includes: i value) ifTrue: [stackTop := i value. ^self].
    r := regOf at: i value + 1.
    r notNil ifTrue: [self op: 9 x: r].
    self op: 13
  ]
  source: v [
    | r i |
    r := self rep: v.
    i := defs at: r + 1.
    (i isKindOf: SsaInstr) ifTrue: [
      (i op = 1 or: [i op = 4]) ifTrue: [^Array with: #const with: (ssa literals at: (i args at: 1) + 1)].
      i op = 2 ifTrue: [^#self].
      i op = 3 ifTrue: [^Array with: #slot with: (i args at: 1) - 1]].
    ^Array with: #slot with: (regOf at: r + 1)
  ]
  "point de désoptimisation de l'état d ; -1 (valeur rendue par l'envoi) : premier élément de pile"
  point: d [
    ^DeoptPoint frames: ((ssa deopts at: d + 1) collect: [:f |
      DeoptFrame method: (f at: 1) pc: (f at: 2) receiver: (self refSource: (f at: 3))
        slots: ((1 to: (f at: 4) size) collect: [:k | | v |
          v := (f at: 4) at: k.
          v isNil ifTrue: [Array with: #slot with: k - 1] ifFalse: [self refSource: v]])
        stack: ((f at: 5) collect: [:v | v = -1 ifTrue: [#(#stack 0)] ifFalse: [self refSource: v]])
        outer: (f size = 6 ifTrue: [f at: 6] ifFalse: [nil])])
  ]
  "source de DeoptFrame d'une référence d'état"
  refSource: r [
    | kind |
    (SsaRef isValue: r) ifTrue: [^self source: r].
    kind := SsaRef kindOf: r.
    kind == #aslot ifTrue: [^Array with: #slot with: (r at: 2)].
    kind == #closure ifTrue: [^r].
    kind == #object ifTrue: [^{#object. r at: 2. r at: 3. (r at: 4) collect: [:x | self refSource: x]}].
    ^self fail: 'référence d''état'
  ]
  deopt: d [
    self op: 32.
    self op: 4 x: (self lit: (self point: d)).
    self op: 15 x: (self lit: #deoptimize:) y: 1
  ]
  "SEND_ARITH, SEND_SPECIAL ou SEND, comme le compilateur"
  send: sel argc: n super: aBoolean [
    | k |
    aBoolean ifTrue: [^self op: 16 x: (self lit: sel) y: n].
    k := n = 1 ifTrue: [StAssembler arithIndexOf: sel] ifFalse: [-1].
    k >= 0 ifTrue: [^self op: 26 x: (self lit: sel) y: k].
    (StAssembler isSpecial: sel) ifTrue: [^self op: 28 x: (self lit: sel) y: n].
    ^self op: 15 x: (self lit: sel) y: n
  ]
  "TEST_CLASS laisse la valeur et empile le booléen : la valeur est retirée sur les deux chemins (la
   désoptimisation ne revient pas, son résultat tient la place de la valeur)"
  guard: v class: aClass deopt: d [
    | skip |
    self push: v.
    self op: 29 x: (self lit: aClass).
    code add: 22. skip := code size. code add: 0; add: 0.
    self op: 13.
    self deopt: d.
    self patch: skip to: code size.
    self op: 13
  ]
  patch: k to: pc [ code at: k + 1 put: (pc bitAnd: 255). code at: k + 2 put: (pc bitShift: -8) ]
  "blocs dans l'ordre postfixe inverse depuis l'entrée (non atteints : omis) : seules les arêtes des
   boucles remontent, comme dans le code du compilateur (le JIT de l'étage 2 prend tout saut arrière
   pour une boucle)"
  layout [
    | seen out work |
    seen := Set with: 0. out := OrderedCollection new.
    work := OrderedCollection with: (Array with: 0 with: 0).
    [work isEmpty] whileFalse: [| top succ |
      top := work last.
      succ := (blocks at: (top at: 1) + 1) successors.
      (top at: 2) < succ size
        ifTrue: [| s |
          top at: 2 put: (top at: 2) + 1.
          "le premier suivant en dernier : il suit son bloc (repli sans saut)"
          s := succ at: succ size + 1 - (top at: 2).
          (seen includes: s) ifFalse: [seen add: s. work add: (Array with: s with: 0)]]
        ifFalse: [out addFirst: (top at: 1). work removeLast]].
    ^out
  ]
  emitAll [
    | order |
    starts := IdentityDictionary new.
    resumes := IdentityDictionary new.
    code := OrderedCollection new.
    lits := OrderedCollection new.
    fixups := OrderedCollection new.
    map := DeoptMap new.
    origins := OrderedCollection new.
    scopes := OrderedCollection with: (Array with: method with: -1 with: 0).
    scopeIds := Dictionary new.
    labels := Array new: blocks size.
    order := self layout.
    order doWithIndex: [:b :n | | next |
      next := n < order size ifTrue: [order at: n + 1] ifFalse: [-1].
      labels at: b + 1 put: code size.
      (blocks at: b + 1) instrs do: [:i | self emit: i next: next]]
  ]
  "pour le profileur (carte : origins, scopes) : les cadres d'un état de désoptimisation, de la méthode
   optimisée à la plus intérieure, donnent la chaîne des portées inlinées ; une entrée au début de
   chaque instruction qui en porte un (les instructions sans état restent à la portée d'avant)"
  origin: frames [
    | s |
    s := 0.
    2 to: frames size do: [:k | | f key |
      f := frames at: k.
      key := Array with: s with: ((frames at: k - 1) at: 2) with: (f at: 1).
      s := scopeIds at: key ifAbsent: [
        scopes add: (Array with: (f at: 1) with: s with: ((frames at: k - 1) at: 2)).
        scopeIds at: key put: scopes size - 1]].
    (origins notEmpty and: [(origins at: origins size - 2) = code size]) ifTrue: [origins removeLast: 3].
    origins add: code size; add: s; add: (frames last at: 2)
  ]
  "next : bloc qui suit dans la disposition (repli sans saut)"
  emit: i next: k [
    | op a |
    op := i op. a := i args.
    i deoptOperand > 0 ifTrue: [self origin: (ssa deopts at: (a at: i deoptOperand) + 1)].
    (stackTop notNil and: [(self emitsNothing: i) not and: [(self firstPushOf: i) ~= stackTop]])
      ifTrue: [^self fail: 'valeur laissée sur la pile'].
    starts at: i put: (Array with: code size with: stackTop).
    self emitOne: i next: k
  ]
  emitOne: i next: k [
    | op a |
    op := i op. a := i args.
    (#(1 2 3 4 9 10 22 23) includes: op) ifTrue: [^self].
    (op = 5 or: [op = 40]) ifTrue: [
      self push: (a at: 3).
      4 to: a size - 1 do: [:n | self push: (a at: n)].
      self send: (ssa literals at: (a at: 1) + 1) argc: (a at: 2) super: op = 40.
      map at: code size put: (self point: a last).
      resumes at: i put: code size.
      ^self result: i].
    op = 7 ifTrue: [^self guard: (a at: 1) class: (ssa literals at: (a at: 2) + 1) deopt: (a at: 3)].
    op = 8 ifTrue: [^self guard: (a at: 1) class: SmallInteger deopt: (a at: 2)].
    "(accès indexé : l'envoi lui-même ; le code natif le sert en ligne, et y reprend sinon)"
    (op between: 45 and: 47) ifTrue: [
      2 to: a size - 1 do: [:n | self push: (a at: n)].
      self send: (ssa literals at: (a at: 1) + 1) argc: op - 45 super: false.
      map at: code size put: (self point: a last).
      ^op = 47 ifTrue: [self op: 13] ifFalse: [self result: i]].
    "(allocation : l'envoi lui-même, que le code natif sert en ligne)"
    op = 48 ifTrue: [
      self push: (a at: 3).
      self send: (ssa literals at: (a at: 1) + 1) argc: 0 super: false.
      map at: code size put: (self point: a last).
      ^self result: i].
    op = 6 ifTrue: [| yes end |
      (fused includes: i value) ifTrue: [^self].
      self push: (a at: 1). self op: 29 x: (self lit: (ssa literals at: (a at: 2) + 1)).
      code add: 22. yes := code size. code add: 0; add: 0.
      self op: 13. self op: 3.
      code add: 20. end := code size. code add: 0; add: 0.
      self patch: yes to: code size.
      self op: 13. self op: 2.
      self patch: end to: code size.
      ^self result: i].
    op = 35 ifTrue: [
      self op: 32.
      self op: 15 x: (self lit: #deoptimizeUncommon) y: 0.
      map at: code size put: (self point: (a at: 1)).
      ^self op: 17].
    op = 21 ifTrue: [| skip skip2 |
      (fused includes: i value) ifTrue: [^self].
      self push: (a at: 1). self op: 29 x: (self lit: True).
      code add: 22. skip := code size. code add: 0; add: 0.
      self op: 29 x: (self lit: False).
      code add: 22. skip2 := code size. code add: 0; add: 0.
      self op: 13.
      self deopt: (a at: 2).
      self patch: skip to: code size. self patch: skip2 to: code size.
      ^self op: 13].
    op = 11 ifTrue: [| t |
      ((self isRemat: (a at: 1)) and: [((defs at: (self rep: (a at: 1)) + 1) op) = 2])
        ifTrue: [self op: 6 x: (a at: 2)]
        ifFalse: [t := self slotHolding: (a at: 1). self op: 30 x: t y: (a at: 2)].
      ^self result: i].
    op = 12 ifTrue: [| t |
      ((self isRemat: (a at: 1)) and: [((defs at: (self rep: (a at: 1)) + 1) op) = 2])
        ifTrue: [self push: (a at: 3). self op: 10 x: (a at: 2)]
        ifFalse: [t := self slotHolding: (a at: 1). self push: (a at: 3). self op: 31 x: t y: (a at: 2)].
      ^self op: 13].
    (op between: 13 and: 18) ifTrue: [| sel |
      sel := #(#+ #- #* #< #<= #=) at: op - 12.
      self push: (a at: 1). self push: (a at: 2).
      self op: 33 x: (self lit: sel) y: (StAssembler arithIndexOf: sel).
      ^self result: i].
    op = 20 ifTrue: [
      self push: (a at: 1). self push: (a at: 2).
      self op: 26 x: (self lit: #==) y: (StAssembler arithIndexOf: #==).
      ^self result: i].
    op = 24 ifTrue: [self op: 5 x: (a at: 1). ^self result: i].
    op = 25 ifTrue: [self push: (a at: 2). self op: 9 x: (a at: 1). ^self op: 13].
    op = 26 ifTrue: [self op: 6 x: (a at: 1). ^self result: i].
    op = 27 ifTrue: [self push: (a at: 2). self op: 10 x: (a at: 1). ^self op: 13].
    op = 28 ifTrue: [self op: 7 x: (self lit: (ssa literals at: (a at: 1) + 1)). ^self result: i].
    op = 29 ifTrue: [self push: (a at: 2). self op: 11 x: (self lit: (ssa literals at: (a at: 1) + 1)). ^self op: 13].
    op = 41 ifTrue: [self op: 23 x: (self lit: (ssa literals at: (a at: 1) + 1)). ^self result: i].
    op = 30 ifTrue: [^self jump: a next: k].
    op = 31 ifTrue: [| c |
      c := defs at: (a at: 1) + 1.
      "test de classe fusionné : TEST_CLASS laisse la valeur, retirée sur chaque arête"
      ((c isKindOf: SsaInstr) and: [c op = 6 and: [fused includes: c value]]) ifTrue: [| no |
        self push: (c args at: 1).
        self op: 29 x: (self lit: (ssa literals at: (c args at: 2) + 1)).
        code add: 21. no := code size. code add: 0; add: 0.
        self op: 13.
        self jump: 20 to: (a at: 2).
        self patch: no to: code size.
        self op: 13.
        (a at: 3) = k ifFalse: [self jump: 20 to: (a at: 3)].
        ^self].
      ((c isKindOf: SsaInstr) and: [fused includes: c value])
        ifTrue: [self push: (c args at: 1)]
        ifFalse: [self push: (a at: 1)].
      (a at: 3) = k
        ifTrue: [self jump: 22 to: (a at: 2)]
        ifFalse: [self jump: 21 to: (a at: 3). (a at: 2) = k ifFalse: [self jump: 20 to: (a at: 2)]].
      ^self].
    op = 32 ifTrue: [
      ((self isRemat: (a at: 1)) and: [((defs at: (self rep: (a at: 1)) + 1) op) = 2]) ifTrue: [^self op: 18].
      self push: (a at: 1).
      ^self op: 17].
    op = 33 ifTrue: [self deopt: (a at: 1). ^self op: 17].
    ^self fail: 'opération ' , (SsaVerifier nameOf: op)
  ]
  "copie parallèle des arguments dans les paramètres du bloc t, par la pile, puis le saut"
  jump: a next: k [
    | t moves |
    t := blocks at: (a at: 1) + 1.
    moves := OrderedCollection new.
    t params doWithIndex: [:p :n | | r src |
      r := regOf at: p + 1.
      src := a at: 2 + n.
      (r notNil and: [((self isRemat: src) not and: [(self regOf: src) = r]) not]) ifTrue: [moves add: (Array with: r with: src)]].
    moves do: [:m | self push: (m at: 2)].
    moves reverseDo: [:m | self op: 9 x: (m at: 1). self op: 13].
    (a at: 1) = k ifFalse: [self jump: 20 to: (a at: 1)]
  ]
  "--- placement (étape 3, #432) : ce que la traduction de l'IR en code de la VM lit de la version
   abaissée, rangé dans la SsaMethod (SsaPlacement)"
  placement [
    | n ord vals ins |
    n := 0.
    blocks do: [:b | n := n + b instrs size].
    ins := Array new: n.
    ord := 0.
    blocks do: [:b | b instrs do: [:i | ord := ord + 1. ins at: ord put: i]].
    vals := (1 to: defs size) collect: [:k | | r | r := regOf at: k. r isNil ifTrue: [-1] ifFalse: [r]].
    ^SsaPlacement new
      setFrame: nslots + nregs
      slots: vals
      reps: ((1 to: defs size) collect: [:k | self rep: k - 1])
      labels: ((1 to: blocks size) collect: [:k | | l | l := labels at: k. l isNil ifTrue: [-1] ifFalse: [l]])
      liveIn: ((1 to: blocks size) collect: [:k | | b |
        b := blocks at: k.
        "(vivants avant la première instruction, pour la traduction : paramètres du bloc compris, qu'une
          entrée depuis l'interpréteur relit dans leurs cases)"
        b instrs isEmpty
          ifTrue: [self vmArray: (blockLiveIn at: k)]
          ifFalse: [self vmArray: (((self vmLiveOf: k) at: 1) at: 1)]])
      starts: (ins collect: [:i | (starts at: i ifAbsent: [#(-1)]) at: 1])
      tops: (ins collect: [:i | | t | t := (starts at: i ifAbsent: [#(-1 nil)]) at: 2. t isNil ifTrue: [-1] ifFalse: [self rep: t]])
      resumes: (ins collect: [:i | resumes at: i ifAbsent: [-1]])
      lives: self vmLives
      literals: self vmLiterals;
      yourself
  ]
  vmArray: aSet [ | r | r := OrderedCollection new. aSet do: [:v | r add: v]. ^r asArray ]
  "vivants de chaque instruction, dans l'ordre de l'IR : après elle pour un envoi (sans son résultat),
   avant elle sinon"
  vmLives [
    | r |
    r := OrderedCollection new.
    blocks doWithIndex: [:b :k | | lv |
      lv := self vmLiveOf: k.
      b instrs doWithIndex: [:i :j |
        r add: ((i op = 5 or: [i op = 40])
          ifTrue: [self vmArray: (((lv at: 2) at: j) reject: [:v | v = (self rep: i value)])]
          ifFalse: [self vmArray: ((lv at: 1) at: j)])]].
    ^r asArray
  ]
  "indice dans la version de chaque littéral de l'IR qu'un objet immédiat ne remplace pas (-1 sinon)"
  vmLiterals [
    | used |
    used := Set new.
    blocks do: [:b | b instrs do: [:i | | op a |
      op := i op. a := i args.
      (#(1 4 5 28 29 40) includes: op) ifTrue: [used add: (a at: 1)].
      (op = 6 or: [op = 7]) ifTrue: [used add: (a at: 2)]]].
    ^(1 to: ssa literals size) collect: [:k | | x |
      x := ssa literals at: k.
      ((used includes: k - 1) and: [(x isNil or: [x == true or: [x == false or: [x class == SmallInteger]]]) not])
        ifTrue: [self lit: x] ifFalse: [-1]]
  ]
  "vivacité de la traduction du bloc k, calculée une fois"
  vmLiveOf: k [
    vmLive isNil ifTrue: [vmLive := Array new: blocks size].
    ^(vmLive at: k) ifNil: [vmLive at: k put: (self vmComputeLiveOf: k)]
  ]
  vmComputeLiveOf: k [
    | b live before after |
    b := blocks at: k.
    live := (blockLiveOut at: k) copy.
    before := Array new: b instrs size. after := Array new: b instrs size.
    b instrs size to: 1 by: -1 do: [:j | | i |
      i := b instrs at: j.
      after at: j put: live copy.
      i value notNil ifTrue: [live remove: (self rep: i value) ifAbsent: [nil]].
      self usesOf: i do: [:v | live add: v].
      "(un TOBOOL fusionné à son saut n'a pas d'usage en bytecodes, mais la traduction teste son opérande
        et peut rendre la main là : l'opérande doit alors être dans sa case)"
      i op = 21 ifTrue: [live add: (self rep: (i args at: 1))].
      "(LOOPCHECK n'a pas d'usage en bytecodes, mais la traduction rend la main avec les valeurs du saut)"
      before at: j put: live copy].
    ^Array with: before with: after
  ]
  build [
    | cm bytes reader depth |
    code size > 65535 ifTrue: [^self fail: 'code trop long'].
    fixups do: [:f | self patch: (f at: 1) to: (labels at: (f at: 2) + 1)].
    map setOrigins: origins asArray scopes: scopes asArray.
    ssa setPlacement: self placement.
    SsaPlan new setSsa: ssa; plan.
    map setSsaMethod: ssa.
    lits add: map.
    bytes := ByteArray new: code size.
    code doWithIndex: [:x :k | bytes at: k put: x].
    cm := CompiledMethod basicNew.
    cm instVarAt: 1 put: method numArgs.
    cm instVarAt: 2 put: nslots + nregs - method numArgs.
    cm instVarAt: 4 put: lits asArray.
    cm instVarAt: 5 put: bytes.
    cm instVarAt: 6 put: method selector.
    cm instVarAt: 7 put: method methodClass.
    cm instVarAt: 8 put: 0.
    reader := StBytecodeReader on: cm.
    depth := 0.
    reader instructions do: [:i | | d |
      d := reader depthAt: (i at: 1).
      d notNil ifTrue: [depth := depth max: (d max: d + (i at: 5))]].
    "le cadre d'origine doit tenir dans l'activation"
    depth := depth max: method numTemps + (method instVarAt: 3) - (nslots + nregs - method numArgs).
    "deux cases de réserve, comme le compilateur (le vérificateur borne la pile à stack - 2)"
    cm instVarAt: 3 put: depth + 2.
    ^cm
  ]
]

"écriture d'une IR (à la main pour les tests ; par l'optimiseur à l'étape 1) : chaque méthode qui
 produit une valeur rend son numéro"
Object subclass: SsaBuilder [
  | method blocks current literals deopts next layout |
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
  layout: aMethod [ layout := aMethod ]
  "disposition propre (nil : celle de la méthode) et méthode traduite"
  layout [ ^layout ]
  method [ ^method ]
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
  isClass: v class: aClass [ ^self emit: 6 args: (Array with: v with: (self lit: aClass)) value: true ]
  deoptUncommon: d [ ^self emit: 35 args: (Array with: d) value: false ]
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
  loopCheck: d [ ^self emit: 23 args: (Array with: d) value: false ]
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
  "octets de l'IR (format de SsaMethod) ; opérandes u8 : ARG, nombre d'arguments, indice de champ"
  bytes [
    | s |
    s := OrderedCollection new.
    s add: 16r53; add: SsaMethod version.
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
  "(épique #467, étape 0) les blocs d'une IR vérifiée, à transformer puis réécrire (code) : mêmes
   littéraux (identité gardée : les associations de validité), mêmes états, même disposition"
  loadFrom: aSsaMethod [
    method := aSsaMethod method.
    layout := aSsaMethod layout == aSsaMethod method ifTrue: [nil] ifFalse: [aSsaMethod layout].
    literals := OrderedCollection withAll: aSsaMethod literals.
    deopts := OrderedCollection withAll: aSsaMethod deopts.
    next := 0.
    blocks := OrderedCollection new.
    aSsaMethod blocks do: [:b |
      next := next + b params size.
      blocks add: (Array
        with: b params copy
        with: (b types collect: [:t | t + 1])
        with: (b instrs collect: [:i |
          i value notNil ifTrue: [next := next + 1].
          Array with: i op with: i args copy with: i value notNil with: i value]) asOrderedCollection)].
    current := nil
  ]
  "blocs : Array de #(paramètres types instructions) ; une instruction : #(op args produitUneValeur
   valeur) (passes de SsaOptimizer)"
  blocks [ ^blocks ]
  literals [ ^literals ]
  deopts [ ^deopts ]
  valueCount [ ^next ]
  "numéro d'une valeur nouvelle (instruction créée par une passe)"
  newValue [ next := next + 1. ^next - 1 ]
  deopts: aCollection [ deopts := aCollection asOrderedCollection ]
  blocks: aCollection [ blocks := aCollection asOrderedCollection ]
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
        (SsaInstr valueOperands: (i at: 1) size: a size) do: [:x | a at: x put: (map at: (a at: x))].
        i at: 2 put: a]].
    "(une valeur jamais créée devient une référence que le vérificateur refuse)"
    deopts := deopts collect: [:fs | SsaRef mapState: fs with: [:v | map at: v ifAbsent: [-2]]].
    next := k
  ]
  "paramètres triviaux : un paramètre qui reçoit de chaque saut la même valeur (ou lui-même) est
   remplacé par elle ; jusqu'à un point fixe (minimal à la Braun et al.)"
  simplifyParams [
    | repl incoming resolve users work queued blockOf posOf ok |
    "(tout est indexé par numéro de valeur, de 0 à next - 1 : des tableaux, pas de dictionnaires)"
    repl := Array new: next.
    resolve := nil.
    resolve := [:v | | x y |
      x := v.
      [(y := repl at: x + 1) notNil] whileTrue: [x := y].
      (x ~= v and: [(repl at: v + 1) ~= x]) ifTrue: [repl at: v + 1 put: x].
      x].
    incoming := (1 to: blocks size) collect: [:k | OrderedCollection new].
    blocks do: [:b | (b at: 3) do: [:i | (i at: 1) = 30 ifTrue: [(incoming at: ((i at: 2) at: 1) + 1) add: i]]].
    "(un bloc qu'un saut atteint avec un autre nombre d'arguments reste tel quel : IR fausse écrite pour
     éprouver le vérificateur, qui la refusera)"
    ok := (1 to: blocks size) collect: [:k | | b |
      b := blocks at: k.
      (incoming at: k) notEmpty and: [(incoming at: k) allSatisfy: [:j | ((j at: 2) at: 2) = (b at: 1) size]]].
    "paramètre -> son bloc et sa place ; valeur -> paramètres qui la reçoivent : quand un paramètre est
     remplacé, seuls ceux-là sont revus (liste de travail)"
    blockOf := Array new: next. posOf := Array new: next. users := Array new: next.
    work := OrderedCollection new.
    queued := Array new: next withAll: false.
    blocks doWithIndex: [:b :k | (ok at: k) ifTrue: [
      (b at: 1) doWithIndex: [:q :n |
        blockOf at: q + 1 put: k. posOf at: q + 1 put: n.
        work add: q. queued at: q + 1 put: true.
        (incoming at: k) do: [:j | | a |
          a := (j at: 2) at: 2 + n.
          ((users at: a + 1) ifNil: [users at: a + 1 put: OrderedCollection new]) add: q]]]].
    [work isEmpty] whileFalse: [| q w many |
      q := work removeFirst.
      queued at: q + 1 put: false.
      (repl at: q + 1) isNil ifTrue: [
        w := nil. many := false.
        (incoming at: (blockOf at: q + 1)) do: [:j | | v |
          many ifFalse: [
            v := resolve value: ((j at: 2) at: 2 + (posOf at: q + 1)).
            v = q ifFalse: [w isNil ifTrue: [w := v] ifFalse: [w = v ifFalse: [many := true]]]]].
        (many not and: [w notNil]) ifTrue: [| us |
          repl at: q + 1 put: w.
          us := users at: q + 1.
          us isNil ifFalse: [
            us do: [:u | (queued at: u + 1) ifFalse: [queued at: u + 1 put: true. work add: u]].
            ((users at: w + 1) ifNil: [users at: w + 1 put: OrderedCollection new]) addAll: us]]]].
    (repl allSatisfy: [:x | x isNil]) ifTrue: [^self].
    blocks doWithIndex: [:b :k | | keep |
      keep := (ok at: k)
        ifTrue: [(1 to: (b at: 1) size) select: [:n | (repl at: ((b at: 1) at: n) + 1) isNil]]
        ifFalse: [nil].
      (keep notNil and: [keep size < (b at: 1) size]) ifTrue: [
        b at: 1 put: (keep collect: [:n | (b at: 1) at: n]) asArray.
        b at: 2 put: (keep collect: [:n | (b at: 2) at: n]) asArray.
        (incoming at: k) do: [:j | | args |
          args := (keep collect: [:n | (j at: 2) at: 2 + n]) asArray.
          j at: 2 put: (Array with: ((j at: 2) at: 1) with: args size) , args]]].
    blocks do: [:b | (b at: 3) do: [:i | | a |
      a := (i at: 2) copy.
      (SsaInstr valueOperands: (i at: 1) size: a size) do: [:x | a at: x put: (resolve value: (a at: x))].
      i at: 2 put: a]].
    deopts := deopts collect: [:fs | SsaRef mapState: fs with: [:v | resolve value: v]]
  ]
  code [
    | c |
    self simplifyParams.
    self renumber.
    c := SsaMethod method: method code: self bytes literals: literals asArray deopts: deopts asArray.
    layout notNil ifTrue: [c setLayout: layout].
    ^c
  ]
]

"passes d'optimisation de l'IR SSA (épique #467) : une IR vérifiée est rechargée dans un SsaBuilder
 (loadFrom:), chaque passe transforme ses blocs, puis l'IR est réécrite (paramètres triviaux retirés,
 renumérotée) et revérifiée par le juge ; une passe qui échoue, ou une IR que le juge refuse, rend
 l'IR d'entrée (raison #irOptRefused). Oracle : SsaInterpreter, même résultat avant et après"
Object subclass: SsaOptimizer [
  | builder deps |
  "sélecteurs des passes, dans l'ordre (étapes suivantes de l'épique)"
  SsaOptimizer class >> passes [ ^#(#fold #promoteInts #indexArrays #inlineAllocations #fold #hoistInvariants #numberValues #fold #narrowRanges #fold) ]
  SsaOptimizer class >> optimize: aSsaMethod [ ^self optimize: aSsaMethod passes: self passes ]
  SsaOptimizer class >> optimize: aSsaMethod passes: anArray [
    | out |
    out := [self new setSsa: aSsaMethod; run: anArray] on: Error do: [:e | nil].
    out isNil ifTrue: [Optimizer noteReason: #irOptRefused. ^aSsaMethod].
    ^out
  ]
  setSsa: aSsaMethod [ builder := SsaBuilder new loadFrom: aSsaMethod. deps := aSsaMethod dependencies asArray ]
  "--- entiers prouvés (épique #467) : paramètres de blocs entiers, envois arithmétiques convertis"
  "deux tours : paramètres dont toutes les valeurs d'entrée sont des entiers passés en entiers, puis
   envois arithmétiques à chemin rapide (+ - * < <= > >= =) dont un opérande est un entier : l'autre
   est gardé s'il est un argument ou défini dans le bloc d'entrée, l'état refait l'envoi dans la méthode
   d'origine (débordement, garde qui échoue)"
  promoteInts [
    | any |
    any := false.
    2 timesRepeat: [
      (self promoteParams) ifTrue: [any := true].
      (self convertArith) ifTrue: [any := true].
      self foldConstants].
    ^any
  ]
  "définitions : valeur -> instruction (paramètre : #(#param bloc indice))"
  definitions [
    | defs |
    defs := Dictionary new.
    builder blocks doWithIndex: [:b :k |
      (b at: 1) doWithIndex: [:p :j | defs at: p put: (Array with: #param with: k with: j)].
      (b at: 3) do: [:i | (i at: 4) notNil ifTrue: [defs at: (i at: 4) put: i]]].
    ^defs
  ]
  "valeur de type entier (paramètre entier, intk, opération entière, unbox)"
  isIntTyped: v defs: defs [
    | d |
    d := defs at: v ifAbsent: [^false].
    (d at: 1) == #param ifTrue: [^(((builder blocks at: (d at: 2)) at: 2) at: (d at: 3)) = 2].
    ^#(4 9 13 14 15 45) includes: (d at: 1)
  ]
  "objet entier prouvé : box d'un entier, constante SmallInteger"
  isIntObject: v defs: defs [
    | d |
    d := defs at: v ifAbsent: [^false].
    (d at: 1) == #param ifTrue: [^false].
    (d at: 1) = 10 ifTrue: [^true].
    ^(d at: 1) = 1 and: [(builder literals at: ((d at: 2) at: 1) + 1) class == SmallInteger]
  ]
  promoteParams [
    | defs cands changed incoming any boxes repl |
    defs := self definitions.
    cands := Set new.
    builder blocks doWithIndex: [:b :k | k > 1 ifTrue: [(b at: 1) doWithIndex: [:p :j | ((b at: 2) at: j) = 1 ifTrue: [cands add: p]]]].
    cands isEmpty ifTrue: [^false].
    "arguments de saut par paramètre"
    incoming := Dictionary new.
    builder blocks do: [:b | | t |
      t := (b at: 3) last.
      (t at: 1) = 30 ifTrue: [| ps |
        ps := (builder blocks at: ((t at: 2) at: 1) + 1) at: 1.
        1 to: ((t at: 2) at: 2) do: [:j | (incoming at: (ps at: j) ifAbsentPut: [OrderedCollection new]) add: ((t at: 2) at: 2 + j)]]].
    changed := true.
    [changed] whileTrue: [
      changed := false.
      cands copy do: [:p |
        ((incoming at: p ifAbsent: [#()]) allSatisfy: [:w | (cands includes: w) or: [self isIntObject: w defs: defs]])
          ifFalse: [cands remove: p. changed := true]]].
    cands := cands select: [:p | (incoming at: p ifAbsent: [#()]) notEmpty].
    cands isEmpty ifTrue: [^false].
    "usages objets du paramètre : la valeur boxée, posée en tête de son bloc"
    boxes := Dictionary new.
    cands do: [:p | boxes at: p put: builder newValue].
    self replace: boxes.
    builder blocks do: [:b | | first |
      first := OrderedCollection new.
      (b at: 1) doWithIndex: [:p :j | (cands includes: p) ifTrue: [
        (b at: 2) at: j put: 2.
        first add: (Array with: 10 with: (Array with: p) with: true with: (boxes at: p))]].
      first isEmpty ifFalse: [b at: 3 put: (first , (b at: 3)) asOrderedCollection]].
    "arguments des sauts vers un paramètre entier : l'entier"
    defs := self definitions.
    builder blocks do: [:b | | t a ps pre |
      t := (b at: 3) last.
      (t at: 1) = 30 ifTrue: [
        a := (t at: 2) copy.
        ps := (builder blocks at: (a at: 1) + 1) at: 1.
        pre := OrderedCollection new.
        1 to: (a at: 2) do: [:j | (cands includes: (ps at: j)) ifTrue: [| w d |
          w := a at: 2 + j.
          d := defs at: w.
          (d at: 1) = 10
            ifTrue: [a at: 2 + j put: ((d at: 2) at: 1)]
            ifFalse: [| v |
              v := builder newValue.
              pre add: (Array with: 4 with: (Array with: (d at: 2) first) with: true with: v).
              a at: 2 + j put: v]]].
        t at: 2 put: a.
        pre isEmpty ifFalse: [b at: 3 put: (((b at: 3) copyFrom: 1 to: (b at: 3) size - 1) , pre , (Array with: t)) asOrderedCollection]]].
    ^true
  ]
  "état qui refait l'envoi : celui de l'envoi (résultat attendu, -1), le cadre de l'envoi ramené au pc
   du SEND_ARITH, receveur et argument à la place du résultat ; nil sinon"
  reexecOf: d recv: r arg: w selector: sel [
    | frames inner |
    frames := builder deopts at: d + 1.
    inner := frames select: [:f | (f at: 5) notEmpty and: [(f at: 5) last = -1]].
    inner size = 1 ifFalse: [^nil].
    inner := inner first.
    ((inner at: 2) >= 3 and: [| bc m | m := inner at: 1. bc := m bytecodes.
      (inner at: 2) <= bc size and: [(bc at: (inner at: 2) - 2) = 26 and: [(m literals at: (bc at: (inner at: 2) - 1) + 1) == sel]]]) ifFalse: [^nil].
    builder deopts add: (frames collect: [:f | | g |
      g := f copy.
      f == inner ifTrue: [
        g at: 2 put: (f at: 2) - 3.
        g at: 5 put: ((f at: 5) copyFrom: 1 to: (f at: 5) size - 1) , (Array with: r with: w)].
      g]).
    ^builder deopts size - 1
  ]
  convertArith [
    | defs any |
    defs := self definitions.
    any := false.
    builder blocks doWithIndex: [:b :bk | | out |
      out := OrderedCollection new.
      (b at: 3) do: [:i | | done |
        done := false.
        ((i at: 1) = 5 and: [((i at: 2) at: 2) = 1]) ifTrue: [| a sel k r w ir iw d guardable |
          a := i at: 2.
          sel := builder literals at: (a at: 1) + 1.
          k := #(#+ #- #* #< #<= #> #>= #=) indexOf: sel.
          r := a at: 3. w := a at: 4.
          guardable := [:v | | dv |
            dv := defs at: v ifAbsent: [nil].
            dv isNil
              ifTrue: [false]
              ifFalse: [(dv at: 1) == #param
                ifTrue: [(dv at: 2) = 1]
                ifFalse: [(dv at: 1) = 3 or: [((builder blocks at: 1) at: 3) includes: dv]]]].
          ir := (self isIntTyped: r defs: defs) or: [self isIntObject: r defs: defs].
          iw := (self isIntTyped: w defs: defs) or: [self isIntObject: w defs: defs].
          (k > 0 and: [(ir or: [iw]) and: [(ir or: [guardable value: r]) and: [(iw or: [guardable value: w])
              and: [(d := self reexecOf: (a at: 5) recv: r arg: w selector: sel) notNil]]]]) ifTrue: [| ur uw c |
            ur := self intOf: r defs: defs deopt: d into: out.
            uw := self intOf: w defs: defs deopt: d into: out.
            k <= 3
              ifTrue: [| v |
                v := builder newValue.
                out add: (Array with: 12 + k with: (Array with: ur with: uw with: d) with: true with: v).
                out add: (Array with: 10 with: (Array with: v) with: true with: (i at: 4))]
              ifFalse: [
                c := builder newValue.
                out add: (k = 4 ifTrue: [Array with: 16 with: (Array with: ur with: uw) with: true with: c] ifFalse: [
                  k = 5 ifTrue: [Array with: 17 with: (Array with: ur with: uw) with: true with: c] ifFalse: [
                  k = 6 ifTrue: [Array with: 16 with: (Array with: uw with: ur) with: true with: c] ifFalse: [
                  k = 7 ifTrue: [Array with: 17 with: (Array with: uw with: ur) with: true with: c] ifFalse: [
                  Array with: 18 with: (Array with: ur with: uw) with: true with: c]]]]).
                out add: (Array with: 22 with: (Array with: c) with: true with: (i at: 4))].
            done := true.
            any := true]].
        done ifFalse: [out add: i]].
      b at: 3 put: out].
    ^any
  ]
  "entier de la valeur v : elle-même (type entier), l'entier d'un box, intk d'une constante, sinon
   garde d'entier et unbox (instructions ajoutées à out)"
  intOf: v defs: defs deopt: d into: out [
    | dv n |
    (self isIntTyped: v defs: defs) ifTrue: [^v].
    dv := defs at: v.
    ((dv at: 1) ~~ #param and: [(dv at: 1) = 10]) ifTrue: [^(dv at: 2) at: 1].
    n := builder newValue.
    ((dv at: 1) ~~ #param and: [(dv at: 1) = 1]) ifTrue: [
      out add: (Array with: 4 with: (Array with: ((dv at: 2) at: 1)) with: true with: n).
      ^n].
    out add: (Array with: 8 with: (Array with: v with: d) with: false with: nil).
    out add: (Array with: 9 with: (Array with: v) with: true with: n).
    ^n
  ]
  "--- #473 : accès indexés"
  "primitive (22 basicSize, 23 basicAt:, 24 basicAt:put:) qu'un envoi de sel à une instance de aClass
   atteint par la recherche, directement ou par des renvois ^self autre args (comme SEND_SPECIAL) ; 0 sinon"
  SsaOptimizer class >> indexedPrimitiveOf: sel in: aClass [
    | s |
    s := sel.
    4 timesRepeat: [| owner m bc n |
      owner := aClass whichClassIncludesSelector: s.
      owner isNil ifTrue: [^0].
      m := owner >> s.
      m primitive > 0 ifTrue: [^m primitive].
      n := s numArgs.
      bc := m bytecodes.
      (bc size = (6 + (2 * n)) and: [(bc at: 1) = 0 and: [(bc at: 2 + (2 * n)) = 28 and: [(bc at: 4 + (2 * n)) = n
        and: [(bc at: 5 + (2 * n)) = 17 and: [(1 to: n) allSatisfy: [:j | (bc at: 2 * j) = 5 and: [(bc at: (2 * j) + 1) = (j - 1)]]]]]]])
        ifFalse: [^0].
      s := m literals at: (bc at: 3 + (2 * n)) + 1.
      (s isSymbol and: [s numArgs = n]) ifFalse: [^0]].
    ^0
  ]
  "un envoi de size, basicSize, at:, basicAt:, at:put:, basicAt:put: devient un test de classe : pour un
   Array (le sélecteur y atteint la primitive : la version dépend de lui et du sélecteur de base), ISIZE,
   IAT ou IATPUT, sinon l'envoi d'origine ; un indice qui n'est pas déjà un entier est testé de la même
   façon (SmallInteger, sinon l'envoi). Le bloc est coupé : la suite reçoit le résultat en paramètre"
  indexArrays [
    | any k done |
    any := false.
    done := IdentitySet new.
    k := 1.
    [k <= builder blocks size] whileTrue: [
      (self splitIndexed: k done: done) ifTrue: [any := true] ifFalse: [k := k + 1]].
    ^any
  ]
  isIndexedSite: i done: done [
    | a n sel |
    ((i at: 1) = 5 and: [(done includes: i) not]) ifFalse: [^false].
    a := i at: 2.
    n := a at: 2.
    (n between: 0 and: 2) ifFalse: [^false].
    sel := builder literals at: (a at: 1) + 1.
    ^((SsaVerifier indexedSelectors at: n + 1) includes: sel) and: [(self class indexedPrimitiveOf: sel in: Array) = (22 + n)]
  ]
  "#474 : état qui refait l'envoi indexé a dans la méthode d'origine (le cadre de l'envoi ramené au pc de
   l'envoi, receveur et arguments sur sa pile), si le profil d'origine n'a vu à ce site que des Array
   (ou rien) : le receveur d'une autre classe y devient une sortie rare (deoptuncommon : version déliée,
   l'envoi refait dans l'originale) au lieu d'un envoi, et la boucle qui le contient n'a plus d'envoi.
   nil sinon"
  uncommonStateFor: a selector: sel [ ^self uncommonStateFor: a selector: sel expect: Array ]
  "(#476 : de même pour un site qui n'a vu que aClass)"
  uncommonStateFor: a selector: sel expect: aClass [
    | frames inner m pc bc prof site st |
    frames := builder deopts at: a last + 1.
    inner := frames last.
    st := inner at: 5.
    (st notEmpty and: [st last = -1]) ifFalse: [^nil].
    m := inner at: 1.
    pc := inner at: 2.
    (m isKindOf: CompiledMethod) ifFalse: [^nil].
    bc := m bytecodes.
    (pc >= 3 and: [pc <= bc size and: [(#(15 28) includes: (bc at: pc - 2)) and: [(m literals at: (bc at: pc - 1) + 1) == sel]]]) ifFalse: [^nil].
    prof := m sendProfile.
    prof isNil ifTrue: [^nil].
    site := prof detect: [:x | (x at: 1) = pc] ifNone: [^nil].
    ((site at: 3) not and: [(site at: 2) allSatisfy: [:c | c == aClass]]) ifFalse: [^nil].
    ^builder deoptFrames: ((frames copyFrom: 1 to: frames size - 1) , (Array with: ((inner copy)
      at: 2 put: pc - 3;
      at: 5 put: (st copyFrom: 1 to: st size - 1) , ((a copyFrom: 3 to: a size - 1) asArray);
      yourself))) asArray
  ]
  "une garde d'entier sur v avant la position j du bloc k (indice depuis 1), ou dans un bloc qui le domine ?"
  guardInt: v dominates: k pos: j [
    | idom x |
    (((builder blocks at: k) at: 3) copyFrom: 1 to: j - 1) do: [:i | ((i at: 1) = 8 and: [((i at: 2) at: 1) = v]) ifTrue: [^true]].
    idom := self dominators.
    x := idom at: k.
    [x notNil] whileTrue: [
      ((builder blocks at: x + 1) at: 3) do: [:i | ((i at: 1) = 8 and: [((i at: 2) at: 1) = v]) ifTrue: [^true]].
      x := x = 0 ifTrue: [nil] ifFalse: [idom at: x + 1]].
    ^false
  ]
  splitIndexed: k done: done [
    | b is j i a sel n defs out tb jb fb c r rf w uw access blocks trap tr needSend gw |
    b := builder blocks at: k.
    is := b at: 3.
    j := 0.
    is doWithIndex: [:x :y | (j = 0 and: [self isIndexedSite: x done: done]) ifTrue: [j := y]].
    j = 0 ifTrue: [^false].
    i := is at: j. a := i at: 2.
    sel := builder literals at: (a at: 1) + 1.
    n := a at: 2.
    r := i at: 4.
    self depend: sel; depend: (#(#basicSize #basicAt: #basicAt:put:) at: n + 1).
    defs := self definitions.
    blocks := builder blocks.
    "blocs ajoutés (indices depuis 0) : vrai, [indice entier], envoi, suite"
    tb := blocks size.
    w := n >= 1 ifTrue: [a at: 4] ifFalse: [nil].
    uw := (w isNil or: [(self isIntTyped: w defs: defs) or: [self isIntObject: w defs: defs]]) ifTrue: [0] ifFalse: [1].
    "(blocs : [test de l'indice], accès, [envoi], [sortie rare], suite)"
    trap := self uncommonStateFor: a selector: sel.
    "(#474 : un indice qu'une garde d'entier domine déjà n'est pas testé par un bloc : garde d'entier dans
      l'accès, avec l'état de la sortie rare, que les valeurs communes fondent dans celle qui domine)"
    gw := uw = 1 and: [trap notNil and: [self guardInt: w dominates: k pos: j]].
    gw ifTrue: [uw := 0].
    needSend := trap isNil or: [uw = 1].
    fb := tb + 1 + uw.
    tr := needSend ifTrue: [fb + 1] ifFalse: [fb].
    jb := trap isNil ifTrue: [tr] ifFalse: [tr + 1].
    c := builder newValue.
    out := (is copyFrom: 1 to: j - 1) asOrderedCollection.
    out add: (Array with: 6 with: (Array with: (a at: 3) with: (builder lit: Array)) with: true with: c).
    out add: (Array with: 31 with: (Array with: c with: tb with: (trap isNil ifTrue: [fb] ifFalse: [tr])) with: false with: nil).
    access := OrderedCollection new.
    uw = 1 ifTrue: [| c2 |
      c2 := builder newValue.
      blocks add: (Array with: #() with: #() with: (OrderedCollection
        with: (Array with: 6 with: (Array with: w with: (builder lit: SmallInteger)) with: true with: c2)
        with: (Array with: 31 with: (Array with: c2 with: tb + 1 with: fb) with: false with: nil)))].
    n = 0
      ifTrue: [| v bx |
        v := builder newValue. bx := builder newValue.
        access add: (Array with: 45 with: (Array with: (a at: 1) with: (a at: 3) with: a last) with: true with: v).
        access add: (Array with: 10 with: (Array with: v) with: true with: bx).
        access add: (Array with: 30 with: (Array with: jb with: 1 with: bx) with: false with: nil)]
      ifFalse: [| u |
        gw ifTrue: [access add: (Array with: 8 with: (Array with: w with: trap) with: false with: nil)].
        (uw = 1 or: [gw])
          ifTrue: [u := builder newValue. access add: (Array with: 9 with: (Array with: w) with: true with: u)]
          ifFalse: [u := self intOf: w defs: defs deopt: nil into: access].
        n = 1
          ifTrue: [| v |
            v := builder newValue.
            access add: (Array with: 46 with: (Array with: (a at: 1) with: (a at: 3) with: u with: a last) with: true with: v).
            access add: (Array with: 30 with: (Array with: jb with: 1 with: v) with: false with: nil)]
          ifFalse: [
            access add: (Array with: 47 with: {a at: 1. a at: 3. u. a at: 5. a last} with: false with: nil).
            access add: (Array with: 30 with: (Array with: jb with: 1 with: (a at: 5)) with: false with: nil)]].
    blocks add: (Array with: #() with: #() with: access).
    needSend ifTrue: [
      rf := builder newValue.
      i := Array with: 5 with: a with: true with: rf.
      done add: i.
      blocks add: (Array with: #() with: #() with: (OrderedCollection with: i with: (Array with: 30 with: (Array with: jb with: 1 with: rf) with: false with: nil)))].
    trap isNil ifFalse: [
      blocks add: (Array with: #() with: #() with: (OrderedCollection with: (Array with: 35 with: (Array with: trap) with: false with: nil)))].
    blocks add: (Array with: (Array with: r) with: #(1) with: (is copyFrom: j + 1 to: is size) asOrderedCollection).
    b at: 3 put: out.
    ^true
  ]
  "--- #476 : allocation en ligne"
  SsaOptimizer class >> maxInlineFixed [ ^16 ]
  "aClass à instances de pointeurs d'au plus maxInlineFixed champs, et sel (sans argument) envoyé à aClass
   atteint Class>>basicNew (primitive classBasicNew) par la recherche, directement ou par renvois"
  SsaOptimizer class >> isInlineAllocatable: aClass selector: sel [
    ^sel numArgs = 0 and: [aClass isMeta not and: [(aClass instVarAt: 3) = 0 and: [(aClass instVarAt: 4) <= self maxInlineFixed
      and: [(self indexedPrimitiveOf: sel in: aClass class) = 40]]]]
  ]
  "un envoi de new ou basicNew à un receveur qu'une garde de sa métaclasse fixe (une métaclasse n'a
   qu'une instance) devient NEW : le code natif alloue l'objet dans l'eden ; la version dépend du
   sélecteur et de basicNew"
  inlineAllocations [
    | any cfg |
    any := false.
    "(#493 : dominateurs et prédécesseurs calculés une fois, et de nouveau seulement après une sortie rare
      qui change le graphe ; recalculés pour chaque envoi unaire, ils rendaient la passe quadratique)"
    cfg := nil.
    builder blocks doWithIndex: [:b :k | | is |
      is := b at: 3.
      1 to: is size do: [:j | | i a m c |
        i := is at: j.
        ((i at: 1) = 5 and: [((i at: 2) at: 2) = 0]) ifTrue: [
          a := i at: 2.
          cfg isNil ifTrue: [cfg := Array with: self dominators with: self predecessorCounts].
          m := self provenClassOf: (a at: 3) block: k pos: j idom: (cfg at: 1) preds: (cfg at: 2).
          (m notNil and: [m isMeta]) ifTrue: [
            c := m instanceClass.
            (self class isInlineAllocatable: c selector: (builder literals at: (a at: 1) + 1)) ifTrue: [
              self depend: (builder literals at: (a at: 1) + 1); depend: #basicNew.
              is at: j put: (Array with: 48 with: (Array with: (a at: 1) with: (builder lit: c) with: (a at: 3) with: a last) with: true with: (i at: 4)).
              (self trapOtherReceivers: (a at: 3) of: m into: k - 1) ifTrue: [cfg := nil].
              any := true]]]]].
    ^any
  ]
  "le bloc x (indice depuis 0) est le bloc vrai d'un BRANCH sur ISCLASS v m : si le bloc faux ne fait que
   l'envoi d'origine à v (new inliné pour la classe du profil), sans argument, et que le profil de ce site
   n'a vu que m, il devient une sortie rare ; la suite n'a plus que le bloc vrai pour prédécesseur, la
   classe du résultat y est connue ; true si le graphe a changé"
  trapOtherReceivers: v of: m into: x [
    | t f fi i a trap |
    builder blocks do: [:b | | is |
      is := b at: 3.
      t := is last.
      ((t at: 1) = 31 and: [((t at: 2) at: 2) = x and: [((t at: 2) at: 3) ~= x]]) ifTrue: [| d |
        d := is detect: [:y | (y at: 4) = ((t at: 2) at: 1)] ifNone: [nil].
        (d notNil and: [(d at: 1) = 6 and: [((d at: 2) at: 1) = v and: [(builder literals at: ((d at: 2) at: 2) + 1) == m]]]) ifTrue: [f := (t at: 2) at: 3]]].
    f isNil ifTrue: [^false].
    fi := (builder blocks at: f + 1) at: 3.
    (fi size = 2 and: [((fi at: 2) at: 1) = 30]) ifFalse: [^false].
    i := fi at: 1.
    a := i at: 2.
    ((i at: 1) = 5 and: [(a at: 2) = 0 and: [(a at: 3) = v]]) ifFalse: [^false].
    trap := self uncommonStateFor: a selector: (builder literals at: (a at: 1) + 1) expect: m.
    trap isNil ifTrue: [^false].
    (builder blocks at: f + 1) at: 3 put: (OrderedCollection with: (Array with: 35 with: (Array with: trap) with: false with: nil)).
    ^true
  ]
  "classe que fixe une garde de v avant la position j du bloc k (indice depuis 1) : GUARDCLASS du bloc
   ou d'un bloc qui le domine, ou garde d'arête (BRANCH sur ISCLASS v, bloc vrai sans autre
   prédécesseur) d'un bloc qui le domine ; nil sinon"
  provenClassOf: v block: k pos: j [ ^self provenClassOf: v block: k pos: j idom: self dominators preds: self predecessorCounts ]
  "nombre de prédécesseurs de chaque bloc (indice depuis 1)"
  predecessorCounts [
    | preds |
    preds := Array new: builder blocks size withAll: 0.
    builder blocks do: [:b | | t |
      t := (b at: 3) last.
      (t at: 1) = 30 ifTrue: [preds at: ((t at: 2) at: 1) + 1 put: (preds at: ((t at: 2) at: 1) + 1) + 1].
      (t at: 1) = 31 ifTrue: [2 to: 3 do: [:n | preds at: ((t at: 2) at: n) + 1 put: (preds at: ((t at: 2) at: n) + 1) + 1]]].
    ^preds
  ]
  "(idom, preds : ceux du graphe actuel, calculés par l'appelant)"
  provenClassOf: v block: k pos: j idom: idom preds: preds [
    | x |
    (((builder blocks at: k) at: 3) copyFrom: 1 to: j - 1) do: [:i | ((i at: 1) = 7 and: [((i at: 2) at: 1) = v]) ifTrue: [^builder literals at: ((i at: 2) at: 2) + 1]].
    x := k - 1.
    [x notNil] whileTrue: [| c |
      x = (k - 1) ifFalse: [((builder blocks at: x + 1) at: 3) do: [:i | ((i at: 1) = 7 and: [((i at: 2) at: 1) = v]) ifTrue: [^builder literals at: ((i at: 2) at: 2) + 1]]].
      c := self edgeClassOf: v into: x preds: preds idom: idom.
      c notNil ifTrue: [^c].
      x := x = 0 ifTrue: [nil] ifFalse: [idom at: x + 1]].
    ^nil
  ]
  "classe que la garde d'arête du bloc x (indice depuis 0) donne à v : x n'a qu'un prédécesseur, qui finit
   par un BRANCH sur un ISCLASS v l de son bloc dont x est le seul bloc vrai"
  edgeClassOf: v into: x preds: preds idom: idom [
    | p is t c d |
    (x = 0 or: [(preds at: x + 1) ~= 1]) ifTrue: [^nil].
    p := idom at: x + 1.
    p isNil ifTrue: [^nil].
    is := (builder blocks at: p + 1) at: 3.
    t := is last.
    ((t at: 1) = 31 and: [((t at: 2) at: 2) = x and: [((t at: 2) at: 3) ~= x]]) ifFalse: [^nil].
    c := (t at: 2) at: 1.
    d := is detect: [:i | (i at: 4) = c] ifNone: [^nil].
    ((d at: 1) = 6 and: [((d at: 2) at: 1) = v]) ifFalse: [^nil].
    ^builder literals at: ((d at: 2) at: 2) + 1
  ]
  "--- #462 : sortie des invariants"
  "gardes d'entier sur une valeur du bloc d'entrée (argument, receveur, valeur calculée à l'entrée)
   posées une fois à la fin du bloc d'entrée, avec l'état d'entrée (la méthode reprise au pc 0 : le
   bloc d'entrée n'a pas d'effet) ; puis les opérations pures sans désoptimisation dont tous les
   opérandes sont définis à l'entrée y sont déplacées (point fixe). Une garde conditionnelle devient
   inconditionnelle : la version peut se désoptimiser plus tôt, jamais calculer autre chose"
  SsaOptimizer class >> hoistableOps [ ^#(1 2 3 4 6 9 10 16 17 18 20 22) ]
  hoistInvariants [
    | b0 entry inB0 guards moved any entryGuarded |
    builder blocks size < 2 ifTrue: [^false].
    b0 := builder blocks at: 1.
    (((b0 at: 3) copyFrom: 1 to: (b0 at: 3) size - 1) allSatisfy: [:i | (self class hoistableOps includes: (i at: 1)) or: [#(6 7 8) includes: (i at: 1)]])
      ifFalse: [^false].
    inB0 := Set withAll: (b0 at: 1).
    (b0 at: 3) do: [:i | (i at: 4) notNil ifTrue: [inB0 add: (i at: 4)]].
    guards := OrderedCollection new.
    (builder blocks copyFrom: 2 to: builder blocks size) do: [:b |
      (b at: 3) do: [:i | ((i at: 1) = 8 and: [(inB0 includes: ((i at: 2) at: 1)) and: [(guards includes: ((i at: 2) at: 1)) not]])
        ifTrue: [guards add: ((i at: 2) at: 1)]]].
    "(sans garde à remonter, ou sans état d'entrée : seulement les opérations pures)"
    guards isEmpty ifFalse: [
      entry := self entryDeopt.
      entry isNil ifTrue: [guards := OrderedCollection new]].
    any := false.
    (builder blocks copyFrom: 2 to: builder blocks size) do: [:b | | keep |
      keep := (b at: 3) reject: [:i | (i at: 1) = 8 and: [guards includes: ((i at: 2) at: 1)]].
      keep size < (b at: 3) size ifTrue: [any := true. b at: 3 put: keep asOrderedCollection]].
    "(les gardes de l'entrée sur ces valeurs, déjà là, sont gardées ; une de plus par valeur sinon)"
    guards := guards reject: [:v | (b0 at: 3) anySatisfy: [:i | (i at: 1) = 8 and: [((i at: 2) at: 1) = v]]].
    moved := OrderedCollection new.
    guards do: [:v | moved add: (Array with: 8 with: (Array with: v with: entry) with: false with: nil)].
    "(un unbox ne monte que sur une valeur gardée à l'entrée : une garde d'arête, isclass puis branch,
      ne domine pas le bloc d'entrée)"
    entryGuarded := Set withAll: guards.
    (b0 at: 3) do: [:i | (i at: 1) = 8 ifTrue: [entryGuarded add: ((i at: 2) at: 1)]].
    [| more |
      more := false.
      (builder blocks copyFrom: 2 to: builder blocks size) do: [:b | | keep |
        keep := OrderedCollection new.
        (b at: 3) do: [:i |
          ((self class hoistableOps includes: (i at: 1)) and: [(i at: 4) notNil and: [(self operandsOf: i allIn: inB0)
              and: [(i at: 1) ~= 9 or: [entryGuarded includes: ((i at: 2) at: 1)]]]])
            ifTrue: [moved add: i. inB0 add: (i at: 4). more := true. any := true]
            ifFalse: [keep add: i]].
        b at: 3 put: keep].
      more] whileTrue.
    moved isEmpty ifFalse: [
      b0 at: 3 put: (((b0 at: 3) copyFrom: 1 to: (b0 at: 3) size - 1) , moved , (Array with: (b0 at: 3) last)) asOrderedCollection].
    ^any
  ]
  "opérandes (valeurs) d'une opération déplaçable : const et intk n'en ont pas (littéral)"
  operandsOf: i allIn: aSet [
    ((i at: 1) = 1 or: [(i at: 1) = 4]) ifTrue: [^true].
    ((i at: 1) = 2) ifTrue: [^true].
    ((i at: 1) = 3) ifTrue: [^false].
    "(isclass : la valeur, puis un littéral)"
    ((i at: 1) = 6) ifTrue: [^aSet includes: ((i at: 2) at: 1)].
    ^(i at: 2) allSatisfy: [:v | aSet includes: v]
  ]
  "état d'entrée : un seul cadre, la méthode elle-même au pc 0 ; construit (arguments, nil) s'il manque ;
   nil sans cadre de référence (la méthode d'origine : celle du cadre extérieur des états)"
  entryDeopt [
    | m ref args nilv k b0 |
    builder deopts isEmpty ifTrue: [^nil].
    m := (builder deopts first at: 1) at: 1.
    k := 0.
    builder deopts doWithIndex: [:d :j |
      (k = 0 and: [d size = 1 and: [((d at: 1) at: 1) == m and: [((d at: 1) at: 2) = 0 and: [((d at: 1) at: 5) isEmpty]]]])
        ifTrue: [k := j]].
    k > 0 ifTrue: [^k - 1].
    ref := builder deopts detect: [:d | ((d at: 1) at: 1) == m] ifNone: [^nil].
    ref := ref at: 1.
    b0 := builder blocks at: 1.
    args := Array new: m numArgs.
    (b0 at: 3) do: [:i | (i at: 1) = 3 ifTrue: [args at: ((i at: 2) at: 1) put: (i at: 4)]].
    (args includes: nil) ifTrue: [^nil].
    (b0 at: 3) do: [:i | ((i at: 1) = 2 and: [(ref at: 3) ~= (i at: 4)]) ifTrue: [^nil]].
    nilv := builder newValue.
    b0 at: 3 put: ((Array with: (Array with: 1 with: (Array with: (builder lit: nil)) with: true with: nilv)) , (b0 at: 3)) asOrderedCollection.
    ^builder deoptFrames: {{m. 0. ref at: 3.
      (1 to: (ref at: 4) size) asArray collect: [:j | j <= args size ifTrue: [args at: j] ifFalse: [nilv]].
      #()}}
  ]
  "--- étape 2 (#460) : valeurs communes"
  "opérations pures (et gardes dont la réponse ne change plus : guardint, tobool) numérotées sur
   l'arbre des dominateurs : une seconde occurrence prend la valeur de la première, qui la domine ;
   lectures de la mémoire (champs, variables d'instance, cases, globales, variables englobantes) et
   gardes de classe dans un bloc seulement, la table vidée par un envoi, une écriture, un point
   d'interruption (un autre processus peut écrire), une écriture y notant sa valeur"
  SsaOptimizer class >> numberedOps [ ^#(1 2 3 4 9 10 13 14 15 16 17 18 20 22) ]
  SsaOptimizer class >> memoryReads [ ^#(11 24 26 28 43) ]
  numberValues [
    | blocks idom kids repl removed |
    blocks := builder blocks.
    idom := self dominators.
    kids := (1 to: blocks size) collect: [:k | OrderedCollection new].
    2 to: blocks size do: [:k | (idom at: k) notNil ifTrue: [(kids at: (idom at: k) + 1) add: k]].
    repl := Dictionary new.
    removed := false.
    self number: 1 kids: kids table: Dictionary new repl: repl removedInto: [removed := true].
    repl isEmpty ifFalse: [self replace: repl].
    ^removed or: [repl notEmpty]
  ]
  "clé d'une instruction (opérandes déjà remplacés) ; l'état de désoptimisation n'en fait pas partie"
  keyOf: i resolve: resolve [
    | a k |
    a := (i at: 2) copy.
    (SsaInstr valueOperands: (i at: 1) size: a size) do: [:j | a at: j put: (resolve value: (a at: j))].
    k := SsaInstr deoptOperand: (i at: 1) size: a size.
    k > 0 ifTrue: [a at: k put: nil].
    ^(Array with: (i at: 1)) , a
  ]
  number: k kids: kids table: table repl: repl removedInto: aBlock [
    | b memory resolve keep |
    b := builder blocks at: k.
    resolve := [:v | | x | x := v. [repl includesKey: x] whileTrue: [x := repl at: x]. x].
    memory := Dictionary new.
    keep := OrderedCollection new.
    (b at: 3) do: [:i | | op key old drop |
      op := i at: 1.
      drop := false.
      ((self class numberedOps includes: op) or: [op = 8 or: [op = 21]]) ifTrue: [
        key := self keyOf: i resolve: resolve.
        old := table at: key ifAbsent: [nil].
        "(une garde n'a pas de valeur : true marque qu'elle a déjà été vue)"
        old isNil
          ifTrue: [table at: key put: ((i at: 4) ifNil: [true])]
          ifFalse: [(i at: 4) notNil ifTrue: [repl at: (i at: 4) put: old]. drop := true]].
      ((self class memoryReads includes: op) or: [op = 7]) ifTrue: [
        key := self keyOf: i resolve: resolve.
        old := memory at: key ifAbsent: [nil].
        old isNil
          ifTrue: [memory at: key put: ((i at: 4) ifNil: [true])]
          ifFalse: [(i at: 4) notNil ifTrue: [repl at: (i at: 4) put: old]. drop := true]].
      (#(5 40 23 12 25 27 29 44) includes: op) ifTrue: [memory := Dictionary new].
      "(une écriture : la lecture qui suit rend la valeur écrite)"
      op = 12 ifTrue: [memory at: (Array with: 11 with: (resolve value: ((i at: 2) at: 1)) with: ((i at: 2) at: 2)) put: (resolve value: ((i at: 2) at: 3))].
      op = 25 ifTrue: [memory at: (Array with: 24 with: ((i at: 2) at: 1)) put: (resolve value: ((i at: 2) at: 2))].
      op = 27 ifTrue: [memory at: (Array with: 26 with: ((i at: 2) at: 1)) put: (resolve value: ((i at: 2) at: 2))].
      op = 29 ifTrue: [memory at: (Array with: 28 with: ((i at: 2) at: 1)) put: (resolve value: ((i at: 2) at: 2))].
      drop ifTrue: [aBlock value] ifFalse: [keep add: i]].
    b at: 3 put: keep.
    "(vraie copie : Dictionary>>copy partage son stockage, les frères se verraient)"
    (kids at: k) do: [:c | | t |
      t := Dictionary new.
      table keysAndValuesDo: [:key :v | t at: key put: v].
      self number: c kids: kids table: t repl: repl removedInto: aBlock]
  ]
  "dominateur immédiat de chaque bloc (indice depuis 0, nil : inatteignable ou bloc 0) ; Cooper,
   Harvey et Kennedy sur l'ordre postfixe inverse"
  dominators [
    | blocks n succ preds order seen post idom changed rpoIndex intersect |
    blocks := builder blocks.
    n := blocks size.
    succ := blocks collect: [:b | | t |
      t := (b at: 3) last.
      (t at: 1) = 30 ifTrue: [Array with: ((t at: 2) at: 1)] ifFalse: [(t at: 1) = 31 ifTrue: [Array with: ((t at: 2) at: 2) with: ((t at: 2) at: 3)] ifFalse: [#()]]].
    preds := (1 to: n) collect: [:k | OrderedCollection new].
    succ doWithIndex: [:ss :k | ss do: [:x | (preds at: x + 1) add: k - 1]].
    seen := Array new: n withAll: false.
    post := OrderedCollection new.
    self post: 0 succ: succ seen: seen into: post.
    order := post reverse.
    rpoIndex := Array new: n.
    order doWithIndex: [:b :j | rpoIndex at: b + 1 put: j].
    idom := Array new: n.
    idom at: 1 put: 0.
    intersect := [:a :b | | x y |
      x := a. y := b.
      [x = y] whileFalse: [
        [(rpoIndex at: x + 1) > (rpoIndex at: y + 1)] whileTrue: [x := idom at: x + 1].
        [(rpoIndex at: y + 1) > (rpoIndex at: x + 1)] whileTrue: [y := idom at: y + 1]].
      x].
    changed := true.
    [changed] whileTrue: [
      changed := false.
      (order copyFrom: 2 to: order size) do: [:b | | new |
        new := nil.
        (preds at: b + 1) do: [:p | (idom at: p + 1) notNil ifTrue: [new := new isNil ifTrue: [p] ifFalse: [intersect value: p value: new]]].
        new ~= (idom at: b + 1) ifTrue: [idom at: b + 1 put: new. changed := true]]].
    idom at: 1 put: nil.
    ^idom
  ]
  post: b succ: succ seen: seen into: post [
    | stack |
    "(itératif : une IR peut avoir beaucoup de blocs)"
    stack := OrderedCollection with: (Array with: b with: 1).
    seen at: b + 1 put: true.
    [stack isEmpty] whileFalse: [| top ss |
      top := stack last.
      ss := succ at: (top at: 1) + 1.
      (top at: 2) <= ss size
        ifTrue: [| x |
          x := ss at: (top at: 2).
          top at: 2 put: (top at: 2) + 1.
          (seen at: x + 1) ifFalse: [seen at: x + 1 put: true. stack add: (Array with: x with: 1)]]
        ifFalse: [post add: (top at: 1). stack removeLast]]
  ]
  "--- étape 1 (#459) : pliage, propagation, code mort"
  "pliage des constantes, branches à condition connue réduites à un saut, blocs inatteignables et
   valeurs pures sans usage retirés, jusqu'à un point fixe (au plus 4 tours) ; puis les états de
   désoptimisation que plus aucune instruction ne nomme"
  fold [
    | n more |
    n := 0.
    more := true.
    [more and: [n < 4]] whileTrue: [| a b c |
      a := self foldConstants.
      b := self pruneBlocks.
      b := self mergeBlocks or: [b].
      c := self pruneValues.
      c := self pruneParams or: [c].
      more := a or: [b or: [c]].
      n := n + 1].
    self pruneDeopts
  ]
  "sélecteurs pliés sur deux SmallInteger constants. Ceux du chemin rapide de SEND_ARITH ont des
   méthodes scellées (21-primtable.lisp) : le résultat ne dépend que des valeurs. Les autres (sélecteurs
   spéciaux et min:, max:) se redéfinissent : un pli note le sélecteur dans les dépendances de la
   version, qu'une redéfinition délie (#465 ; bitAnd:, bitOr:, bitXor: étaient pliés sans dépendance).
   Un diviseur nul n'est pas plié (l'erreur reste à l'exécution)"
  SsaOptimizer class >> foldableSelectors [ ^#(#+ #- #* #< #> #<= #>= #= #~= #bitAnd: #bitOr: #bitXor: #\\ #// #rem: #quo: #bitShift: #min: #max:) ]
  SsaOptimizer class >> sealedSelectors [ ^#(#+ #- #* #< #> #<= #>= #= #~=) ]
  "dépendance de la version au sélecteur sel (une redéfinition la délie)"
  depend: sel [ (deps includes: sel) ifFalse: [deps := deps , (Array with: sel)] ]
  isImmediateConstant: x [ ^x class == SmallInteger or: [x isNil or: [x == true or: [x == false]]] ]
  foldConstants [
    | lits ints objs bools defs repl changed |
    lits := builder literals.
    ints := Dictionary new. objs := Dictionary new. bools := Dictionary new.
    defs := Dictionary new. repl := Dictionary new.
    changed := false.
    "(définitions remplies d'abord : un bloc ajouté après coup, par indexArrays, définit une valeur qu'un
      bloc d'avant lit ; sans elle, unbox d'un box n'était pas plié alors que sa garde, plus bas, était
      retirée : IR refusée)"
    builder blocks do: [:b | (b at: 3) do: [:i | (i at: 4) notNil ifTrue: [defs at: (i at: 4) put: i]]].
    builder blocks do: [:b | | instrs |
      instrs := b at: 3.
      1 to: instrs size do: [:k | | i op a v r |
        i := instrs at: k. op := i at: 1. a := i at: 2. v := i at: 4.
        r := self fold: op args: a value: v ints: ints objs: objs bools: bools defs: defs repl: repl.
        r notNil ifTrue: [instrs at: k put: r. changed := true. i := r. op := r at: 1. a := r at: 2].
        v notNil ifTrue: [defs at: v put: i].
        op = 1 ifTrue: [objs at: v put: (lits at: (a at: 1) + 1)].
        op = 4 ifTrue: [ints at: v put: (lits at: (a at: 1) + 1)]]].
    "(GUARDINT sur une constante entière : tous les UNBOX de la valeur sont devenus des INTK)"
    builder blocks do: [:b | | keep |
      "(garde d'entier sur une constante entière ou un box, tobool d'un boolobj : toujours vraies)"
      keep := (b at: 3) reject: [:i | | d |
        d := ((i at: 1) = 8 or: [(i at: 1) = 21]) ifTrue: [(defs at: ((i at: 2) at: 1) ifAbsent: [#(0)]) at: 1] ifFalse: [0].
        ((i at: 1) = 8 and: [(objs at: ((i at: 2) at: 1) ifAbsent: [nil]) class == SmallInteger or: [d = 10]])
          or: [(i at: 1) = 21 and: [d = 22]]].
      keep size < (b at: 3) size ifTrue: [b at: 3 put: keep. changed := true]].
    repl isEmpty ifFalse: [self replace: repl. changed := true].
    ^changed
  ]
  "instruction pliée (même valeur), ou nil ; une valeur remplacée par une autre va dans repl"
  fold: op args: a value: v ints: ints objs: objs bools: bools defs: defs repl: repl [
    | x y r d sel |
    (op = 9 or: [op = 10 or: [op = 21]]) ifTrue: [
      x := a at: 1.
      d := defs at: x ifAbsent: [nil].
      op = 9 ifTrue: [
        ((objs at: x ifAbsent: [nil]) class == SmallInteger) ifTrue: [^Array with: 4 with: (Array with: (builder lit: (objs at: x))) with: true with: v].
        (d notNil and: [(d at: 1) = 10]) ifTrue: [repl at: v put: ((d at: 2) at: 1)]].
      op = 10 ifTrue: [
        (ints includesKey: x) ifTrue: [^Array with: 1 with: (Array with: (builder lit: (ints at: x))) with: true with: v].
        (d notNil and: [(d at: 1) = 9]) ifTrue: [repl at: v put: ((d at: 2) at: 1)]].
      op = 21 ifTrue: [
        ((objs at: x ifAbsent: [nil]) == true or: [(objs at: x ifAbsent: [nil]) == false]) ifTrue: [bools at: v put: (objs at: x)].
        (d notNil and: [(d at: 1) = 22]) ifTrue: [repl at: v put: ((d at: 2) at: 1)]].
      ^nil].
    (op between: 13 and: 18) ifTrue: [
      x := a at: 1. y := a at: 2.
      ((ints includesKey: x) and: [ints includesKey: y]) ifFalse: [^nil].
      x := ints at: x. y := ints at: y.
      op = 16 ifTrue: [bools at: v put: x < y. ^nil].
      op = 17 ifTrue: [bools at: v put: x <= y. ^nil].
      op = 18 ifTrue: [bools at: v put: x = y. ^nil].
      r := op = 13 ifTrue: [x + y] ifFalse: [op = 14 ifTrue: [x - y] ifFalse: [x * y]].
      r class == SmallInteger ifFalse: [^nil].
      ^Array with: 4 with: (Array with: (builder lit: r)) with: true with: v].
    op = 20 ifTrue: [
      x := a at: 1. y := a at: 2.
      x = y ifTrue: [bools at: v put: true. ^nil].
      ((objs includesKey: x) and: [(objs includesKey: y) and: [(self isImmediateConstant: (objs at: x)) and: [self isImmediateConstant: (objs at: y)]]])
        ifTrue: [bools at: v put: (objs at: x) == (objs at: y)].
      ^nil].
    "(#476 : la classe d'un objet que NEW alloue est connue)"
    op = 6 ifTrue: [
      d := defs at: (a at: 1) ifAbsent: [nil].
      (d notNil and: [(d at: 1) = 48]) ifTrue: [bools at: v put: (builder literals at: ((d at: 2) at: 2) + 1) == (builder literals at: (a at: 2) + 1)].
      ^nil].
    op = 22 ifTrue: [
      (bools includesKey: (a at: 1)) ifTrue: [^Array with: 1 with: (Array with: (builder lit: (bools at: (a at: 1)))) with: true with: v].
      ^nil].
    op = 31 ifTrue: [
      (bools includesKey: (a at: 1)) ifTrue: [^Array with: 30 with: (Array with: ((bools at: (a at: 1)) ifTrue: [a at: 2] ifFalse: [a at: 3]) with: 0) with: false with: nil].
      ^nil].
    op = 5 ifTrue: [
      (a at: 2) = 1 ifFalse: [^nil].
      sel := builder literals at: (a at: 1) + 1.
      (self class foldableSelectors includes: sel) ifFalse: [^nil].
      x := objs at: (a at: 3) ifAbsent: [nil]. y := objs at: (a at: 4) ifAbsent: [nil].
      (x class == SmallInteger and: [y class == SmallInteger]) ifFalse: [^nil].
      (y = 0 and: [#(#\\ #// #rem: #quo:) includes: sel]) ifTrue: [^nil].
      ((sel == #bitShift:) and: [y abs > 64]) ifTrue: [^nil].
      r := x perform: sel with: y.
      (r class == SmallInteger or: [r == true or: [r == false]]) ifFalse: [^nil].
      (self class sealedSelectors includes: sel) ifFalse: [self depend: sel].
      ^Array with: 1 with: (Array with: (builder lit: r)) with: true with: v].
    ^nil
  ]
  "remplace chaque valeur de repl (chaînes suivies) dans les opérandes et les états"
  replace: repl [
    | resolve |
    resolve := [:v | | x | x := v. [repl includesKey: x] whileTrue: [x := repl at: x]. x].
    builder blocks do: [:b | (b at: 3) do: [:i | | a |
      a := (i at: 2) copy.
      (SsaInstr valueOperands: (i at: 1) size: a size) do: [:k | a at: k put: (resolve value: (a at: k))].
      i at: 2 put: a]].
    builder deopts: (builder deopts collect: [:fs | SsaRef mapState: fs with: [:v | resolve value: v]])
  ]
  "blocs que le bloc 0 n'atteint pas retirés, sauts renumérotés"
  pruneBlocks [
    | blocks seen work map n |
    blocks := builder blocks.
    seen := Array new: blocks size withAll: false.
    work := OrderedCollection with: 0.
    seen at: 1 put: true.
    [work isEmpty] whileFalse: [| t |
      t := ((blocks at: work removeFirst + 1) at: 3) last.
      ((t at: 1) = 30 ifTrue: [Array with: ((t at: 2) at: 1)] ifFalse: [(t at: 1) = 31 ifTrue: [Array with: ((t at: 2) at: 2) with: ((t at: 2) at: 3)] ifFalse: [#()]])
        do: [:s | (seen at: s + 1) ifFalse: [seen at: s + 1 put: true. work add: s]]].
    (seen allSatisfy: [:x | x]) ifTrue: [^false].
    map := Array new: blocks size.
    n := 0.
    1 to: blocks size do: [:k | (seen at: k) ifTrue: [map at: k put: n. n := n + 1]].
    builder blocks: (((1 to: blocks size) select: [:k | seen at: k]) collect: [:k | blocks at: k]).
    builder blocks do: [:b | | t a |
      t := (b at: 3) last.
      a := (t at: 2) copy.
      (t at: 1) = 30 ifTrue: [a at: 1 put: (map at: (a at: 1) + 1)].
      (t at: 1) = 31 ifTrue: [a at: 2 put: (map at: (a at: 2) + 1). a at: 3 put: (map at: (a at: 3) + 1)].
      t at: 2 put: a].
    ^true
  ]
  "un saut vers un bloc (autre que le bloc 0) qui n'a pas d'autre prédécesseur : le bloc est ajouté à
   celui du saut, ses paramètres remplacés par les arguments ; les blocs vidés sont retirés ensuite
   (pruneBlocks)"
  mergeBlocks [
    | blocks preds changed |
    blocks := builder blocks.
    preds := Array new: blocks size withAll: 0.
    blocks do: [:b | | t |
      t := (b at: 3) last.
      (t at: 1) = 30 ifTrue: [preds at: ((t at: 2) at: 1) + 1 put: (preds at: ((t at: 2) at: 1) + 1) + 1].
      (t at: 1) = 31 ifTrue: [
        preds at: ((t at: 2) at: 2) + 1 put: (preds at: ((t at: 2) at: 2) + 1) + 1.
        preds at: ((t at: 2) at: 3) + 1 put: (preds at: ((t at: 2) at: 3) + 1) + 1]].
    changed := false.
    blocks doWithIndex: [:b :k | | go |
      go := true.
      [go] whileTrue: [| t n target repl |
        go := false.
        t := (b at: 3) last.
        ((t at: 1) = 30 and: [(n := (t at: 2) at: 1) ~= 0 and: [n + 1 ~= k and: [(preds at: n + 1) = 1]]]) ifTrue: [
          target := blocks at: n + 1.
          repl := Dictionary new.
          (target at: 1) doWithIndex: [:q :j | repl at: q put: ((t at: 2) at: 2 + j)].
          b at: 3 put: (((b at: 3) copyFrom: 1 to: (b at: 3) size - 1) , (target at: 3)) asOrderedCollection.
          target at: 1 put: #(). target at: 2 put: #().
          "(le bloc vidé reste un saut sur lui-même, inatteignable : pruneBlocks le retire)"
          target at: 3 put: (OrderedCollection with: (Array with: 30 with: (Array with: n with: 0) with: false with: nil)).
          preds at: n + 1 put: 0.
          repl isEmpty ifFalse: [self replace: repl].
          changed := true.
          go := true]]].
    ^changed
  ]
  "opérations sans effet (une désoptimisation au débordement n'est pas un effet : l'interpréteur
   ferait le même calcul, sans usage)"
  SsaOptimizer class >> pureOps [ ^#(1 2 3 4 6 9 10 11 13 14 15 16 17 18 20 22 24 26 28 43) ]
  "valeurs pures sans usage retirées (usages : opérandes et états nommés par une instruction)"
  pruneValues [
    | changed any pure |
    pure := self class pureOps.
    changed := false.
    any := true.
    [any] whileTrue: [| used |
      used := Set new.
      builder blocks do: [:b | (b at: 3) do: [:i | | a k |
        a := i at: 2.
        (SsaInstr valueOperands: (i at: 1) size: a size) do: [:j | used add: (a at: j)].
        k := SsaInstr deoptOperand: (i at: 1) size: a size.
        k > 0 ifTrue: [SsaRef mapState: (builder deopts at: (a at: k) + 1) with: [:v | used add: v. v]]]].
      any := false.
      builder blocks do: [:b | | keep |
        keep := (b at: 3) reject: [:i | (i at: 4) notNil and: [(pure includes: (i at: 1)) and: [(used includes: (i at: 4)) not]]].
        keep size < (b at: 3) size ifTrue: [b at: 3 put: keep. any := true. changed := true]]].
    ^changed
  ]
  "paramètres de bloc sans usage retirés, avec leurs arguments dans les sauts (hors du bloc 0). Un
   paramètre est vivant s'il est l'opérande d'une instruction autre qu'un saut, ou nommé par un état ;
   un argument de saut ne rend vivante sa valeur que si le paramètre qui le reçoit l'est (un paramètre
   qui ne fait que passer d'un tour à l'autre est mort)"
  pruneParams [
    | blocks live work jumps dead |
    blocks := builder blocks.
    live := Set new.
    jumps := OrderedCollection new.
    blocks do: [:b | (b at: 3) do: [:i | | a k |
      a := i at: 2.
      (i at: 1) = 30
        ifTrue: [jumps add: a]
        ifFalse: [(SsaInstr valueOperands: (i at: 1) size: a size) do: [:j | live add: (a at: j)]].
      k := SsaInstr deoptOperand: (i at: 1) size: a size.
      k > 0 ifTrue: [SsaRef mapState: (builder deopts at: (a at: k) + 1) with: [:v | live add: v. v]]]].
    (blocks at: 1) first do: [:q | live add: q].
    work := true.
    [work] whileTrue: [
      work := false.
      jumps do: [:a | | ps |
        ps := (blocks at: (a at: 1) + 1) at: 1.
        1 to: (a at: 2) do: [:j |
          ((live includes: (ps at: j)) and: [(live includes: (a at: 2 + j)) not]) ifTrue: [
            live add: (a at: 2 + j). work := true]]]].
    dead := Set new.
    blocks do: [:b | (b at: 1) do: [:q | (live includes: q) ifFalse: [dead add: q]]].
    dead isEmpty ifTrue: [^false].
    blocks do: [:b | (b at: 3) do: [:i | (i at: 1) = 30 ifTrue: [| a ps keep |
      a := i at: 2.
      ps := (blocks at: (a at: 1) + 1) at: 1.
      keep := OrderedCollection new.
      1 to: (a at: 2) do: [:j | (dead includes: (ps at: j)) ifFalse: [keep add: (a at: 2 + j)]].
      i at: 2 put: (Array with: (a at: 1) with: keep size) , keep asArray]]].
    blocks do: [:b | | ps ts |
      ps := OrderedCollection new. ts := OrderedCollection new.
      (b at: 1) doWithIndex: [:q :j | (dead includes: q) ifFalse: [ps add: q. ts add: ((b at: 2) at: j)]].
      b at: 1 put: ps asArray.
      b at: 2 put: ts asArray].
    ^true
  ]
  "--- intervalles des entiers (#463) : borne de chaque valeur entière (INTK, UNBOX, IADD, ISUB, IMUL,
   paramètres entiers des blocs), affinée dans les blocs dominés par une arête conditionnelle (ILT, ILE,
   IEQ), avec les faits a < b ou a <= b que ces arêtes donnent ; point fixe sur les paramètres des
   boucles, élargis aux bornes des SmallInteger après trois tours. Un résultat qui sortirait des SmallInteger désoptimise : il est borné par elles. Une branche
   dont la comparaison est décidée devient un saut (fold retire ensuite le bloc et la comparaison)"
  narrowRanges [
    | blocks preds idom kids defs ranges params decide changed round stable |
    blocks := builder blocks.
    preds := Array new: blocks size withAll: 0.
    blocks do: [:b | | t |
      t := (b at: 3) last.
      (t at: 1) = 30 ifTrue: [preds at: ((t at: 2) at: 1) + 1 put: (preds at: ((t at: 2) at: 1) + 1) + 1].
      (t at: 1) = 31 ifTrue: [
        preds at: ((t at: 2) at: 2) + 1 put: (preds at: ((t at: 2) at: 2) + 1) + 1.
        preds at: ((t at: 2) at: 3) + 1 put: (preds at: ((t at: 2) at: 3) + 1) + 1]].
    idom := self dominators.
    kids := (1 to: blocks size) collect: [:k | OrderedCollection new].
    2 to: blocks size do: [:k | (idom at: k) notNil ifTrue: [(kids at: (idom at: k) + 1) add: k]].
    defs := Dictionary new.
    blocks do: [:b | (b at: 3) do: [:i | (i at: 4) notNil ifTrue: [defs at: (i at: 4) put: i]]].
    "(paramètres entiers, type 2 : nil tant qu'aucun saut ne les a atteints ; ceux du bloc d'entrée, entiers)"
    params := Dictionary new.
    blocks doWithIndex: [:b :k | (b at: 1) doWithIndex: [:q :j | ((b at: 2) at: j) = 2 ifTrue: [
      params at: q put: (k = 1 ifTrue: [self fullRange] ifFalse: [nil])]]].
    round := 0.
    stable := false.
    [stable or: [round >= 8]] whileFalse: [| joins |
      round := round + 1.
      joins := Dictionary new.
      ranges := Dictionary new.
      decide := Dictionary new.
      self range: 1 kids: kids preds: preds defs: defs params: params ranges: ranges ctx: Dictionary new joins: joins decide: decide.
      stable := true.
      params keysAndValuesDo: [:q :old | | new |
        new := joins at: q ifAbsent: [old].
        (old notNil and: [new notNil]) ifTrue: [
          new := Array with: ((old at: 1) min: (new at: 1)) with: ((old at: 2) max: (new at: 2)).
          (round >= 3 and: [new ~= old]) ifTrue: [
            new := Array with: ((new at: 1) < (old at: 1) ifTrue: [SmallInteger minVal] ifFalse: [old at: 1])
              with: ((new at: 2) > (old at: 2) ifTrue: [SmallInteger maxVal] ifFalse: [old at: 2])]].
        new ~= old ifTrue: [stable := false. params at: q put: new]]].
    stable ifFalse: [^false].
    changed := false.
    decide keysAndValuesDo: [:k :target | | b |
      b := blocks at: k.
      (b at: 3) removeLast.
      (b at: 3) addLast: (Array with: 30 with: (Array with: target with: 0) with: false with: nil).
      Optimizer noteReason: #rangeBranch.
      changed := true].
    ^changed
  ]
  fullRange [ ^Array with: SmallInteger minVal with: SmallInteger maxVal ]
  "bloc k (indice depuis 1) et ceux qu'il domine ; ctx : intervalles affinés par les arêtes au-dessus"
  range: k kids: kids preds: preds defs: defs params: params ranges: ranges ctx: ctx joins: joins decide: decide [
    | b get t |
    b := builder blocks at: k.
    get := [:v | ctx at: v ifAbsent: [ranges at: v ifAbsent: [(params includesKey: v) ifTrue: [params at: v] ifFalse: [self fullRange]]]].
    (b at: 1) do: [:q | (params includesKey: q) ifTrue: [ranges at: q put: (params at: q)]].
    (b at: 3) do: [:i | | op a v x y r |
      op := i at: 1. a := i at: 2. v := i at: 4.
      op = 4 ifTrue: [x := builder literals at: (a at: 1) + 1. ranges at: v put: (Array with: x with: x)].
      op = 9 ifTrue: [ranges at: v put: self fullRange].
      (op between: 13 and: 15) ifTrue: [
        x := get value: (a at: 1). y := get value: (a at: 2).
        r := (x isNil or: [y isNil]) ifTrue: [nil] ifFalse: [self range: op x: x y: y].
        ranges at: v put: r].
      (op = 31 and: [(a at: 2) ~= (a at: 3)]) ifTrue: [| c d |
        c := defs at: (a at: 1) ifAbsent: [nil].
        (c notNil and: [(c at: 1) between: 16 and: 18]) ifTrue: [
          x := get value: ((c at: 2) at: 1). y := get value: ((c at: 2) at: 2).
          d := self decide: (c at: 1) x: ((c at: 2) at: 1) y: ((c at: 2) at: 2) facts: (ctx at: #facts ifAbsent: [#()]).
          (d isNil and: [x notNil and: [y notNil]]) ifTrue: [d := self decide: (c at: 1) x: x y: y].
          d notNil ifTrue: [decide at: k put: (d ifTrue: [a at: 2] ifFalse: [a at: 3])]]].
      op = 30 ifTrue: [| ps |
        ps := (builder blocks at: (a at: 1) + 1) at: 1.
        1 to: (a at: 2) do: [:j | | q w old |
          q := ps at: j.
          (params includesKey: q) ifTrue: [
            w := get value: (a at: 2 + j).
            old := joins at: q ifAbsent: [nil].
            w notNil ifTrue: [joins at: q put: (old isNil ifTrue: [w] ifFalse: [Array with: ((old at: 1) min: (w at: 1)) with: ((old at: 2) max: (w at: 2))])]]]]].
    t := (b at: 3) last.
    (kids at: k) do: [:c | | sub |
      sub := Dictionary new.
      ctx keysAndValuesDo: [:key :w | sub at: key put: w].
      ((t at: 1) = 31 and: [(preds at: c) = 1 and: [((t at: 2) at: 2) ~= ((t at: 2) at: 3)]]) ifTrue: [| cmp |
        cmp := defs at: ((t at: 2) at: 1) ifAbsent: [nil].
        (cmp notNil and: [(cmp at: 1) between: 16 and: 18]) ifTrue: [
          self refine: sub op: (cmp at: 1) x: ((cmp at: 2) at: 1) y: ((cmp at: 2) at: 2)
            holds: c - 1 = ((t at: 2) at: 2) get: get]].
      self range: c kids: kids preds: preds defs: defs params: params ranges: ranges ctx: sub joins: joins decide: decide]
  ]
  "intervalle du résultat de IADD, ISUB, IMUL (borné par les SmallInteger : au-delà, désoptimisation)"
  range: op x: x y: y [
    | c lo hi |
    op = 13 ifTrue: [lo := (x at: 1) + (y at: 1). hi := (x at: 2) + (y at: 2)].
    op = 14 ifTrue: [lo := (x at: 1) - (y at: 2). hi := (x at: 2) - (y at: 1)].
    op = 15 ifTrue: [
      c := Array with: (x at: 1) * (y at: 1) with: (x at: 1) * (y at: 2) with: (x at: 2) * (y at: 1) with: (x at: 2) * (y at: 2).
      lo := c inject: (c at: 1) into: [:m :e | m min: e].
      hi := c inject: (c at: 1) into: [:m :e | m max: e]].
    ^Array with: (lo max: SmallInteger minVal) with: (hi min: SmallInteger maxVal)
  ]
  "comparaison ILT, ILE, IEQ décidée par les intervalles : true, false, ou nil"
  decide: op x: x y: y [
    op = 16 ifTrue: [(x at: 2) < (y at: 1) ifTrue: [^true]. (x at: 1) >= (y at: 2) ifTrue: [^false]].
    op = 17 ifTrue: [(x at: 2) <= (y at: 1) ifTrue: [^true]. (x at: 1) > (y at: 2) ifTrue: [^false]].
    op = 18 ifTrue: [
      ((x at: 1) = (x at: 2) and: [(y at: 1) = (y at: 2) and: [(x at: 1) = (y at: 1)]]) ifTrue: [^true].
      ((x at: 2) < (y at: 1) or: [(y at: 2) < (x at: 1)]) ifTrue: [^false]].
    ^nil
  ]
  "comparaison décidée par les faits des arêtes au-dessus ({a. b. strict} : a < b, ou a <= b)"
  decide: op x: x y: y facts: facts [
    | has |
    has := [:a :b :strict | facts anySatisfy: [:f | (f at: 1) = a and: [(f at: 2) = b and: [(f at: 3) or: [strict not]]]]].
    op = 16 ifTrue: [(has value: x value: y value: true) ifTrue: [^true]. (has value: y value: x value: false) ifTrue: [^false]].
    op = 17 ifTrue: [(has value: x value: y value: false) ifTrue: [^true]. (has value: y value: x value: true) ifTrue: [^false]].
    (op = 18 and: [(has value: x value: y value: true) or: [has value: y value: x value: true]]) ifTrue: [^false].
    ^nil
  ]
  "intervalles de x et y dans le bloc atteint quand la comparaison vaut holds, et le fait qu'elle donne"
  refine: ctx op: op x: x y: y holds: holds get: get [
    | rx ry nx ny f |
    f := op = 16
      ifTrue: [holds ifTrue: [Array with: x with: y with: true] ifFalse: [Array with: y with: x with: false]]
      ifFalse: [op = 17
        ifTrue: [holds ifTrue: [Array with: x with: y with: false] ifFalse: [Array with: y with: x with: true]]
        ifFalse: [nil]].
    f notNil ifTrue: [ctx at: #facts put: ((Set withAll: (ctx at: #facts ifAbsent: [#()])) add: f; yourself)].
    rx := get value: x. ry := get value: y.
    (rx isNil or: [ry isNil]) ifTrue: [^self].
    nx := rx copy. ny := ry copy.
    op = 16 ifTrue: [holds
      ifTrue: [nx at: 2 put: ((rx at: 2) min: (ry at: 2) - 1). ny at: 1 put: ((ry at: 1) max: (rx at: 1) + 1)]
      ifFalse: [nx at: 1 put: ((rx at: 1) max: (ry at: 1)). ny at: 2 put: ((ry at: 2) min: (rx at: 2))]].
    op = 17 ifTrue: [holds
      ifTrue: [nx at: 2 put: ((rx at: 2) min: (ry at: 2)). ny at: 1 put: ((ry at: 1) max: (rx at: 1))]
      ifFalse: [nx at: 1 put: ((rx at: 1) max: (ry at: 1) + 1). ny at: 2 put: ((ry at: 2) min: (rx at: 2) - 1)]].
    (op = 18 and: [holds]) ifTrue: [
      nx at: 1 put: ((rx at: 1) max: (ry at: 1)). nx at: 2 put: ((rx at: 2) min: (ry at: 2)). ny := nx copy].
    ((nx at: 1) <= (nx at: 2) and: [(ny at: 1) <= (ny at: 2)]) ifFalse: [^self].
    ctx at: x put: nx.
    ctx at: y put: ny
  ]
  "états de désoptimisation nommés par une instruction seulement, renumérotés"
  pruneDeopts [
    | keep map |
    keep := OrderedCollection new.
    map := Dictionary new.
    builder blocks do: [:b | (b at: 3) do: [:i | | a k |
      a := i at: 2.
      k := SsaInstr deoptOperand: (i at: 1) size: a size.
      k > 0 ifTrue: [| d |
        d := a at: k.
        (map includesKey: d) ifFalse: [map at: d put: keep size. keep add: (builder deopts at: d + 1)].
        a := a copy. a at: k put: (map at: d). i at: 2 put: a]]].
    builder deopts: keep
  ]
  builder [ ^builder ]
  run: anArray [
    | out |
    anArray do: [:sel | self perform: sel].
    out := builder code.
    out setDependencies: deps.
    out verify.
    ^out
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Association Behavior ByteArray CompiledMethod DeoptClosure DeoptFrame DeoptMap DeoptPoint Deoptimizer Dictionary Error False
  IdentityDictionary IdentitySet Object Optimizer OrderedCollection Set SmallInteger StAssembler StBytecodeReader String True
  WriteStream"
