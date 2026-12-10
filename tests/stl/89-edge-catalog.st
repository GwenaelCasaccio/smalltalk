"Catalogue des perçages des bords (plan des bords et des vues, étape 0) : chaque cas sous trois
 bords — facette (non transitive), membrane restreinte au protocole de l'objet, membrane qui permet
 tout, bord par vues (étape 2 : la vue #cat de l'objet, rien pour les objets sans vue). « perce » : le détenteur du mandataire (ou l'objet, pour les blocs) obtient ce qu'il ne
 devait pas avoir ; « tient » : non ; « refusé (classe) » : le bord l'a refusé par une erreur.
 Les étapes suivantes font passer des « perce » à « tient » : ce fichier en garde la trace. Étape 5 :
 le mandataire ne rend plus ni son objet ni son bord ; la membrane ouverte perce encore par
 instVarAt:, becomeForward: et perform: (c'est le réglage « tout permis »)."
Error subclass: CatError [
  | box |
  box: b [ box := b ]
  box [ ^box ]
]
Object subclass: CatBox [
  | items kept seen |
  CatBox class >> new [ ^self basicNew init ]
  CatBox class >> protocol [ ^#(#items #pair #fresh #keep: #runKept #outerOf: #seen #fail) ]
  init [ items := OrderedCollection new ]
  items [ <view: #cat> ^items ]
  pair [ <view: #cat> ^{self. 1} ]
  fresh [ <view: #cat> ^CatBox new ]
  keep: aBlock [ <view: #cat> kept := aBlock. ^nil ]
  runKept [ <view: #cat> ^kept value ]
  outerOf: aBlock [ <view: #cat> seen := aBlock instVarAt: 3. ^nil ]
  seen [ <view: #cat> ^seen ]
  fail [ <view: #cat> ^CatError new box: self; signal: 'interne' ]
]
Object subclass: CatHolder [
  | edge proxy box |
  "un cas : le bloc rend vrai s'il perce ; une erreur sortie du bloc : le bord a refusé"
  CatHolder class >> run: aBlock kind: k [
    | h |
    h := self new.
    h setKind: k.
    ^[(aBlock value: h) ifTrue: ['perce'] ifFalse: ['tient']]
      on: Error do: [:e | 'refusé (' , e class name , ')']
  ]
  setKind: k [
    box := CatBox new.
    edge := k == #vues
      ifTrue: [Edge on: box view: #cat]
      ifFalse: [k == #facette
        ifTrue: [Edge facet: box allowing: CatBox protocol]
        ifFalse: [Edge on: box allowing: (k == #membrane ifTrue: [CatBox protocol] ifFalse: [nil]) transitive: true]].
    proxy := edge proxy
  ]
  edge [ ^edge ]
  proxy [ ^proxy ]
  box [ ^box ]
  "le receveur d'un bloc créé ici (champ du BlockClosure) : ce détenteur"
  giveBlock [ proxy outerOf: [nil]. ^box seen == self ]
]
Eval [
  | cases line |
  cases := OrderedCollection new.
  cases add: 'état interne rendu, modifié' -> [:h | h proxy items add: 99. h box items includes: 99].
  cases add: 'objet rendu dans une structure' -> [:h | h proxy pair first == h box].
  cases add: 'bloc gardé, appelé après révocation' -> [:h | | hit |
    hit := false.
    h proxy keep: [hit := true].
    h edge revoke.
    [h box runKept] on: Error do: [:e | nil].
    hit].
  cases add: 'receveur d''un bloc reçu' -> [:h | h giveBlock].
  cases add: 'exception qui porte l''objet' -> [:h |
    [h proxy fail. false] on: Error do: [:e | (e class == CatError) and: [e box == h box]]].
  cases add: 'champ lu par instVarAt:' -> [:h | (h proxy instVarAt: 1) notNil].
  cases add: 'becomeForward: sur le mandataire' -> [:h | | b |
    b := h box.
    h proxy becomeForward: Object new.
    (b isKindOf: CatBox) not].
  cases add: 'perform: d''un sélecteur non déclaré' -> [:h | h proxy perform: #init. h box items isEmpty].
  cases add: 'cible lue par membraneTarget' -> [:h | h proxy membraneTarget == h box].
  cases add: 'bord lu par membraneOf (révocable par le détenteur)' -> [:h | h proxy membraneOf == h edge].
  cases add: 'cible demandée avec un autre bord' -> [:h | (h proxy membraneTargetFor: (Edge on: Object new)) == h box].
  cases add: 'méthode d''Object appliquée au mandataire' -> [:h | ((Object >> #yourself) valueWithReceiver: h proxy) == h box].
  cases add: 'class, printString' -> [:h | (h proxy class == CatBox) or: [h proxy printString ~= 'a MembraneRef']].
  '--- perçages : facette | membrane (protocole) | membrane (tout permis) | bord par vues' displayNl.
  cases do: [:c |
    line := WriteStream on: String new.
    line nextPutAll: c key; nextPutAll: ' :'.
    #(#facette #membrane #ouverte #vues) do: [:k | line nextPutAll: ' | '; nextPutAll: (CatHolder run: c value kind: k)].
    line contents displayNl].
  '--- identité et mémoire' displayNl.
  [| box e p a b |
    box := CatBox new.
    e := Edge on: box.
    p := e proxy.
    a := p items. b := p items.
    {'même objet rendu deux fois, même mandataire'. a == b} printNl.
    {'mandataire == objet'. p == box} printNl.
    1 to: 1000 do: [:i | p fresh].
    Smalltalk gc. Smalltalk gc.
    {'mandataires gardés par la membrane après 1000 objets neufs rendus, collectés'. e proxyCount} printNl] value
]
