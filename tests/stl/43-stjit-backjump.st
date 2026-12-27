"#439 : un saut arrière qui ne ferme pas une boucle. Méthode construite octet par octet, le bloc d'arrivée
 placé avant le saut (comme un abaissement dont les blocs suivent l'ordre de leur création) :
   0 JUMP 9 | 3 PUSH_LIT 1, RETURN_TOP | 6 PUSH_LIT 2, RETURN_TOP | 9 PUSH_TEMP x, JUMP_TRUE 3 | 14 JUMP 6
 Le JIT des méthodes analysait la pile en une seule passe vers l'avant : le code vu avant le saut qui y
 mène n'avait pas de profondeur, et son retour rendait une case hors de la pile. Lancé aussi sous
 ST_JIT_THRESHOLD=1 par la CI (systeme.yml)."
Object subclass: StjitBackJump [
]
Eval [
  | cm r |
  cm := CompiledMethod basicNew.
  cm instVarAt: 1 put: 1.
  cm instVarAt: 2 put: 0.
  cm instVarAt: 3 put: 8.
  cm instVarAt: 4 put: #(1 2).
  cm instVarAt: 5 put: #[20 9 0  4 0 17  4 1 17  5 0 22 3 0  20 6 0].
  cm instVarAt: 6 put: #pick:.
  cm instVarAt: 7 put: StjitBackJump.
  cm instVarAt: 8 put: 0.
  StjitBackJump primInstall: cm selector: #pick:.
  r := OrderedCollection new.
  1 to: 200 do: [:i | r add: (StjitBackJump new pick: i odd)].
  (r first: 4) printNl.
  ((1 to: 200) allSatisfy: [:i | (r at: i) = (i odd ifTrue: [1] ifFalse: [2])]) printNl
]
