# Piste 4 : tour réflexive finie et sûre (#120)

## État de l'art

| Travail | Ce qu'il couvre | Ce qu'il laisse de côté |
|---|---|---|
| 3-Lisp (Smith, POPL 1984), *Reification* (Friedman, Wand, LFP 1984) | Tours réflexives infinies, sémantiques. | Interprétées, sans implantation d'une VM réelle. |
| Brown, Black (Asai ; compilation par MetaOCaml, GPCE 2014) | Tours compilées. | Non vérifiées en détail. |
| Meta-helix (Chiba, Kiczales, Lamping, ISOTAS 1996), méta-contexte (Denker, Suen, Ducasse, TOOLS 2008) | Évitent la confusion et la récursion entre niveau méta et niveau de base (méta-stabilité). | Ne valident pas une modification. |
| Pinocchio (OOPSLA 2010) | Tour d'interpréteurs de première classe. | Ni GC ni JIT. |
| Worlds (Warth, Ohshima, Kaehler, Kay, ECOOP 2011) | Effets confinés à un monde enfant, puis `commit`. | Porte sur l'état du programme, pas sur la sémantique de la VM. |
| Object spaces (IWST 2009) | Chirurgie d'une image dans un espace séparé. | — |
| Mvedsua, Tachyon | Copie jetable, validation, retour en arrière. | Pour des applications. |

## Ce qui reste nouveau

Appliquer une modification du niveau de base (sa recherche des méthodes, son GC) dans une VM enfant jetable, la valider, puis l'accepter ou la refuser, sans que l'ancienne version cesse jamais de tourner. C'est le mécanisme de la [piste 1](piste-1-mise-a-jour.md), vu sous l'angle de la réflexion.

Le cadre de la tour n'ajoute qu'un argument : **la finitude**. Deux niveaux suffisent, car le niveau méta est l'hôte, qui n'est pas modifié tant que la VM enfant n'a pas passé la validation. Il n'y a donc pas de régression infinie : ce n'est jamais le code en cours de validation qui sert à la valider.

## Verdict : fusionnée dans la piste 1

Le ticket #120 est mené avec la piste 1, sur ses deux critères :
- une modification volontairement fatale du runtime (recherche des méthodes cassée), appliquée dans une VM enfant : le système survit et rapporte l'échec ;
- une modification correcte acceptée, puis rendue active dans la VM principale.

Le coût de la validation est mesuré.

## Sources

- Smith, *Reflection and Semantics in Lisp*, POPL 1984, doi:10.1145/800017.800513
- Friedman, Wand, *Reification: Reflection without Metaphysics*, LFP 1984, doi:10.1145/800055.802051
- Asai, *Compiling a Reflective Language using MetaOCaml*, GPCE 2014.
- Chiba, Kiczales, Lamping, *Avoiding Confusion in Metacircularity: The Meta-Helix*, ISOTAS 1996. https://static.csg.ci.i.u-tokyo.ac.jp/papers/96/chiba-isotas96.pdf
- Denker, Suen, Ducasse, *The Meta in Meta-object Architectures*, TOOLS Europe 2008, doi:10.1007/978-3-540-69824-1_13
- Warth, Ohshima, Kaehler, Kay, *Worlds: Controlling the Scope of Side Effects*, ECOOP 2011, doi:10.1007/978-3-642-22655-7_9
- Pinocchio, Object spaces et Mvedsua : voir les pistes [1](piste-1-mise-a-jour.md) et [3](piste-3-politiques.md).
- Non vérifiées : Wand, Friedman, *The Mystery of the Tower Revealed* (Brown), Lisp and Symbolic Computation 1988 ; Black (Asai et al.).

## Réalisation (2026-12-15, avec la piste 1)

`RuntimeUpdate fatalLookup` remplace la recherche des méthodes par une fonction qui ne trouve rien. Validé dans une VM enfant, le changement tue l'enfant au message suivant (« message non compris (erreur du runtime) »). L'hôte, qui n'a jamais quitté l'ancien runtime, rapporte le refus, et `apply` refuse d'appliquer un changement refusé. Les changements corrects (cache des méthodes, listes des contextes) sont acceptés puis rendus actifs chez l'hôte.

Les deux niveaux sont concrets :
- le niveau méta est l'hôte, qui exécute `validate` sur son runtime intact ;
- le niveau de base modifié est une copie jetable.

Il n'y a pas de régression : ce n'est jamais le runtime en cours de validation qui sert à valider.

Coût de la validation : 1,1 à 1,55 s avec `st` et un tas de 64 Mo, dont 0,16 s pour copier l'hôte, 0,5 à 0,7 s pour copier l'enfant, et 0,25 à 0,4 s par rejeu. Un enfant tué tôt (changement fatal) ne raccourcit que son propre rejeu. Mesures et limites : [piste 1](piste-1-mise-a-jour.md#réalisation-2026-12-15).

Le critère « aucune modification du runtime ne peut rendre le système inutilisable » tient pour ce qui passe par `RuntimeUpdate`. `Lisp evaluate:` reste une porte directe, sans validation, voulue pour la mise au point.
