"Miroirs de processus et de cadres (plan des applications en vats légers, étape 8) : cadres d'un
 processus suspendu, opérations, miroirs bornés à un vat (ses processus seulement, opérations
 servies par sa capacité), question isGranted:, redémarrage d'un cadre : refusé dans un vat, permis
 au code de l'hôte sous un grant: #processes"
Object subclass: ProcCalc [
  | n |
  loop [ n := (n ifNil: [0]) + 1. n < 3 ifTrue: [^self error: 'encore']. ^n ]
  wait: s [ s wait. ^#fini ]
]
Eval [
  | try s p m v done r other ms cap |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  '--- miroir d''un processus' displayNl.
  s := Semaphore new.
  p := [ProcCalc new wait: s] newProcess.
  p name: 'attente'.
  "jusqu'à ce qu'il attende (un seul yield dépendait du rythme), borné"
  p resume.
  m := ProcessMirror on: p.
  1 to: 100 do: [:i | m status == #waiting ifFalse: [Processor yield]].
  {m name. m status. m isTerminated. m vat} printNl.
  ((m frames collect: [:f | f label]) first: 2) printNl.
  ((m frames detect: [:f | f label = 'ProcCalc>>wait:']) variables collect: [:a | a key]) asArray printNl.
  (ProcessMirror on: Processor activeProcess) frames printNl.
  m terminate.
  {m status. m frames} printNl.
  '--- question isGranted:' displayNl.
  {Capability isGranted: #processes. Capability isGranted: #system} printNl.
  v := Vat forHostCode: 'procs'.
  done := Semaphore new.
  cap := Capability system attenuateTo: #processes.
  r := nil.
  (v newProcess: [r := {Capability isGranted: #processes. cap grant: [Capability isGranted: #processes]. cap grant: [Capability isGranted: #system]}. done signal]) resume.
  done wait. r printNl.
  '--- miroirs bornés à un vat' displayNl.
  s := Semaphore new.
  other := [s wait] newProcess. other resume.
  (v newProcess: [| q | q := [s wait] fork. Processor yield.
     r := {Vat current processMirrors size. (Vat current processMirrors collect: [:x | x vat == Vat current]) asSet asArray. (Vat current processMirrors first process)}.
     done signal]) resume.
  done wait. r printNl.
  "the vat process that signaled done finishes: waited for by a bounded loop (its end depended on where
   the time slice fell)"
  100 timesRepeat: [v processMirrors size > 1 ifTrue: [Processor yield]].
  ms := v processMirrors.
  (ms collect: [:x | x status]) printNl.
  (try value: [ProcessMirror on: other vat: v capability: nil]) displayNl.
  "interrompre depuis le vat : servi par la capacité du vat (le processus du vat abandonne son attente)"
  (v newProcess: [r := try value: [(Vat current processMirrors detect: [:x | x status == #waiting]) interrupt. #ok]. done signal]) resume.
  done wait. r printNl.
  "le processus interrompu finit : attendu par une boucle bornée, pas par un seul yield"
  100 timesRepeat: [v processMirrors isEmpty ifFalse: [Processor yield]].
  (v processMirrors collect: [:x | x status]) printNl.
  "sans la capacité (miroir fabriqué dans le vat) : refusé"
  (v newProcess: [| q | q := [s wait] fork. Processor yield. r := try value: [(ProcessMirror on: q vat: Vat current capability: nil) interrupt. #ok]. done signal]) resume.
  done wait. r printNl.
  other terminate.
  '--- redémarrer un cadre' displayNl.
  (v newProcess: [| c | c := ProcCalc new.
     r := try value: [[c loop] on: Error do: [:ex | ex restartFrom: (ex debugFrames detect: [:f | f method selector == #loop])]]. done signal]) resume.
  done wait. r printNl.
  (v newProcess: [| c | c := ProcCalc new.
     r := try value: [cap grant: [[c loop] on: Error do: [:ex | ex restartFrom: (ex debugFrames detect: [:f | f method selector == #loop])]]]. done signal]) resume.
  done wait. r printNl.
  r := ProcCalc new.
  ([r loop] on: Error do: [:ex | ex restartFrom: (ex debugFrames detect: [:f | f method selector == #loop])]) printNl.
  v stop
]
