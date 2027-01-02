"Assistant du FFI en C contre la VM (plan des primitives distantes, étape 7) : st --test ffi/tests/assistant.st
 (ffi/test.sh ; l'assistant : $ST_FFI, sinon ffi/st-ffi). Sans écran : Gio et GObject seulement.
 Ne touche à aucun fichier : lance l'assistant et lui parle par ses tubes."
Object subclass: FfiAssistant [
  FfiAssistant class >> path [ ^(Fs getenv: 'ST_FFI') ifNil: ['ffi/st-ffi'] ]
  FfiAssistant class >> open: args [ ^Job open: {self path} , args ]
  FfiAssistant class >> session [ ^FfiSession on: (RpcStreamTransport on: (JobByteStream on: (self open: #()))) ]
]

"générateur pseudo-aléatoire reproductible (congruentiel)"
Object subclass: FfiRnd [
  | state |
  FfiRnd class >> seed: n [ ^self new setSeed: n ]
  setSeed: n [ state := n ]
  step [ state := state * 6364136223846793005 + 1442695040888963407 \\ 18446744073709551616. ^state // 4294967296 ]
  between: a and: b [ ^a + (self step \\ (b - a + 1)) ]
  next [ ^self step / 4294967296.0 ]
]

"le codec de l'assistant (st-ffi --echo) contre celui de la VM"
TestCase subclass: FfiCodecTest [
  | job stream |
  FfiCodecTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [
    job := FfiAssistant open: #('--echo').
    stream := JobByteStream on: job
  ]
  tearDown [ job closeInput. job wait ]
  echo: aString [
    Framing send: aString on: stream.
    ^Wire decode: (Framing receiveFrom: stream)
  ]
  values [
    ^{nil. true. false. 0. 1. -1. 63. 64. -64. -65. 1000000. SmallInteger maxVal. SmallInteger minVal.
      SmallInteger maxVal + 1. SmallInteger minVal - 1. 9223372036854775807. -9223372036854775808.
      ''. 'abc'. 'été ✓'. (String new: 300 withAll: $x). #sym. #with:with:. #[]. #[0 1 255].
      0.0. 1.5. -2.25. 0.1. 1.0e300. 1.0e-300. 123456789.123. Float infinity. Float negativeInfinity.
      1/3. -7/2. $a. (Character value: 16r1F600). #(). #(1 #(2 #(3 nil)) 'x').
      {1. {2.5. #[7]. {#obj. 3. 'Gtk.Window'}}}}
  ]
  testRoundTrip [
    self values do: [:v | | r |
      r := self echo: (Wire encode: v).
      (self expect: r first) to beTrue.
      (self expect: r last) to equal: v]
  ]
  testNaN [
    | r |
    r := self echo: (Wire encode: Float nan).
    (self expect: r last isNaN) to beTrue
  ]
  "beaucoup de valeurs au hasard"
  testRandomValues [
    | rnd |
    rnd := FfiRnd seed: 42.
    300 timesRepeat: [| v r |
      v := self randomValue: rnd depth: 0.
      r := self echo: (Wire encode: v).
      (self expect: r) to equal: {true. v}]
  ]
  randomValue: rnd depth: d [
    | k |
    k := rnd between: 1 and: (d > 3 ifTrue: [8] ifFalse: [9]).
    k = 1 ifTrue: [^nil].
    k = 2 ifTrue: [^rnd next < 0.5].
    k = 3 ifTrue: [^(rnd between: -1000000 and: 1000000) * (rnd between: 1 and: 4611686018427)].
    k = 4 ifTrue: [^String new: (rnd between: 0 and: 20) withAll: (Character value: (rnd between: 32 and: 126))].
    k = 5 ifTrue: [^('s' , (rnd between: 0 and: 999) printString) asSymbol].
    k = 6 ifTrue: [| a | a := ByteArray new: (rnd between: 0 and: 10). 1 to: a size do: [:i | a at: i put: (rnd between: 0 and: 255)]. ^a].
    k = 7 ifTrue: [^(rnd between: -100000 and: 100000) / 7.0].
    k = 8 ifTrue: [^(rnd between: 1 and: 1000) / (rnd between: 2 and: 1000)].
    ^((1 to: (rnd between: 0 and: 4)) collect: [:i | self randomValue: rnd depth: d + 1]) asArray
  ]
  "octets abîmés : l'assistant rend une erreur exactement quand la VM en rend une (et la même valeur
   sinon), sans jamais tomber"
  testCorruptedBytes [
    | rnd |
    rnd := FfiRnd seed: 7.
    400 timesRepeat: [| s vm r |
      s := (Wire encode: (self randomValue: rnd depth: 0)) copy.
      s isEmpty ifFalse: [
        (rnd between: 1 and: 3) timesRepeat: [s at: (rnd between: 1 and: s size) put: (Character value: (rnd between: 0 and: 255))]].
      (rnd next < 0.3 and: [s size > 1]) ifTrue: [s := s copyFrom: 1 to: s size - 1].
      vm := [{true. Wire decode: s}] on: WireError do: [:e | #(false)].
      r := self echo: s.
      (self expect: r first) to equal: vm first.
      vm first ifTrue: [(self expect: r last) to equal: vm last]]
  ]
]

"le protocole sur Gio et GObject (sans écran)"
TestCase subclass: FfiGioTest [
  | ffi |
  FfiGioTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [
    ffi := FfiAssistant session.
    ffi require: 'Gio' version: '2.0'
  ]
  tearDown [ ffi close ]
  testHello [
    (self expect: ffi hello) to equal: #(1 'st-ffi').
    (self expect: [ffi require: 'NoSuchNamespace' version: nil]) to raise: FfiError
  ]
  testObjectsAndProperties [
    | act |
    act := ffi new: 'Gio.SimpleAction' props: {'name' -> 'go'}.
    (self expect: act ffiType) to equal: 'Gio.SimpleAction'.
    (self expect: act getName) to equal: 'go'.
    (self expect: (act get: 'enabled')) to beTrue.
    act setEnabled: false.
    (self expect: (act get: 'enabled')) to beFalse.
    act set: 'enabled' to: true.
    (self expect: act getEnabled) to beTrue.
    (self expect: (ffi typeOf: act)) to equal: 'Gio.SimpleAction'
  ]
  "constructeur d'un type, fonction d'un espace, arguments de sortie"
  testFunctions [
    | menu r |
    menu := (ffi type: 'Gio.Menu') new.
    menu append: 'Ouvrir' detailedAction: 'app.open'.
    menu append: 'Fermer' detailedAction: 'app.close'.
    (self expect: menu getNItems) to equal: 2.
    (self expect: (ffi call: 'GLib' method: 'get_prgname' arguments: #())) to beNil.
    r := ffi call: 'GObject' method: 'signal_parse_name' arguments: #('notify' 'GObject' false).
    (self expect: r first) to beTrue.
    (self expect: (r at: 2) > 0) to beTrue
  ]
  "un objet passé puis rendu : le même mandataire"
  testIdentity [
    | app act |
    app := ffi new: 'Gio.SimpleActionGroup'.
    act := ffi new: 'Gio.SimpleAction' props: {'name' -> 'go'}.
    app addAction: act.
    (self expect: (app lookupAction: 'go')) to beIdenticalTo: act
  ]
  "signal : requête de l'assistant, émetteur et arguments, rappel pendant le signal"
  testSignals [
    | act n name c |
    act := ffi new: 'Gio.SimpleAction' props: {'name' -> 'go'}.
    n := 0.
    c := act on: 'activate' do: [:a :param | n := n + 1. name := a getName].
    act activate: nil.
    act activate: nil.
    (self expect: n) to equal: 2.
    (self expect: name) to equal: 'go'.
    act disconnect: c.
    act activate: nil.
    (self expect: n) to equal: 2
  ]
  "la réponse du bloc est celle du signal (notify, sans valeur ; propriété changée)"
  testNotifySignal [
    | act seen |
    act := ffi new: 'Gio.SimpleAction' props: {'name' -> 'go'}.
    act on: 'notify::enabled' do: [:a :pspec | seen := a getEnabled].
    act setEnabled: false.
    (self expect: seen) to beFalse
  ]
  testErrors [
    | act |
    act := ffi new: 'Gio.SimpleAction' props: {'name' -> 'go'}.
    (self expect: [act frobnicate]) to raise: FfiError.
    (self expect: [act setEnabled: 3]) to raise: FfiError.
    (self expect: [act setEnabled: true with: 3]) to raise: FfiError.
    (self expect: [ffi new: 'Gio.Nothing']) to raise: FfiError.
    (self expect: [ffi new: 'Gio.SimpleAction' props: {'nothing' -> 1}]) to raise: FfiError.
    (self expect: [act get: 'nothing']) to raise: FfiError.
    (self expect: [act on: 'nothing' do: [:a | nil]]) to raise: FfiError.
    (self expect: [(ffi new: 'Gio.Menu') addAction: act]) to raise: FfiError.
    "l'assistant sert encore"
    (self expect: act getName) to equal: 'go'
  ]
  testDescribe [
    | d |
    d := (ffi type: 'Gio.SimpleAction') describe.
    (self expect: d first) to equal: 'GObject.Object'.
    (self expect: ((d at: 2) includes: 'set_enabled')) to beTrue.
    (self expect: ((d at: 3) includes: 'enabled')) to beTrue.
    (self expect: ((d at: 4) includes: 'activate')) to beTrue
  ]
  "mandataires morts : l'assistant rend ses références"
  testRelease [
    | keep |
    keep := ffi new: 'Gio.SimpleAction' props: {'name' -> 'garde'}.
    self makeGarbage.
    [(ffi request: 'stats' arguments: #()) first > 1] whileTrue: [Smalltalk gc. (Delay forMilliseconds: 20) wait].
    (self expect: keep getName) to equal: 'garde'
  ]
  makeGarbage [ 50 timesRepeat: [(ffi new: 'Gio.SimpleAction' props: {'name' -> 'x'}) getName] ]
  testAssistantKilled [
    | act |
    act := ffi new: 'Gio.SimpleAction' props: {'name' -> 'go'}.
    ffi channel transport stream job kill.
    (self expect: [act getName]) to raise: RpcDied.
    "the failure tells how the helper ended"
    (self expect: ([act getName. ''] on: RpcDied do: [:e | e messageText])) to startWith: 'rpc: channel closed - end of stream; program exit '
  ]
]
