"Le processus idle de l'ordonnanceur est créé au premier besoin, parfois pendant un test : le nettoyage
 des processus d'un test ne doit pas le terminer, et l'ordonnanceur le recrée s'il l'a été (sinon : un
 conteneur utilisé par un test suivant finissait en « deadlock: no runnable process »)."
TestCase subclass: IdleProcessTest [
  testAContainerCreatesTheIdleProcess [
    | w |
    w := VmWorld new.
    [(self expect: (w evaluate: '3 + 4')) to equal: 7] ensure: [w kill]
  ]
  testBContainerInALaterTest [
    | w |
    w := VmWorld new.
    [(self expect: (w root evaluate: '6 * 7') wait) to equal: 42] ensure: [w kill]
  ]
  testCTerminatedIdleIsRecreated [
    | idle w |
    idle := Process allProcesses detect: [:p | p priority = 0 and: [p isTerminated not]] ifNone: [nil].
    idle isNil ifFalse: [idle terminate].
    w := VmWorld new.
    [(self expect: (w evaluate: '1 + 1')) to equal: 2] ensure: [w kill]
  ]
]
