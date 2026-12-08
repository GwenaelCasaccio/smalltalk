"Chemins rapides de l'interpréteur : SEND_ARITH (repli sur l'envoi normal), méthodes rapides
 (^self, ^ivar, setter) exécutées sans contexte, cache de méthodes vidé par génération,
 aiguillage appris des primitives"
Object subclass: Q [
  | a b |
  a [ ^a ]
  a: x [ a := x ]
  b: x [ b := x ]
  me [ ^self ]
  empty [ ]
  b [ ^b ]
  sum [ ^a + b ]
]
Q subclass: Q2 [
  a [ ^super a * 10 ]
  me [ ^#overridden ]
]
Object subclass: Num [
  | v |
  Num class >> v: x [ ^self new setV: x ]
  setV: x [ v := x ]
  v [ ^v ]
  + other [ ^Num v: v + other v ]
  < other [ ^v < other v ]
  = other [ ^(other isKindOf: Num) and: [v = other v] ]
  hash [ ^v hash ]
  printOn: s [ s nextPutAll: 'Num('; print: v; nextPutAll: ')' ]
]
Eval [
  | q q2 r max |
  "SEND_ARITH : SmallIntegers"
  (3 + 4) printNl. (3 - 10) printNl. (6 * 7) printNl.
  (1 < 2) printNl. (2 > 3) printNl. (2 <= 2) printNl. (3 >= 4) printNl.
  (5 = 5) printNl. (5 ~= 5) printNl. (5 == 5) printNl.
  "bornes : 2^62 - 1 est le plus grand SmallInteger"
  max := (1 bitShift: 61) - 1 + (1 bitShift: 61).
  max printNl.
  (max - 1) printNl.
  r := [max + 1] on: Error do: [:e | 'débordement'].
  r printNl.
  r := [4294967296 * 4294967296] on: Error do: [:e | 'débordement *'].
  r printNl.
  (max negated - 1 < 0) printNl.
  r := [max negated - 2] on: Error do: [:e | 'débordement -'].
  r printNl.
  "repli : autres receveurs ou arguments"
  ((Num v: 1) + (Num v: 2)) printNl.
  ((Num v: 1) < (Num v: 2)) printNl.
  ((Num v: 3) = (Num v: 3)) printNl.
  ((Num v: 3) ~= (Num v: 4)) printNl.
  (3 = 'trois') printNl.
  (3 ~= nil) printNl.
  ('abc' < 'abd') printNl.
  ('abc' = 'abc') printNl.
  ('abc' == 'abc' copy) printNl.
  (#sym == #sym) printNl.
  (nil == nil) printNl.
  r := [3 + nil] on: Error do: [:e | e messageText].
  r printNl.
  r := [nil + 3] on: MessageNotUnderstood do: [:e | e messageText].
  r printNl.
  "dans une boucle to:do: inlinée"
  r := 0. 1 to: 10 do: [:i | r := r + i]. r printNl.
  r := 0. 10 to: 1 by: -1 do: [:i | r := r * 2 + i]. r printNl.

  "méthodes rapides"
  q := Q new.
  (q a: 5) == q.
  (q a: 5; b: 6; sum) printNl.
  q a printNl.
  (q me == q) printNl.
  (q empty == q) printNl.
  q b printNl.
  q2 := Q2 new.
  q2 a: 7.
  q2 a printNl.
  q2 me printNl.
  "recompilation : une méthode rapide qui ne l'est plus, et l'inverse"
  Q compile: 'a [ ^a + 100 ]'.
  q a printNl.
  q2 a printNl.
  Q compile: 'sum [ ^b ]'.
  q sum printNl.
  Q compile: 'me [ ^42 ]'.
  q me printNl.
  "ajout dans une sous-classe après un premier envoi (cache)"
  q2 b printNl.
  Q2 compile: 'b [ ^#fromQ2 ]'.
  q2 b printNl.
  q b printNl.
  Q2 removeSelector: #b.
  q2 b printNl.
  "primitives : la même deux fois (groupe appris) ; une primitive qui n'est pas déclarée dans la table
   (21-primtable) est refusée à la compilation"
  (Array new: 3) size printNl.
  (Array new: 4) size printNl.
  ([Q compile: 'nope [ <primitive: 499> ^#repli ]'] on: CompileError do: [:e | e messageText]) printNl.
  (q respondsTo: #nope) printNl
]
