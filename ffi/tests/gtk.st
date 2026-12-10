"GTK 4 par l'assistant du FFI (plan des primitives distantes, étape 8) : FFI_GTK=1 ffi/test.sh, ou
 st --test ffi/tests/gtk.st (un écran : DISPLAY ou WAYLAND_DISPLAY ; xvfb-run en CI). Aucune fenêtre
 n'est présentée : les widgets se construisent, s'activent et émettent leurs signaux sans être
 affichés. L'assistant : $ST_FFI, sinon ffi/st-ffi."
Object subclass: GtkAssistant [
  GtkAssistant class >> session [
    | ffi |
    ffi := FfiSession on: (RpcStreamTransport on: (JobByteStream on: (Job open: {(Fs getenv: 'ST_FFI') ifNil: ['ffi/st-ffi']}))).
    ffi require: 'Gtk' version: '4.0'.
    ffi call: 'Gtk' method: 'init' arguments: #().
    ^ffi
  ]
]

TestCase subclass: FfiGtkTest [
  | ffi |
  FfiGtkTest class >> defaultTimeoutMs [ ^60000 ]
  setUp [ ffi := GtkAssistant session ]
  tearDown [ ffi close ]
  gtk: aName [ ^ffi type: 'Gtk.' , aName ]
  testWidgetTree [
    | win box label button |
    win := (self gtk: 'Window') new.
    win setTitle: 'Bonjour'.
    (self expect: win getTitle) to equal: 'Bonjour'.
    box := (self gtk: 'Box') new: 1 spacing: 6.
    label := (self gtk: 'Label') new: 'zéro'.
    button := (self gtk: 'Button') newWithLabel: 'Plus'.
    box append: label.
    box append: button.
    win setChild: box.
    (self expect: win getChild) to beIdenticalTo: box.
    (self expect: box getFirstChild) to beIdenticalTo: label.
    (self expect: label getNextSibling) to beIdenticalTo: button.
    (self expect: button getParent) to beIdenticalTo: box.
    (self expect: label ffiType) to equal: 'Gtk.Label'.
    win destroy
  ]
  "clicked émis par l'assistant (activate le ferait plus tard, par une minuterie de GTK) ; le bloc
   rappelle l'assistant pendant le signal"
  testButtonClicked [
    | label button n |
    label := (self gtk: 'Label') new: '0'.
    button := (self gtk: 'Button') newWithLabel: 'Plus'.
    n := 0.
    button on: 'clicked' do: [:b | n := n + 1. label setLabel: n printString].
    button emit: 'clicked'.
    button emit: 'clicked'.
    (self expect: n) to equal: 2.
    (self expect: label getLabel) to equal: '2'
  ]
  "close-request : la réponse du bloc est la valeur du signal pour GTK (true : la fenêtre reste)"
  testCloseRequest [
    | win keep |
    win := (self gtk: 'Window') new.
    keep := true.
    win on: 'close-request' do: [:w | keep].
    (self expect: (win emit: 'close-request')) to beTrue.
    keep := false.
    (self expect: (win emit: 'close-request')) to beFalse.
    win destroy
  ]
  "le nombre d'arguments d'un signal émis est vérifié"
  testEmitArguments [
    | win |
    win := (self gtk: 'Window') new.
    (self expect: [win emit: 'close-request' with: 3]) to raise: FfiError.
    (self expect: [win emit: 'nothing']) to raise: FfiError.
    win destroy
  ]
  "une méthode d'interface (Gtk.Editable) et son signal"
  testEntry [
    | entry changes |
    entry := (self gtk: 'Entry') new.
    changes := 0.
    entry on: 'changed' do: [:e | changes := changes + 1].
    entry setText: 'abc'.
    (self expect: entry getText) to equal: 'abc'.
    (self expect: changes) to beAtLeast: 1.
    entry setText: ''.
    (self expect: entry getText) to equal: ''
  ]
  "propriétés : énumération, booléen, objet"
  testProperties [
    | label win |
    label := ffi new: 'Gtk.Label' props: {'label' -> 'x'. 'justify' -> 2. 'selectable' -> true}.
    (self expect: (label get: 'justify')) to equal: 2.
    (self expect: label getSelectable) to beTrue.
    win := ffi new: 'Gtk.Window' props: {'child' -> label. 'title' -> 'p'}.
    (self expect: (win get: 'child')) to beIdenticalTo: label.
    win destroy
  ]
  testErrors [
    | win |
    win := (self gtk: 'Window') new.
    (self expect: [win setChild: 3]) to raise: FfiError.
    (self expect: [win setChild: (ffi new: 'Gio.SimpleAction' props: {'name' -> 'x'})]) to raise: FfiError.
    (self expect: [(self gtk: 'Widget') new]) to raise: FfiError.
    (self expect: win getTitle) to beNil.
    win destroy
  ]
]
