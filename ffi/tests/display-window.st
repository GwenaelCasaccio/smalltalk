"Assistant d'affichage avec une vraie fenêtre : GTK 4 (un écran : DISPLAY ou WAYLAND_DISPLAY,
 xvfb-run en CI) ou Cocoa sous macOS. st --test ffi/tests/display-window.st (FFI_GTK=1 ou
 FFI_WINDOW=1 ffi/test.sh). Vérifie l'image de l'assistant et mesure le débit (écran entier) et la
 latence d'un aller-retour."
TestCase subclass: DisplayWindowTest [
  | session |
  DisplayWindowTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [ session := DisplaySession open ]
  tearDown [ session close ]
  "la taille annoncée par la fenêtre (le gestionnaire de fenêtres peut en donner une autre)"
  waitSize [ | ev | [ev := session nextEvent. ev isArray and: [ev first == #size]] whileFalse. ^ev ]
  testWindowShowsTheDamage [
    | size f t0 n |
    session openTitle: 'st-display : test' width: 640 height: 400.
    size := self waitSize.
    f := Form width: (size at: 2) height: (size at: 3) color: 16rE6E6E1.
    f fill: (Rect x: 10 y: 10 width: 100 height: 40) color: 16rFFCB00.
    (Fonts named: #sans size: 15) draw: 'Monolithe' on: (PixelCanvas on: f) atX: 20 y: 60 ink: 0 paper: 16rE6E6E1.
    t0 := Delay clock.
    session showAll: f.
    session sync.
    Transcript showCr: 'écran entier (' , f width printString , ' × ' , f height printString , ') : ' , (Delay clock - t0) printString , ' µs'.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    n := (1 to: 20) inject: 0 into: [:a :i | a + session sync].
    Transcript showCr: 'aller-retour moyen : ' , (n // 20) printString , ' µs'.
    t0 := Delay clock.
    f fill: (Rect x: 200 y: 200 width: 9 height: 15) color: 0.
    session show: f rect: (Rect x: 200 y: 200 width: 9 height: 15); sync.
    Transcript showCr: 'un caractère (9 × 15) affiché : ' , (Delay clock - t0) printString , ' µs'
  ]
]
