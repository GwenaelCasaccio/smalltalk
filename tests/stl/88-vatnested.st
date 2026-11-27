"Vats légers, étape 4d : symboles traduits par nom à la frontière (le sélecteur d'un message ne
 l'est pas), vues emboîtées (un vat crée des vats enfants qui n'ont jamais plus que lui), run: réservé
 à l'hôte."
Object subclass: VnHost [
  isGlobal: s [ ^s == #subclass: ]
  name [ ^#subclass: ]
  echo: x [ ^x ]
]
Eval [
  | r host vat a b bo p nest |
  r := [:pr | [pr wait] on: Error do: [:e | e class name , ' : ' , e messageText]].
  host := VnHost new.
  '--- symboles traduits par nom à la frontière' displayNl.
  vat := Vat light: 'a' view: (VatView standard far: host as: #Host; allowAll: #(#isGlobal: #name #echo:); yourself).
  (r value: (vat evaluate: 'Host isGlobal: #subclass:')) printNl.
  (r value: (vat evaluate: 'Host name then: [:s | s == #subclass:]')) printNl.
  (r value: (vat evaluate: 'Host name then: [:s | s == ''subclass:'' asSymbol]')) printNl.
  ((r value: (vat evaluate: 'Host echo: #size')) == #size) printNl.
  ((r value: (vat evaluate: 'Host echo: #subclass:')) == #subclass:) printNl.
  ((vat symbols privates collect: [:s | s asString]) includes: 'subclass:') printNl.
  '--- le sélecteur d''un message n''est pas traduit' displayNl.
  (r value: (vat evaluate: 'Host subclass: #VnX')) displayNl.
  (r value: (vat evaluate: 'Host perform: #subclass: with: #VnX')) displayNl.
  (Smalltalk includesKey: #VnX) printNl.
  '--- entre deux vats : la table du destinataire' displayNl.
  b := Vat light: 'b' view: (VatView standard allow: #frob; yourself).
  bo := (b run: [OrderedCollection new]) wait.
  a := Vat light: 'a2' view: (VatView standard far: bo as: #Bo; allow: #frob; yourself).
  (r value: (a evaluate: 'Bo add: #frob. Bo add: #zork. Bo size')) printNl.
  (b run: [bo lightTarget asArray collect: [:s | {s == #frob. s == (b symbols intern: 'zork'). s == (a symbols intern: 'zork')}]]) wait printNl.
  '--- run: réservé à l''hôte' displayNl.
  p := Vat light: 'p' view: (VatView standard share: #Vat; share: #VatView;
    allowAll: #(#light: #light:view: #evaluate: #stop #run: #local #share: #allow:); yourself).
  (r value: (p evaluate: 'Vat local run: [3]')) displayNl.
  (r value: (p evaluate: '(Vat light: ''x'') run: [3]')) displayNl.
  '--- vues emboîtées' displayNl.
  (r value: (p evaluate: '(Vat light: ''c'') evaluate: ''#(1 2 3) inject: 0 into: [:x :y | x + y]''')) printNl.
  (r value: (p evaluate: '(Vat light: ''c'') evaluate: ''Vat''')) printNl.
  (r value: (p evaluate: '(Vat light: ''c'') evaluate: ''Smalltalk''')) displayNl.
  (r value: (p evaluate: 'Vat light: ''c'' view: (VatView new share: #Transcript; yourself)')) displayNl.
  (r value: (p evaluate: 'Vat light: ''c'' view: (VatView new allow: #subclass:; yourself)')) displayNl.
  (r value: (p evaluate: '((Vat light: ''c'' view: (VatView new share: #Vat; yourself)) evaluate: ''3 + 4'')')) printNl.
  (r value: (p evaluate: '((Vat light: ''c'' view: (VatView new share: #Vat; yourself)) evaluate: ''#(1) collect: [:e | e]'')')) displayNl.
  nest := '(Vat light: ''c'') evaluate: ''(Vat light: ''''g'''') evaluate: ''''6 * 7'''''''.
  (r value: (p evaluate: nest)) printNl.
  '--- un vat enfant n''envoie que ce que son parent envoie' displayNl.
  (r value: (p evaluate: '(Vat light: ''c'') evaluate: ''3 printString''')) printNl.
  (r value: (p evaluate: '(Vat light: ''c'') evaluate: ''3 frob''')) displayNl.
  vat stop. a stop. b stop. p stop
]
