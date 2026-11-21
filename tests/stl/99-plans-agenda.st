"Agenda des bases de plans (étape 5) : entrées lues dans l'index des bases (plans non chargés),
 nom de la base devant chaque entrée, requête base:, filtre des bases de l'app Agenda (menu, cases,
 gardé d'une ouverture à l'autre), base indisponible signalée, Entrée ouvre le plan sur la tâche,
 Espace (outil ouvert : son historique ; fermé : transaction de l'agenda), commande des shells"
Eval [
  | reg a b c ag d tool rows labels e t pt show |
  PlanBases path: '/reg/bases'.
  AgendaTool filterPath: '/reg/agenda'.
  reg := PlanBases current.
  a := reg create: 'travail' in: '/plans/travail'.
  b := reg create: 'perso' in: '/plans/perso'.
  c := reg create: 'loisirs' in: '/plans/loisirs'.
  a add: (Outline title: 'Projet' do: [:p |
    p task: 'écrire' do: [:x | x due: Date today; priority: 1].
    p task: 'relire' do: [:x | x due: Date today + 2; tags: #(#revue)].
    p task: 'archiver']).
  b add: (Outline title: 'Maison' do: [:p |
    p task: 'courses' do: [:x | x due: Date today - 1].
    p task: 'jardin' do: [:x | x due: Date today + 3]]).
  c add: (Outline title: 'Sorties' do: [:p | p task: 'cinéma' do: [:x | x due: Date today + 1]]).
  "--- agenda de toutes les bases, sans charger les plans"
  ag := Agenda bases: nil.
  ag size printNl.
  ag baseNames printNl.
  ag problems printNl.
  ((ag upcoming: 7) collect: [:x | x printString]) asArray printNl.
  ((ag select: (OutlineQuery base: 'perso')) collect: [:x | x title]) asArray printNl.
  ((ag select: (OutlineQuery base: 'perso') & OutlineQuery overdue) collect: [:x | x title]) asArray printNl.
  ((ag select: [:x | x baseName = 'travail' and: [x priority = 1]]) collect: [:x | x title]) asArray printNl.
  ((Agenda bases: #('loisirs')) entries collect: [:x | x title]) asArray printNl.
  (ag entries first outline title) printNl.
  (ag entries first = (Agenda bases: nil) entries first) printNl.
  "--- commande des shells"
  agenda bases printNl.
  ((agenda base: 'perso') collect: [:x | x title]) asArray printNl.
  (agenda all size) printNl.
  "--- app Agenda : filtre des bases"
  show := [:tl | (tl list labels select: [:l | (l startsWith: '──') not]) asArray printNl].
  d := Desktop on: (Screen width: 120 height: 30).
  tool := AgendaTool openIn: d bases: nil.
  tool isBasesMode printNl.
  show value: tool.
  tool basesText printNl.
  tool toggleBase: 'perso'.
  tool baseFilter printNl.
  show value: tool.
  tool basesText printNl.
  (Fs read: '/reg/agenda') printNl.
  AgendaTool savedFilter printNl.
  "menu : une entrée par base, cochée si elle est montrée"
  ((tool menuEntries detect: [:x | x key = 'Bases']) value collect: [:x | x key]) printNl.
  "dialogue (cases travail, perso, loisirs, puis OK) : décocher loisirs, valider"
  tool chooseBases.
  d handleEvent: Key tab.
  d handleEvent: Key tab.
  d handleEvent: $  value.
  d handleEvent: Key tab.
  d handleEvent: Key enter.
  tool baseFilter printNl.
  show value: tool.
  tool showBases: nil.
  tool baseFilter printNl.
  AgendaTool savedFilter printNl.
  d close: tool window.
  "le filtre enregistré sert à l'ouverture suivante"
  tool showBases: #('perso').
  tool := AgendaTool new attachTo: d; start; yourself.
  tool baseFilter printNl.
  tool showBases: nil.
  d close: tool window.
  "--- base indisponible : signalée, les autres montrées"
  c close.
  Fs rename: '/plans/loisirs' to: '/plans/ailleurs'.
  tool := AgendaTool openIn: d bases: nil.
  show value: tool.
  tool basesText printNl.
  Fs rename: '/plans/ailleurs' to: '/plans/loisirs'.
  "--- Entrée : le plan s'ouvre dans l'outil, la tâche choisie"
  tool reload.
  tool list selectItem: (tool agenda entries detect: [:x | x title = 'relire']).
  t := tool openEntry: tool selectedEntry.
  t base name printNl.
  t selectedNode title printNl.
  "--- Espace : plan ouvert, par l'outil (annulable)"
  tool list selectItem: (tool agenda entries detect: [:x | x title = 'relire']).
  tool advance.
  ((tool agenda entries detect: [:x | x title = 'relire']) state) printNl.
  t history size printNl.
  t undo.
  ((Agenda bases: #('travail')) entries detect: [:x | x title = 'relire']) state printNl.
  "--- Espace : plan fermé, par une transaction de l'agenda"
  tool reload.
  tool list selectItem: (tool agenda entries detect: [:x | x title = 'jardin']).
  tool advance.
  ((tool agenda entries detect: [:x | x title = 'jardin']) state) printNl.
  ((b outlineAt: 1) tasks detect: [:x | x title = 'jardin']) state printNl.
  b verifyIndex printNl.
  "--- sans base dans le registre : l'agenda du répertoire, comme avant"
  reg closeAll.
  PlanBases path: '/reg/vide'.
  AgendaCommand new all class printNl.
  (AgendaTool new attachTo: d; start; yourself) isBasesMode printNl.
  'fin' printNl
]
