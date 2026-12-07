"Vats, étape 9 : liens directs entre frères — une référence vers l'objet d'un frère, passée par le
 parent, prend une route directe (VM_LINK, cadeau déposé chez l'exportateur, pris par le
 destinataire) ; ensuite ses messages ne passent plus par le parent ; ordre gardé pendant le
 changement de route, identité, repli par le relais (handoffs: false), frère mort"
Object subclass: VhHelper [
  "attend (au plus 30 s virtuelles) que bloc rende vrai. Le frère #pool tourne sur un vrai fil, à son
   rythme, alors que ce délai est compté en temps virtuel : 2 s ne suffisaient pas sur une machine de
   CI chargée (route pas encore prise). L'attente s'arrête dès que bloc rend vrai"
  VhHelper class >> waitUntil: aBlock [
    | n |
    n := 0.
    [aBlock value or: [n > 3000]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1].
    ^aBlock value
  ]
]
Eval [
  | w1 w2 c2 before slice |
  slice := Processor timeSlice: 0.
  #(#green #pool) do: [:place |
    Transcript showCr: '--- ' , place.
    w1 := VmWorld new.
    w2 := place = #green ifTrue: [VmWorld new] ifFalse: [VmWorld pooled].
    c2 := (w2 root evaluate: 'Smalltalk at: #HoColl put: OrderedCollection new') wait.
    (w1 introduce: c2 as: #coll) wait printNl.
    "messages envoyés tout de suite (relais pendant que la route se prépare), puis la route"
    (w1 root evaluate: '1 to: 10 do: [:i | (Vat named: #coll) add: i]. 0') wait printNl.
    "route prête et plus aucun message relayé en vol : avant, les envois suivent encore le relais
     (ordre gardé) ; les réponses des messages relayés peuvent arriver après la route"
    (VhHelper waitUntil: [(w1 root evaluate: '(Vat named: #coll) farRoute notNil and: [(Vat named: #coll) farInflightCount = 0]') wait]) printNl.
    before := w1 vatConnection relayedCount.
    (w1 root evaluate: '11 to: 20 do: [:i | (Vat named: #coll) add: i]. (Vat named: #coll) size') wait printNl.
    "plus rien par le parent, et l'ordre est gardé"
    (w1 vatConnection relayedCount = before) printNl.
    (w2 root evaluate: 'HoColl asArray = (1 to: 20) asArray') wait printNl.
    "rappel direct : w2 appelle un bloc de w1"
    "les résultats des rappels sont des promesses : calcul à la façon de E (then:, Promise all:)"
    (w1 root evaluate: '((Vat named: #coll) collect: [:x | x * 2]) asArray then: [:a | (Promise all: a) then: [:v | v inject: 0 into: [:s :x | s + x]]]') wait printNl.
    "une promesse dans une addition : erreur ordinaire (pas fatale), le vat continue"
    ([(w1 root evaluate: '3 + (Vat named: #coll) size') wait] on: BrokenPromise do: [:e | e reason messageText]) printNl.
    (w1 root evaluate: '1 + 1') wait printNl.
    "identité : chez w2, la référence de w1 est l'objet lui-même ; chez l'hôte, sa FarRef"
    (w1 root evaluate: '(Vat named: #coll) add: (Vat named: #coll). 0') wait printNl.
    "l'ajout part de w1 par la route directe, la question de l'hôte par une autre connexion : rien
     ne les ordonne (frère #pool sur un vrai fil), d'où l'attente"
    (VhHelper waitUntil: [(w2 root evaluate: 'HoColl last == HoColl') wait]) printNl.
    ((w1 root evaluate: 'Vat named: #coll') wait == c2) printNl.
    "le frère meurt : la route et le relais rompent les promesses ; VatGone sur place si w1 a déjà vu
     le lien mort, sinon portée par une RemoteError (selon l'ordre d'arrivée)"
    w2 kill.
    (w1 root evaluate: '((Vat named: #coll) size) catch: [:e | (e isKindOf: RemoteError) ifTrue: [e remoteClass] ifFalse: [e class name asString]]') wait printNl.
    w1 kill].
  "sans liens directs : relais seulement"
  VatConnection handoffs: false.
  w1 := VmWorld new. w2 := VmWorld new.
  c2 := (w2 root evaluate: 'Smalltalk at: #HoColl put: OrderedCollection new') wait.
  (w1 introduce: c2 as: #coll) wait printNl.
  (w1 root evaluate: '(Vat named: #coll) add: 1; add: 2; size') wait printNl.
  (w1 root evaluate: '(Vat named: #coll) farRoute isNil') wait printNl.
  (w1 vatConnection relayedCount > 0) printNl.
  w1 kill. w2 kill.
  VatConnection handoffs: true.
  Processor timeSlice: slice
]
