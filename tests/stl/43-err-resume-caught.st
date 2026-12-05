"resume: d'une Error dans un gestionnaire : IllegalResumeAttempt, rattrapée par un gestionnaire englobant"
Eval [
  | r |
  r := [[1 / 0] on: ZeroDivide do: [:e | e resume: 5]] on: IllegalResumeAttempt do: [:x | {x class name. x messageText. x exception class name}].
  r printNl.
  ([[Error signal: 'x'] on: Error do: [:e | e resume: 1]] on: Error do: [:x | x class name]) printNl.
  "le gestionnaire interne reste désactivé : la reprise refusée ne le rappelle pas"
  ([[Error signal: 'y'] on: Error do: [:e | e resume: 2]] on: Error do: [:x | x return: 7]) printNl.
  "les blocs ensure: du calcul protégé s'exécutent au déroulement"
  r := OrderedCollection new.
  ([[[r add: #body. 1 / 0] ensure: [r add: #ensure]] on: ZeroDivide do: [:e | e resume: 1]]
    on: IllegalResumeAttempt do: [:x | r add: #caught. 0]) printNl.
  r asArray printNl.
  "une exception reprenable se reprend toujours"
  ([(Warning signal: 'w') + 1] on: Warning do: [:e | e resume: 41]) printNl
]
