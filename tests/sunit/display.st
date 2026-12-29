"IHM native, étape 5 : session de l'écran natif, avec l'assistant simulé (st/kernel/91-display.st)"
TestCase subclass: DisplayTest [
  | session |
  setUp [ session := DisplaySession simulated ]
  tearDown [ session close ]
  pattern: w height: h [
    | f |
    f := Form width: w height: h color: 16rE6E6E1.
    f fill: (Rect x: 3 y: 2 width: 10 height: 5) color: 16rFFCB00.
    f dither: (Rect x: 20 y: 10 width: 30 height: 20) color: 0 color: 16rFFFFFF.
    ^f
  ]

  testOpenAnnouncesSize [
    session openTitle: 'essai' width: 64 height: 40.
    (self expect: session nextEvent) to equal: #(#size 64 40 1).
    (self expect: session screenSize) to equal: #(64 40 1)
  ]
  "l'image de l'assistant suit les dommages envoyés : même empreinte que la Form"
  testDamageKeepsRemoteImageInStep [
    | f |
    session openTitle: 'essai' width: 64 height: 40.
    f := self pattern: 64 height: 40.
    session showAll: f; present.
    session sync.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    f fill: (Rect x: 30 y: 30 width: 4 height: 4) color: 16rC8102E.
    session show: f rect: (Rect x: 30 y: 30 width: 4 height: 4).
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f)
  ]
  "un grand rectangle part en bandes sous la limite d'une trame"
  testLargeDamageIsSplitIntoBands [
    <timeout: 60000>
    | f |
    session openTitle: 'grand' width: 400 height: 300.
    f := self pattern: 400 height: 300.
    session showAll: f.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    (self expect: 400 * 300 * 4) to beGreaterThan: Framing limit
  ]
  testScrollIsDoneRemotely [
    | f |
    session openTitle: 'défile' width: 60 height: 40.
    f := self pattern: 60 height: 40.
    session showAll: f.
    f scroll: (Rect x: 0 y: 0 width: 60 height: 40) dx: 0 dy: -7.
    session scroll: (Rect x: 0 y: 0 width: 60 height: 40) dx: 0 dy: -7.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f)
  ]
  testSyncMeasuresARoundTrip [ (self expect: session sync) to beAtLeast: 0 ]

  "réglage « réduire les animations » (version 9) : annoncé après hello, suivi ; rien avant la 9"
  testReducedMotionComesFromTheAssistant [
    | old |
    session sync.
    (self expect: session reducedMotion) to beFalse.
    session echo: #(#motion 1).
    session sync.
    (self expect: session reducedMotion) to beTrue.
    session echo: #(#motion 0).
    session sync.
    (self expect: session reducedMotion) to beFalse.
    (self expect: session isSimulated) to beTrue.
    old := DisplaySession simulated: 8.
    [old sync. (self expect: old reducedMotion) to beFalse] ensure: [old close]
  ]
  "touches de l'assistant -> entiers du terminal"
  testKeysAreTranslated [
    | keys |
    keys := OrderedCollection new.
    #(#(#key 'a' 97 0 true) #(#key 'A' 65 1 true) #(#key 'a' 97 2 true) #(#key 'Return' 13 0 true)
      #(#key 'Left' 0 1 true) #(#key 'F5' 0 0 true) #(#key 'Shift_L' 0 0 true) #(#key 'a' 97 0 false)
      #(#key 'eacute' 233 0 true) #(#key 'Tab' 9 4 true)) do: [:e | session echo: e].
    session sync.
    [session hasEvents] whileTrue: [keys add: session nextEvent].
    (self expect: (keys collect: [:k | Key describe: k]) asArray) to equal: #('a' 'A' 'ctrl+a' 'enter' 'shift+left' 'F5' 'é' 'alt+tab')
  ]
  "souris en pixels : appui, glisser avec le bouton tenu, relâche, survol, molette"
  testMouseIsTranslated [
    | evs |
    #(#(#mouse #down 300 200 1 0) #(#mouse #move 310 205 0 0) #(#mouse #up 311 206 1 0) #(#mouse #move 5 6 0 2)
      #(#mouse #down 7 8 3 1) #(#wheel 0 200 40 50 0) #(#wheel 0 -100 40 50 0)) do: [:e | session echo: e].
    session sync.
    evs := OrderedCollection new.
    [session hasEvents] whileTrue: [evs add: (MouseEvent from: session nextEvent) describe].
    (self expect: evs asArray) to equal: #('mouse-left-press@300,200' 'mouse-left-drag@310,205' 'mouse-left-release@311,206' 'mouse-none-drag@5,6' 'mouse-right-press@7,8' 'mouse-wheeldown@40,50' 'mouse-wheeldown@40,50' 'mouse-wheelup@40,50')
  ]
  "assistant de version 3 : les parts de cran se cumulent ; un cran entier donne un événement, le
   reste s'annonce quand il change (défilement au pixel près)"
  testWheelPartsAccumulate [
    | evs |
    #(#(#wheel 0 40 40 50 0) #(#wheel 0 70 40 50 0) #(#wheel 0 -10 40 50 0) #(#wheel 0 -100 40 50 0) #(#wheel 0 100 40 50 0)) do: [:e | session echo: e].
    session sync.
    evs := OrderedCollection new.
    [session hasEvents] whileTrue: [ | ev |
      ev := session nextEvent.
      evs add: (ev isArray ifTrue: [ev] ifFalse: [(MouseEvent from: ev) describe])].
    (self expect: evs asArray) to equal: {#(#wheelRest 0 40 40 50). 'mouse-wheeldown@40,50'. #(#wheelRest 0 10 40 50). #(#wheelRest 0 0 40 50). 'mouse-wheelup@40,50'. 'mouse-wheeldown@40,50'}.
    (self expect: session wheelRest) to equal: #(0 0)
  ]
  "un assistant de version 2 : un cran au moins par message, rien de cumulé"
  testWheelPartsWithAnOlderAssistant [
    | old evs |
    old := DisplaySession simulated: 2.
    [old echo: #(#wheel 0 40 40 50 0); sync.
     evs := OrderedCollection new.
     [old hasEvents] whileTrue: [evs add: (MouseEvent from: old nextEvent) describe].
     (self expect: evs asArray) to equal: #('mouse-wheeldown@40,50').
     (self expect: old canNudge) to beFalse] ensure: [old close]
  ]
  "forme du pointeur (version 4) : envoyée quand elle change, un nom inconnu n'est pas envoyé ; un
   assistant plus ancien n'en reçoit pas"
  testCursorIsSentWhenItChanges [
    | old |
    session sync.
    (self expect: session canCursor) to beTrue.
    session cursor: #text.
    (self expect: session lastCursor) to equal: #text.
    session cursor: #zorglub.
    (self expect: session lastCursor) to equal: #text.
    session cursor: #hand.
    (self expect: session lastCursor) to equal: #hand.
    old := DisplaySession simulated: 3.
    [old sync. old cursor: #text. (self expect: old lastCursor) to beNil] ensure: [old close]
  ]
  "saisie composée (version 5) : le texte en composition passe tel quel (borné), le texte composé
   arrive en touches (sans caractères de contrôle) ; le curseur de texte n'est envoyé que s'il bouge"
  testComposedInput [
    | evs |
    session echo: #(#preedit 'e' 1); echo: #(#preedit 'ab' 99); echo: #(#preedit 42 1); echo: #(#commit 'été'); echo: (Array with: #commit with: (String with: (Character value: 7) with: $x)); echo: #(#commit 3).
    session sync.
    evs := OrderedCollection new.
    [session hasEvents] whileTrue: [evs add: session nextEvent].
    (self expect: evs asArray) to equal: {#(#preedit 'e' 1). #(#preedit 'ab' 2). 233. 116. 233. 120}.
    (self expect: session canCompose) to beTrue.
    session caret: (Rect x: 14 y: 34 width: 2 height: 17).
    (self expect: session lastCaret) to equal: #(14 34 2 17)
  ]
  "fichiers déposés (version 6) : chemins absolus gardés, bornés ; morceaux de la page vérifiés"
  testDroppedFilesAreChecked [
    | evs |
    session echo: #(#files 3 4 #('/a' 'b' 42 '')); echo: #(#files 3 4 #('b')); echo: #(#files 'x' 4 #('/a')).
    session echo: #(#fileData 1 2 'n' 0 #[1 2] true); echo: #(#fileData 1 2 '' 0 #[1] true); echo: #(#fileData 1 2 'n' -1 #[1] true); echo: #(#fileData 1 2 'n' 0 'texte' true).
    session sync.
    evs := OrderedCollection new.
    [session hasEvents] whileTrue: [evs add: session nextEvent].
    (self expect: evs size) to equal: 2.
    (self expect: evs first) to equal: #(#files 3 4 #('/a')).
    (self expect: (evs last at: 6) asArray) to equal: #(1 2)
  ]
  "fenêtres du système (version 7) : chacune a son image (messages de dessin à la cible), ses
   événements reviennent enveloppés ; la refermer rend la cible à la principale"
  testSystemWindowsHaveTheirImageAndEvents [
    | main f evs |
    session openTitle: 'essai' width: 64 height: 40.
    (self expect: session nextEvent) to equal: #(#size 64 40 1).
    session showAll: (self pattern: 64 height: 40).
    main := session remoteChecksum.
    (self expect: session canOpenWindows) to beTrue.
    session openWindow: 2 title: 'deux' width: 8 height: 6.
    (self expect: session nextEvent) to equal: #(#inWindow 2 #(#size 8 6 1)).
    session target: 2.
    f := Form width: 8 height: 6 color: 16rC8102E.
    session showAll: f.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    session target: 0.
    (self expect: session remoteChecksum) to equal: main.
    session echo: #(#from 2); echo: #(#close); echo: #(#from 99); echo: #(#focus true).
    session sync.
    evs := OrderedCollection new.
    [session hasEvents] whileTrue: [evs add: session nextEvent].
    (self expect: evs asArray) to equal: #(#(#inWindow 2 #(#close)) #(#focus true)).
    session target: 2; closeWindow: 2.
    (self expect: session remoteChecksum) to equal: main
  ]
  testOtherEventsPassThrough [
    session echo: #(#focus true); echo: #(#close).
    session sync.
    (self expect: session nextEvent) to equal: #(#focus true).
    (self expect: session nextEvent) to equal: #(#close)
  ]
  testClipboardWithoutScreenIsNil [ (self expect: session clipboardText) to beNil ]
]
