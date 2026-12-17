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
  "par défaut : le message transmis à la cible"
  proxy: aProxy target: t send: aSelector [ ^t perform: aSelector ]
  proxy: aProxy target: t send: aSelector with: a [ ^t perform: aSelector with: a ]
  proxy: aProxy target: t send: aSelector with: a with: b [ ^t perform: aSelector with: a with: b ]
  proxy: aProxy target: t send: aSelector with: a with: b with: c [ ^t perform: aSelector with: a with: b with: c ]
  proxy: aProxy target: t send: aSelector withArguments: args [ ^t perform: aSelector withArguments: args ]
]

Object subclass: Proxy [
  | target handler |
  "mandataire de anObject dont les messages vont à aHandler (un ProxyHandler)"
  Proxy class >> target: anObject handler: aHandler [ ^self primTarget: anObject handler: aHandler ]
  Proxy class >> primTarget: anObject handler: aHandler [
    <primitive: #proxyNew>
    ^Error new signal: 'a proxy handler must be a ProxyHandler'
  ]
  "mandataire qui transmet tout à anObject"
  Proxy class >> on: anObject [ ^self target: anObject handler: ProxyHandler new ]
  "gestionnaire d'un mandataire, nil pour un autre objet (outils, miroirs : autorité d'administration)"
  Proxy class >> handlerOf: anObject [ <primitive: #proxyHandlerOf> ^nil ]
]
Eval [ Proxy instVarAt: 1 put: nil ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Error Object"
