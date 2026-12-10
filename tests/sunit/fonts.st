"IHM native, étape 3 : polices vectorielles (st/kernel/91-fonts.st)"
TestCase subclass: FontsTest [
  "petite police : .notdef vide, A = carré, B = deux A empilés (composé), C = quart de disque (quadratique)"
  builder [
    | fb |
    fb := FontBuilder new.
    fb glyph: #() advance: 500.
    fb map: 65 to: (fb glyph: {FontBuilder boxX: 100 y: 0 width: 500 height: 500} advance: 700).
    fb map: 66 to: (fb composite: #(#(1 0 0) #(1 0 600)) advance: 700).
    fb map: 67 to: (fb glyph: {{{0. 0. true}. {0. 500. false}. {500. 500. true}}} advance: 600).
    ^fb
  ]
  small [ ^FontFace fromBytes: self builder bytes ]
  "lire la police et dessiner quelques glyphes : seule FontError est permise"
  readAndDraw: bytes [
    ^[ | f font |
      f := FontFace fromBytes: bytes.
      font := Font face: f size: 12.
      0 to: (f numGlyphs min: 4) - 1 do: [:g | font glyph: g].
      font widthOf: 'ABC'.
      #ok] on: FontError do: [:e | e return: #refused]
  ]

  testEmbeddedFaces [
    | sans mono code |
    sans := Fonts face: #sans. mono := Fonts face: #system. code := Fonts face: #code.
    (self expect: sans isCff) to beTrue.
    (self expect: mono isCff) to beFalse.
    (self expect: {sans unitsPerEm. mono unitsPerEm. code unitsPerEm}) to equal: #(1000 1000 1000).
    (self expect: {sans isFixedPitch. mono isFixedPitch. code isFixedPitch}) to equal: {false. true. true}.
    (self expect: (Fonts face: #sans)) to beIdenticalTo: sans.
    (self expect: Fonts roles asArray) to equal: #(#sans #sansBold #system #code #codeBold)
  ]
  testKnownAdvancesAndCharacters [
    | sans mono |
    sans := Fonts face: #sans. mono := Fonts face: #system.
    (self expect: (sans advanceOf: (sans glyphFor: $a value))) to equal: 556.
    (self expect: (sans advanceOf: (sans glyphFor: $W value))) to equal: 944.
    (self expect: (mono advanceOf: (mono glyphFor: $W value))) to equal: 600.
    (self expect: (mono glyphFor: $a value)) to equal: 4.
    "caractère absent : .notdef"
    (self expect: (sans glyphFor: 16r1F600)) to equal: 0.
    (self expect: (mono glyphFor: 16rFFFF)) to equal: 0.
    (self expect: (sans glyphFor: 233)) not to equal: 0
  ]
  testMetricsAreSnapped [
    #(#sans #system #code) do: [:r | | font |
      font := Fonts named: r size: 13.
      (self expect: font ascent isInteger & font height isInteger & font xHeight isInteger) to beTrue.
      (self expect: font xHeight) to equal: 7.
      (self expect: font height) to beAtLeast: 13].
    (self expect: (Fonts named: #sans size: 13)) to beIdenticalTo: (Fonts named: #sans size: 13)
  ]
  "rendu stable : empreinte de la ligne rastérisée de chaque police"
  testGlyphDigests [
    (self expect: ((Fonts named: #sans size: 13) lineForm: 'Ag é0' ink: 0 paper: 16rFFFFFF) digest) to equal: '27efa8e6d8526f484201dfcb2834ddc677df4fa7362d8c2984852bfbd14567a0'.
    (self expect: ((Fonts named: #system size: 13) lineForm: 'Ag é0' ink: 0 paper: 16rFFFFFF) digest) to equal: '2baa570521fe1a2c61d3e0db1a8ac5bf97e4cf572773ef20c6789f09a11a4b3f'.
    (self expect: ((Fonts named: #code size: 13) lineForm: 'Ag é0' ink: 0 paper: 16rFFFFFF) digest) to equal: '0ad2e9878acf3336bc48a6af39eaf22bf74e8d5ea89b5e7305075a818bfaa47c'
  ]
  testMixedTextWidths [
    | mono sans tab |
    mono := Fonts named: #code size: 13.
    (self expect: (mono widthOf: 'abc')) to equal: 3 * mono cellWidth.
    (self expect: (mono widthOf: 'aé€')) to equal: 3 * mono cellWidth.
    (self expect: (mono widthOf: '')) to equal: 0.
    tab := String with: (Character value: 9).
    (self expect: (mono widthOf: tab)) to equal: 8 * mono cellWidth.
    (self expect: (mono widthOf: 'ab' , tab)) to equal: 8 * mono cellWidth.
    sans := Fonts named: #sans size: 13.
    (self expect: (sans widthOf: 'il')) to beLessThan: (sans widthOf: 'WM').
    "le glyphe .notdef a une avance : un caractère absent prend sa place"
    (self expect: (sans widthOf: 'a' , (String fromCodePoints: #(16r1F600)))) to beGreaterThan: (sans widthOf: 'a')
  ]
  testFitWithEllipsis [
    | font s |
    font := Fonts named: #sans size: 13.
    (self expect: (font fit: 'court' width: 200)) to equal: 'court'.
    s := font fit: 'Un titre bien trop long pour la place' width: 120.
    (self expect: (s endsWith: (String fromCodePoints: #(16r2026)))) to beTrue.
    (self expect: (font widthOf: s)) to beAtMost: 120.
    (self expect: (font fit: 'abc' width: 0)) to equal: (String fromCodePoints: #(16r2026))
  ]
  testDrawUsesLineCacheAndClips [
    | font f c endX |
    font := Fonts named: #sans size: 13.
    (self expect: (font lineForm: 'Abc' ink: 0 paper: 16rFFFFFF)) to beIdenticalTo: (font lineForm: 'Abc' ink: 0 paper: 16rFFFFFF).
    f := Form width: 40 height: 30 color: 16rFFFFFF.
    c := PixelCanvas on: f.
    endX := font draw: 'Abc' on: c atX: 30 y: 20 ink: 0 paper: 16rFFFFFF.
    (self expect: endX) to equal: 30 + (font widthOf: 'Abc').
    "découpé en bas à droite : le début du A seulement"
    (self expect: f histogram size) to beGreaterThan: 1.
    (self expect: (f pixelAtX: 29 y: 29)) to equal: 16rFFFFFF.
    "glyphe par glyphe et ligne en cache : mêmes pixels"
    #('Abc' 'fjord' 'Wy ÉÀ') do: [:s | | a b |
      a := Form width: 80 height: 30 color: 16rFFFFFF.
      b := Form width: 80 height: 30 color: 16rFFFFFF.
      font draw: s on: (PixelCanvas on: a) atX: 3 y: 4 ink: 0 paper: 16rFFFFFF.
      font drawGlyphs: s on: (PixelCanvas on: b) atX: 3 y: 4 ink: 0 paper: 16rFFFFFF.
      (self expect: a digest) to equal: b digest]
  ]
  testWavyUnderline [
    | f |
    f := Form width: 8 height: 3 color: 16rFFFFFF.
    (PixelCanvas on: f) wavyX: 0 y: 1 width: 8 color: 0.
    (self expect: (f asciiWith: (Dictionary new at: 0 put: $#; at: 16rFFFFFF put: $.; yourself))) to equal: '........
##..##..
..##..##'
  ]
  testBuiltFontSimpleCompositeQuadratic [
    | f font a |
    f := self small.
    (self expect: {f glyphFor: 65. f glyphFor: 66. f glyphFor: 67. f glyphFor: 90}) to equal: #(1 2 3 0).
    (self expect: (f outlineOf: 1)) to equal: #(#(#m 100 0) #(#l 100 500) #(#l 600 500) #(#l 600 0) #(#l 100 0)).
    (self expect: (f outlineOf: 2) size) to equal: 10.
    (self expect: (f boundsOf: 2)) to equal: #(100 0 600 1100).
    (self expect: ((f outlineOf: 3) collect: [:c | c first])) to equal: #(#m #q #l).
    (self expect: (f boundsOf: 0)) to beNil.
    font := Font face: f size: 10.
    a := font glyphFor: 65.
    (self expect: {a left. a top. a advance}) to equal: #(1 -5 7).
    (self expect: a coverage area) to equal: 25.0.
    (self expect: (font glyphFor: 0) isBlank) to beTrue
  ]
  testTruncatedFontsOnlyRaiseFontError [
    <timeout: 60000>
    | b results |
    b := self builder bytes.
    results := Set new.
    0 to: b size by: 7 do: [:n | results add: (self readAndDraw: (b copyFrom: 1 to: n))].
    (self expect: (results includes: #refused)) to beTrue.
    (self expect: (self readAndDraw: b)) to equal: #ok
  ]
  testForgedFonts [
    <timeout: 120000>
    | b c |
    b := self builder bytes.
    "nombre de tables démesuré"
    c := b copy. c at: 5 put: 255; at: 6 put: 255.
    (self expect: (self readAndDraw: c)) to equal: #refused.
    "chaque octet de l'en-tête et du répertoire changé en 255 : jamais d'autre erreur"
    1 to: 12 + (9 * 16) do: [:i | c := b copy. c at: i put: 255. (self expect: (#(#ok #refused) includes: (self readAndDraw: c))) to beTrue].
    "composé qui se contient lui-même : profondeur bornée"
    (self expect: [ | fb |
      fb := FontBuilder new. fb glyph: #() advance: 1.
      fb map: 65 to: (fb composite: #(#(1 0 0)) advance: 1).
      (FontFace fromBytes: fb bytes) outlineOf: 1]) to raise: FontError.
    (self expect: [FontFace fromBytes: 'pas une police'] ) to raise: FontError.
    (self expect: [FontFace fromBytes: #[]] ) to raise: FontError.
    (self expect: [Font face: self small size: 0]) to raise: FontError
  ]
  "parties tronquées ou abîmées des vraies polices (glyf et CFF)"
  testDamagedEmbeddedFonts [
    <timeout: 120000>
    | ttf otf |
    ttf := Fonts resource: 'fonts/IBMPlexMono-Regular.ttf'.
    otf := Fonts resource: 'fonts/texgyreheros-regular.otf'.
    #(0 4 12 100 300 1000) do: [:n |
      (self expect: (self readAndDraw: (ttf copyFrom: 1 to: n))) to equal: #refused.
      (self expect: (self readAndDraw: (otf copyFrom: 1 to: n))) to equal: #refused].
    "la table CFF abîmée par endroits : la police est refusée ou lue, jamais une autre erreur"
    #(16r100 16r200 16r400 16r800 16r1000 16r4000) do: [:off | | c f |
      c := otf copy.
      f := FontFace fromBytes: otf.
      c at: (f tableOffset: 'CFF ') + off put: (Character value: 255).
      (self expect: (#(#ok #refused) includes: (self readAndDraw: c))) to beTrue]
  ]
]
