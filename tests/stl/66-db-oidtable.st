"Tables par oid de la base (DbOidTable, 89-db.st) : pages de 256 cases, clés hors pages (négatives,
 au-delà de MaxPaged, grands entiers, autres objets) dans un Dictionary à part, sans tableau
 démesuré ; protocole des dictionnaires utilisé par la base. Chemins des segments du journal gardés
 (DbLog>>pathOf:). Dictionary/IdentityDictionary : slotFor: écrit en ligne (même place des clés)."
Eval [ | t ks big d id log r n |
  t := DbOidTable new.
  ks := {0. 1. 255. 256. 257. 65535. 65536. 16777215. 16777216. -1. SmallInteger maxVal. SmallInteger minVal. 100000000000000000000. #sym. 'str'. nil}.
  ks doWithIndex: [:k :i | t at: k put: i * 10].
  t size printNl.
  (ks collect: [:k | t at: k]) printNl.
  (ks allSatisfy: [:k | t includesKey: k]) printNl.
  {t includesKey: 2. t includesKey: 16777214. t includesKey: -2. t includesKey: 'autre'. t at: 3 ifAbsent: [#absent]} printNl.
  "pages créées seulement pour les petites clés : la plus grande paginée (16777215) en crée une seule"
  ((t instVarAt: 1) size <= 65536) printNl.
  "valeur nil gardée, remplacement sans compter deux fois"
  t at: 7 put: nil. t at: 7 put: nil. t at: 1 put: #un.
  {t size. t includesKey: 7. t at: 7. t at: 1} printNl.
  "ordre de parcours : oids croissants, puis les clés à part (ordre du Dictionary)"
  (t keys asArray first: 9) printNl.
  "retraits"
  {t removeKey: 256. t removeKey: SmallInteger maxVal. t removeKey: 'str'. t removeKey: 12345 ifAbsent: [#non]. t removeKey: #autre ifAbsent: [#non]} printNl.
  {t size. t includesKey: 256. t at: 256 ifAbsent: [#parti]} printNl.
  ([t at: 12345] on: Error do: [:e | e messageText]) printNl.
  ([t at: #autre] on: Error do: [:e | e messageText]) printNl.
  ([t removeKey: 999] on: Error do: [:e | e messageText]) printNl.
  {t at: 99 ifAbsentPut: [#neuf]. t at: 99 ifAbsentPut: [#autre]} printNl.
  "comptes et contenus d'accord avec un Dictionary sur une suite d'opérations"
  big := DbOidTable new. d := Dictionary new.
  1 to: 3000 do: [:i | | k | k := i * 7919 \\ 5003. big at: k put: i. d at: k put: i].
  1 to: 3000 by: 3 do: [:i | | k | k := i * 7919 \\ 5003. big removeKey: k ifAbsent: [nil]. d removeKey: k ifAbsent: [nil]].
  n := 0. big keysAndValuesDo: [:k :v | (d at: k) = v ifTrue: [n := n + 1]].
  {big size = d size. (d keys allSatisfy: [:k | (big at: k) = (d at: k)]). n = d size. d size} printNl.
  "Dictionary : nil comme clé, retrait puis recherche, chaînes égales ; IdentityDictionary : identité"
  d := Dictionary new. d at: nil put: 1. d at: 'ab' put: 2. d at: 3 put: 3.
  {d at: nil. d at: 'a' , 'b'. d includesKey: 'ab' copy. d includesKey: 4. (d removeKey: 'ab'). d includesKey: 'ab'. d size} printNl.
  ([d at: #zut] on: Error do: [:e | e messageText]) printNl.
  id := IdentityDictionary new. r := 'cle'. id at: r put: 1. id at: r copy put: 2.
  {id size. id at: r. id includesKey: 'cle'. id includesKey: r} printNl.
  "chemins des segments"
  log := DbLog new setDir: '/x/db'.
  {log pathOf: 1. log pathOf: 256. log pathOf: 257. log pathOf: 0. (log pathOf: 3) == (log pathOf: 3)} printNl
]
