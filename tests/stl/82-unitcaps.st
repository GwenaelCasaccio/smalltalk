"Les requis sont des capacités (plan des domaines, étape 4) : genres déclarés par une unité,
 vérifiés au lien (hôte, code de l'hôte dans un vat sous grant:, module d'un vat léger), capacité
 du manifeste atténuée aux genres déclarés, révoquée au retrait ; services requis"
Eval [
  | try u inst cap v hostv r m |
  try := [:blk | [blk value] on: Error do: [:x | x class name , ' : ' , x messageText]].
  '--- déclaration' displayNl.
  u := Unit named: 'outil' source: 'Object subclass: UcTool [ UcTool class >> run [ ^Fs cwd ] ]
"requires: Fs Object"
"capabilities: system"'.
  u declaredCapabilities printNl.
  u requiredServices printNl.
  u authority printNl.
  '--- dans l hôte : accordé' displayNl.
  u dryLink printNl.
  inst := u link.
  inst grantedKinds printNl.
  cap := inst capability.
  {cap allows: #system. cap allows: #worlds. cap isRoot. inst capability == cap} printNl.
  inst unlink.
  {cap isRevoked. Smalltalk includesKey: #UcTool} printNl.
  inst := (Unit named: 'rien' source: 'Object subclass: UcNone [ ]') link.
  inst capability printNl.
  inst unlink.
  '--- genre inconnu' displayNl.
  (try value: [(Unit named: 'x' source: 'Object subclass: UcX [ ]
"capabilities: system reseau magie"') link]) displayNl.
  (Smalltalk includesKey: #UcX) printNl.
  '--- code de l hôte dans un vat : seulement sous un grant: qui le permet' displayNl.
  hostv := Vat forHostCode: 'unites'.
  r := hostv run: [[(Unit named: 'h' source: 'Object subclass: UcH [ ]
"capabilities: system"') link. #lie] on: LinkError do: [:x | x messageText]].
  r wait printNl.
  r := hostv run: [(Capability system isNil) printString].
  r wait printNl.
  "sous le grant: d'une capacité qui permet #system, et ce qu'exerce le lien (#compile #globals)"
  cap := Capability system attenuateTo: #(#system #compile #globals).
  r := hostv run: [cap grant: [| i | i := (Unit named: 'h' source: 'Object subclass: UcH [ ]
"capabilities: system"') link. i unlink. #lie]].
  r wait printNl.
  cap revoke.
  hostv stop.
  '--- module d un vat léger : aucun genre, jamais' displayNl.
  v := Vat light: 'unites'.
  m := VatModule named: 'mod' source: 'Object subclass: UcMod [ ]
"capabilities: output"'.
  (try value: [v instantiate: m]) displayNl.
  (VatModule named: 'mod2' source: 'Object subclass: UcMod2 [ ]') declaredCapabilities printNl.
  (v instantiate: (VatModule named: 'mod2' source: 'Object subclass: UcMod2 [ ]')) grantedKinds printNl.
  v stop
]
