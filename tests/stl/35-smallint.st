"SmallIntegers sur 63 bits pour toutes les opérations (-2^62 .. 2^62 - 1) ; au-delà : erreur de
 débordement (pas de grands entiers), aussi par le chemin rapide SEND_ARITH et la primitive"
Eval [
  | max min try ops sq |
  max := SmallInteger maxVal. min := SmallInteger minVal.
  {max. min. max = 4611686018427387903. min = (max negated - 1)} printNl.
  "résultat ou message d'erreur"
  try := [:blk | [blk value] on: Error do: [:e | e messageText]].
  "multiplication : plus de limite à 32 bits par opérande"
  sq := 2147483647.
  {try value: [2147483648 * 2]. try value: [sq * sq]. try value: [3037000499 * 3037000499].
   try value: [3037000500 * 3037000500]. try value: [max * 1]. try value: [1 * max]. try value: [max * -1].
   try value: [min * 1]. try value: [min * -1]. try value: [max * 2]. try value: [min * 2].
   try value: [(1 bitShift: 31) * (1 bitShift: 30)]. try value: [(1 bitShift: 31) * (1 bitShift: 31)]
   } do: [:r | r printNl].
  "même calcul par perform: (primitive, pas le chemin rapide du générateur)"
  {try value: [max perform: #* with: 1]. try value: [min perform: #* with: -1].
   try value: [2147483648 perform: #* with: 2]} printNl.
  "addition, soustraction, aux bornes"
  {try value: [max + 1]. try value: [max - -1]. try value: [min - 1]. try value: [min + -1].
   try value: [max + min]. try value: [min negated]. try value: [min abs]. try value: [max negated]} printNl.
  "division : minVal par -1 ne tient pas"
  {try value: [min // -1]. try value: [min quo: -1]. try value: [min \\ -1]. try value: [min rem: -1].
   try value: [min // 1]. try value: [max // -1]. try value: [min // 2]. try value: [-7 // 2]. try value: [-7 quo: 2].
   try value: [-7 \\ 2]. try value: [-7 rem: 2]} printNl.
  "décalages et opérations sur les bits"
  {try value: [1 bitShift: 61]. try value: [1 bitShift: 62]. try value: [-1 bitShift: 62].
   try value: [max bitAnd: 255]. try value: [min bitOr: 0]. try value: [max bitXor: -1]} printNl.
  "factorielles et puissances"
  {try value: [20 factorial]. try value: [21 factorial]. try value: [(2 raisedTo: 61)]. try value: [(2 raisedTo: 62)].
   try value: [(3 raisedTo: 39)]. try value: [(3 raisedTo: 40)]} printNl.
  "boucle to:do: et accumulation dans les grands entiers"
  ops := 1. 1 to: 39 do: [:i | ops := ops * 3].
  ops printNl.
  (try value: [ops * 3]) printNl.
  "rem: et quo: sur toutes les combinaisons de signes"
  {7 rem: 2. -7 rem: 2. 7 rem: -2. -7 rem: -2. 6 rem: 3. -6 rem: 3. 7 quo: -2. -7 quo: -2. try value: [7 rem: 0]} printNl.
  "Wire : tous les SmallIntegers"
  ops := {0. 1. -1. 63. 64. -64. -65. 8191. 8192. 1073741823. -1073741824. 3000000000. -3000000000.
    (1 bitShift: 56). (1 bitShift: 56) - 1. max. min. max - 1. min + 1}.
  (ops allSatisfy: [:v | (Wire decode: (Wire encode: v)) = v]) printNl.
  {(Wire encode: max) size. (Wire encode: min) size. (Wire encode: 63) size. (Wire encode: 64) size} printNl.
  "valeurs déjà codées avant (zigzag LEB128) : mêmes octets"
  #(300 -300) do: [:v | | e | e := Wire encode: v. ((1 to: e size) collect: [:i | (e at: i) value]) printNl].
  "décodage borné : 10 octets refusés"
  sq := String new: 11.
  sq at: 1 put: (Character value: 3).
  2 to: 10 do: [:i | sq at: i put: (Character value: 255)].
  sq at: 11 put: (Character value: 1).
  (try value: [Wire decode: sq]) printNl.
  'fin' printNl
]
