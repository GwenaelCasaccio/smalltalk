# Le runtime vivant : état de l'art et choix des pistes (épique #115, étape 0, #116)

Le runtime Smalltalk de ce projet est du Lisp chargé au démarrage : le GC, la recherche des méthodes, l'interpréteur, l'ordonnanceur et le JIT des méthodes. Il se recompile pendant l'exécution, par le service des unités ou par le compilateur Lisp écrit en Lisp, et le code natif est jeté à chaque `CODE_PATCH`. Le projet a aussi :
- des VM enfants ;
- une exécution déterministe dans les harnais (horloge virtuelle, instructions comptées) ;
- la migration hors ligne des images (#70).

L'épique demande ce que cela permet qu'on ne peut pas faire ailleurs. Cette étape vérifie l'état de l'art de chaque piste avant d'y investir.

## Méthode

La recherche a été faite sur le web, travail par travail et thème par thème. Les sources viennent de PLDI, OOPSLA/Onward!, ECOOP, DLS, ISMM, VMIL, IWST, ManLang, ASPLOS, EuroSys, USENIX ATC et Security, ICSE, TSE et de la revue *Programming*.

Limites :
- VMIL, MPLR, DLS, IWST et ISMM n'ont pas été dépouillés numéro par numéro.
- Pour la plupart des travaux, seuls la notice et le résumé ont été lus.
- Les sources marquées « non vérifiée » dans les fiches sont citées de mémoire ou n'ont pas été retrouvées.

Ces limites sont à lever avant toute publication.

## Verdicts

| Piste | Ticket | Verdict | Ce qui reste nouveau |
|---|---|---|---|
| [1. Mise à jour à chaud du runtime](piste-1-mise-a-jour.md) | #117 | **Gardée, recentrée** | Validation d'un changement **du runtime** (pas d'une application) avant la bascule, par un rejeu déterministe exact dans une VM enfant, avec transfert de l'état interne. Le déterminisme rend inutile le langage d'écarts admis de Mvedsua ou Mx. |
| [2. Spécialisation du runtime](piste-2-specialisation.md) | #118 | **Reformulée** | Spéculer sur du code de runtime est connu (Truffle, TruffleMATE). Il reste un **registre unique et interrogeable** des invariants du runtime, avec le code qui en dépend, appliqué à des services déjà bon marché ; le gain est à mesurer d'abord. |
| [3. Politiques par monde ou par vat](piste-3-politiques.md) | #119 | **Fusionnée dans la 2** | Une politique par VM enfant est banale (MVM, tas par processus d'Erlang). Seule la composition de politiques dans **un tas partagé** (vats légers) reste ouverte, et elle se dit en invariants du registre de la piste 2. |
| [4. Tour réflexive finie et sûre](piste-4-tour.md) | #120 | **Fusionnée dans la 1** | Changer le niveau de base dans une VM enfant jetable et valider avant d'accepter, c'est le mécanisme de la piste 1. La tour n'apporte que l'argument de finitude : deux niveaux suffisent, l'hôte inchangé étant le niveau méta. |
| [5. Sondes dans le runtime](piste-5-sondes.md) | #121 | **Outil, pas recherche** | Une sonde posée par recompilation et sans coût une fois retirée est connue (DTrace, MetaLinks). Il reste l'outillage : sondes écrites depuis l'image, coût exactement nul vérifié par les comptes d'instructions. Elles servent de mesure aux pistes 1 et 2. |

## Ordre de travail

1. **Piste 5 (#121), outil.** Points de sonde dans le GC, la recherche des méthodes et le recyclage des contextes, posés depuis l'image par recompilation. Vérifier par les comptes d'instructions que le coût est nul une fois les sondes retirées.
2. **Piste 1 avec la 4 (#117, #120).** Service du runtime remplacé à chaud et validé par un rejeu dans une VM enfant avant la bascule. Un changement défectueux est refusé sans que l'ancienne version cesse de tourner (#120).
3. **Piste 2 avec la 3 (#118, #119).** Registre des invariants du runtime, puis une spécialisation mesurée. Les politiques par vat sont des ensembles d'invariants, et un conflit entre elles est une contradiction dans le registre (#119).

Les tickets #119 et #120 sont menés avec la piste dans laquelle ils sont fusionnés, sur leur question reformulée. Chacun garde sa PR, pour que ce qui est fait pour lui reste lisible.

## Liens

- Épique #70 (migration hors ligne des images) : transfert d'état, base de la piste 1.
- Épiques #105 et #114 (dispatch guidé par le profil) : base de la piste 2.
- Épique #93 (#96 exécution spéculative dans des mondes jetables, #98 optimiseur avec preuve).

## Résultats (2026-12-15)

- **Piste 5** ([fiche](piste-5-sondes.md#réalisation-2026-12-15)) : sondes posées depuis l'image. Les points vides ne coûtent rien (comptes identiques à l'instruction près).
- **Pistes 1 et 4** ([fiche](piste-1-mise-a-jour.md#réalisation-2026-12-15)) :
  - les unités sont compilées comme au démarrage ;
  - `RuntimeUpdate` valide un changement du runtime par rejeu dans deux VM enfants avant la bascule ;
  - deux services basculent à chaud avec transfert d'état ; deux mutations et un changement fatal sont refusés sans arrêter l'hôte ;
  - la pause suit l'état transféré, pas le tas.
- **Pistes 2 et 3** ([fiche](piste-2-specialisation.md#réalisation-2026-12-15)) :
  - registre interrogeable des invariants du runtime, et désoptimisation correcte ;
  - le gain est de 1 à 1,6 % (H2 réfutée), moins que le bruit de disposition du cache des méthodes ;
  - politiques des vats dites en invariants, conflits détectés, aucun coût sur les chemins chauds.
