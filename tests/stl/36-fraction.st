"Fractions (plan des nombres) : Integer>>/ rend une fraction réduite quand la division n'est pas
 exacte ; arithmétique, comparaisons et égalité entre entiers, fractions et flottants (généralité)."
Eval [
  | h t try |
  try := [:blk | [blk value] on: ZeroDivide do: [:e | 'ZeroDivide : ' , e messageText]].
  h := 1 / 2.
  {7 / 2. 6 / 3. -6 / 4. 6 / -4. 0 / 5. 1 / 3} printNl.
  {h class. (6 / 3) class. h numerator. h denominator. (-6 / 4) numerator. (-6 / 4) denominator} printNl.
  {h + (1 / 3). h - (1 / 3). h * (2 / 3). h / (1 / 4). h + h. h * 2. 2 * h. 1 - h. h + 1} printNl.
  {h < (2 / 3). (2 / 3) < h. h < 1. 1 < h. h <= h. h >= (1 / 3). h > 0} printNl.
  {h = (2 / 4). h = (1 / 3). h = 1. 1 = h. (4 / 2) = 2. h ~= (1 / 3). h = 'x'} printNl.
  {(Set new add: (1 / 2); add: (2 / 4); add: (3 / 6); yourself) size. (2 / 4) hash = h hash} printNl.
  '--- avec les flottants' displayNl.
  {h asFloat. h + 1 asFloat. 1 asFloat + h. h = (1 asFloat / 2). (1 asFloat / 2) = h. h < 1 asFloat} printNl.
  {(1 / 3) asFloat. (2 / 3) + (1 asFloat / 3)} printNl.
  '--- conversions et fonctions' displayNl.
  {(7 / 2) truncated. (-7 / 2) truncated. (7 / 2) floor. (-7 / 2) floor. (7 / 2) ceiling. (-7 / 2) ceiling.
   (7 / 2) rounded. (-7 / 2) rounded. (5 / 3) rounded} printNl.
  {(7 / 2) // 1. (7 / 2) \\ 1. (-7 / 2) \\ 1. (7 / 2) negated. (7 / 2) reciprocal. (1 / 7) reciprocal. (-2 / 3) abs} printNl.
  {(2 / 3) raisedTo: 3. (2 / 3) raisedTo: -2. (2 / 3) squared. (1 / 4) sqrt} printNl.
  {7 // (1 / 2). 7 \\ (2 / 3). 7 quo: (2 / 3)} printNl.
  (((1 to: 10) inject: 0 into: [:a :i | a + (1 / i)])) printNl.
  ((1 to: 4) collect: [:i | i / 4]) printNl.
  ({3 / 4. 1 / 3. 2. 1 / 2} asSortedCollection) asArray printNl.
  '--- erreurs' displayNl.
  (try value: [1 / 0]) displayNl.
  (try value: [h / 0]) displayNl.
  (try value: [(0 / 1) reciprocal]) displayNl.
  ([h + 'x'] on: Error do: [:e | e messageText]) displayNl
]
