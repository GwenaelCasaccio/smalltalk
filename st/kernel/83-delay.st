"Noyau : Delay. Les échéances sont tenues dans une file triée (`DelayQueue`) ; le runtime lève le
 vecteur logiciel 31 (TIMER) quand la première est atteinte : pendant un calcul, l'horloge est
 vérifiée au tick de la VM (≈ 1 ms tant qu'un Delay attend) ; quand tout le monde dort, le
 processus idle attend jusqu'à l'échéance. Horloge en µs (`Delay clock`) : monotone, virtuelle
 et déterministe dans les tests (1 µs toutes les 100 instructions)."

Object subclass: Delay [
  | duration deadline sem |
  Delay class >> forMicroseconds: n [ ^self new setDuration: n ]
  Delay class >> forMilliseconds: n [ ^self forMicroseconds: n * 1000 ]
  Delay class >> forSeconds: n [ ^self forMicroseconds: n * 1000000 ]
  "µs depuis le démarrage"
  Delay class >> clock [ <primitive: #delayClock> ^0 ]
  Delay class >> millisecondClock [ ^self clock // 1000 ]
  Delay class >> primSchedule: aDeadline [ <primitive: #delaySchedule> ^self error: 'bad deadline' ]

  "handler du vecteur TIMER (interruptions masquées) : réveille les Delay échus"
  Delay class >> handleTimer [
    | now |
    now := self clock.
    [DelayQueue notEmpty and: [DelayQueue first deadline <= now]]
      whileTrue: [DelayQueue removeFirst expired].
    self reschedule
  ]
  Delay class >> reschedule [
    self primSchedule: (DelayQueue isEmpty ifTrue: [nil] ifFalse: [DelayQueue first deadline])
  ]
  Delay class >> schedule: aDelay [
    | i |
    i := 1.
    [i <= DelayQueue size and: [(DelayQueue at: i) deadline <= aDelay deadline]] whileTrue: [i := i + 1].
    DelayQueue add: aDelay beforeIndex: i.
    self reschedule
  ]
  Delay class >> unschedule: aDelay [
    (DelayQueue includes: aDelay) ifTrue: [DelayQueue remove: aDelay. self reschedule]
  ]

  setDuration: n [ duration := n max: 0 ]
  duration [ ^duration ]
  deadline [ ^deadline ]
  expired [ sem signal ]
  "bloque le processus actif pendant la durée ; les autres processus tournent"
  wait [
    sem := Semaphore new.
    deadline := Delay clock + duration.
    Smalltalk withoutInterrupts: [Delay schedule: self].
    [sem wait] ifCurtailed: [Smalltalk withoutInterrupts: [Delay unschedule: self]]
  ]
  printOn: aStream [ aStream nextPutAll: 'a Delay('; print: duration // 1000; nextPutAll: ' ms)' ]
]

Semaphore extend [
  "attend un signal au plus ms millisecondes ; vrai si le signal est arrivé"
  waitTimeoutMs: ms [
    | timer fired |
    fired := false.
    timer := [(Delay forMilliseconds: ms) wait. fired := true. self signal] forkAt: Processor highestPriority.
    self wait.
    fired ifFalse: [timer terminate].
    ^fired not
  ]
]

Eval [
  DelayQueue := OrderedCollection new.
  Smalltalk onSignal: 31 do: [Delay handleTimer]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: DelayQueue Object OrderedCollection Processor Semaphore Smalltalk"
