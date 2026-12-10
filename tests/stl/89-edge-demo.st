"Démonstration des bords et des vues (plan des bords et des vues, étape 8) : un compte déclare deux
 vues ; un guichet (vat léger) reçoit le compte par la vue #guichet, un auditeur (autre vat) par la
 vue #lecteur ; chacun ne fait que ce que sa vue permet, ce que le compte rend suit la vue de sa
 propre classe, et l'hôte révoque le guichet sans toucher à l'auditeur."
Object subclass: DemoOp [
  | montant |
  DemoOp class >> montant: n [ ^self basicNew setMontant: n ]
  setMontant: n [ montant := n ]
  montant [ <view: #lecteur> ^montant ]
  annuler [ montant := 0 ]
]
Object subclass: DemoCompte [
  | solde ops |
  DemoCompte class >> new [ ^self basicNew init ]
  init [ solde := 0. ops := OrderedCollection new ]
  solde [ <view: #(#lecteur #guichet)> ^solde ]
  depose: n [ <view: #guichet>
    n > 0 ifFalse: [^self error: 'montant invalide'].
    solde := solde + n. ops add: (DemoOp montant: n). ^solde ]
  derniere [ <view: #lecteur> ^ops isEmpty ifTrue: [nil] ifFalse: [ops last] ]
  montants [ <view: #lecteur> ^(ops collect: [:o | o montant]) asArray ]
  vider [ solde := 0. ops := OrderedCollection new ]
]
Eval [
  | compte guichet auditeur vg va try ask |
  try := [:blk | [blk value printString] on: Error do: [:x |
    x class name , ' : ' , ((x isKindOf: BrokenPromise) ifTrue: [x reason class name] ifFalse: [x messageText])]].
  compte := DemoCompte new.
  '--- les vues du compte' displayNl.
  DemoCompte viewsComment displayNl.
  guichet := Edge on: compte view: #guichet.
  auditeur := Edge on: compte view: #lecteur.
  {Edge describe: guichet proxy. Edge describe: auditeur proxy} printNl.
  "deux vats légers ; chacun importe les sélecteurs qu'il envoie"
  vg := Vat light: 'guichet' view: (VatView standard allowAll: #(#depose: #solde #montants #vider); yourself).
  va := Vat light: 'auditeur' view: (VatView standard allowAll: #(#solde #montants #derniere #montant #annuler #depose:); yourself).
  "un bloc compilé pour le vat, appelé dans un de ses processus avec son mandataire"
  ask := [:v :p :src | try value: [| blk | blk := (v evaluate: src) wait. (v run: [blk value: p]) wait]].
  '--- le guichet dépose, ne lit pas l''historique' displayNl.
  (ask value: vg value: guichet proxy value: '[:c | c depose: 100. c depose: 20]') displayNl.
  (ask value: vg value: guichet proxy value: '[:c | c montants]') displayNl.
  (ask value: vg value: guichet proxy value: '[:c | c vider]') displayNl.
  (ask value: vg value: guichet proxy value: '[:c | c depose: -5]') displayNl.
  '--- l''auditeur lit, ne dépose pas' displayNl.
  (ask value: va value: auditeur proxy value: '[:c | {c solde. c montants}]') displayNl.
  (ask value: va value: auditeur proxy value: '[:c | c depose: 1]') displayNl.
  '--- ce que le compte rend suit la vue de sa classe' displayNl.
  (ask value: va value: auditeur proxy value: '[:c | c derniere montant]') displayNl.
  (ask value: va value: auditeur proxy value: '[:c | c derniere annuler]') displayNl.
  "la première traversée d'une opération a eu lieu dans le vat de l'auditeur : ses vues ont été lues
   en symboles globaux et l'hôte compile ensuite son mandataire"
  {DemoOp viewSelectors: #lecteur. (Edge on: (DemoOp montant: 1) view: #lecteur) proxy basicClass name} printNl.
  '--- l''hôte révoque le guichet' displayNl.
  guichet revoke.
  (ask value: vg value: guichet proxy value: '[:c | c solde]') displayNl.
  (ask value: va value: auditeur proxy value: '[:c | c solde]') displayNl.
  compte solde printNl
]
