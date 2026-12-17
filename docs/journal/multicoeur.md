# Multicœur (épique #224)

Tirer parti des machines multicœurs sans perdre le déterminisme : isolats (VM) bon marché, messages
sans copie, parallélisme en Smalltalk, parallélisme interne de la VM. Étapes #225 à #234.

## Étape 0 : mesures de référence (#225, 2026-12-17)
- **Bancs** : `./bench/multicore.sh [1 2 4 8 16]` (`bench/realtime/multicore.st`, temps réel, scénario
  par `$MC`) : coût d'une VM, Wire, GC, puis pour chaque taille du groupe de fils (`VM_POOL_THREADS`,
  une VM par fil) calcul parfaitement parallèle, pipeline, acteurs bavards, gros transfert. Compteurs
  du groupe de fils (`src/vm/pool.rs`, `pool::counters`) : prises du verrou de la file et temps passé à
  l'attendre, tranches, réveils ; écrits par `st` en sortant avec `VM_POOL_STATS=1`. Le job `bench` de
  la CI lance `multicore.sh 1 2 4` (réduit) sans seuil et met le rapport dans son résumé.
- **Mesures** (16 cœurs, tas de l'hôte 64 Mo, `--heap-max` 1 Go par défaut) :

  | Frein | Mesure |
  |---|---|
  | Création d'une VM depuis le modèle (`VmWorld fromTemplate`) | **0,6 / 1,9 / 12,7 s** avec `--heap-max` 256 Mo / 1 Go / 4 Go |
  | Copie de l'hôte (`VmWorld new`) | 97 / 260 / 1 980 ms (même dépendance) |
  | Mémoire résidente d'une VM | ≈ 55 Mo, 77 Mo après un peu de travail ; vivants du modèle 22 Mo (tas 64 Mo) |
  | Premier message à une VM neuve | 3 à 14 ms |
  | Aller-retour Wire (hôte ↔ enfant) | entier 1,5 ms ; chaîne 1 Mo 5 à 10 ms ; 10 000 entiers 125 à 220 ms (≈ 15 µs par élément) ; graphe de 10 000 objets 0,65 à 1,1 s |
  | Gros transfert (16 × 1 Mo vers une VM) | 115 à 190 Mo/s |
  | GC (allocation de 2 millions de petits objets, 0 à 10⁶ vivants) | 2 % du temps |

  Le coût de création ne dépend pas du tas utilisé mais du **tas réservé** : la copie d'un enfant
  (`VM_SPAWN from=`, `clone_vm` de `src/vm/children.rs`) lit toute la mémoire `[0, 8 sp)` (réservation
  du tas comprise, pages nulles lues une à une) ; la copie de l'hôte saute les zones libres que le
  Smalltalk lui donne, mais lit encore la réservation de l'ancien tas. Premier levier de l'étape 1
  (#226) : ne copier que ce qui est écrit, et partager le noyau.

  | Fils (une VM chacun) | 1 | 2 | 4 | 8 | 16 |
  |---|---|---|---|---|---|
  | Accélération du calcul parallèle | 1,05 | 1,60 | 2,78 | 4,13 | 4,43 |
  | Temps d'attente du verrou de la file | 2 ms | 6 ms | 18 ms | 92 ms | **2,8 s** |
  | Pipeline (µs par message et par VM traversée) | 2 020 | 2 040 | 3 630 | 3 780 | 4 490 |
  | Acteurs bavards (messages/s, tous) | 1 812 | 2 500 | 1 898 | 1 769 | 1 744 |

  À 16 fils, ≈ 545 000 prises du verrou pour 182 000 tranches (trois par tranche) et 2,8 s d'attente
  cumulée pour un calcul de 1,5 s : la file unique du groupe est le mur de l'ordonnanceur (étape 4,
  #229 : files par fil, vol de travail). Les acteurs bavards ne passent pas l'échelle parce que l'hôte
  envoie tous les messages (et les copie par Wire, étape 2, #227) ; le pipeline paie un réveil de fil
  par VM traversée.
