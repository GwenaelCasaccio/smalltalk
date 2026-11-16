"Presse-papiers du système : détection (Wayland, X11, macOS, SSH, réglages), copie et collage d'un
 TextView par wl-copy / wl-paste (simulés par MemFs), repli sur le presse-papiers interne"
Eval [ | v w ext |
  "sans session graphique : interne seulement"
  SystemClipboard redetect.
  SystemClipboard backend printNl.
  SystemClipboard description printNl.
  v := TextView new. v text: 'alpha beta'.
  v selectFrom: 0 col: 0 to: 0 col: 5. v copySelection.
  TextView clipboard printNl.
  "Wayland : programmes trouvés dans le PATH"
  Fs mkdir: '/bin'.
  #('wl-copy' 'wl-paste') do: [:p | Fs write: '/bin/' , p with: ''].
  env at: 'PATH' put: '/bin'.
  env at: 'WAYLAND_DISPLAY' put: 'wayland-0'.
  SystemClipboard redetect.
  SystemClipboard backend printNl.
  SystemClipboard description printNl.
  "vide côté système : le texte interne"
  TextView clipboard printNl.
  "une copie dans le bureau va au système (relue par wl-paste)"
  v selectFrom: 0 col: 6 to: 0 col: 10. v copySelection.
  SystemClipboard paste printNl.
  "copié par une autre application : Ctrl-V le colle"
  ext := Job launch: #('wl-copy') options: 'merge'.
  ext write: 'venu d''ailleurs'. ext closeInput. ext wait.
  w := TextView new. w text: ''.
  w handleKey: (Key withCtrl: $v value).
  w text printNl.
  "couper et curseurs multiples passent aussi par le système"
  w selectAll. w cutSelection.
  SystemClipboard paste printNl.
  TextView internalClipboard printNl.
  "pas du texte (octet nul) : repli sur le texte interne"
  ext := Job launch: #('wl-copy') options: 'merge'.
  ext write: 'a' , (String with: (Character value: 0)) , 'b'. ext closeInput. ext wait.
  SystemClipboard paste printNl.
  TextView clipboard printNl.
  "réglages : ST_CLIPBOARD=none, X11, SSH (OSC 52), réglage explicite"
  env at: 'ST_CLIPBOARD' put: 'none'. SystemClipboard redetect.
  SystemClipboard backend printNl.
  env remove: 'ST_CLIPBOARD'. env remove: 'WAYLAND_DISPLAY'.
  env at: 'DISPLAY' put: ':0'. Fs write: '/bin/xclip' with: ''. SystemClipboard redetect.
  SystemClipboard description printNl.
  (SystemClipboard backend pasteArgv) printNl.
  env remove: 'DISPLAY'. env at: 'SSH_TTY' put: '/dev/pts/3'. SystemClipboard redetect.
  SystemClipboard backend printNl.
  "hors bureau, OSC 52 n'écrit rien (pas de terminal à soi)"
  (SystemClipboard copy: 'x') printNl.
  SystemClipboard backend: #none.
  SystemClipboard backend printNl.
  SystemClipboard backend: nil. env remove: 'SSH_TTY'. SystemClipboard redetect.
  SystemClipboard backend printNl.
  "base 64 (RFC 4648)"
  (#('' 'f' 'fo' 'foo' 'foob' 'fooba' 'foobar') collect: [:s | Base64 encode: s]) printNl.
  (Base64 encode: 'é') printNl ]
