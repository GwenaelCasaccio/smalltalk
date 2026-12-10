"Une fenêtre GTK 4 pilotée depuis la VM par l'assistant du FFI : make -C ffi, puis
   cargo run --release --bin st -- ffi/examples/compteur.st
 (un écran ; l'assistant : $ST_FFI, sinon ffi/st-ffi). La boucle de GTK tourne dans l'assistant ; chaque
 clic y émet clicked, qui appelle le bloc ici. Fermer la fenêtre termine le programme."
Eval [
  | ffi gtk win box label plus reset n done |
  ffi := FfiSession on: (RpcStreamTransport on: (JobByteStream on: (Job open: {(Fs getenv: 'ST_FFI') ifNil: ['ffi/st-ffi']}))).
  ffi require: 'Gtk' version: '4.0'.
  ffi call: 'Gtk' method: 'init' arguments: #().
  gtk := [:name | ffi type: 'Gtk.' , name].
  n := 0.
  done := Semaphore new.
  win := (gtk value: 'Window') new.
  win setTitle: 'Compteur'.
  win setDefaultSize: 260 height: 120.
  box := (gtk value: 'Box') new: 1 spacing: 8.
  label := (gtk value: 'Label') new: '0'.
  plus := (gtk value: 'Button') newWithLabel: 'Plus un'.
  reset := (gtk value: 'Button') newWithLabel: 'Remettre à zéro'.
  box append: label; append: plus; append: reset.
  win setChild: box.
  plus on: 'clicked' do: [:b | n := n + 1. label setLabel: n printString].
  reset on: 'clicked' do: [:b | n := 0. label setLabel: '0'].
  win on: 'close-request' do: [:w | done signal. false].
  win present.
  done wait.
  Transcript showCr: 'compteur : ' , n printString.
  ffi close
]
