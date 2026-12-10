"Vats, étape 7 : membranes — mandataire transitif (résultats, arguments, blocs, retour de l'autre
 côté), atténuation, révocation, erreurs sans fuite ; capacité offerte à un conteneur scellé puis
 révoquée"
Object subclass: VmbBox [
  | items log |
  init [ items := OrderedCollection new. log := OrderedCollection new ]
  VmbBox class >> new [ ^self basicNew init ]
  add: x [ items add: x. ^x ]
  items [ ^items ]
  first [ ^items first ]
  each: aBlock [ items do: [:x | aBlock value: x]. ^items size ]
  same: x [ ^x == items first ]
  log [ ^log ]
  fail [ ^self error: 'secret interne' ]
  name [ ^'boîte' ]
]
Eval [
  | box m p it o got e w r cap slice |
  slice := Processor timeSlice: 0.
  box := VmbBox new.
  m := Membrane on: box.
  p := m proxy.
  (MembraneRef isMembraneRef: p) printNl.
  (p == box) printNl.
  (p add: 3) printNl.
  "un objet rendu est enveloppé (le même mandataire à chaque fois) ; une chaîne est copiée"
  it := p items.
  (MembraneRef isMembraneRef: it) printNl.
  (it == p items) printNl.
  it size printNl.
  (p name == box name) printNl.
  "un objet de l'extérieur entre enveloppé, et redevient lui-même en ressortant"
  o := Object new.
  p add: o.
  (box items last == o) printNl.
  (MembraneRef isMembraneRef: box items last) printNl.
  (p items last == o) printNl.
  "un mandataire qui revient de l'autre côté redevient l'objet"
  (p same: p first) printNl.
  "blocs : l'objet appelle le bloc par la membrane"
  got := OrderedCollection new.
  (p each: [:x | got add: x]) printNl.
  got size printNl.
  "erreur : texte seulement"
  e := [p fail] on: MembraneError do: [:x | x messageText].
  e printNl.
  "atténuation"
  "les sélecteurs explicites valent pour la classe de l'objet ; la collection rendue : les siens"
  m := Membrane on: box allowing: #(#name #items).
  m allowing: #(#size) for: OrderedCollection.
  (m proxy name) printNl.
  m proxy items size printNl.
  ([m proxy add: 5] on: NotAllowed do: [:x | x messageText]) printNl.
  ([m proxy items add: 5] on: NotAllowed do: [:x | x messageText]) printNl.
  "révocation : tous les mandataires"
  m := Membrane on: box.
  p := m proxy.
  it := p items.
  m revoke.
  ([p name] on: RevokedReference do: [:x | 'révoqué']) printNl.
  ([it size] on: RevokedReference do: [:x | 'révoqué']) printNl.
  p printString printNl.
  "capacité offerte à un conteneur scellé : il lit ce répertoire, et rien d'autre ; puis révoquée"
  Fs mkdir: 'vmb'.
  Fs write: 'vmb/a.txt' with: 'contenu A'.
  Fs write: 'secret.txt' with: 'secret'.
  cap := Membrane on: (DirectoryCapability on: 'vmb') allowing: #(#read: #names).
  w := VmWorld new.
  w sealed: true.
  w offer: cap proxy.
  r := w root.
  (r evaluate: 'Vat parent read: ''a.txt''') wait printNl.
  (r evaluate: 'Vat parent names') wait printNl.
  (r evaluate: '(Vat parent read: ''../secret.txt'') catch: [:x | x remoteClass]') wait printNl.
  (r evaluate: '(Vat parent setDir: ''/'') catch: [:x | x remoteClass]') wait printNl.
  cap revoke.
  (r evaluate: '(Vat parent read: ''a.txt'') catch: [:x | x remoteClass]') wait printNl.
  w kill.
  Processor timeSlice: slice
]
