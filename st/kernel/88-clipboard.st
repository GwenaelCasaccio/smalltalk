"Presse-papiers du système : ce qui est copié dans le bureau (Ctrl-C, couper, menus « Copier »)
 va aussi au presse-papiers de la session graphique, et Ctrl-V colle ce qui y a été copié par une
 autre application. Programme choisi d'après la session : Wayland (WAYLAND_DISPLAY) wl-copy /
 wl-paste, X11 (DISPLAY) xclip ou xsel, macOS pbcopy / pbpaste ; sinon, dans une session SSH, la
 copie part par la séquence OSC 52 vers le terminal (local), qui la range (la lecture n'est pas
 demandée au terminal : coller par le terminal reste possible, Ctrl-Maj-V) ; sinon interne seulement.
 Dans la page web (Platform current isWeb), la copie part par OSC 52 vers le presse-papiers du
 navigateur, et Ctrl-V y est un collage du terminal.
 ST_CLIPBOARD=none ou SystemClipboard backend: #none : presse-papiers interne seulement ;
 ST_CLIPBOARD=osc52 : OSC 52 seulement. Les programmes tournent comme des jobs : seul le processus
 qui colle attend (au plus PasteTimeout ms), le reste du système continue."
Object subclass: SystemClipboard [
  "nil = détection automatique, #none, #osc52, ou un SystemClipboardBackend"
  Backend := nil.
  Detected := nil.
  Pending := nil.
  PasteTimeout := 1000.
  "facette (plan des applications en vats légers, étape 3) : copier et coller lancent un programme
   ou écrivent au terminal, refusés à une application placée dans un vat ; une capacité à lui,
   servie seulement pour cela"
  Granted := nil.
  SystemClipboard class >> initCapability [
    (Granted isNil and: [Capability system notNil]) ifTrue: [Granted := Capability system attenuateTo: #(#system #terminal #output)]
  ]
  SystemClipboard class >> granted: aBlock [ ^Granted isNil ifTrue: [aBlock value] ifFalse: [Granted grant: aBlock] ]
  SystemClipboard class >> pasteTimeout [ ^PasteTimeout ]
  SystemClipboard class >> pasteTimeout: ms [ PasteTimeout := ms ]
  "réglage : nil (automatique), #none, #osc52, ou un SystemClipboardBackend"
  SystemClipboard class >> backend: aBackend [ Backend := aBackend. Detected := nil ]
  "relance la détection (session changée, programme installé)"
  SystemClipboard class >> redetect [ Detected := nil ]
  "moyen utilisé : un SystemClipboardBackend, #osc52 ou #none"
  SystemClipboard class >> backend [
    Backend isNil ifFalse: [^Backend].
    Detected isNil ifTrue: [Detected := [self detect] on: Error do: [:e | #none]].
    ^Detected
  ]
  SystemClipboard class >> envSet: aName [ | v | v := Fs getenv: aName. ^v notNil and: [v notEmpty] ]
  SystemClipboard class >> has: aProgram [ ^(Run new which: aProgram) notNil ]
  "réglage ST_CLIPBOARD, sinon le moyen de la plateforme (88-platform)"
  SystemClipboard class >> detect [
    | choice |
    choice := Fs getenv: 'ST_CLIPBOARD'.
    choice = 'none' ifTrue: [^#none].
    choice = 'osc52' ifTrue: [^#osc52].
    ^Platform current clipboardBackend
  ]
  "binaire st : programme de la session graphique, OSC 52 par SSH, sinon interne"
  SystemClipboard class >> detectNative [
    ((self envSet: 'WAYLAND_DISPLAY') and: [(self has: 'wl-copy') and: [self has: 'wl-paste']]) ifTrue: [
      ^SystemClipboardBackend name: 'wayland' copy: #('wl-copy') paste: #('wl-paste' '--no-newline')].
    (self envSet: 'DISPLAY') ifTrue: [
      (self has: 'xclip') ifTrue: [
        ^SystemClipboardBackend name: 'x11' copy: #('xclip' '-selection' 'clipboard') paste: #('xclip' '-selection' 'clipboard' '-o')].
      (self has: 'xsel') ifTrue: [
        ^SystemClipboardBackend name: 'x11' copy: #('xsel' '--clipboard' '--input') paste: #('xsel' '--clipboard' '--output')]].
    ((self has: 'pbcopy') and: [self has: 'pbpaste']) ifTrue: [
      ^SystemClipboardBackend name: 'macos' copy: #('pbcopy') paste: #('pbpaste')].
    "par SSH, seul le terminal (local) a accès au presse-papiers"
    ((self envSet: 'SSH_TTY') or: [self envSet: 'SSH_CONNECTION']) ifTrue: [^#osc52].
    ^#none
  ]
  "nom du moyen (aide, ligne d'état)"
  SystemClipboard class >> description [
    | b |
    b := self backend.
    b == #none ifTrue: [^'interne'].
    b == #osc52 ifTrue: [^'OSC 52 (copie par le terminal)'].
    ^b name , ' (' , (b copyArgv at: 1) , ')'
  ]
  "copie aString dans le presse-papiers du système (sans attendre) ; rend vrai si c'est parti"
  SystemClipboard class >> copy: aString [ ^self granted: [self copyNow: aString] ]
  SystemClipboard class >> paste [ ^self granted: [self pasteNow] ]
  SystemClipboard class >> copyNow: aString [
    | b |
    b := self backend.
    b == #none ifTrue: [^false].
    b == #osc52 ifTrue: [^self osc52Copy: aString].
    ^[Pending := b copy: aString. true] on: Error do: [:e | false]
  ]
  "texte du presse-papiers du système, ou nil (pas de programme, vide, pas du texte, trop lent) ;
   une copie de notre part pas encore prise en compte par le programme : nil (le texte interne est
   alors le bon)"
  SystemClipboard class >> pasteNow [
    | b |
    b := self backend.
    (b == #none or: [b == #osc52]) ifTrue: [^nil].
    (Pending notNil and: [(Pending wait: PasteTimeout) not]) ifTrue: [^nil].
    Pending := nil.
    ^[b paste: PasteTimeout] on: Error do: [:e | nil]
  ]
  "OSC 52 : ESC ] 52 ; c ; base64 BEL, seulement si le bureau tourne (sinon pas de terminal à soi)"
  SystemClipboard class >> osc52Copy: aString [
    Desktop current isNil ifTrue: [^false].
    aString size > 100000 ifTrue: [^false].
    Terminal write: (String with: (Character value: 27)) , ']52;c;' , (Base64 encode: aString) , (String with: (Character value: 7)).
    ^true
  ]
]

Eval [ SystemClipboard initCapability ]

"programmes de copie et de lecture d'un presse-papiers (argv sans shell)"
Object subclass: SystemClipboardBackend [
  | name copyArgv pasteArgv |
  SystemClipboardBackend class >> name: aString copy: copyArgv paste: pasteArgv [
    ^self new setName: aString copy: copyArgv paste: pasteArgv
  ]
  setName: aString copy: c paste: p [ name := aString. copyArgv := c. pasteArgv := p ]
  name [ ^name ]
  copyArgv [ ^copyArgv ]
  pasteArgv [ ^pasteArgv ]
  "lance la copie (le programme lit son entrée puis se détache) ; rend le job, oublié à sa fin"
  copy: aString [
    | j |
    "quiet : le programme se détache en gardant ses sorties (wl-copy, xclip) : rien à capturer"
    j := Job launch: copyArgv options: 'quiet'.
    j write: aString.
    j closeInput.
    [j wait. j forget] forkAt: Processor userBackgroundPriority.
    ^j
  ]
  "lit le presse-papiers : texte UTF-8 sans octet nul, ou nil (échec, vide, autre chose que du texte,
   plus de ms millisecondes)"
  paste: ms [
    | j t |
    j := Job launch: pasteArgv options: ''.
    j closeInput.
    (j wait: ms) ifFalse: [j kill. j forget. ^nil].
    t := j output.
    j forget.
    j status = 0 ifFalse: [^nil].
    ((t includes: (Character value: 0)) or: [t isValidUtf8 not]) ifTrue: [^nil].
    ^t
  ]
  printOn: aStream [ aStream nextPutAll: 'SystemClipboardBackend('; nextPutAll: name; nextPutAll: ')' ]
]

"base 64 (RFC 4648, avec remplissage)"
Object subclass: Base64 [
  Base64 class >> alphabet [ ^'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/' ]
  Base64 class >> encode: aString [
    | s al n i b0 b1 b2 |
    al := self alphabet.
    s := WriteStream on: (String new: aString size * 4 // 3 + 4).
    n := aString size.
    i := 1.
    [i <= n] whileTrue: [
      b0 := (aString at: i) value.
      b1 := i + 1 <= n ifTrue: [(aString at: i + 1) value] ifFalse: [0].
      b2 := i + 2 <= n ifTrue: [(aString at: i + 2) value] ifFalse: [0].
      s nextPut: (al at: (b0 bitShift: -2) + 1).
      s nextPut: (al at: ((b0 bitAnd: 3) bitShift: 4) + (b1 bitShift: -4) + 1).
      s nextPut: (i + 1 <= n ifTrue: [al at: ((b1 bitAnd: 15) bitShift: 2) + (b2 bitShift: -6) + 1] ifFalse: [$=]).
      s nextPut: (i + 2 <= n ifTrue: [al at: (b2 bitAnd: 63) + 1] ifFalse: [$=]).
      i := i + 3].
    ^s contents
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Capability Character Desktop Error Fs Job Object Platform Processor Run String Terminal WriteStream"
