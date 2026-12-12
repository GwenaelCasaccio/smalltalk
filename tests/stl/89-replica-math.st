"Plan Croquet, étape 1 : mathématiques identiques bit à bit sur toutes les plateformes. Les
 fonctions (FMath, FBin) passent par libm (Rust pur) et non par celle de la plateforme : ce fichier
 attendu est le même sous x86_64, aarch64, macOS et dans la page (wasm32). L'écriture la plus courte
 d'un flottant se relit à l'identique : deux écritures égales = mêmes bits. Un NaN a toujours les
 mêmes bits (NaN canonique)."
Eval [
  | xs show pi |
  pi := Float pi.
  xs := {0.0. -0.0. 1.0e-310. 1.0e-8. 0.1. 0.5. 1.0. 2.0. pi / 4. pi / 2. pi. 3.0e1. 1.0e5. 1.0e22. 1.0e300. -0.7. -3.5. Float infinity}.
  show := [:name :blk |
    Transcript show: name; show: ' :'.
    xs do: [:x | Transcript show: ' '; show: ([blk value: x] on: Error do: [:e | 'erreur']) printString].
    Transcript cr].
  show value: 'sqrt' value: [:x | x sqrt].
  show value: 'sin' value: [:x | x sin].
  show value: 'cos' value: [:x | x cos].
  show value: 'tan' value: [:x | x tan].
  show value: 'arcSin' value: [:x | (x / 1.0e300) arcSin].
  show value: 'arcCos' value: [:x | (x / 1.0e300) arcCos].
  show value: 'arcTan' value: [:x | x arcTan].
  show value: 'exp' value: [:x | x exp].
  show value: 'ln' value: [:x | x ln].
  show value: 'log' value: [:x | x log].
  show value: 'raisedTo: 0.37' value: [:x | x raisedTo: 0.37].
  show value: '1.7 raisedTo:' value: [:x | 1.7 raisedTo: x].
  show value: 'arcTan: -2.5' value: [:x | x arcTan: -2.5].
  show value: 'rem: 0.3' value: [:x | x rem: 0.3].
  show value: 'floor' value: [:x | [x floor] on: Error do: [:e | #trop]].
  show value: 'rounded' value: [:x | [x rounded] on: Error do: [:e | #trop]].
  "une suite qui accumule les écarts d'un dernier bit"
  ((1 to: 2000) inject: 0.5 into: [:a :i | (a * 3.7) sin + (i ln * a) cos]) printNl.
  '--- NaN canonique' displayNl.
  {-1.0 sqrt hash = Float nan hash. (Float infinity - Float infinity) hash = Float nan hash. -1.0 ln hash = Float nan hash.
   (0.0 raisedTo: -0.0 - Float infinity) printString. (Float infinity * 0.0) hash = Float nan hash} printNl.
  {Float nan printString. (Float nan * -1.0) printString} printNl
]
