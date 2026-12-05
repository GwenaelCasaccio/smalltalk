"Journal des primitives refusées dans les vats légers (prim 318) et processus d'un vat hors de ses
 tours (Vat>>newProcess:) : inventaire du plan des applications en vats légers"
Eval [ | v d p done r log inner sem |
  v := Vat light: 'journal'.
  done := Semaphore new.
  "un processus du vat : il peut attendre (pas un tour) ; ses refus sont notés"
  d := Vat denialsDuring: [
    p := v newProcess: [
      Transcript show: 'jamais'.
      r := [Smalltalk at: #Transcript] on: Error do: [:e | #refuse].
      (Delay forMilliseconds: 1) wait.
      done signal].
    p vat == v ifFalse: [self error: 'vat'].
    p resume.
    done wait].
  r printNl.
  ((d keys asArray sort: [:a :b | a <= b]) collect: [:k | k -> (d at: k)]) printNl.
  "journal fermé : plus rien n'est noté"
  p := v newProcess: [Transcript show: 'jamais'. done signal].
  p resume. done wait.
  (Vat primDenialLog: false) printNl.
  "les méthodes qui portent une primitive"
  ((Vat methodsWithPrimitive: 81) includes: 'SystemDictionary>>at:') printNl.
  "lecture du journal et création d'un processus du vat : seulement depuis l'hôte"
  p := v newProcess: [
    log := [Vat primDenialLog: true] on: Error do: [:e | e class name].
    inner := [v newProcess: [nil]] on: Error do: [:e | e class name].
    done signal].
  p resume. done wait.
  log printNl.
  inner printNl.
  "stop termine aussi un processus du vat qui attend"
  sem := Semaphore new.
  p := v newProcess: [sem wait].
  p resume.
  Processor yield.
  v stop.
  p isTerminated printNl.
  ([v newProcess: [nil]] on: VatError do: [:e | e messageText]) printNl.
  "redémarrer un cadre dans un vat : refusé avant de dérouler la pile (le calcul continue)"
  v := Vat light: 'restart'.
  p := v newProcess: [
    r := [[1 / 0] on: ZeroDivide do: [:ex | ex restartFrom: ex debugFrames first]] on: VatError do: [:e | e messageText].
    done signal].
  p resume. done wait.
  r printNl.
  v stop
]
