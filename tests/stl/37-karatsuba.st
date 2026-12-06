"Grands entiers, multiplication bornée : la prim 339 multiplie d'un coup si le travail est borné
 (≈ 10 ms), sinon son repli découpe (Karatsuba) en appels bornés ; même résultat, même erreur
 au-delà de 32 Ko"
Eval [ | seed rnd ok mod p q a b c |
  seed := 12345.
  rnd := [:n | | x |
    x := 1.
    n timesRepeat: [
      seed := seed * 1103515245 + 12345 \\ 2147483648.
      x := (x shiftBytes: 1) + ((seed bitShift: -16) \\ 256)].
    x].
  "découpe et décalage par octets"
  a := rnd value: 40.
  {(a lowBytes: 10) + ((a highBytes: 10) shiftBytes: 10) = a. (a highBytes: 40). (a highBytes: 41). (a lowBytes: 0). (a lowBytes: 99) = a} printNl.
  {(5 shiftBytes: 2). (300 lowBytes: 1). (300 highBytes: 1). 0 byteSize. 255 byteSize. 256 byteSize. a byteSize} printNl.
  "Karatsuba avec de petits seuils contre la primitive d'un coup (sous la borne)"
  ok := true.
  #(1 3 8 9 17 64 150 300) do: [:n | #(1 8 33 150 300) do: [:k |
    a := rnd value: n. b := rnd value: k.
    #(1 4 8 16) do: [:t |
      (Integer karatsuba: a with: b threshold: t) = (a primDigitMultiply: b negative: false) ifFalse: [ok := false]]]].
  ok printNl.
  "au-delà de la borne : la primitive échoue, le repli calcule ; vérifié modulo deux premiers"
  p := 1000003. q := 998244353.
  mod := [:x :y :m | (x * y \\ m) = (((x \\ m) * (y \\ m)) \\ m)].
  #(500 2000 7000) do: [:n |
    a := rnd value: n. b := rnd value: n // 3 + 1.
    c := a * b.
    {n. c byteSize = (a byteSize + b byteSize) or: [c byteSize + 1 = (a byteSize + b byteSize)].
     mod value: a value: b value: p. mod value: a value: b value: q.
     (a negated * b) = c negated. (a * b negated) = c negated. (a negated * b negated) = c. (b * a) = c} printNl].
  "carré : (x + 1)^2 = x^2 + 2x + 1"
  a := rnd value: 3000.
  ((a + 1) * (a + 1) = ((a * a) + (2 * a) + 1)) printNl.
  "factorielles : 2000! / 1998! = 2000 * 1999"
  (2000 factorial // 1998 factorial) printNl.
  "même erreur au-delà de 32 Ko"
  ([(1 bitShift: 200000) * (1 bitShift: 100000)] on: Error do: [:e | e messageText]) printNl.
  ([(rnd value: 20000) * (rnd value: 13000)] on: Error do: [:e | e messageText]) printNl
]
"aucun appel de la primitive ne dépasse ≈ 10 ms, même pour un produit de 16 Ko"
Eval [ | a b r |
  a := (1 bitShift: 16000 * 8) - 1 // 3. b := (1 bitShift: 15990 * 8) - 1 // 7.
  r := Profiler spyOn: [a * b] period: 100000.
  ((r longestPrimitives detect: [:x | x key = 'Integer>>primDigitMultiply:negative:']) value < 1000000) printNl.
  ((r longestPrimitives select: [:x | x key startsWith: 'Integer>>primDigit']) allSatisfy: [:x | x value < 1000000]) printNl.
  (r total > 50000000) printNl
]
