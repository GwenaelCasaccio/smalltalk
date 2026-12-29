"IHM native, étape 1 : Color, Form, PixelCanvas, DamageList (st/kernel/91-pixels.st)"
TestCase subclass: PixelsTest [
  | white black grey |
  setUp [ white := 16rFFFFFF. black := 0. grey := 16rBDBDBD ]
  art: aForm [ ^aForm asciiWith: (Dictionary new at: white put: $.; at: black put: $#; at: grey put: $g; at: 16r555555 put: $d; yourself) ]
  form: w by: h [ ^Form width: w height: h color: white ]

  "--- copie sans rectangle (src entière dans l'image, sans dommages notés) : mêmes pixels que la
   copie coupée, en dedans comme à cheval sur un bord ; avec dommages notés, le rectangle copié"
  testWholeCopyMatchesTheClippedCopy [
    | src a b c |
    src := Form width: 5 height: 4 color: grey.
    (PixelCanvas on: src) fill: (Rect x: 1 y: 1 width: 2 height: 2) color: black.
    #(#(2 3) #(-2 1) #(8 6) #(0 0)) do: [:p |
      a := self form: 10 by: 8. b := self form: 10 by: 8.
      a draw: src atX: p first y: p last.
      (PixelCanvas on: b) draw: src rect: src bounds atX: p first y: p last.
      (self expect: (self art: a)) to equal: (self art: b)].
    c := self form: 10 by: 8.
    c trackDamage.
    (PixelCanvas on: c) draw: src atX: 2 y: 3.
    (self expect: c damage takeAll asArray) to equal: {Rect x: 2 y: 3 width: 5 height: 4}
  ]
  "--- couleurs"
  testColorComponents [
    | c |
    c := Color r: 255 g: 203 b: 0.
    (self expect: c) to equal: 16rFFCB00.
    (self expect: {Color red: c. Color green: c. Color blue: c}) to equal: #(255 203 0).
    (self expect: (Color r: 300 g: -5 b: 128)) to equal: 16rFF0080.
    (self expect: (Color hex: '#ffcb00')) to equal: c.
    (self expect: (Color hex: 'FFCB00')) to equal: c.
    (self expect: (Color printHex: 16r00ff)) to equal: '#0000ff'.
    (self expect: [Color hex: '#fff']) to raise: Error
  ]
  testColorMixAndBytes [
    (self expect: (Color mix: black with: white alpha: 0)) to equal: black.
    (self expect: (Color mix: black with: white alpha: 255)) to equal: white.
    (self expect: (Color mix: black with: white alpha: 128)) to equal: 16r808080.
    (self expect: (Color bytes: 16r112233) asArray) to equal: #(16r33 16r22 16r11 255).
    (self expect: (Color luminance: white)) to equal: 255.
    (self expect: (Color luminance: black)) to equal: 0
  ]
  testPatternRowsAreCachedAndLongEnough [
    | r |
    r := Color row: 16r123456.
    (self expect: r size) to equal: Color rowPixels + 1 * 4.
    (self expect: (Color row: 16r123456)) to beIdenticalTo: r.
    r := Color patternRow: {black. white}.
    (self expect: (r copyFrom: 1 to: 8) asArray) to equal: #(0 0 0 255 255 255 255 255).
    (self expect: (r copyFrom: r size - 3 to: r size) asArray) to equal: #(255 255 255 255)
  ]

  testPatternRowsAreCachedByValue [
    (self expect: (Color patternRow: {black. white})) to beIdenticalTo: (Color patternRow: (Array with: black with: white))
  ]
  testPixelCacheKindsAndLimits [
    | c n |
    c := PixelCache new.
    (self expect: (c at: 1 in: #a)) to beNil.
    n := 0.
    (self expect: (c at: 1 in: #a ifAbsentPut: [n := n + 1. #un])) to equal: #un.
    (self expect: (c at: 1 in: #a ifAbsentPut: [n := n + 1. #deux])) to equal: #un.
    (self expect: n) to equal: 1.
    c at: 1 in: #b put: #autre.
    (self expect: c kinds asArray) to equal: #(#a #b).
    c limit: 3 for: #a.
    2 to: 3 do: [:i | c at: i in: #a put: i].
    (self expect: (c sizeOf: #a)) to equal: 3.
    c at: 4 in: #a put: 4.
    "pleine : vidée avant l'ajout"
    (self expect: (c sizeOf: #a)) to equal: 1.
    (self expect: (c at: 1 in: #b)) to equal: #autre.
    c flush: #b.
    (self expect: (c sizeOf: #b)) to equal: 0.
    c flushAll.
    (self expect: (c sizeOf: #a)) to equal: 0
  ]

  "--- Form"
  testNewFormIsBlackAndSized [
    | f |
    f := Form width: 3 height: 2.
    (self expect: {f width. f height. f bits size. f stride}) to equal: #(3 2 24 12).
    (self expect: (f pixelAtX: 2 y: 1)) to equal: 0.
    (self expect: (f pixelAtX: 3 y: 0)) to beNil.
    (self expect: (Form width: 0 height: 5) isEmpty) to beTrue.
    (self expect: [Form width: -1 height: 2]) to raise: Error
  ]
  testFillIsClippedToTheForm [
    | f |
    f := self form: 4 by: 3.
    f fill: (Rect x: -2 y: 1 width: 4 height: 9) color: black.
    (self expect: (self art: f)) to equal: '....
##..
##..'.
    f fill: (Rect x: 10 y: 10 width: 5 height: 5) color: black.
    f fill: (Rect x: 1 y: 1 width: 0 height: 2) color: black.
    (self expect: (f pixelAtX: 2 y: 2)) to equal: white
  ]
  "plus large qu'une ligne préparée : copie par morceaux"
  testFillWiderThanAPreparedRow [
    | w f |
    w := Color rowPixels * 2 + 37.
    f := Form width: w height: 2 color: grey.
    f fill: (Rect x: 1 y: 1 width: w - 2 height: 1) color: black.
    (self expect: {f pixelAtX: 0 y: 1. f pixelAtX: 1 y: 1. f pixelAtX: Color rowPixels + 5 y: 1. f pixelAtX: w - 2 y: 1. f pixelAtX: w - 1 y: 1. f pixelAtX: w // 2 y: 0})
      to equal: {grey. black. black. black. grey. grey}
  ]
  testDitherIsAlignedOnTheForm [
    | f |
    f := self form: 5 by: 3.
    f dither: (Rect x: 1 y: 0 width: 4 height: 3) color: black color: white.
    (self expect: (self art: f)) to equal: '..#.#
.#.#.
..#.#'
  ]
  testStripes [
    | c |
    c := PixelCanvas on: (self form: 3 by: 6).
    c stripes: (Rect x: 0 y: 1 width: 3 height: 4) color: black every: 2.
    (self expect: (self art: c form)) to equal: '...
###
...
###
...
...'
  ]
  "une rayure garde sa place quand le haut du rectangle est coupé"
  testStripesKeepTheirPhaseWhenClipped [
    | c |
    c := (PixelCanvas on: (self form: 2 by: 4)) sub: (Rect x: 0 y: 0 width: 2 height: 4).
    c stripes: (Rect x: 0 y: -1 width: 2 height: 5) color: black every: 2.
    (self expect: (self art: c form)) to equal: '..
##
..
##'
  ]
  testCopyIsClippedOnBothSides [
    | src dst |
    src := Form width: 3 height: 3 color: black.
    dst := self form: 4 by: 4.
    dst copy: src rect: (Rect x: -1 y: 0 width: 3 height: 3) toX: 2 y: -1.
    (self expect: (self art: dst)) to equal: '...#
...#
....
....'.
    dst := self form: 2 by: 2.
    dst draw: src atX: 5 y: 5.
    (self expect: (self art: dst)) to equal: '..
..'
  ]
  testScrollWithinTheSameForm [
    | f col |
    f := Form width: 3 height: 5.
    0 to: 4 do: [:y | f fill: (Rect x: 0 y: y width: 3 height: 1) color: y + 1].
    col := [(0 to: 4) collect: [:y | f pixelAtX: 1 y: y]].
    f scroll: f bounds dx: 0 dy: 2.
    (self expect: col value asArray) to equal: #(1 2 1 2 3).
    f scroll: f bounds dx: 0 dy: -3.
    (self expect: col value asArray) to equal: #(2 3 1 2 3)
  ]
  testHorizontalScrollOverlapping [
    | f |
    f := Form width: 5 height: 1.
    0 to: 4 do: [:x | f pixelAtX: x y: 0 put: x + 1].
    f scroll: f bounds dx: 2 dy: 0.
    (self expect: ((0 to: 4) collect: [:x | f pixelAtX: x y: 0]) asArray) to equal: #(1 2 1 2 3).
    f scroll: f bounds dx: -1 dy: 0.
    (self expect: ((0 to: 4) collect: [:x | f pixelAtX: x y: 0]) asArray) to equal: #(2 1 2 3 3)
  ]
  testCopyRectAndSamePixels [
    | f g |
    f := self form: 4 by: 4.
    f fill: (Rect x: 1 y: 1 width: 2 height: 2) color: black.
    g := f copyRect: (Rect x: 1 y: 1 width: 5 height: 5).
    (self expect: {g width. g height}) to equal: #(3 3).
    (self expect: (self art: g)) to equal: '##.
##.
...'.
    (self expect: (g samePixelsAs: (g copyRect: g bounds))) to beTrue.
    (self expect: (g samePixelsAs: f)) to beFalse
  ]
  testDigestIsDeterministic [
    | a b |
    a := self form: 7 by: 3. b := self form: 7 by: 3.
    (self expect: a digest) to equal: b digest.
    b pixelAtX: 6 y: 2 put: black.
    (self expect: a digest = b digest) to beFalse.
    (self expect: a digest size) to equal: 64
  ]
  testHistogram [
    | f h |
    f := self form: 3 by: 2.
    f fill: (Rect x: 0 y: 0 width: 1 height: 2) color: black.
    h := f histogram.
    (self expect: {h at: white. h at: black}) to equal: #(4 2)
  ]

  "--- dommages"
  testDamageIsTrackedOnDemand [
    | f |
    f := self form: 10 by: 10.
    f fill: (Rect x: 0 y: 0 width: 2 height: 2) color: black.
    (self expect: f damage) to beNil.
    f trackDamage.
    f fill: (Rect x: 8 y: 8 width: 5 height: 5) color: black.
    f pixelAtX: 0 y: 0 put: white.
    (self expect: f damage rects asArray) to equal: {Rect x: 8 y: 8 width: 2 height: 2. Rect x: 0 y: 0 width: 1 height: 1}.
    (self expect: f damage takeAll size) to equal: 2.
    (self expect: f damage isEmpty) to beTrue
  ]
  testDamageMergesWhatTouches [
    | d |
    d := DamageList new.
    d add: (Rect x: 0 y: 0 width: 2 height: 2); add: (Rect x: 2 y: 0 width: 2 height: 2); add: (Rect x: 9 y: 9 width: 1 height: 1).
    (self expect: d rects asArray) to equal: {Rect x: 0 y: 0 width: 4 height: 2. Rect x: 9 y: 9 width: 1 height: 1}.
    "un pont entre deux rectangles les fond tous les trois"
    d add: (Rect x: 3 y: 1 width: 7 height: 9).
    (self expect: d rects asArray) to equal: {Rect x: 0 y: 0 width: 10 height: 10}.
    d add: (Rect x: 0 y: 0 width: 0 height: 5).
    (self expect: d size) to equal: 1
  ]
  testDamageCollapsesBeyondItsLimit [
    | d |
    d := DamageList limit: 3.
    0 to: 3 do: [:i | d add: (Rect x: i * 10 y: 0 width: 1 height: 1)].
    (self expect: d rects asArray) to equal: {Rect x: 0 y: 0 width: 31 height: 1}.
    (self expect: d bounds) to equal: (Rect x: 0 y: 0 width: 31 height: 1)
  ]

  "--- canevas"
  testSubCanvasTranslatesAndClips [
    | c s |
    c := PixelCanvas on: (self form: 6 by: 4).
    s := c sub: (Rect x: 2 y: 1 width: 3 height: 2).
    (self expect: {s width. s height. s originX. s originY}) to equal: #(3 2 2 1).
    s fill: (Rect x: -5 y: -5 width: 50 height: 50) color: black.
    (self expect: (self art: c form)) to equal: '......
..###.
..###.
......'.
    (self expect: (s visibleX: 0 y: 0)) to beTrue.
    (self expect: (s visibleX: 3 y: 0)) to beFalse.
    (self expect: ((s sub: (Rect x: 2 y: 1 width: 9 height: 9)) bounds)) to equal: (Rect x: 0 y: 0 width: 1 height: 1)
  ]
  testFrameAndBevel [
    | c |
    c := PixelCanvas on: (Form width: 5 height: 4 color: grey).
    c bevel: c bounds light: white dark: 16r555555.
    (self expect: (self art: c form)) to equal: '.....
.gggd
.gggd
.dddd'.
    c clear: white.
    c frame: c bounds color: black.
    (self expect: (self art: c form)) to equal: '#####
#...#
#...#
#####'.
    c clear: white.
    c frame: (Rect x: 0 y: 0 width: 3 height: 3) color: black width: 5.
    (self expect: (c form pixelAtX: 1 y: 1)) to equal: black
  ]
  testDashes [
    | c |
    c := PixelCanvas on: (self form: 9 by: 1).
    c dashX: 0 y: 0 width: 9 on: 2 off: 1 color: black.
    (self expect: (self art: c form)) to equal: '##.##.##.'
  ]
  testDrawPartOfAFormThroughASubCanvas [
    | c src |
    src := Form width: 4 height: 4 color: black.
    src fill: (Rect x: 0 y: 0 width: 4 height: 1) color: grey.
    c := (PixelCanvas on: (self form: 5 by: 3)) sub: (Rect x: 1 y: 1 width: 3 height: 2).
    c draw: src rect: (Rect x: 0 y: 0 width: 2 height: 2) atX: -1 y: -1.
    (self expect: (self art: c form)) to equal: '.....
.#...
.....'.
    c draw: src atX: 1 y: 0.
    (self expect: (self art: c form)) to equal: '.....
.#gg.
..##.'
  ]
]
