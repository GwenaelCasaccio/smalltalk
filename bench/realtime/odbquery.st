"Base objet serveur, étape 5 (#289) : objets lus par une requête servie par un index et par un
 parcours, selon la taille de la collection ($ODB_DIR : la base, créée puis retirée par
 l'appelant ; tailles 1 000 et 10 000). Objets chargés un par un (faultBatch: 1), session neuve
 pour chaque requête. Chaque ligne : « taille requête résultats objets-lus ms »."
Object subclass: QbPerson [
  | name age |
  name [ ^name ] age [ ^age ]
  setName: n age: a [ name := n. age := a ]
]
Object subclass: QbBench [
  QbBench class >> measure: aBlock on: db label: aString size: n [
    | s r |
    s := Semaphore new.
    [| before t k |
     db begin.
     before := db session loadedCount.
     t := Delay clock.
     k := aBlock value: (db at: n).
     r := {k. db session loadedCount - before. (Delay clock - t) // 1000}.
     db abort. db closeSession. s signal] fork.
    s wait.
    Transcript showCr: n printString , ' ' , aString , ' ' , (r at: 1) printString , ' ' , (r at: 2) printString , ' ' , (r at: 3) printString
  ]
  QbBench class >> run [
    | db |
    db := ObjectDB open: (Fs getenv: 'ODB_DIR').
    #(1000 10000) do: [:n |
      db transaction: [| c |
        c := DbIndexedSet new.
        c index: #age.
        1 to: n do: [:i | c add: (QbPerson new setName: 'p' , i printString age: i \\ 500)].
        db at: n put: c]].
    ObjectDB faultBatch: 1.
    #(1000 10000) do: [:n |
      self measure: [:c | (c select: [:p | p age = 7]) size] on: db label: 'index' size: n.
      self measure: [:c | (c asArray select: [:p | p age = 7]) size] on: db label: 'parcours' size: n].
    db close
  ]
]
Eval [ QbBench run ]
