"Plan des domaines, étape 8 : l'outil « Domaines » — tous les domaines vivants (hôte, modules,
 vats légers, VM enfants), description par préréglage, évaluation, arrêt, outil propre à la sorte"
Eval [
  | lv w m scr d type t labels names find |
  lv := Domain spawn: (DomainSpec lightVat name: 'outil-lv'; maxProcesses: 5; yourself).
  w := Domain spawn: (DomainSpec container name: 'outil-c'; yourself).
  m := Domain spawn: (DomainSpec module name: 'outil-m'; yourself).
  m link: (Unit named: 'dtm' source: 'Object subclass: DtHidden [ ]
Object subclass: DtShown [ ]
"requires: Object"
"private: DtHidden"').
  '--- découverte' displayNl.
  names := Domain all collect: [:x | x preset].
  {names first. names includes: #module. names includes: #lightVat. names includes: #container} printNl.
  {(Domain all includes: lv). (Domain on: lv vat) = lv. (Domain on: w world) preset. (Domain on: Vat local) preset} printNl.
  '--- application' displayNl.
  scr := Screen width: 120 height: 40.
  d := Desktop on: scr.
  type := [:str | str do: [:ch | d handleEvent: ch value]].
  ToolJob grace: 100000.
  t := DomainTool openIn: d.
  t window title printNl.
  labels := t list items collect: [:x | DomainTool label: x].
  (labels first startsWith: 'host') printNl.
  (labels anySatisfy: [:l | l = 'lightVat  outil-lv  ready']) printNl.
  (labels anySatisfy: [:l | l = 'module  outil-m  ready']) printNl.
  find := [:x | t list selectItem: (t list items detect: [:y | y = x]). t showDomain].
  find value: m.
  (t info text splitLines copyFrom: 1 to: 4) do: [:l | l displayNl].
  (t info text splitLines anySatisfy: [:l | l = '  dtm : dtm::DtHidden DtShown']) printNl.
  find value: lv.
  ((t info text splitLines copyFrom: 1 to: 5) reject: [:l | l startsWith: 'Rapport']) do: [:l | l displayNl].
  (t info text splitLines anySatisfy: [:l | l startsWith: 'Sait faire : evaluate blocks symbols stop']) printNl.
  d handleEvent: Key enter.
  (t window focusView == t input) printNl.
  type value: '6 * 7'.
  d handleEvent: Key enter.
  t output text printNl.
  find value: m.
  t evaluate: '1'.
  d message printNl.
  find value: (Domain host).
  t stopDomain.
  d message printNl.
  '--- outil propre' displayNl.
  find value: lv.
  t window focusView: t list.
  d handleEvent: $o value.
  (d windows anySatisfy: [:x | x title = 'Vats légers']) printNl.
  '--- arrêt' displayNl.
  lv stop. w stop. m stop.
  d activate: t window.
  t window focusView: t list.
  d handleEvent: $g value.
  (t list items anySatisfy: [:x | x = lv or: [x = m]]) printNl
]
