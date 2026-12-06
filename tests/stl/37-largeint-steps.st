"Grands entiers, division, écriture et lecture bornées : au-delà d'un travail borné, les prims 340
 (division), 223 (printString:) et 225 (readFrom:radix:) échouent et leurs replis découpent en
 appels bornés ; mêmes résultats"
Eval [ | seed rnd ok a b qr t |
  seed := 777.
  rnd := [:n | | x |
    x := 1.
    n timesRepeat: [
      seed := seed * 1103515245 + 12345 \\ 2147483648.
      x := (x shiftBytes: 1) + ((seed bitShift: -16) \\ 256)].
    x].
  "tranches d'octets"
  a := rnd value: 30.
  {(a bytesFrom: 1 count: 30) = (a lowBytes: 30). (a bytesFrom: 11 count: 5) = ((a highBytes: 10) lowBytes: 5). (a bytesFrom: 40 count: 3). (300 bytesFrom: 2 count: 1)} printNl.
  "division : q * b + r = a, |r| < |b|, r du signe du dividende ; d'un coup ou par tranches"
  ok := true.
  #(7 8 20 100 600 3000 9000) do: [:n | #(7 9 50 500 2999 4000) do: [:k |
    a := rnd value: n. b := rnd value: k.
    #(1 -1) do: [:sa | #(1 -1) do: [:sb | | x y |
      x := a * sa. y := b * sb.
      qr := x quoRem: y.
      (((qr at: 1) * y) + (qr at: 2) = x and: [(qr at: 2) abs < y abs
          and: [(qr at: 2) = 0 or: [(qr at: 2) negative = x negative]]])
        ifFalse: [ok := false]]]]].
  ok printNl.
  a := rnd value: 9000. b := rnd value: 4000.
  {(a // b) * b + (a \\ b) = a. (a negated // b) * b + (a negated \\ b) = a negated. (a \\ b negated) <= 0} printNl.
  "écriture et lecture, d'un coup ou par morceaux"
  #(10 600 3000 9000) do: [:n |
    a := rnd value: n.
    #(10 16 2 36) do: [:base |
      t := a printString: base.
      ok := ok and: [(Integer readFrom: t radix: base) = a
        and: [(Integer readFrom: '-' , t radix: base) = a negated
        and: [(a negated printString: base) = ('-' , t)]]]]].
  ok printNl.
  t := 3000 factorial printString.
  {t size. (t copyFrom: 1 to: 12). (t copyFrom: 9131 - 747 to: 9131 - 740)} printNl.
  "zéros au milieu : les morceaux sont complétés"
  a := (10 raisedTo: 5000) + 7.
  t := a printString.
  {t size. t first. t last. (t select: [:ch | ch = $0]) size} printNl.
  "lecture : texte invalide après un long préfixe, signe au milieu"
  {Integer readFrom: (String new: 3000 withAll: $7) , 'x' radix: 10.
   Integer readFrom: (String new: 3000 withAll: $7) , '-1' radix: 10.
   (Integer readFrom: (String new: 3000 withAll: $1) radix: 10) printString size} printNl
]
"aucun appel au-delà de ≈ 12 ms"
Eval [ | a b r |
  a := (1 bitShift: 60000) - 1. b := (1 bitShift: 30000) + 7.
  r := Profiler spyOn: [(a quoRem: b) first printString. (Integer readFrom: a printString radix: 10)] period: 100000.
  ((r longestPrimitives select: [:x | (x key startsWith: 'Integer') or: [x key startsWith: 'Integer class']])
    allSatisfy: [:x | x value < 1300000]) printNl.
  (r total > 10000000) printNl
]
