"Un bord vu du code d'un vat léger (plan des bords et des vues, étape 5) : le mandataire ne rend ni
 son objet ni son bord, et le code du vat n'a aucune réflexion pour le contourner (ni thisContext,
 ni MembraneRef, ni sélecteurs des contextes dans la vue standard). Un vat à qui l'hôte importe
 signalerContext, sender et receiver voit la pile : le bord et l'objet. Dans l'hôte, la réflexion
 perce tout (miroir racine, contextes) : le bord n'y est une frontière que par discipline."
Object subclass: EvatBox [
  | secret |
  init [ secret := 42 ]
  val [ <view: #v> ^1 ]
  boom [ <view: #v> ^self error: 'interne' ]
]
Eval [
  | p e vat refl try inVat |
  try := [:blk | [blk value printString] on: Error do: [:x |
    x class name , ' : ' , ((x isKindOf: BrokenPromise) ifTrue: [x reason printString] ifFalse: [x messageText])]].
  e := Edge on: EvatBox new init view: #v.
  p := e proxy.
  "les sélecteurs du test importés (sinon le vat envoie ses propres symboles, que rien ne comprend)"
  vat := Vat light: 'bordvat' view: (VatView standard allowAll: #(#val #boom #membraneTarget #membraneOf #init); yourself).
  "un vat à qui l'hôte donne la réflexion des contextes"
  refl := Vat light: 'reflvat' view: (VatView standard allowAll: #(#boom #signalerContext #receiver #sender #name #asArray); yourself).
  "un bloc compilé pour le vat, appelé dans un de ses processus avec le mandataire"
  inVat := [:src :v | try value: [| blk | blk := (v evaluate: src) wait. (v run: [blk value: p]) wait]].
  '--- permis' displayNl.
  (inVat value: '[:q | q val]' value: vat) displayNl.
  (inVat value: '[:q | [q boom] on: Error do: [:x | x messageText]]' value: vat) displayNl.
  '--- refusé' displayNl.
  (inVat value: '[:q | q membraneTarget]' value: vat) displayNl.
  (inVat value: '[:q | q membraneOf]' value: vat) displayNl.
  (inVat value: '[:q | q instVarAt: 1]' value: vat) displayNl.
  (inVat value: '[:q | q perform: #init]' value: vat) displayNl.
  (inVat value: '[:q | [q boom] on: Error do: [:x | x signalerContext]]' value: vat) displayNl.
  (inVat value: '[:q | thisContext]' value: vat) displayNl.
  (inVat value: '[:q | MembraneRef]' value: vat) displayNl.
  (inVat value: '[:q | q class compile: ''peek [ ^membraneTarget ]'']' value: vat) displayNl.
  '--- réflexion des contextes importée : la pile est visible, bord et objet compris' displayNl.
  (inVat value: '[:q | [q boom] on: Error do: [:x | | c r | c := x signalerContext. r := OrderedCollection new. [c notNil] whileTrue: [r add: c receiver class name asString. c := c sender]. {(r includes: ''Edge''). (r includes: ''EvatBox'')}]]' value: refl) displayNl.
  '--- révocation par l''hôte' displayNl.
  e revoke.
  (inVat value: '[:q | q val]' value: vat) displayNl
]
