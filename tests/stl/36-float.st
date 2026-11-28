"Flottants (plan des nombres, étape 3) : SmallFloat64 immédiats et BoxedFloat64, arithmétique,
 comparaisons, généralité avec les entiers, = et hash, écriture et lecture, fonctions. Pas encore de
 littéraux : les flottants viennent de asFloat, de / et de Float readFrom:."
Eval [
  | f half big tiny try d |
  try := [:blk | [blk value] on: Error do: [:e | 'Error : ' , e messageText]].
  f := [:s | Float readFrom: s].
  half := 1 asFloat / 2.
  half printNl.
  half class printNl.
  (half + 1) printNl.
  (1 + half) printNl.
  (3 - half) printNl.
  (half * 4) printNl.
  (1 / 3 asFloat) printNl.
  (7 / 2) printNl.
  (7 / 2 asFloat) printNl.
  {half < 1. 1 < half. half <= half. 2 > half. half >= 3} printNl.
  {half = (1 / 2 asFloat). 2 asFloat = 2. 2 = 2 asFloat. half = 'x'. half ~= half. 3 ~= 3 asFloat} printNl.
  (2 asFloat hash = 2 hash) printNl.
  (Set new add: 2; add: 2 asFloat; add: half; yourself) size printNl.
  '--- objets (exposants extrêmes)' displayNl.
  big := f value: '1e300'.
  tiny := f value: '5e-324'.
  {big class. tiny class. (big * big) class} printNl.
  {big printString. tiny printString. (big * big) printString. (big * big) negated printString} printNl.
  {(f value: 'NaN') isNaN. (big * big) isInfinite. big isFinite. half isNaN} printNl.
  ((f value: 'NaN') = (f value: 'NaN')) printNl.
  (big * 0) printNl.
  (big / big) printNl.
  '--- écriture' displayNl.
  {f value: '0.1'. f value: '1e16'. f value: '1e-7'. f value: '-0.0'. f value: '123456789.25'} printNl.
  ((f value: '0.1') + (f value: '0.2')) printNl.
  (f value: 'bof') printNl.
  ((f value: '2.5') printString = '2.5') printNl.
  ((f value: (f value: '0.3') printString) = (f value: '0.3')) printNl.
  '--- conversions' displayNl.
  {(f value: '2.7') truncated. (f value: '-2.7') truncated. (f value: '2.5') rounded. (f value: '-2.5') rounded.
   (f value: '2.7') floor. (f value: '-2.7') floor. (f value: '2.1') ceiling} printNl.
  {(f value: '2.75') fractionPart. (f value: '2.75') integerPart} printNl.
  (try value: [big truncated]) displayNl.
  (try value: [(f value: 'NaN') truncated]) displayNl.
  (try value: [half + 'x']) displayNl.
  (try value: [3 + nil]) displayNl.
  '--- fonctions' displayNl.
  {2 sqrt. 1 asFloat exp. 1 asFloat ln. (f value: '1000') log. 2 asFloat raisedTo: 10. Float pi. Float e} printNl.
  {(f value: '7.5') \\ 2. (f value: '-7.5') \\ 2. (f value: '-7.5') rem: 2. (f value: '7.5') // 2} printNl.
  {(f value: '-1.5') abs. half negated. half squared. Float pi sin abs < (f value: '1e-15')} printNl.
  '--- collections et boucles' displayNl.
  d := 0.
  1 to: 1000 do: [:i | d := d + (1 / i asFloat)].
  d printNl.
  ((1 to: 5) collect: [:i | i asFloat / 4]) printNl.
  ({3 asFloat. 1. half. 2} asSortedCollection: [:a :b | a <= b]) asArray printNl.
  ((1 to: 10) inject: 0 into: [:a :i | a + (i asFloat sqrt)]) printNl
]
