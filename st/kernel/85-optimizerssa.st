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
   30 JUMP b n:u8 v*n           31 BRANCH v b b (blocs sans paramètre)
   32 RETURN v                  33 DEOPT d

 Table de désoptimisation : un état par entrée, Array de cadres du plus extérieur au plus intérieur ;
 un cadre est #(méthode pc receveur cases pile), receveur, cases et pile étant des numéros de valeurs
 (objet ou entier) : les cadres d'origine reprennent par Optimizer mirror deoptimize:above:frames:.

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
  isTerminator [ ^op >= 30 ]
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
  trampoline [
    | m |
    m := CompiledMethod basicNew.
    m instVarAt: 1 put: method numArgs.
    m instVarAt: 2 put: method numTemps + (method instVarAt: 3).
    m instVarAt: 3 put: 4.
    m instVarAt: 4 put: (Array with: self with: #runIn:).
    m instVarAt: 5 put: #[4 0 32 15 1 1 17].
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
  | ssa code pos blocks types defBlock defPos guards dom literals deopts readers |
  SsaVerifier class >> on: aSsaCode [ ^self new setSsa: aSsaCode ]
  SsaVerifier class >> nameOf: op [
    | t |
    t := #(1 'const' 2 'self' 3 'arg' 4 'intk' 5 'send' 7 'guardclass' 8 'guardint' 9 'unbox' 10 'box' 11 'field'
      12 'setfield' 13 'iadd' 14 'isub' 15 'imul' 16 'ilt' 17 'ile' 18 'ieq' 20 'ident' 21 'tobool' 22 'boolobj'
      23 'loopcheck' 30 'jump' 31 'branch' 32 'return' 33 'deopt').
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
    op = 30 ifTrue: [| n | args add: self u16. n := self u8. args add: n. n timesRepeat: [args add: self u16]].
    op = 31 ifTrue: [args add: self u16; add: self u16; add: self u16].
    op = 32 ifTrue: [args add: self u16].
    op = 33 ifTrue: [args add: self dpt].
    ((#(1 2 3 4 5 7 8 9 10 11 12 13 14 15 16 17 18 20 21 22 23 30 31 32 33) includes: op)) ifFalse: [^self fail: 'opcode inconnu'].
    result notNil ifTrue: [
      next >= nv ifTrue: [^self fail: 'plus de valeurs que déclaré'].
      types at: next + 1 put: result. defBlock at: next + 1 put: k. defPos at: next + 1 put: j.
      ^SsaInstr op: op args: args asArray value: next].
    ^SsaInstr op: op args: args asArray value: nil
  ]
  "--- dominance (ensembles, point fixe ; les blocs non atteints ne dominent ni ne sont dominés)"
  computeDominators [
    | n preds reach changed all |
    n := blocks size.
    preds := (1 to: n) collect: [:k | OrderedCollection new].
    blocks doWithIndex: [:b :k | b successors do: [:s | (preds at: s + 1) add: k]].
    reach := Set new.
    self reach: 1 into: reach.
    all := Set withAll: reach.
    dom := Array new: n.
    1 to: n do: [:k | dom at: k put: (k = 1 ifTrue: [Set with: 1] ifFalse: [Set withAll: all])].
    changed := true.
    [changed] whileTrue: [
      changed := false.
      2 to: n do: [:k | (reach includes: k) ifTrue: [| d |
        d := nil.
        (preds at: k) do: [:p | (reach includes: p) ifTrue: [
          d := d isNil ifTrue: [Set withAll: (dom at: p)] ifFalse: [d select: [:x | (dom at: p) includes: x]]]].
        d := d isNil ifTrue: [Set new] ifFalse: [d].
        d add: k.
        d size = (dom at: k) size ifFalse: [dom at: k put: d. changed := true]]]].
    readers := reach
  ]
  reach: k into: aSet [
    | work |
    work := OrderedCollection with: k.
    [work isEmpty] whileFalse: [| b |
      b := work removeLast.
      (aSet includes: b) ifFalse: [
        aSet add: b.
        (blocks at: b) successors do: [:s | work add: s + 1]]]
  ]
  "la valeur v est définie avant la position j du bloc k, sur tout chemin"
  dominates: v at: k pos: j [
    | b |
    (v isInteger and: [v >= 0 and: [v < types size]]) ifFalse: [^false].
    b := defBlock at: v + 1.
    b = k ifTrue: [^(defPos at: v + 1) < j].
    ^(dom at: k) includes: b
  ]
  use: v type: t at: k pos: j [
    (self dominates: v at: k pos: j) ifFalse: [^self fail: 'valeur v' , v printString , ' utilisée sans être définie avant'].
    (t notNil and: [(types at: v + 1) ~= t]) ifTrue: [^self fail: 'valeur v' , v printString , ' de mauvais type']
  ]
  "une garde (classe ou #int) sur v, à la position (k, j), qui domine la position donnée"
  guarded: v by: aTest at: k pos: j [
    (guards at: v + 1) ifNil: [^false].
    ^(guards at: v + 1) anySatisfy: [:g |
      (aTest value: (g at: 1)) and: [(g at: 2) = k ifTrue: [(g at: 3) < j] ifFalse: [(dom at: k) includes: (g at: 2)]]]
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
    op = 32 ifTrue: [self use: (a at: 1) type: 0 at: k pos: j].
    "chaque état de désoptimisation : ses valeurs définies au point où il sert"
    (#(5 7 8 13 14 15 21 33) includes: op) ifTrue: [self checkDeopt: a last at: k pos: j]
  ]
  checkDeopt: d at: k pos: j [
    (deopts at: d + 1) do: [:f |
      self use: (f at: 3) type: nil at: k pos: j.
      ((f at: 4) , (f at: 5)) do: [:v |
        self use: v type: nil at: k pos: j.
        (types at: v + 1) = 2 ifTrue: [^self fail: 'booléen brut dans un état de désoptimisation']].
      (types at: (f at: 3) + 1) = 2 ifTrue: [^self fail: 'booléen brut dans un état de désoptimisation']]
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
        r := StBytecodeReader on: m.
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
      {f at: 1. f at: 2. self v: (f at: 3). (f at: 4) collect: [:n | self v: n]. (f at: 5) collect: [:n | self v: n]}].
    Optimizer mirror deoptimize: context above: nil frames: frames.
    ^SsaError new signal: 'la désoptimisation n''a pas repris'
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
    ((blocks at: current + 1) at: 3) add: (Array with: op with: anArray with: aBoolean).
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
          small := (op = 3 and: [k = 1]) or: [((op = 5 or: [op = 30]) and: [k = 2]) or: [(op = 11 or: [op = 12]) and: [k = 2]]].
          small ifTrue: [s add: x] ifFalse: [self put16: x on: s]]]].
    ^ByteArray withAll: s
  ]
  put16: n on: s [ s add: (n bitAnd: 255); add: (n bitShift: -8) ]
  code [ ^SsaCode method: method code: self bytes literals: literals asArray deopts: deopts asArray ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior ByteArray CompiledMethod Error Object Optimizer OrderedCollection Set
  SmallInteger StBytecodeReader String WriteStream"
