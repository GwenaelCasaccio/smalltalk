"Quota de VM d'un conteneur (plan des conteneurs unifiés, étape 5) : maxVms: / maxVms / vmCount,
 création refusée au-delà (toute la descendance compte), place rendue à la destruction, quota
 reposé par la remise à zéro ; outil des conteneurs (vms=) ; bac à sable des plans (aucune VM)"
Eval [
  | w s |
  w := VmWorld new.
  {w maxVms. w vmCount} printNl.
  w maxVms: 2.
  w maxVms printNl.
  (w evaluate: 'Smalltalk at: #QA put: VmWorld new. Smalltalk at: #QB put: VmWorld new. #deux') printNl.
  w vmCount printNl.
  (w evaluate: '[VmWorld new. #trois] on: WorldError do: [:e | e messageText]') printNl.
  "petit-enfant : compte aussi pour le quota de w"
  (w evaluate: 'QA evaluate: ''[VmWorld new. #petit] on: WorldError do: [:e | #refus]''') printNl.
  "une VM détruite rend sa place"
  (w evaluate: 'QB kill. [VmWorld new. #encore] on: WorldError do: [:e | e messageText]') printNl.
  w vmCount printNl.
  ([w maxVms: -1] on: WorldError do: [:e | e messageText]) printNl.
  "un conteneur ne change pas son propre quota"
  (w evaluate: 'VmWorld primMaxVms: 0 set: 9') printNl.
  "remise à zéro : descendance vidée, quota reposé"
  w reset.
  {w maxVms. w vmCount} printNl.
  (w evaluate: '| a b | a := VmWorld new. b := VmWorld new. [VmWorld new. #trois] on: WorldError do: [:e | #refus]') printNl.
  w maxVms: nil.
  (w evaluate: '[VmWorld new. #libre] on: WorldError do: [:e | #refus]') printNl.
  w kill.
  "outil : vms= dans les limites"
  w := VmWorld new.
  s := WorldSession adopt: w named: 'quota' base: 'clone'.
  (s limitsString endsWith: 'vms=-') printNl.
  (s applyLimits: 'vms=3') printNl.
  {w maxVms. s limitsString endsWith: 'vms=3'} printNl.
  (s applyLimits: 'vms=x') printNl.
  (s applyLimits: 'priorité=-') printNl.
  (s applyLimits: 'vms=-') printNl.
  w maxVms printNl.
  ((WorldSession defaultLimits indexOfSubstring: 'vms=32') > 0) printNl.
  s forget.
  "bac à sable des plans : aucune VM dans son conteneur"
  OutlineSandbox world maxVms printNl
]
