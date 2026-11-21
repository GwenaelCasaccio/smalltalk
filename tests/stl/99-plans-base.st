"Bases de plans nommées (étape 1) : création, réouverture, registre, renommage, base déplacée,
 verrou exclusif (un seul processus), base absente ou qui n'en est pas une"
Eval [
  | reg b b2 r err |
  err := [:blk | [blk value. 'pas d''erreur'] on: PlanBaseError do: [:e | e messageText]].
  PlanBases path: '/reg/bases'.
  reg := PlanBases current.
  reg names printNl.
  reg default printNl.
  "--- création : la première base devient celle par défaut"
  b := reg create: 'travail' in: '/plans/travail'.
  b name printNl.
  b isOpen printNl.
  b format printNl.
  (b db at: #outlines) size printNl.
  reg create: ' perso ' in: '/plans/perso'.
  reg names printNl.
  reg defaultName printNl.
  (reg default == b) printNl.
  (Fs read: '/reg/bases') printNl.
  "même instance dans le même processus"
  ((reg named: 'travail') == b) printNl.
  ((PlanBase directory: '/plans/travail') == b) printNl.
  "--- refus"
  (err value: [reg create: 'travail' in: '/plans/autre']) printNl.
  (err value: [reg create: 'x' in: '/plans/travail']) printNl.
  Fs mkdir: '/plans/plein'. Fs write: '/plans/plein/f' with: 'x'.
  (err value: [reg create: 'x' in: '/plans/plein']) printNl.
  (err value: [reg create: 'a:b' in: '/plans/ab']) printNl.
  (err value: [reg create: '  ' in: '/plans/ab']) printNl.
  (err value: [reg named: 'absente']) printNl.
  (err value: [PlanBase directory: '/plans/plein']) printNl.
  "--- verrou exclusif : une autre ouverture (comme un autre processus st) est refusée"
  (err value: [(PlanBase new setDirectory: '/plans/travail') open]) printNl.
  (Fs tryLock: '/plans/travail/plans.lock' exclusive: true) printNl.
  b close.
  b isOpen printNl.
  (Fs tryLock: '/plans/travail/plans.lock' exclusive: true) release.
  "--- réouverture : le registre relu (comme au démarrage suivant)"
  PlanBases path: '/reg/bases'.
  reg := PlanBases current.
  reg names printNl.
  b := reg named: 'travail'.
  b name printNl.
  (b == (PlanBase directory: '/plans/travail')) printNl.
  "--- renommage : dans la base et dans le registre"
  (reg rename: 'travail' to: 'boulot') name printNl.
  reg names printNl.
  reg defaultName printNl.
  (err value: [reg rename: 'boulot' to: 'perso']) printNl.
  "--- base par défaut"
  reg default: 'perso'.
  reg default name printNl.
  (err value: [reg default: 'inconnue']) printNl.
  "--- base déplacée : inscrite de nouveau sous son nom, le registre suit"
  b close.
  Fs rename: '/plans/travail' to: '/plans/deplacee'.
  (reg isAvailable: 'boulot') printNl.
  (reg problemOf: 'boulot') notNil printNl.
  reg available size printNl.
  (reg register: '/plans/deplacee') name printNl.
  (reg directoryOf: 'boulot') printNl.
  (reg problemOf: 'boulot') printNl.
  (reg isAvailable: 'boulot') printNl.
  "--- oublier : la base est fermée, ses fichiers restent"
  r := reg forget: 'boulot'.
  r printNl.
  reg names printNl.
  (PlanBase isBaseDirectory: r) printNl.
  (reg register: r) name printNl.
  reg names printNl.
  reg closeAll.
  PlanBase openBases size printNl.
  'fin' printNl
]
