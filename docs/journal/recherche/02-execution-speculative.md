# Piste 2 : exécution spéculative généralisée (chaque action dans un monde jetable)

Issue #96. Question initiale : toute action s'exécute dans un monde copié à faible coût (copie à l'écriture des pages du tas) ; on voit la différence d'objets, puis on valide ou on jette, au niveau de la VM pour tout le système.

## Travaux liés
1. Warth, Ohshima, Kaehler, Kay, « Worlds: Controlling the Scope of Side Effects », ECOOP 2011, LNCS 6813. DOI 10.1007/978-3-642-22655-7_9. Mondes de première classe en JS et Squeak, au niveau du langage ; commit avec vérification de conflits.
2. Burckhardt et al., « Revisions », OOPSLA 2010 (voir fiche 01). Copie à l'écriture et fusion déterministe, limitées aux données déclarées.
3. Aviram, Weng, Hu, Ford, « Efficient System-Enforced Deterministic Parallelism » (Determinator), OSDI 2010. Espaces d'adressage privés, fusion de la mémoire au join, au niveau de l'OS.
4. Nightingale, Chen, Flinn, « Speculative Execution in a Distributed File System » (Speculator), SOSP 2005. Spéculation dans le noyau, propagation causale, **sorties retenues** jusqu'à confirmation : le modèle pour les entrées-sorties en tampon.
5. Casaccio, Pollet, Denker, Ducasse, « Object Spaces for Safe Image Surgery » (venue probable IWST 2009, non vérifiée). https://hal.archives-ouvertes.fr/inria-00531046v2. Lien avec la thèse de Polito (Espell, Lille 2015). Images de première classe manipulées depuis une image hôte.
6. Steinert et al., versionnement d'objets dans Lively (2014) et CoExist (2012) (voir fiche 01). Annulation d'actions de programmation.
7. McDirmid, Edwards, « Programming with Managed Time », Onward! 2014. DOI 10.1145/2661136.2661145. Temps géré, réexécution et retour arrière pour la programmation vivante.
8. Oka, Masuhara, Aotani et al., Kanon (PX/17, Onward! 2018). Visualisation vivante des structures de données, portée limitée à un programme de test.
9. Antithesis, « deterministic hypervisor » et « multiverse debugging » (industriel, non évalué). Branchement massif d'états de VM déterministes. Aussi TClone (arXiv 2605.17320, 2026, notice seulement) : fork en copie à l'écriture d'environnements graphiques vivants pour agents.

## Ce qu'ils laissent de côté
Worlds n'isole que les champs : ni primitives, ni interface, ni entrées-sorties, ni classes, et pas de diff d'objets montré à l'utilisateur. Determinator, Speculator et Antithesis travaillent sur des octets ou des processus, sans sémantique objet. Aucun ne combine copie à l'écriture des pages du tas, diff au niveau objet et validation interactive pour toute action d'un système vivant.

## Verdict
**À reformuler.** L'idée de base est couverte (Worlds, Speculator). La nouveauté est le passage au niveau de la VM pour tout le système, et la projection « pages modifiées → diff d'objets lisible ».

## Question reformulée
Une VM déterministe à tas paginé en copie à l'écriture peut-elle offrir des mondes spéculatifs transparents (primitives, interface, entrées-sorties retenues à la Speculator), avec un coût de l'ordre du millier de pages copiées par action et un diff au niveau objet calculé depuis les pages modifiées et l'historique des classes ? Mesures : latence création/diff/validation sur de vrais do-its et migrations, part des effets non virtualisables.

## Risques
- Effets externes irréversibles (réseau, horloge réelle).
- Bruit du diff : GC qui déplace les objets, caches, compteurs.
- Validation de mondes concurrents : on retombe sur la piste 1.
- Coût de la copie à l'écriture si le GC touche beaucoup de pages.
- Valeur ajoutée par rapport à Worlds perçue comme « de l'ingénierie ».
