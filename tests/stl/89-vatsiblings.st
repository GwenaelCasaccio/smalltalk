"Vats, étape 8 : frères par l'ancêtre — une référence vers un objet d'un conteneur, présentée à un
 autre conteneur (introduce:as:, Vat named:), est relayée par le parent : messages, réponses,
 rappels (blocs) dans les deux sens, identité au retour, trois frères (green et groupe de fils),
 frère mort (promesse rompue au bout du relais)"
Eval [
  | w1 w2 w3 c2 got r slice |
  slice := Processor timeSlice: 0.
  w1 := VmWorld new.
  w2 := VmWorld new.
  w3 := VmWorld pooled.
  c2 := (w2 root evaluate: 'Smalltalk at: #SibColl put: OrderedCollection new') wait.
  (w1 introduce: c2 as: #coll) wait printNl.
  "w1 parle à l'objet de w2 (par l'hôte)"
  (w1 root evaluate: '(Vat named: #coll) add: 5') wait printNl.
  (w1 root evaluate: '((Vat named: #coll) add: 6; yourself) size') wait printNl.
  (w2 root evaluate: 'SibColl asArray') wait printNl.
  "rappels : w2 appelle un bloc de w1 (deux relais)"
  (w1 root evaluate: '((Vat named: #coll) collect: [:x | x * 10]) asArray') wait printNl.
  "pipelining à travers le relais"
  "les résultats des rappels sont des promesses : calcul à la façon de E"
  (w1 root evaluate: '((Vat named: #coll) collect: [:x | x + 1]) asArray then: [:a | (Promise all: a) then: [:v | v inject: 0 into: [:s :x | s + x]]]') wait printNl.
  "identité : la référence revient à l'hôte telle qu'il l'a, et chez w2 c'est l'objet lui-même"
  ((w1 root evaluate: 'Vat named: #coll') wait == c2) printNl.
  (w2 root evaluate: '[:x | x == SibColl]' with: (w1 root evaluate: 'Vat named: #coll') wait) wait printNl.
  "w1 donne à w2 un objet à lui (par l'hôte) : w2 le garde et l'appelle ; la réponse attend la fin
   de l'add: (sinon la demande suivante de l'hôte à w2, par un autre chemin, peut le devancer)"
  (w1 root evaluate: '((Vat named: #coll) add: (Smalltalk at: #SibW1 put: (OrderedCollection with: #w1))) then: [:x | 0]') wait printNl.
  (w2 root evaluate: 'SibColl last first') wait printNl.
  (w2 root evaluate: 'SibColl last add: #parW2') wait printNl.
  (w1 root evaluate: 'SibW1 asArray') wait printNl.
  "trois frères : w3 (groupe de fils) voit le même objet de w2"
  (w3 introduce: c2 as: #coll) wait printNl.
  (w3 root evaluate: '(Vat named: #coll) size') wait printNl.
  "le frère meurt : les messages rompent leurs promesses (par le relais de l'hôte : RemoteError de
   classe VatGone ; par le lien direct, si la route est déjà prise : VatGone)"
  w2 kill.
  (w1 root evaluate: '((Vat named: #coll) size) catch: [:e | (e isKindOf: RemoteError) ifTrue: [e remoteClass] ifFalse: [e class name asString]]') wait printNl.
  (w3 root evaluate: '((Vat named: #coll) size) catch: [:e | (e isKindOf: RemoteError) ifTrue: [e remoteClass] ifFalse: [e class name asString]]') wait printNl.
  "w1 et w3 restent vivants"
  (w1 root evaluate: '1 + 1') wait printNl.
  w1 kill. w3 kill.
  Processor timeSlice: slice
]
