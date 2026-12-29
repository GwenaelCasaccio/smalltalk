"Assistant d'affichage en C contre la VM (IHM native, étape 5) : st --test ffi/tests/display.st
 (ffi/test.sh ; l'assistant : $ST_DISPLAY, sinon ffi/st-display). Mode --headless : l'image est
 gardée sans fenêtre, sans écran. Ne touche à aucun fichier : lance l'assistant et lui parle par ses
 tubes. Les mêmes vérifications que tests/sunit/display.st (assistant simulé), sur le vrai."
TestCase subclass: DisplayHelperTest [
  | session |
  DisplayHelperTest class >> defaultTimeoutMs [ ^120000 ]
  setUp [ session := DisplaySession open: #('--headless') ]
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
    (self expect: session nextEvent) to equal: #(#size 64 40 1)
  ]
  testDamageAndScrollKeepTheImageInStep [
    | f |
    session openTitle: 'essai' width: 300 height: 200.
    session nextEvent.
    f := self pattern: 300 height: 200.
    session showAll: f.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    f scroll: (Rect x: 10 y: 10 width: 200 height: 150) dx: 3 dy: -9.
    session scroll: (Rect x: 10 y: 10 width: 200 height: 150) dx: 3 dy: -9.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    f scroll: (Rect x: 0 y: 0 width: 300 height: 200) dx: -5 dy: 12.
    session scroll: (Rect x: 0 y: 0 width: 300 height: 200) dx: -5 dy: 12.
    f fill: (Rect x: -5 y: 190 width: 400 height: 40) color: 16rC8102E.
    session show: f rect: (Rect x: 0 y: 190 width: 300 height: 10).
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f)
  ]
  testLargeDamage [
    | f |
    session openTitle: 'grand' width: 1280 height: 800.
    session nextEvent.
    f := self pattern: 1280 height: 800.
    session showAll: f.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f)
  ]
  testEventsComeBackTranslated [
    session echo: #(#key 'a' 97 2 true); echo: #(#mouse #down 300 200 1 0); echo: #(#focus false).
    session sync.
    (self expect: (Key describe: session nextEvent)) to equal: 'ctrl+a'.
    (self expect: (MouseEvent from: session nextEvent) describe) to equal: 'mouse-left-press@300,200'.
    (self expect: session nextEvent) to equal: #(#focus false)
  ]
  "glissé au pixel près (version 2) : la fenêtre soulevée est dessinée par-dessus l'image, mais
   l'image et son empreinte restent celles de la VM, à travers dommages, défilements, mouvements du
   pointeur et lâcher ; un soulèvement mal formé est ignoré"
  testLiftLeavesTheImageToTheVm [
    | f |
    session openTitle: 'essai' width: 300 height: 200.
    session nextEvent.
    session sync.
    (self expect: session canLift) to beTrue.
    f := self pattern: 300 height: 200.
    session showAll: f.
    session send: #(#lift 10 5 100 60 20 10).
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    f fill: (Rect x: 0 y: 0 width: 150 height: 90) color: 16r2E6BC8.
    session show: f rect: (Rect x: 0 y: 0 width: 150 height: 90).
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    #(#(25 14) #(90 70) #(-40 -30) #(400 300) #(140 95)) do: [:p | session send: {#pointer. p first. p last}].
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    f scroll: (Rect x: 0 y: 0 width: 300 height: 200) dx: 7 dy: 4.
    session scroll: (Rect x: 0 y: 0 width: 300 height: 200) dx: 7 dy: 4.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    session drop.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    session send: #(#lift 0 0 -5 10); send: #(#lift 0 0 99999999 10); send: #(#lift 1 2); send: #(#pointer 3); send: #(#drop 1).
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f)
  ]
  "zone transparente de la fenêtre soulevée (version 10) : on y voit l'image dessous, à la position
   courante ; le reste du soulevé est dessiné ; l'image et son empreinte restent celles de la VM ;
   zone mal formée, hors du soulevé ou sans soulevé : ignorée"
  testLiftHoleShowsTheImageBelow [
    | f l g |
    session openTitle: 'essai' width: 300 height: 200.
    session nextEvent.
    session sync.
    (self expect: session canLiftHole) to beTrue.
    f := self pattern: 300 height: 200.
    session showAll: f.
    session send: #(#liftHole 0 0 10 10).
    session send: #(#lift 10 5 100 60 20 10).
    session liftHole: (Rect x: 40 y: 5 width: 70 height: 15).
    session send: #(#liftHole 0 0 -5 10); send: #(#liftHole 1 2).
    session send: #(#pointer 120 90).
    l := f copyRect: (Rect x: 10 y: 5 width: 100 height: 60).
    g := f copyRect: f bounds.
    g copy: l rect: (Rect x: 0 y: 0 width: 30 height: 15) toX: 110 y: 85.
    g copy: l rect: (Rect x: 0 y: 15 width: 100 height: 45) toX: 110 y: 100.
    (self expect: session shownChecksum) to equal: (DisplaySimulator checksumOf: g).
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    "une zone qui dépasse est bornée au soulevé"
    session send: #(#liftHole 0 0 9999 9999).
    (self expect: session shownChecksum) to equal: (DisplaySimulator checksumOf: f).
    session drop.
    (self expect: session shownChecksum) to equal: (DisplaySimulator checksumOf: f)
  ]
  "bande décalée (version 3) : ce qui est montré change, l'image et son empreinte restent celles de
   la VM, à travers un dommage dessous et un soulèvement par-dessus ; dy = 0 remet la grille"
  testNudgeLeavesTheImageToTheVm [
    | f sum |
    session openTitle: 'essai' width: 300 height: 200.
    session nextEvent.
    session sync.
    (self expect: session canNudge) to beTrue.
    f := self pattern: 300 height: 200.
    session showAll: f.
    sum := DisplaySimulator checksumOf: f.
    session nudge: (Rect x: 0 y: 0 width: 120 height: 80) dy: -9.
    (self expect: session remoteChecksum) to equal: sum.
    (self expect: session shownChecksum = sum) to beFalse.
    f fill: (Rect x: 5 y: 5 width: 40 height: 20) color: 16r2E6BC8.
    session show: f rect: (Rect x: 5 y: 5 width: 40 height: 20).
    sum := DisplaySimulator checksumOf: f.
    (self expect: session remoteChecksum) to equal: sum.
    session send: #(#lift 10 5 100 60 20 10).
    session send: #(#pointer 60 40).
    (self expect: session remoteChecksum) to equal: sum.
    session drop.
    session nudge: (Rect x: 0 y: 0 width: 120 height: 80) dy: 0.
    (self expect: session shownChecksum) to equal: sum.
    session send: #(#nudge 0 0 10 10 999); send: #(#nudge 0 0 -3 10 2); send: #(#nudge 1 2).
    (self expect: session shownChecksum) to equal: sum
  ]
  "forme du pointeur (version 4) : sans fenêtre, l'assistant l'accepte et continue, même mal formée"
  testCursorMessagesAreAccepted [
    session sync.
    (self expect: session canCursor) to beTrue.
    DisplaySession cursorNames do: [:n | session send: {#cursor. n}].
    session send: #(#cursor #zorglub); send: #(#cursor 'text'); send: #(#cursor).
    (self expect: session sync) to beAtLeast: 0
  ]
  "saisie composée (version 5) : place du curseur de texte acceptée, même mal formée ; les événements
   de composition reviennent par le chemin retour"
  testComposedInputMessages [
    session sync.
    (self expect: session canCompose) to beTrue.
    session caret: (Rect x: 10 y: 20 width: 2 height: 17).
    session send: #(#caret 1 2 -3 4); send: #(#caret 1 2 99999999 4); send: #(#caret 'x').
    session echo: #(#preedit 'e' 1); echo: #(#commit 'é').
    session sync.
    (self expect: session nextEvent) to equal: #(#preedit 'e' 1).
    (self expect: session nextEvent) to equal: 233
  ]
  "fenêtres du système (version 7) : une image par fenêtre, à la cible des dessins ; numéros hors
   bornes ou fenêtre déjà ouverte refusés ; refermée, la cible revient à la principale"
  testSystemWindows [
    | main f |
    session sync.
    main := session remoteChecksum.
    session openWindow: 3 title: 'trois' width: 8 height: 6.
    (self expect: session nextEvent) to equal: #(#inWindow 3 #(#size 8 6 1)).
    session send: #(#openWindow 3 'encore' 8 6); send: #(#openWindow 16 'x' 8 6); send: #(#openWindow 0 'x' 8 6); send: #(#target 9).
    session target: 3.
    f := Form width: 8 height: 6 color: 16rC8102E.
    session showAll: f.
    (self expect: session remoteChecksum) to equal: (DisplaySimulator checksumOf: f).
    session closeWindow: 3.
    (self expect: session remoteChecksum) to equal: main.
    session echo: #(#preedit '' 0).
    (self expect: session nextEvent) to equal: #(#preedit '' 0)
  ]
  "réglage « réduire les animations » (version 9) : annoncé après hello (en --headless :
   ST_DISPLAY_REDUCED_MOTION, absent ici) ; l'assistant réel n'est pas simulé"
  testMotionSettingFollowsHello [
    session sync.
    (self expect: session reducedMotion) to beFalse.
    (self expect: session isSimulated) to beFalse
  ]
  "arbre d'accessibilité (version 8) : nœuds posés, changés, retirés ; nœud mal formé, rôle inconnu
   (#group), textes bornés"
  testAccessibilityTree [
    | r long |
    session sync.
    (self expect: session canAccessibility) to beTrue.
    long := String new: 3000 withAll: $a.
    session accessibility: {#(1 0 #window 'Texte' nil 0 0 0 100 50). #(2 1 #button 'OK' nil 3 4 4 20 10). #(3 1 #inconnu nil nil 0 0 0 1 1). #(0 0 #button 'x' nil 0 0 0 1 1). #(4 1 #button)} removed: #() focus: 2.
    r := session remoteAccessibility.
    (self expect: r first) to equal: 2.
    (self expect: (r last collect: [:n | n first]) asArray) to equal: #(1 2 3).
    (self expect: ((r last detect: [:n | n first = 3]) at: 3)) to equal: #group.
    session accessibility: {{2. 1. #button. long. nil. 1. 4. 4. 20. 10}} removed: #(3) focus: 1.
    r := session remoteAccessibility.
    (self expect: (r last collect: [:n | n first]) asArray) to equal: #(1 2).
    (self expect: ((r last detect: [:n | n first = 2]) at: 4) size) to equal: 1024.
    (self expect: r first) to equal: 1
  ]
  "un message inconnu ou mal formé est ignoré, l'assistant continue"
  testBadMessagesAreIgnored [
    session send: #(#zorglub 1 2); send: #(#damage 0 0 10 10 'pas des pixels'); send: #(#damage 0 0 -1 99999999 #[1 2 3]); send: #(#scroll 1 2).
    (self expect: session sync) to beAtLeast: 0
  ]
]
