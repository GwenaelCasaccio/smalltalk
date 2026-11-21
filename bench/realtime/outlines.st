"Plans et agenda : mesures en temps réel (plan « plans dans la base objet » : fichiers, référence
 de l'étape 0, puis bases de plans). Lancer : ./target/release/st --compiler lisp bench/realtime/outlines.st
 Écrit dans $ST_BENCH_DIR (par défaut /tmp/st-bench-outlines, retiré à la fin).
 Mesures : écrire un plan (DSL), le relire par le bac à sable (chargement ordinaire) et en
 confiance, agenda d'un répertoire de plans, état suivant d'une tâche depuis l'agenda (plan
 fermé : relu, modifié, réécrit)."
Eval [
  | us dir make plan t paths ag e n b k o task |
  us := [:blk | | t0 | t0 := Delay clock. blk value. (Delay clock - t0) // 1000].
  dir := (Fs getenv: 'ST_BENCH_DIR') ifNil: ['/tmp/st-bench-outlines'].
  (Fs exists: dir) ifTrue: [rm tree: dir].
  Fs mkdir: dir.
  "plan de s sections de k tâches (une sur trois datée, une sur quatre étiquetée)"
  make := [:i :s :k | | o |
    o := Outline title: 'Plan ' , i printString.
    1 to: s do: [:a | | sec |
      sec := o add: (Section title: 'Section ' , a printString).
      1 to: k do: [:b | | task |
        task := sec add: (Task title: 'Tâche ' , a printString , '.' , b printString).
        b \\ 3 = 0 ifTrue: [task due: (Date year: 2026 month: 11 day: 1) + (b \\ 28)].
        b \\ 4 = 0 ifTrue: [task tags: #(#bureau)].
        b \\ 5 = 0 ifTrue: [task priority: 1]].
      sec add: (Note text: 'note de la section ' , a printString)].
    o].
  #(#(1 20) #(5 20) #(10 20)) do: [:p | | s k |
    s := p at: 1. k := p at: 2.
    plan := make value: 0 value: s value: k.
    n := plan allNodes size - 1.
    t := us value: [plan saveTo: dir , '/p.st'].
    Transcript showCr: 'plan de ' , n printString , ' nœuds : écrire ' , t printString , ' ms, ' ,
      (Fs size: dir , '/p.st') printString , ' octets'.
    t := us value: [Outline load: dir , '/p.st'].
    Transcript showCr: '  relire (bac à sable) ' , t printString , ' ms'.
    t := us value: [Outline loadTrusted: dir , '/p.st'].
    Transcript showCr: '  relire (confiance) ' , t printString , ' ms'].
  Fs unlink: dir , '/p.st'.
  "agenda d'un répertoire de 10 plans de 5 x 20 tâches"
  paths := (1 to: 10) collect: [:i | | p | p := dir , '/plan' , i printString , '.st'. (make value: i value: 5 value: 20) saveTo: p. p].
  t := us value: [ag := Agenda directory: dir].
  Transcript showCr: 'agenda de 10 plans (' , ag size printString , ' tâches) : ' , t printString , ' ms'.
  t := us value: [(ag upcoming: 7) size].
  Transcript showCr: '  semaine : ' , t printString , ' ms'.
  "état suivant d'une tâche d'un plan fermé : relu, modifié, réécrit"
  e := ag entries first.
  t := us value: [| o task |
    o := Outline load: e path.
    task := o nodeAtPath: e indexPath.
    task advance.
    o saveTo: e path].
  Transcript showCr: 'état suivant (plan fermé, relu et réécrit) : ' , t printString , ' ms'.
  "--- bases de plans"
  PlanBases path: dir , '/bases'.
  b := PlanBases current create: 'banc' in: dir , '/base'.
  plan := make value: 0 value: 10 value: 20.
  t := us value: [k := b add: plan].
  Transcript showCr: 'base : ranger un plan de 220 nœuds ' , t printString , ' ms'.
  b close.
  t := us value: [b := PlanBases named: 'banc'. o := b loadedOutlineAt: k. o allNodes size].
  Transcript showCr: '  rouvrir la base et relire le plan ' , t printString , ' ms'.
  task := o tasks first.
  t := us value: [b update: o do: [task advance]].
  Transcript showCr: '  une modification (transaction, index) ' , t printString , ' ms'.
  1 to: 10 do: [:i | b add: (make value: i value: 5 value: 20)].
  b close.
  t := us value: [ag := Agenda bases: #('banc')].
  Transcript showCr: '  agenda de la base rouverte (' , ag size printString , ' tâches, 11 plans) : ' , t printString , ' ms'.
  t := us value: [(ag upcoming: 7) size].
  Transcript showCr: '  semaine : ' , t printString , ' ms'.
  b := PlanBases named: 'banc'.
  e := ag entries detect: [:x | x task number > k].
  t := us value: [| p x | p := b loadedOutlineAt: e task number. x := p nodeWithId: e task id. b update: p touching: {x} do: [x advance]].
  Transcript showCr: '  état suivant d''une tâche d''un plan fermé : ' , t printString , ' ms'.
  PlanBases current closeAll.
  PlanBases path: nil.
  rm tree: dir
]
