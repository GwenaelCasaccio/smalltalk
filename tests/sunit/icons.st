"IHM native, étape 4 : icônes vectorielles (st/kernel/91-icons.st)"
TestCase subclass: IconsTest [
  colorsOf: aPalette [ ^IconPalette roleNames collect: [:r | aPalette colorOf: r] ]

  testEveryIconRendersAtAnySize [
    <timeout: 120000>
    Icons names do: [:n |
      #(16 24 32) do: [:px | | f |
        f := Icons form: n size: px palette: IconPalette color background: 16rBFBFBA.
        (self expect: {f width. f height}) to equal: {px. px}.
        (self expect: f histogram size) to beGreaterThan: 1]]
  ]
  "les icônes faites de rectangles restent franches à toute échelle (couches nettes calées au pixel)"
  testRectangleIconsHaveNoBlendedPixels [
    | allowed |
    allowed := (self colorsOf: IconPalette color) asSet add: 16rBFBFBA; yourself.
    #(#application #browser #worlds #transcript) do: [:n |
      #(16 24 40) do: [:px | | f |
        f := Icons form: n size: px palette: IconPalette color background: 16rBFBFBA.
        (self expect: (f histogram keys allSatisfy: [:c | allowed includes: c])) to beTrue]]
  ]
  "variante 1 bit : noir et blanc, aucun gris, même pour les courbes"
  testMonoPaletteIsBlackAndWhite [
    #(#inspector #ask #debugger #objects) do: [:n | | f |
      f := Icons form: n size: 32 palette: IconPalette mono background: 16rFFFFFF.
      (self expect: (f histogram keys allSatisfy: [:c | c = 0 or: [c = 16rFFFFFF]])) to beTrue]
  ]
  testFormsAreCachedPerSizePaletteAndBackground [
    | a |
    a := Icons form: #folder size: 32 palette: IconPalette color background: 16rBFBFBA.
    (self expect: (Icons form: #folder size: 32 palette: IconPalette color background: 16rBFBFBA)) to beIdenticalTo: a.
    (self expect: (Icons form: #folder size: 32 palette: IconPalette color background: 16rFFFFFF)) not to beIdenticalTo: a.
    (self expect: (Icons form: #folder size: 32 palette: IconPalette mono background: 16rBFBFBA)) not to beIdenticalTo: a.
    (self expect: (Icons named: #folder)) to beIdenticalTo: (Icons named: #folder)
  ]
  "rendu stable"
  testDigest [
    (self expect: (Icons form: #folder size: 32 palette: IconPalette color background: 16rBFBFBA) digest) to equal: (Icons form: #folder size: 32 palette: IconPalette color background: 16rBFBFBA) digest.
    (self expect: ((Icons form: #folder size: 16 palette: IconPalette color background: 16rBFBFBA) pixelAtX: 3 y: 6)) to equal: 16rFFCB00.
    (self expect: ((Icons form: #folder size: 16 palette: IconPalette color background: 16rBFBFBA) pixelAtX: 0 y: 0)) to equal: 16rBFBFBA
  ]
  testPalettes [
    | p |
    p := IconPalette color.
    (self expect: (p colorOf: #yellow)) to equal: 16rFFCB00.
    (self expect: (p inverted colorOf: #ink)) to equal: 16rFFFFFF.
    (self expect: p inverted name) to equal: #colorInverted.
    (self expect: [p colorOf: #violet]) to raise: IconError.
    (self expect: [Icons named: #absente]) to raise: IconError.
    (self expect: [Icons form: #folder size: 0 palette: p background: 0]) to raise: IconError
  ]
  "les couches se composent sur la couleur déjà peinte, pas sur le fond"
  testLayersBlendOnWhatIsBelow [
    | i f |
    i := Icon named: #essai.
    i rect: #red x: 0 y: 0 width: 16 height: 16.
    i circle: #paper x: 8 y: 8 radius: 6.
    f := i renderSize: 16 palette: IconPalette color background: 0.
    (self expect: (f pixelAtX: 0 y: 0)) to equal: 16rC8102E.
    (self expect: (f pixelAtX: 8 y: 8)) to equal: 16rFFFFFF.
    "un bord du disque : entre le rouge et le blanc, jamais du noir du fond"
    (self expect: (f histogram keys allSatisfy: [:c | (c bitShift: -16) >= 16rC8])) to beTrue
  ]

  testSvgPaths [
    (self expect: (IconPath parse: 'M0 0 H4 V4 H0 Z') bounds) to equal: #(0.0 0.0 4.0 4.0).
    (self expect: (IconPath parse: 'm1 1 h2 v2 h-2 z') bounds) to equal: #(1.0 1.0 3.0 3.0).
    "couples après M : des L ; virgules et nombres collés"
    (self expect: (IconPath parse: 'M0,0 4,0 4-4z') bounds) to equal: #(0.0 -4.0 4.0 0.0).
    (self expect: (IconPath parse: 'M0 0 L1.5 .25') bounds) to equal: #(0.0 0.0 1.5 0.25).
    (self expect: (IconPath parse: 'M0 0 Q4 4 8 0 Z') segmentCount) to beGreaterThan: 3.
    (self expect: (IconPath parse: 'M0 0 c1 2 3 2 4 0 Z') bounds last) to beGreaterThan: 1.0.
    (self expect: (IconPath parse: '') isEmpty) to beTrue
  ]
  testSvgErrors [
    #('X 1 2' '1 2' 'M 1' 'M 1 a' 'M 1234567890123 1' 'M - 1' 'A 1 2 3 4 5 6 7') do: [:s |
      (self expect: [IconPath parse: s]) to raise: IconError].
    (self expect: [IconPath parse: (String new: 5000 withAll: $1)]) to raise: IconError
  ]
]
