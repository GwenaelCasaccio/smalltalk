"Segment commun du modèle des conteneurs (multicœur, étape 1 : #226) : le modèle compacte son ancien
 tas, qui devient un segment que ses copies partagent en copie à l'écriture (pages communes) ; le GC
 d'une copie ne le marque ni ne le balaie, et ne parcourt que ses objets qui désignent un objet
 privé (cartes notées par la barrière). Une classe du noyau modifiée dans une copie ne l'est pas
 dans les autres ; un objet privé désigné seulement depuis le segment survit aux cycles complets ;
 le tas reste cohérent (heap-verify : objet du segment à carte non notée = ne désigne que le
 segment)"
Eval [ | a b c |
  "objets de l'hôte faits avant le modèle : dans son segment commun"
  Smalltalk at: #ZzPerm put: (Array with: 'un' with: 'deux' with: 'trois').
  Smalltalk at: #ZzPerm2 put: (OrderedCollection withAll: #(1 2 3)).
  VmWorld makeTemplate.
  a := VmWorld fromTemplate.
  b := VmWorld fromTemplate.
  "le segment est posé dans le modèle, donc dans ses copies ; pas chez l'hôte"
  ((Lisp evaluate: 'perm-hi') = 0) printNl.
  (a evaluate: '(Lisp evaluate: ''perm-hi'') > 0') printNl.
  "méthode ajoutée à une classe du segment, global ajouté : dans a seulement"
  (a evaluate: 'Integer compile: ''zzShared ^self * 6''. 7 zzShared') printNl.
  (b evaluate: '7 respondsTo: #zzShared') printNl.
  (a evaluate: 'Smalltalk at: #ZzKeep put: ((1 to: 3000) collect: [:i | i printString -> (Array new: 3 withAll: i)]). (Smalltalk at: #ZzKeep) size') printNl.
  c := VmWorld fromTemplate.
  (c evaluate: '{7 respondsTo: #zzShared. Smalltalk includesKey: #ZzKeep}') printNl.
  "cycles complets dans a (objets privés désignés seulement depuis le segment : la méthode depuis
   le dictionnaire de méthodes d'Integer, le tableau depuis Smalltalk), puis vérification du tas"
  (a evaluate: '1 to: 3 do: [:k | 1 to: 20000 do: [:i | Array new: 20]. Smalltalk gcAtOnce].
    {7 zzShared. ((Smalltalk at: #ZzKeep) inject: 0 into: [:s :x | s + (x value at: 3)]). (Smalltalk at: #ZzKeep) last key. Lisp evaluate: ''(heap-verify)''}') printNl.
  "pendant un cycle par étapes, une écriture dans le segment (barrière : la valeur est grisée)"
  (a evaluate: '| r | Smalltalk gc. Integer compile: ''zzOther ^#(1 2 3) , #(4)''. Smalltalk at: #ZzKeep put: nil. Smalltalk at: #ZzKeep2 put: (Array new: 5 withAll: ''x''). Smalltalk gcAtOnce. Smalltalk gcAtOnce.
    {3 zzOther. (Smalltalk at: #ZzKeep2) last. Lisp evaluate: ''(heap-verify)''}') printNl.
  (b evaluate: 'Smalltalk gcAtOnce. Lisp evaluate: ''(heap-verify)''') printNl.
  "become: et becomeForward: d'objets du segment, hachage d'identité"
  (b evaluate: '| p q h r | p := Smalltalk at: #ZzPerm. q := Smalltalk at: #ZzPerm2. h := q identityHash.
    r := Array with: (String new: 5 withAll: $z) with: (1 to: 1000) asArray.
    p become: r. q becomeForward: (OrderedCollection withAll: #(7 8 9)).
    1 to: 20000 do: [:i | Array new: 20]. Smalltalk gcAtOnce. Smalltalk gcAtOnce.
    {(Smalltalk at: #ZzPerm) first. ((Smalltalk at: #ZzPerm) at: 2) size. r first. (Smalltalk at: #ZzPerm2) asArray. (Smalltalk at: #ZzPerm2) identityHash = h. Lisp evaluate: ''(heap-verify)''}') printNl.
  (c evaluate: '{Smalltalk at: #ZzPerm. (Smalltalk at: #ZzPerm2) asArray}') printNl.
  "le compactage (tout bouge) défait le segment : la copie reste cohérente"
  (b evaluate: 'Lisp evaluate: ''(gc-compact!)''. {Lisp evaluate: ''perm-hi''. 7 respondsTo: #zzShared. Lisp evaluate: ''(heap-verify)''}') printNl.
  {a. b. c} do: [:w | w kill].
  (3 + 4) printNl
]
