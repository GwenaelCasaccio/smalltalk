"IHM native, étape 0 : ce que coûte un rendu en pixels écrit en Smalltalk (design/ihm-native/PLAN.md).
 Copie de lignes, remplissage d'un écran, boucle par pixel, rastérisation d'un glyphe par accumulation
 d'aire, pose de glyphes en cache par copies de lignes, débit d'un tube vers un processus fils.
 Lancer : ./target/release/st bench/realtime/pixels.st (temps réel ; lance sh -c 'cat >/dev/null')."
Object subclass: PixBench [
  PixBench class >> us: aBlock times: k [ | t0 | t0 := Delay clock. k timesRepeat: aBlock. ^Delay clock - t0 / k ]
  PixBench class >> show: label us: us [
    Transcript showCr: label , ' : ' , (us < 1000
      ifTrue: [((us * 100) rounded / 100.0) printString , ' µs']
      ifFalse: [((us / 10) rounded / 100.0) printString , ' ms'])
  ]

  "remplit le rectangle (x y w h) d'un écran de largeur sw pixels (4 octets) : une ligne préparée, recopiée"
  PixBench class >> fill: screen width: sw x: x y: y w: w h: h row: row [
    | stride off n |
    stride := sw * 4. n := w * 4.
    y to: y + h - 1 do: [:r |
      off := r * stride + (x * 4).
      screen primReplaceFrom: off + 1 to: off + n with: row startingAt: 1]
  ]

  "couverture d'un polygone (tableau de points x y en flottants) dans une grille w × h,
   accumulation d'aire signée (font-rs) ; rend un ByteArray de w × h octets"
  PixBench class >> raster: pts w: w h: h [
    | acc out n a sum |
    acc := Array new: w * h + 1 withAll: 0.0.
    n := pts size // 2.
    1 to: n do: [:i | | j |
      j := i \\ n + 1.
      self line: acc w: w h: h
        x0: (pts at: 2 * i - 1) y0: (pts at: 2 * i) x1: (pts at: 2 * j - 1) y1: (pts at: 2 * j)].
    out := ByteArray new: w * h.
    sum := 0.0.
    1 to: w * h do: [:k |
      sum := sum + (acc at: k).
      a := sum abs min: 1.0.
      out at: k put: (a * 255.0) rounded].
    ^out
  ]
  PixBench class >> line: acc w: w h: h x0: ax0 y0: ay0 x1: ax1 y1: ay1 [
    | dir x0 y0 x1 y1 dxdy x ystart yend |
    ay0 = ay1 ifTrue: [^self].
    ay0 < ay1
      ifTrue: [dir := 1.0. x0 := ax0. y0 := ay0. x1 := ax1. y1 := ay1]
      ifFalse: [dir := -1.0. x0 := ax1. y0 := ay1. x1 := ax0. y1 := ay0].
    dxdy := (x1 - x0) / (y1 - y0).
    x := x0.
    y0 < 0.0 ifTrue: [x := x - (y0 * dxdy)].
    ystart := (y0 max: 0.0) floor.
    yend := (y1 min: h asFloat) ceiling.
    ystart to: yend - 1 do: [:yi | | linestart dy xnext d x0f x1f |
      linestart := yi * w.
      dy := ((yi + 1) asFloat min: y1) - (yi asFloat max: y0).
      xnext := x + (dxdy * dy).
      d := dy * dir.
      x0f := x min: xnext. x1f := x max: xnext.
      (x1f floor) = (x0f floor) | (x1f - x0f < 0.0001)
        ifTrue: [ | xi xmf |
          xi := x0f floor max: 0.
          xi < w ifTrue: [
            xmf := 0.5 * (x0f + x1f) - xi.
            acc at: linestart + xi + 1 put: (acc at: linestart + xi + 1) + (d - (d * xmf)).
            xi + 1 < w ifTrue: [acc at: linestart + xi + 2 put: (acc at: linestart + xi + 2) + (d * xmf)]]]
        ifFalse: [ | s x0i x1i a0 x0b x1b am xi2 |
          s := 1.0 / (x1f - x0f).
          x0i := x0f floor. x1i := x1f ceiling.
          x0b := x0f - x0i. x1b := x1f - x1i + 1.0.
          a0 := 0.5 * s * (1.0 - x0b) * (1.0 - x0b).
          am := 0.5 * s * x1b * x1b.
          self acc: acc at: linestart + x0i w: w add: d * a0.
          x1i = (x0i + 1)
            ifTrue: [self acc: acc at: linestart + x0i + 1 w: w add: d * (1.0 - a0 - am)]
            ifFalse: [ | a1 |
              a1 := s * (1.5 - x0b).
              self acc: acc at: linestart + x0i + 1 w: w add: d * (a1 - a0).
              x0i + 2 to: x1i - 2 do: [:xi | self acc: acc at: linestart + xi w: w add: d * s].
              xi2 := a1 + ((x1i - x0i - 3) * s).
              self acc: acc at: linestart + x1i - 1 w: w add: d * (1.0 - xi2 - am)].
          self acc: acc at: linestart + x1i w: w add: d * am].
      x := xnext]
  ]
  PixBench class >> acc: acc at: k w: w add: v [
    (k >= 0 and: [k < acc size]) ifTrue: [acc at: k + 1 put: (acc at: k + 1) + v]
  ]
  "contour d'un « o » : deux cercles (extérieur, intérieur en sens inverse), n segments chacun"
  PixBench class >> ringW: w n: n [
    | pts c r1 r2 |
    pts := OrderedCollection new.
    c := w / 2.0. r1 := w / 2.0 - 0.5. r2 := r1 - 1.6.
    0 to: n - 1 do: [:i | | t | t := 2.0 * Float pi * i / n. pts add: c + (r1 * t cos); add: c + (r1 * t sin)].
    ^pts asArray
  ]
  "même anneau en deux contours : on rastérise le cercle extérieur puis l'intérieur inversé"
  PixBench class >> glyphW: w [
    | outer inner o i out |
    outer := self ringW: w n: 24.
    inner := OrderedCollection new.
    24 to: 1 by: -1 do: [:k | | t c r | c := w / 2.0. r := w / 2.0 - 2.1. t := 2.0 * Float pi * (k - 1) / 24.
      inner add: c + (r * t cos); add: c + (r * t sin)].
    o := self raster: outer w: w h: w.
    i := self raster: inner asArray w: w h: w.
    out := ByteArray new: w * w.
    1 to: w * w do: [:k | out at: k put: ((o at: k) - (255 - (i at: k)) max: 0)].
    ^out
  ]
  "compose une couverture avec deux couleurs (BGRA) : le glyphe en cache, w × h pixels"
  PixBench class >> compose: cov w: w h: h ink: ink paper: paper [
    | out |
    out := ByteArray new: w * h * 4.
    1 to: w * h do: [:k | | a o |
      a := cov at: k. o := k - 1 * 4.
      1 to: 4 do: [:c | out at: o + c put: ((ink at: c) * a + ((paper at: c) * (255 - a))) // 255]].
    ^out
  ]
  "pose un glyphe en cache (w × h) à (x, y) : une copie par ligne"
  PixBench class >> blit: g w: w h: h on: screen width: sw x: x y: y [
    | n stride |
    n := w * 4. stride := sw * 4.
    0 to: h - 1 do: [:r | | off |
      off := (y + r) * stride + (x * 4).
      screen primReplaceFrom: off + 1 to: off + n with: g startingAt: r * n + 1]
  ]
]

"variante en virgule fixe (1/256 px, entiers seulement) et composition par plages"
Object subclass: RInt [
  InkRow := ByteArray new: 4096.
  PaperRow := ByteArray new: 4096 withAll: 255.
  "accumulation d'aire en entiers ; unité : 1/65536 de pixel"
  RInt class >> raster: contours w: w h: h [
    | acc out sum |
    acc := Array new: w * h + 2 withAll: 0.
    contours do: [:pts | | n |
      n := pts size // 2.
      1 to: n do: [:i | | j |
        j := i \\ n + 1.
        self line: acc w: w h: h x0: (pts at: 2 * i - 1) y0: (pts at: 2 * i) x1: (pts at: 2 * j - 1) y1: (pts at: 2 * j)]].
    out := ByteArray new: w * h.
    sum := 0.
    1 to: w * h do: [:k | | a |
      sum := sum + (acc at: k).
      a := sum abs.
      a > 65535 ifTrue: [a := 65535].
      out at: k put: (a bitShift: -8)].
    ^out
  ]
  "segment en 1/256 px"
  RInt class >> line: acc w: w h: h x0: ax0 y0: ay0 x1: ax1 y1: ay1 [
    | dir x0 y0 x1 y1 dx dy yi ytop ybot xa xb |
    ay0 = ay1 ifTrue: [^self].
    ay0 < ay1
      ifTrue: [dir := 1. x0 := ax0. y0 := ay0. x1 := ax1. y1 := ay1]
      ifFalse: [dir := -1. x0 := ax1. y0 := ay1. x1 := ax0. y1 := ay0].
    dx := x1 - x0. dy := y1 - y0.
    yi := (y0 max: 0) bitShift: -8.
    [ytop := (yi bitShift: 8) max: y0.
     ybot := ((yi + 1) bitShift: 8) min: y1.
     ytop < ybot and: [yi < h]] whileTrue: [
      xa := x0 + (dx * (ytop - y0) // dy).
      xb := x0 + (dx * (ybot - y0) // dy).
      self row: acc base: yi * w w: w xa: xa xb: xb d: (ybot - ytop) * dir.
      yi := yi + 1]
  ]
  "portion d'un segment dans une rangée : xa, xb en 1/256 px, d = hauteur signée en 1/256"
  RInt class >> row: acc base: base w: w xa: xa xb: xb d: d [
    | lo hi c0 c1 |
    lo := xa min: xb. hi := xa max: xb.
    c0 := lo bitShift: -8. c1 := (hi - 1 max: lo) bitShift: -8.
    c0 = c1 ifTrue: [^self cell: acc at: base + c0 w: w mid: (lo + hi) // 2 - (c0 bitShift: 8) d: d].
    c0 to: c1 do: [:c | | l r part |
      l := lo max: (c bitShift: 8). r := hi min: ((c + 1) bitShift: 8).
      part := d * (r - l) // (hi - lo).
      self cell: acc at: base + c w: w mid: (l + r) // 2 - (c bitShift: 8) d: part]
  ]
  "une cellule : d × (1 - milieu) dans la cellule, d × milieu dans la suivante"
  RInt class >> cell: acc at: k w: w mid: m d: d [
    k < 0 ifTrue: [^self].
    k + 1 <= acc size ifTrue: [acc at: k + 1 put: (acc at: k + 1) + (d * (256 - m))].
    k + 2 <= acc size ifTrue: [acc at: k + 2 put: (acc at: k + 2) + (d * m)]
  ]
  RInt class >> circle: c r: r n: n reverse: rev [
    | pts |
    pts := OrderedCollection new.
    0 to: n - 1 do: [:i | | t |
      t := 2.0 * Float pi * (rev ifTrue: [n - i] ifFalse: [i]) / n.
      pts add: (c + (r * t cos) * 256.0) rounded; add: (c + (r * t sin) * 256.0) rounded].
    ^pts asArray
  ]
  RInt class >> glyphW: w [
    | c |
    c := w / 2.0.
    ^self raster: {self circle: c r: c - 0.5 n: 24 reverse: false. self circle: c r: c - 2.1 n: 24 reverse: true} w: w h: w
  ]
  "table de composition : 256 pixels BGRA, de paper (0) à ink (255)"
  RInt class >> lutInk: ink paper: paper [
    | t |
    t := ByteArray new: 1024.
    0 to: 255 do: [:a | 1 to: 4 do: [:c | t at: a * 4 + c put: ((ink at: c) * a + ((paper at: c) * (255 - a))) // 255]].
    ^t
  ]
  "composition par plages : 0 et 255 en copies de rangées pleines, le reste par la table"
  RInt class >> compose: cov w: w h: h lut: lut [
    | out k |
    out := ByteArray new: w * h * 4.
    k := 1.
    [k <= (w * h)] whileTrue: [ | a e |
      a := cov at: k. e := k.
      [e < (w * h) and: [(cov at: e + 1) = a]] whileTrue: [e := e + 1].
      (a = 0 or: [a = 255])
        ifTrue: [ | src | src := a = 0 ifTrue: [PaperRow] ifFalse: [InkRow].
          out primReplaceFrom: k * 4 - 3 to: e * 4 with: src startingAt: 1]
        ifFalse: [k to: e do: [:i | out primReplaceFrom: i * 4 - 3 to: i * 4 with: lut startingAt: a * 4 + 1]].
      k := e + 1].
    ^out
  ]
  RInt class >> us: aBlock times: n [ | t0 | t0 := Delay clock. n timesRepeat: aBlock. ^Delay clock - t0 // n ]
]

Eval [
  | sw sh screen row us g cov big job chunk t n |
  sw := 1280. sh := 800.
  screen := ByteArray new: sw * sh * 4.
  row := ByteArray new: sw * 4.
  1 to: sw do: [:i | row at: i * 4 - 3 put: 189; at: i * 4 - 2 put: 189; at: i * 4 - 1 put: 189; at: i * 4 put: 255].
  Transcript showCr: '--- écran ' , sw printString , ' × ' , sh printString , ' BGRA (' , (screen size // 1024) printString , ' Ko)'.

  us := PixBench us: [screen primReplaceFrom: 1 to: row size with: row startingAt: 1] times: 2000.
  PixBench show: 'copie d''une ligne de 1280 pixels' us: us.
  us := PixBench us: [PixBench fill: screen width: sw x: 0 y: 0 w: sw h: sh row: row] times: 20.
  PixBench show: 'remplissage de l''écran (800 lignes copiées)' us: us.
  us := PixBench us: [PixBench fill: screen width: sw x: 100 y: 100 w: 80 h: 24 row: row] times: 2000.
  PixBench show: 'bouton 80 × 24 (remplissage)' us: us.

  us := PixBench us: [ | o | 0 to: 99 do: [:y | o := y * sw * 4. 1 to: 400 do: [:k | screen at: o + k put: 7]]] times: 20.
  PixBench show: 'boucle par octet, 100 × 100 pixels' us: us.
  PixBench show: '  extrapolé à l''écran' us: us * (sw * sh / 10000).

  us := PixBench us: [PixBench glyphW: 8] times: 50.
  PixBench show: 'rastérisation d''un « o » 8 × 8 (2 contours de 24 segments)' us: us.
  us := PixBench us: [PixBench glyphW: 12] times: 50.
  PixBench show: 'rastérisation d''un « o » 12 × 12' us: us.
  us := PixBench us: [PixBench glyphW: 24] times: 20.
  PixBench show: 'rastérisation d''un « o » 24 × 24 (×2)' us: us.
  us := PixBench us: [RInt glyphW: 8] times: 50.
  PixBench show: '  en virgule fixe, 8 × 8' us: us.
  us := PixBench us: [RInt glyphW: 12] times: 50.
  PixBench show: '  en virgule fixe, 12 × 12' us: us.
  us := PixBench us: [RInt glyphW: 24] times: 20.
  PixBench show: '  en virgule fixe, 24 × 24' us: us.
  cov := PixBench glyphW: 8.
  us := PixBench us: [PixBench compose: cov w: 8 h: 8 ink: #(0 0 0 255) paper: #(255 255 255 255)] times: 200.
  PixBench show: 'composition d''un glyphe 8 × 8 en BGRA (cache froid)' us: us.
  us := PixBench us: [RInt lutInk: #(0 0 0 255) paper: #(255 255 255 255)] times: 20.
  PixBench show: '  table de composition d''un couple de couleurs (une fois)' us: us.
  cov := RInt glyphW: 12.
  g := RInt lutInk: #(0 0 0 255) paper: #(255 255 255 255).
  us := PixBench us: [RInt compose: cov w: 12 h: 12 lut: g] times: 100.
  PixBench show: '  composition par plages, 12 × 12' us: us.

  g := ByteArray new: 8 * 16 * 4.
  us := PixBench us: [PixBench blit: g w: 8 h: 16 on: screen width: sw x: 400 y: 300] times: 5000.
  PixBench show: 'pose d''un glyphe 8 × 16 en cache (16 lignes)' us: us.
  us := PixBench us: [0 to: 49 do: [:l | 0 to: 99 do: [:c | PixBench blit: g w: 8 h: 16 on: screen width: sw x: c * 8 y: l * 16]]] times: 3.
  PixBench show: 'écran de code plein, 50 × 100 glyphes en cache' us: us.

  Transcript showCr: '--- tube vers un processus fils (sh -c ''cat >/dev/null'')'.
  chunk := String new: 1024 * 1024 withAll: $x.
  job := Job open: #('sh' '-c' 'cat >/dev/null').
  t := Delay clock. n := 16.
  n timesRepeat: [job write: chunk].
  job closeInput. job wait.
  us := Delay clock - t.
  PixBench show: '16 Mo écrits' us: us.
  PixBench show: '  par image 1280 × 800 (4 Mo)' us: us / 4.
  big := nil.
]
