"Mandataires (épique #259, docs/journal/proxys.md). Un Proxy n'a ni superclasse ni méthode
 d'instance : tout message qu'il reçoit va à son gestionnaire (un ProxyHandler), que le runtime
 active directement (33-proxy.lisp) : proxy: p target: t send: sel [with: a [with: b [with: c]]],
 ou proxy: p target: t send: sel withArguments: args au-delà de trois arguments. Aucun nom n'est réservé au
 mandataire, et aucun Message n'est alloué. Le gestionnaire seul obtient la cible d'un de ses
 mandataires (targetOf:) : un autre code n'a que le mandataire. Un Proxy n'est fait que par
 Proxy target:handler: (basicNew est refusé : forme fixée par le runtime)."
Object subclass: ProxyHandler [
  "cible de aProxy si c'est un mandataire de ce gestionnaire ; nil sinon"
  targetOf: aProxy [ <primitive: #proxyTargetOf> ^nil ]
  "par défaut (docs/proxys.md) : le message transmis à la cible ; le mandataire reste un objet
   distinct (identityHash est le sien, ~~ le compare lui-même), et une réponse identique à la cible
   rend le mandataire (la cible ne s'échappe pas par un ^self)"
  proxy: aProxy target: t send: aSelector [
    aSelector == #identityHash ifTrue: [^self identityHashOf: aProxy].
    "saut en ligne : la valeur du saut (jamais le mandataire, qui le referait sans fin)"
    aSelector == #mustBeBoolean ifTrue: [^t mustBeBoolean].
    ^self answer: (t perform: aSelector) of: t for: aProxy
  ]
  proxy: aProxy target: t send: aSelector with: a [
    aSelector == #~~ ifTrue: [^(aProxy == a) not].
    ^self answer: (t perform: aSelector with: a) of: t for: aProxy
  ]
  proxy: aProxy target: t send: aSelector with: a with: b [
    ^self answer: (t perform: aSelector with: a with: b) of: t for: aProxy
  ]
  proxy: aProxy target: t send: aSelector with: a with: b with: c [
    ^self answer: (t perform: aSelector with: a with: b with: c) of: t for: aProxy
  ]
  proxy: aProxy target: t send: aSelector withArguments: args [
    ^self answer: (t perform: aSelector withArguments: args) of: t for: aProxy
  ]
  "une primitive qui échoue avec ce mandataire en argument peut-elle être refaite avec sa cible à sa
   place ? (lu à la création du mandataire) Oui par défaut : le mandataire est transparent pour
   les primitives. Une membrane ou une capacité répond non : la cible ne passe jamais par une
   primitive, le repli de la méthode travaille par des envois, donc par le gestionnaire"
  allowsUnwrapping [ ^true ]
  "réponse de la cible vue de l'appelant : la cible elle-même devient le mandataire"
  answer: anObject of: aTarget for: aProxy [ ^anObject == aTarget ifTrue: [aProxy] ifFalse: [anObject] ]
  "identityHash d'un objet, sans lui envoyer de message (celui d'un mandataire est le sien)"
  identityHashOf: anObject [ <primitive: #objectIdentityHash> ^0 ]
]

Object subclass: Proxy [
  | target handler unwrap |
  "mandataire de anObject dont les messages vont à aHandler (un ProxyHandler)"
  Proxy class >> target: anObject handler: aHandler [
    ^self primTarget: anObject handler: aHandler unwrap: (aHandler allowsUnwrapping == true)
  ]
  Proxy class >> primTarget: anObject handler: aHandler unwrap: aBoolean [
    <primitive: #proxyNew>
    ^Error new signal: 'a proxy handler must be a ProxyHandler'
  ]
  "mandataire qui transmet tout à anObject"
  Proxy class >> on: anObject [ ^self target: anObject handler: ProxyHandler new ]
  "gestionnaire d'un mandataire, nil pour un autre objet (outils, miroirs : autorité d'administration)"
  Proxy class >> handlerOf: anObject [ <primitive: #proxyHandlerOf> ^nil ]
]
Eval [ Proxy instVarAt: 1 put: nil ]

"un miroir voit le mandataire lui-même (classe Proxy), sans rien lui envoyer"
LiveObjectMirror extend [
  isProxy [ ^(self primClassOf: reflectee) == Proxy ]
  "gestionnaire et cible du mandataire réfléchi (autorité d'administration) ; nil sans elle"
  proxyHandler [ ^self isProxy ifTrue: [self class handlerOfProxy: reflectee] ifFalse: [nil] ]
  proxyTarget [ ^self proxyHandler ifNotNil: [:h | h targetOf: reflectee] ]
  "gestionnaire d'un mandataire pour les outils (autorité d'administration) ; nil sans elle"
  LiveObjectMirror class >> handlerOfProxy: aProxy [ ^[Proxy handlerOf: aProxy] on: Error do: [:e | nil] ]
  "texte d'un mandataire dans les outils, sans rien lui envoyer"
  LiveObjectMirror class >> describeProxy: aProxy [
    ^(self handlerOfProxy: aProxy)
      ifNil: ['a Proxy']
      ifNotNil: [:h | 'a Proxy (' , h class name , ')']
  ]
]

"un saut en ligne (ifTrue:, and:, whileTrue:…) sur une valeur qui n'est pas un booléen envoie
 mustBeBoolean et se refait avec sa réponse (30-interp, must-be-boolean!) : un mandataire le reçoit
 comme tout message, son gestionnaire le transmet, et un booléen y répond par lui-même"
Boolean extend [
  mustBeBoolean [ ^self ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Boolean Error LiveObjectMirror Object"
