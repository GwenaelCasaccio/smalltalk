# Piste 5 : code proposé par le système, exécuté sous confinement

Issue #99. Question initiale : sur un `doesNotUnderstand:` ou un test qui échoue, le système propose une méthode (synthèse, modèle de langage), l'exécute dans un vat confiné et un monde jetable, vérifie tests et types, puis montre la différence avant adoption.

## Travaux liés
1. Rauch, Rein, Ramson, Lincke, Hirschfeld, « Babylonian-style Programming », The Art, Science, and Engineering of Programming 3(3), art. 9, 2019. https://programming-journal.org/2019/3/9/. Exemples vivants dans le code (implémentation Squeak), sans synthèse ni confinement.
2. Perelman, Gulwani, Grossman, Provost, « Test-Driven Synthesis », PLDI 2014. DOI 10.1145/2594291.2594297. Synthèse guidée par les tests sur un DSL.
3. Xia, Zhang, « Keep the Conversation Going: Fixing 162 out of 337 bugs for $0.42 each using ChatGPT » (ChatRepair), ISSTA 2024. DOI 10.1145/3650212.3680323. Boucle « proposer, tester, raffiner » par LLM.
4. Long, Rinard, « Prophet », POPL 2016 ; Le Goues, Nguyen, Forrest, Weimer, « GenProg », IEEE TSE 2012 (cités de mémoire, non revérifiés). Réparation automatique ; problème des patchs plausibles mais faux.
5. Yang et al., « SWE-agent », NeurIPS 2024 (cité de mémoire). Agent dans un conteneur : isolation au niveau de l'OS, pas des objets.
6. Debenedetti et al. (Google DeepMind), « Defeating Prompt Injections by Design » (CaMeL), arXiv 2503.18813, 2025. Valeurs étiquetées de capacités et politiques vérifiées à chaque appel d'outil.
7. « LACUNA: Safe Agents as Recursive Program Holes », arXiv 2605.28617, 2026 (auteurs non vérifiés). Action de l'agent comme trou typé vérifié au grain des capacités, échec atomique.
8. Thiede (HPI), SemanticText, cadre LLM pour Squeak (logiciel, exposé UKSTUG 2024). Pas de confinement.
9. « Teaching LLMs a Low-Resource Language: Enhancing Code Completion in Pharo », arXiv 2607.04939, 2026 (auteurs non vérifiés).
10. Fondations (de mémoire, non revérifiées ici) : Miller, *Robust Composition*, thèse 2006 ; Worlds (ECOOP 2011) ; SES / Hardened JavaScript.

## Ce qu'ils laissent de côté
- La réparation par LLM confine au niveau du conteneur ou de la microVM, pas au niveau des objets d'un système vivant où le code partage le tas et le métaniveau.
- Aucun ne combine déclenchement par `doesNotUnderstand:`, vat à capacités, monde cloné et vérification avant adoption.
- CaMeL et LACUNA confinent des actions d'agent, pas des méthodes installées durablement.
- Le problème d'oracle reste entier, et Worlds ne traite pas l'autorité.

## Verdict
**À reformuler.** La boucle de génération est une démonstration d'ingénierie, couverte par la réparation automatique et les agents. La question neuve porte sur les **garanties** : dans un système réflexif, la réflexion est de l'autorité ambiante.

## Question reformulée
Dans une VM Smalltalk réflexive, quel sous-ensemble de la réflexion peut-on exposer à une méthode synthétisée sans casser le confinement par capacités, et peut-on établir que son exécution dans un monde cloné est observationnellement équivalente à l'exécution réelle, aux effets autorisés près ? Deux contributions mesurables : une politique d'autorité minimale inférée des traces du monde jetable puis figée à l'adoption ; un modèle de menace couvrant `thisContext`, `become:`, `instVarAt:` et les primitives.

## Risques
- Fuites d'autorité par le métaniveau (globales, `Smalltalk at:`, débogueur) : Newspeak a dû retirer les globales pour cette raison.
- Divergence entre monde cloné et monde réel (entrées-sorties, temps).
- Surapprentissage aux tests.
- Canaux auxiliaires et déni de service : comptabilité des ressources par vat.
- Concurrence forte des agents de code industriels : rester sur les garanties de la VM.
