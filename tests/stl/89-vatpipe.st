"Vats, étape 4 : pipelining (messages à une réponse pas encore arrivée envoyés vers elle sans
 attendre), réponse lointaine passée en argument, promesse locale passée en argument (résolue plus
 tard chez l'autre), réponses oubliées, pipeline rompu, forme synchrone (wait) hors des tours"
Eval [
  | w r c p q a rr p2 e slice |
  slice := Processor timeSlice: 0.
  #(#green #pool) do: [:place |
    Transcript showCr: '--- ' , place.
    w := place = #green ifTrue: [VmWorld new] ifFalse: [VmWorld pooled].
    r := w root.
    "chaîne d'envois sans attendre : chacun part vers la réponse du précédent"
    p := r evaluate: 'Smalltalk at: #VpColl put: OrderedCollection new'.
    q := p add: 7.
    (p add: 8; yourself) printNl.
    a := (p collect: [:x | x * 10]) asArray.
    {q wait. a wait} printNl.
    (w vatConnection pipelinedCount > 0) printNl.
    (r evaluate: 'VpColl asArray') wait printNl.
    "après la réponse : les messages vont à la FarRef"
    (p add: 9) wait printNl.
    p wait size wait printNl.
    "réponse lointaine en argument : l'autre y voit sa propre promesse"
    a := r evaluate: '5'.
    (r evaluate: '[:x | x + 1]' with: a) wait printNl.
    "promesse locale en argument : l'autre a une promesse, résolue quand la nôtre l'est"
    rr := PromiseResolver new.
    p2 := r evaluate: '[:x | x then: [:v | v * 2]]' with: rr promise.
    p2 isPending printNl.
    rr resolve: 21.
    p2 wait printNl.
    rr := PromiseResolver new.
    p2 := r evaluate: '[:x | x catch: [:err | #rompue]]' with: rr promise.
    rr break: 'non'.
    p2 wait printNl.
    "promesse tenue en argument : sa valeur"
    (r evaluate: '[:x | x]' with: (Promise fulfilled: 33)) wait printNl.
    "pipeline rompu"
    e := [((r evaluate: '1/0') foo: 1) wait] on: BrokenPromise do: [:x | x reason remoteClass].
    e printNl.
    "les réponses sont oubliées quand celui qui a demandé les a reçues"
    (w evaluate: '(VmChannel id: 0) vatConnection answerCount') printNl.
    w vatConnection pendingQuestions printNl.
    w kill].
  Processor timeSlice: slice
]
