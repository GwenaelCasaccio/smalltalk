"Objet du noyau compilé réparti dans des VM enfants (KernelObject textOfFiles:jobs:, st/boot/regen.sh) :
 même texte qu'en un seul tenant, sections remises dans l'ordre du chargement"
Eval [ | names one two |
  names := #('10-object.st' '30-number.st' '40-collection.st' '50-string.st').
  one := KernelObject textOfFiles: names jobs: 1.
  two := KernelObject textOfFiles: names jobs: 3.
  (one = two) printNl.
  (one splitLines select: [:l | l startsWith: 'file ']) size printNl.
  ((KernelObject names: names parts: 3) collect: [:p | p size]) printNl
]
