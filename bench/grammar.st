"unités: 1000 — grammaires (83-grammar.st) : MetaGrammar lit son propre texte (≈ 3 500 caractères), puis 500 petites règles"
Eval [ | t |
  t := MetaGrammar grammar.
  MetaGrammar parse: t.
  1 to: 500 do: [:i | MetaGrammar parse: 'a = "x" b:y -> [y]'] ]
