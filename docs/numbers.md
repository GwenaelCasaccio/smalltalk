# Les nombres

Le Smalltalk de ce dépôt a quatre sortes de nombres : les entiers, petits ou grands, les flottants et les fractions. Un calcul passe de l'une à l'autre tout seul ; ce guide dit quand, et ce que cela coûte.

```smalltalk
3 + 4                      "7"
7 / 2                      "(7/2)"
7 / 2.0                    "3.5"
30 factorial               "265252859812191058636308480000000"
(2 raisedTo: 100) // 3     "422550200076076467165567735125"
0.1 + 0.2                  "0.30000000000000004"
1 / 3 + (1 / 6)            "(1/2)"
```

## Entiers

`SmallInteger` couvre −2^62 à 2^62 − 1 : la valeur est dans le mot lui-même, sans objet, et l'arithmétique est la plus rapide. Un résultat qui sort de ces bornes devient un **grand entier** (`LargePositiveInteger` ou `LargeNegativeInteger`), et un grand entier qui y revient redevient un `SmallInteger` :

```smalltalk
SmallInteger maxVal + 1             "4611686018427387904, un LargePositiveInteger"
(SmallInteger maxVal + 1 - 1) class "SmallInteger"
SmallInteger minVal // -1           "4611686018427387904"
```

Tout le protocole des entiers marche pour les deux : `+ - * // \\ quo: rem: gcd: lcm: factorial raisedTo:`, les comparaisons, `even`, `odd`, `printString:` (bases 2 à 36), `Integer readFrom:radix:`. Les opérations bit à bit (`bitAnd: bitOr: bitXor: bitShift:`) suivent le complément à deux, négatifs compris : `-1 bitXor: (2 raisedTo: 70)` vaut `-1180591620717411303425`.

`//` et `\\` arrondissent vers −∞ (le reste a le signe du diviseur), `quo:` et `rem:` vers zéro (le reste a le signe du dividende). `raisedTo:` procède par carrés ; un exposant négatif donne une fraction.

**Taille bornée.** Un grand entier tient en 32 Ko au plus, soit environ 79 000 chiffres décimaux : `10000 factorial` passe, `2 raisedTo: 300000` signale « integer too large ».

**Calculs longs préemptibles.** Une primitive n'est jamais interrompue. La multiplication de deux grands facteurs ne se fait donc pas d'un seul appel : au-delà d'environ 340 octets par facteur, la primitive échoue et son code de repli applique l'algorithme de Karatsuba en Smalltalk (`Integer class>>karatsuba:with:`), avec des appels bornés de la primitive (≈ 5 ms au plus). Le processus peut être préempté entre deux appels : un produit de 16 Ko prend environ 4,5 s virtuelles, pendant lesquelles le reste du système continue. Même chose pour la division (division longue par tranches d'octets du dividende), l'écriture (`printString:` au-delà de 512 octets : divisions courtes répétées) et la lecture (`readFrom:radix:` au-delà de 1 200 caractères : deux moitiés). Reste d'un bloc : un littéral entier très long dans un source, lu pendant la compilation.

## Flottants

Les flottants sont des doubles IEEE 754. La plupart sont **immédiats** (`SmallFloat64`, codage de Spur) : comme un `SmallInteger`, ils ne sont pas des objets du tas. Les autres, très grands, très petits, infinis ou NaN, sont des `BoxedFloat64` d'un mot. Les deux ont le même protocole, celui de `Float` :

```smalltalk
2 sqrt                     "1.4142135623730951"
Float pi sin abs < 1.0e-15 "true"
1.5e300 * 1.0e300          "inf"
-7.5 \\ 2                  "0.5"
2.7 floor                  "2"
1.0e30 truncated           "1000000000000000019884624838656"
```

`printString` donne l'écriture la plus courte qui se relit à l'identique : `0.1`, `1.0e16`, `-0.0`, `inf`, `NaN`. `Float readFrom: '2.5e-3'` relit (nil pour un texte invalide).

Les fonctions sont `sqrt sin cos tan arcSin arcCos arcTan exp ln log log: raisedTo: arcTan:`, les arrondis `truncated rounded floor ceiling fractionPart integerPart`, les prédicats `isNaN isInfinite isFinite`. `truncated` et ses dérivés rendent un entier exact, grand si besoin ; NaN et les infinis signalent une erreur. Les fonctions donnent les **mêmes bits sur toutes les plateformes** (natif x86_64, aarch64, macOS, page web) : elles passent par `libm` (Rust pur) et non par la bibliothèque du système, quitte à un dernier bit d'écart avec la valeur exacte (`1.0 exp` = `2.7182818284590455`, `Float e` = `2.718281828459045`) ; un NaN a toujours les mêmes bits. C'est ce qui permet des VM répliquées (`docs/journal/croquet.md`).

## Fractions

Une division entière qui ne tombe pas juste donne une `Fraction` :

```smalltalk
7 / 2            "(7/2)"
6 / 3            "2"
(1 / 3) + (2 / 3) "1"
(3 / 4) asFloat  "0.75"
(2 / 3) rounded  "1"
```

Une fraction est toujours réduite. Son dénominateur est positif et plus grand que 1 : sinon le résultat est un entier. Numérateur et dénominateur peuvent être de grands entiers. La division par zéro signale `ZeroDivide`.

## Mélanger les genres

Chaque genre a une **généralité** : Integer 10, Fraction 20, Float 30. Une opération entre deux genres différents est refaite dans le plus général des deux : entier + fraction = fraction, fraction + flottant = flottant, et `(2 raisedTo: 70) + 0.5` est un flottant. L'égalité suit la même règle : `0.5 = (1 / 2)` et `(2 raisedTo: 70) = (2 raisedTo: 70) asFloat` sont vrais, et les hachages concordent (un flottant entier a le hachage de l'entier égal).

Ajouter un genre de nombre revient à donner `generality` et `coerce:` à sa classe. Le code de repli des primitives arithmétiques s'appuie sur `retry:coercing:` et `retryEqualityCoercing:` de `Number` pour faire la conversion.

`asFloat` d'un grand entier passe par son écriture décimale, coupée à 40 chiffres significatifs. Dans un cas exactement à mi-chemin entre deux doubles, l'arrondi peut donc être faux d'une unité au dernier rang.

## Littéraux

```smalltalk
3.14   -2.5e-3   1.0e16          "flottants : un point entre deux chiffres, exposant facultatif"
123456789012345678901234567890   "entier : grand au-delà de 2^62"
16rFFFFFFFFFFFFFFFFFFFF  -16rFF  "bases 2 à 36"
1e10   25e2                      "entier avec exposant : 10000000000, 2500"
#(1.5 -2.25 99999999999999999999) "dans un tableau littéral"
```

`1.` reste l'entier 1 suivi d'un point, qui termine l'instruction. Un exposant entier vaut au plus 10 000, et un flottant qui dépasse les doubles vaut l'infini. Les deux compilateurs, celui du runtime en Lisp et celui écrit en Smalltalk, produisent les mêmes méthodes, et la coloration du bureau reconnaît ces littéraux.

## Hors du système

- **Conteneurs, vats et Wire.** Les trois genres sont copiés comme des valeurs : `w evaluate: '2 raisedTo: 100'` rend le grand entier. Wire les encode par des types à part : 9 pour un flottant (son écriture la plus courte), 10 pour un grand entier (sa magnitude), 11 pour une fraction (vérifiée à la lecture).
- **Valeurs gelées.** Les grands entiers et les `BoxedFloat64` sont gelés dès leur création : ce sont des valeurs. Entre vats légers et à travers une membrane, ils passent donc tels quels ; une fraction, objet ordinaire, est recopiée.
- **Base objet.** Flottants et grands entiers sont enregistrés comme des valeurs, sans identité ; une fraction est un objet comme un autre.
- **Registre de données.** `DataType integer` accepte les grands entiers. `DataType float` et `DataType number` (entier, flottant ou fraction) acceptent des bornes : `min:max:`.
- **Inspecteur.** Un flottant y montre son écriture, son genre (immédiat ou non), sa partie entière et sa partie fractionnaire. Un grand entier y montre ses écritures décimale et hexadécimale, son nombre d'octets et son signe, au lieu de ses octets bruts.

## Typage

Les déclarations utilisent des signatures génériques bornées. `<N: Number> + N -> N` sur Integer veut dire qu'un entier plus un flottant est un flottant, et un entier plus un entier un entier. `/ Number -> Number` couvre le cas d'une fraction. Un entier littéral est typé `Integer`, qui comprend les grands entiers.

## Sous le capot

Pour aller plus loin : [`docs/journal/vm.md`](journal/vm.md) (instructions flottantes de la VM) et [`docs/journal/smalltalk.md`](journal/smalltalk.md) (conventions du runtime, plan des nombres) ; les règles du runtime sont résumées dans [`AGENTS.md`](../AGENTS.md).

- **VM** : instructions flottantes `FAdd`… `TextToF` (opcodes 78-91), compilées en natif par le JIT. Le Lisp les utilise sous les noms `f+ f- f* f/ …`.
- **Étiquettes des valeurs** : bit 0 à 1 pour un SmallInteger, trois bits bas à `010` pour un flottant immédiat.
- **Flottants** : primitives 320-336 dans `st/50-float.lisp`.
- **Float fast path** (epic #654): `+ - * < > <= >= = ~=` on a `SmallFloat64` receiver, with a `SmallFloat64` or `SmallInteger` argument, run inline in `SEND_ARITH` (interpreter `run-fast!` and `op-h-send-arith`, method JIT, optimized versions) through `arith-float`, with the same bits as the primitives. A result that is not an immediate float (NaN, infinities, very large or very small values, denormals) goes through the ordinary send, whose primitive boxes it. These `Float` methods are therefore **sealed**, like those of `SmallInteger`: redefining them (or defining them in `SmallFloat64`, `BoxedFloat64`) without their primitive is refused. `/` and an integer receiver with a float argument stay ordinary sends.
- **Grands entiers** : `st/51-largeint.lisp`, avec cinq primitives génériques sur les magnitudes (337-341 : addition, soustraction, multiplication, division avec reste, comparaison). La division utilise l'algorithme D de Knuth en base 256. Le reste est en Smalltalk (`st/kernel/30-number.st`) : signes, arrondis, bits, conversions.
- **Banc** : `bench/numbers.st`, `bench/floats.st` (Mandelbrot).
