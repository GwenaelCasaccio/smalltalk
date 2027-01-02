"Apprendre (epic #753), step 4: the figures of the maths exercises, as vector scenes (93-vector.st).
 A figure helps without giving the answer away: the unknown side of a right triangle is a question
 mark, the graph of a function marks the abscissa asked, not its image.
 - MathsFigures rightTriangle: the triangle ABC right-angled at A, drawn to scale, with its known
   lengths and the unknown one.
 - MathsFigures affineGraph: axes with graduations, the line of f(x) = ax + b on [-10, 10], and the
   abscissa k marked on the x axis.
 - MathsFigures fractionBars: one bar per fraction, cut into its denominator, the numerator shaded.
 - MathsFigures percentBar: a bar of 100 squares (10 × 10), p of them shaded (p ≤ 100), or more bars.
 Colours come from a small palette readable in the light and dark themes of the native desktop and
 far enough from white to become Braille dots at the terminal."

Object subclass: MathsFigures [
  MathsFigures class >> ink [ ^16r202020 ]
  MathsFigures class >> accent [ ^16r1F5FBF ]
  MathsFigures class >> shade [ ^16r7FA8E0 ]
  MathsFigures class >> light [ ^16rE8EEF8 ]
  MathsFigures class >> textStyle [ ^VecStyle stroke: self ink width: 0 ]

  "legs and hypotenuse: Integers or nil for the unknown one (exactly one nil); lengths in cm"
  MathsFigures class >> rightTriangleAB: ab ac: ac bc: bc [
    | s lx ly k ax ay bx by cx cy |
    (({ab. ac. bc} select: [:x | x isNil]) size = 1) ifFalse: [^LearnError signal: 'learn: one unknown side expected'].
    lx := ab ifNil: [(bc * bc - (ac * ac)) sqrt]. ly := ac ifNil: [(bc * bc - (ab * ab)) sqrt].
    k := 80 / (lx max: ly).
    ax := 20. ay := 100. bx := ax + (lx * k). by := ay. cx := ax. cy := ay - (ly * k).
    s := VecScene width: 140 height: 120.
    s add: (VecPolyline points: {ax. ay. bx. by. cx. cy} closed: true) style: (VecStyle stroke: self ink width: 1.5 fill: self light).
    s add: (VecRect x: ax y: ay - 6 width: 6 height: 6) style: (VecStyle stroke: self ink width: 1).
    s add: (VecText x: ax - 10 y: ay + 10 text: 'A' size: 9) style: self textStyle.
    s add: (VecText x: bx + 2 y: by + 10 text: 'B' size: 9) style: self textStyle.
    s add: (VecText x: cx - 10 y: cy - 2 text: 'C' size: 9) style: self textStyle.
    s add: (VecText x: ax + (bx - ax / 2) - 6 y: ay + 12 text: (self length: ab) size: 8) style: self textStyle.
    s add: (VecText x: 2 y: ay + (cy - ay / 2) + 3 text: (self length: ac) size: 8) style: self textStyle.
    s add: (VecText x: ax + (bx - ax / 2) + 4 y: ay + (cy - ay / 2) - 2 text: (self length: bc) size: 8)
      style: (VecStyle stroke: (bc isNil ifTrue: [self accent] ifFalse: [self ink]) width: 0).
    ^s
  ]
  MathsFigures class >> length: n [ ^n isNil ifTrue: ['?'] ifFalse: [n printString] ]

  "f(x) = a x + b on [-10, 10], y clipped to [-10, 10]; the abscissa k marked"
  MathsFigures class >> affineGraphA: a b: b mark: k [
    | s u ox oy x0 x1 |
    s := VecScene width: 130 height: 130.
    u := 5. ox := 65. oy := 65.
    -10 to: 10 do: [:i | i = 0 ifFalse: [
      s add: (VecLine x1: ox + (i * u) y1: oy - 1.5 x2: ox + (i * u) y2: oy + 1.5) style: (VecStyle stroke: self ink width: 0.5).
      s add: (VecLine x1: ox - 1.5 y1: oy - (i * u) x2: ox + 1.5 y2: oy - (i * u)) style: (VecStyle stroke: self ink width: 0.5)]].
    s add: (VecLine x1: ox - (10 * u) y1: oy x2: ox + (10 * u) + 4 y2: oy) style: (VecStyle stroke: self ink width: 1).
    s add: (VecLine x1: ox y1: oy + (10 * u) x2: ox y2: oy - (10 * u) - 4) style: (VecStyle stroke: self ink width: 1).
    s add: (VecText x: ox + (10 * u) y: oy + 10 text: 'x' size: 7) style: self textStyle.
    s add: (VecText x: ox + 3 y: oy - (10 * u) text: 'y' size: 7) style: self textStyle.
    s add: (VecText x: ox + u - 2 y: oy + 9 text: '1' size: 6) style: self textStyle.
    "the part of the line inside the square [-10, 10]²"
    x0 := -10. x1 := 10.
    a > 0
      ifTrue: [x0 := x0 max: (-10 - b) / a. x1 := x1 min: (10 - b) / a]
      ifFalse: [x0 := x0 max: (10 - b) / a. x1 := x1 min: (-10 - b) / a].
    x0 < x1 ifTrue: [
      s add: (VecLine x1: ox + (x0 * u) y1: oy - ((a * x0 + b) * u) x2: ox + (x1 * u) y2: oy - ((a * x1 + b) * u))
        style: (VecStyle stroke: self accent width: 1.5)].
    (k between: -10 and: 10) ifTrue: [
      s add: (VecCircle cx: ox + (k * u) cy: oy r: 2) style: (VecStyle stroke: self accent width: 1 fill: self accent).
      s add: (VecText x: ox + (k * u) - 3 y: oy + 17 text: k printString size: 7) style: (VecStyle stroke: self accent width: 0)].
    ^s
  ]

  "pairs {numerator. denominator}, denominators from 1 to 24, numerators from 0 to the denominator"
  MathsFigures class >> fractionBars: pairs [
    | s w |
    (pairs size between: 1 and: 4) ifFalse: [^LearnError signal: 'learn: 1 to 4 fractions'].
    s := VecScene width: 140 height: pairs size * 22 + 4.
    w := 120.
    pairs doWithIndex: [:p :i | | n d y |
      n := p first. d := p last.
      ((d between: 1 and: 24) and: [n between: 0 and: d]) ifFalse: [^LearnError signal: 'learn: bad fraction for a bar'].
      y := i - 1 * 22 + 4.
      0 to: d - 1 do: [:j |
        s add: (VecRect x: 4 + (w * j / d) y: y width: w / d height: 14)
          style: (VecStyle stroke: self ink width: 1 fill: (j < n ifTrue: [self shade] ifFalse: [nil]))].
      s add: (VecText x: w + 8 y: y + 11 text: n printString , '/' , d printString size: 8) style: self textStyle].
    ^s
  ]

  "p from 0 to 300: one 10 × 10 grid per hundred, p squares shaded"
  MathsFigures class >> percentBar: p [
    | s grids |
    (p isInteger and: [p between: 0 and: 300]) ifFalse: [^LearnError signal: 'learn: bad percentage for a figure'].
    grids := (p + 99 // 100) max: 1.
    s := VecScene width: grids * 54 + 4 height: 58.
    1 to: grids do: [:g | 0 to: 99 do: [:i | | x y |
      x := g - 1 * 54 + 4 + (i \\ 10 * 5). y := 4 + (i // 10 * 5).
      s add: (VecRect x: x y: y width: 5 height: 5)
        style: (VecStyle stroke: self ink width: 0.5 fill: (g - 1 * 100 + i < p ifTrue: [self shade] ifFalse: [nil]))]].
    ^s
  ]
]

"requires: Array LearnError Object VecCircle VecLine VecPolyline VecRect VecScene VecStyle VecText"
