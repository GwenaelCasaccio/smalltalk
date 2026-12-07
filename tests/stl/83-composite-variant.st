"Classes par composition, étape 5 : remplacement d'un composant pour une seule instance — classe
 cachée par combinaison (privée, sans globale, mise en cache), champs recopiés par nom,
 migrateFrom:, becomeForward: (identité et hachage gardés), class rend le composite visible."
Component subclass: Plain [
  | text |
  text [ ^text ]
  text: s [ text := s ]
  render [ ^text ]
]
Component subclass: Loud [
  | text |
  text [ ^text ]
  text: s [ text := s ]
  render [ ^text asUppercase , '!' ]
]
Component subclass: Boxed [
  | lines |
  migrateFrom: old [ lines := {old at: #text} ]
  text [ ^lines first ]
  text: s [ lines := {s} ]
  render [ ^'[' , lines first , ']' ]
]
Component subclass: Counted [
  | n |
  bump [ n := (n ifNil: [0]) + 1 ]
  n [ ^n ifNil: [0] ]
]
Component subclass: Failing [
  | text |
  migrateFrom: old [ self error: 'no' ]
  text [ ^text ]
  text: s [ text := s ]
  render [ ^text ]
]
Eval [
  | try cls a b c set h key |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  cls := Composite named: #Badge components: {#look -> Plain. #count -> Counted}.
  cls compile: 'show [ count bump. ^look render ]'.
  a := cls new text: 'hi'; yourself.
  b := cls new text: 'yo'; yourself.
  a bump; bump.
  h := a identityHash.
  set := IdentitySet with: a.
  '--- une seule instance change' displayNl.
  a replaceComponent: #look with: Loud.
  {a show. b show. a n. a text} printNl.
  {a class == cls. a realClass == cls. a realClass isVariant. a realClass visibleComposite == cls. b realClass == cls} printNl.
  {a identityHash = h. set includes: a. a printString} printNl.
  (a componentAt: #look) printNl.
  (Smalltalk includesKey: a realClass name) printNl.
  a realClass name printNl.
  '--- même combinaison : même classe cachée' displayNl.
  b replaceComponent: #look with: Loud.
  {b realClass == a realClass. cls layout variants size} printNl.
  '--- migrateFrom: et retour au composite visible' displayNl.
  c := cls new text: 'box'; yourself.
  c replaceComponent: #look with: Boxed.
  {c show. c text. c realClass allInstVarNames} printNl.
  a replaceComponent: #look with: Plain.
  {a show. a realClass == cls. a n} printNl.
  '--- échec : rien ne change' displayNl.
  (try value: [b replaceComponent: #look with: Failing]) displayNl.
  {b show. b realClass == (cls layout variants at: 'look=Loud,count=Counted')} printNl.
  (try value: [b replaceComponent: #nope with: Plain]) displayNl.
  (try value: [b replaceComponent: #look with: Object]) displayNl.
  '--- les méthodes du composite suivent' displayNl.
  cls compile: 'twice [ ^look render , look render ]'.
  {b twice. a twice. cls new text: 'x'; twice} printNl
]
