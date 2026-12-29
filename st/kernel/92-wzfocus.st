"Focus au clavier (épique #504, étape 0) : le parcours Tab / Maj-Tab / F6, tabIndex: et le focus au
 clic existaient déjà (Window et Dialog, 93-desktop.st, 93-dialogs.st). S'ajoutent : le clic sur
 une vue qui ne prend pas le focus le donne à son plus proche parent qui le prend (focusTarget :
 un libellé dans une vue défilante, une case d'un composite) ; une touche d'accès (mnemonic: $n)
 donne le focus par Alt+lettre, et presse un bouton ; elle se voit soulignée dans le libellé d'un
 bouton."

View extend [
  mnemonic [ ^self propertyAt: #mnemonic ]
  mnemonic: aCharacter [ self propertyAt: #mnemonic put: aCharacter asLowercase. self invalidate ]
  "la vue qui prend le focus pour un clic sur celle-ci : elle-même ou un parent (nil : aucune)"
  focusTarget [
    | v |
    v := self.
    [v notNil and: [(v isKindOf: Window) not]] whileTrue: [
      v canFocus ifTrue: [^v].
      v := v parent].
    ^nil
  ]
  "Alt+lettre (sans Ctrl) : la vue focalisable de cette touche d'accès, ou nil"
  View class >> mnemonicIn: views key: ev [
    | c |
    ((Key alt: ev) and: [(Key ctrl: ev) not]) ifFalse: [^nil].
    c := Key code: ev.
    (c between: 97 and: 122) ifFalse: [^nil].
    ^views detect: [:v | v mnemonic notNil and: [v mnemonic value = c]] ifNone: [nil]
  ]
  "donne le focus par la touche d'accès dans un conteneur de focus (Window, Dialog) ; vrai si pris"
  View class >> focusMnemonic: ev in: aFocusOwner [
    | v |
    v := self mnemonicIn: aFocusOwner focusables key: ev.
    v isNil ifTrue: [^false].
    aFocusOwner focusView: v.
    (v isKindOf: Button) ifTrue: [v press].
    ^true
  ]
]

Button extend [
  "{colonne depuis 0. indice} de la touche d'accès dans le libellé, nil sans elle"
  mnemonicSpot [
    | m t i |
    m := self mnemonic.
    m isNil ifTrue: [^nil].
    t := self label asLowercase.
    i := t indexOf: m.
    i = 0 ifTrue: [^nil].
    ^{Utf8 columnsOf: (self label copyFrom: 1 to: i - 1). i}
  ]
]

"requires: Array Button Key Utf8 View Window"
