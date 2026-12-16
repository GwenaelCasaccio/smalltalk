# Agenda

Calendriers d'événements écrits en Smalltalk, avec les échéances des tâches des plans, au bureau en
console comme dans l'IHM native (`st --gui=native`). Application **Agenda** (initiale A, catégorie
Organisation : vues Mois, Heures, Jour, À venir, en plus des vues des tâches), commande `agenda` des
shells. Les tâches des plans sont décrites dans [bureau.md](bureau.md#plans-et-agenda).

## Écrire un calendrier

```smalltalk
c := EventCalendar named: 'Travail' color: #green do: [:c |
  c event: 'Réunion' at: '2026-12-17 10:00' for: 90 minutes.
  c event: 'Noël' on: '2026-12-25'.
  c event: 'Congés' from: '2026-12-28' to: '2027-01-01'.
  c event: 'Stand-up' at: '2026-12-01 09:30' for: 15 minutes do: [:e |
    e every: #week. e interval: 2. e onDays: #(1 3). e until: '2027-06-30'.
    e except: '2026-12-16'.
    e location: 'Salle 2'. e notes: 'Dire bonjour'. e tags: #('équipe').
    e remind: 10 minutes]].
```

- Événements : `event:at:for:` (début, durée), `event:on:` (un jour entier), `event:from:to:`
  (plusieurs jours entiers), chacun avec une variante `…do: [:e | …]`.
- Dates et heures : `'2026-12-17'`, `'2026-12-17 10:00'`, `'2026-12-17T10:00:00+01:00'` (un
  décalage autre que le décalage local est gardé tel quel). Il n'y a ni fuseau nommé ni heure d'été :
  un instant est une heure locale et un décalage fixe (`DateTime`, `86-datetime.st`).
- Durées : `90 minutes`, `1 hour`, `2 days`, `1 week` (`Duration`) ; `Duration fromString:` lit
  aussi `'1h30'`, `'45 min'`, `'2 j'` (les champs des formulaires).
- Répétitions : `every: #day | #week | #month | #year`, `interval:`, `onDays:` (jours de la
  semaine, 1 = lundi, hebdomadaire seulement), `until:` (date), `count:`, `except:` (une date
  sautée, qui compte dans `count:`). Un 31 ou un 29 février est sauté les mois ou années qui n'en
  ont pas.
- Le reste : `location:`, `notes:`, `tags:`, `remind:` (rappel avant le début), `object:` (un
  littéral), `uid:` (identifiant iCalendar).
- Couleurs des calendriers : `#blue #green #red #yellow #magenta #cyan`.

`c dslString` écrit la forme canonique, que `EventCalendar fromString:` relit en la même écriture.
**Rien n'est exécuté à la lecture** : `CalendarReader` analyse le texte et n'applique que les
messages ci-dessus, sur des littéraux ; il borne son travail (100 000 nœuds, profondeur 32) et ne
lève que `CalendarError` (avec le numéro de la ligne). Un calendrier peut donc venir d'un fichier ou
d'un pair sans conteneur ni vat.

Requêtes : `c occurrencesFrom: d1 to: d2` (triées : jours entiers d'abord, puis début, puis titre),
`occurrencesOn:`, `eventsTagged:`, `search:`, `eventWithUid:`. Modifications annulables :
`addEvent:`, `removeEvent:`, `moveEvent:by:`, `resizeEvent:by:`, `replaceEvent:withSource:`, puis
`undo` / `redo` (200 instantanés).

`Planner calendars: {c1. c2}` réunit plusieurs calendriers (on en masque avec `hide:` / `toggle:`)
et, par `tasks:`, les échéances des tâches ouvertes des plans : une tâche en retard apparaît aussi
aujourd'hui, en rouge.

## Fichiers

Les calendriers sont des fichiers `.st` du répertoire `~/.st/agenda` (un par calendrier, nommé
d'après lui), lus à l'ouverture de l'Agenda (un fichier illisible est sauté) ; « Personnel » est créé s'il n'y en
a aucun. Chaque modification faite dans l'application est
enregistrée aussitôt.

## L'application

- Vues 5 à 8 : **Mois** (grille ; `+n` quand un jour déborde), **Heures** (la semaine, une ou deux
  rangées par heure, les événements simultanés côte à côte), **Jour**, **À venir** (deux semaines en
  liste). L'Agenda s'ouvre sur le Mois quand des calendriers existent.
- Touches : flèches (un jour ; haut et bas : une semaine, ou une heure dans Heures et Jour), PgUp /
  PgDn (une période), Début ou `t` (aujourd'hui), Tab / Maj-Tab (occurrence suivante), Entrée
  (modifier l'événement, ou ouvrir le plan d'une échéance), Ctrl-N (nouvel événement), `e`
  (modifier), Suppr, `>` / `<` (déplacer d'un pas : un jour pour un jour entier, sinon un quart
  d'heure), `+` / `-` (allonger, raccourcir du même pas), Ctrl-Z / Ctrl-Y, `/` (chercher), Ctrl-O (ouvrir un
  calendrier `.st` ou `.ics`).
- Formulaire d'un événement : titre, début, durée (`1h30`), jour entier, calendrier (il y change
  de calendrier), répétition, lieu, rappel avant.
- Menu Calendriers : montrer ou masquer, nouveau, ouvrir, couleur suivante, texte dans l'éditeur
  (le DSL, relu à l'enregistrement), export iCalendar, partage par une session. « HTML : exporter le
  mois… » écrit une page autonome (grille et liste, textes échappés).
- Commande des shells : `agenda calendars`, `agenda events` (les 7 prochains jours),
  `agenda on: '2026-12-17'`, `agenda add: 'Dentiste' at: '2026-12-17 10:00' for: 30 minutes`.

## Rappels

Un événement avec `remind:` prévient à l'heure dite (début moins le rappel) tant que l'Agenda est
ouvert : notification du bureau et dialogue « Reporter (5 min) / Ignorer ». La vérification a lieu
toutes les 30 secondes (`AgendaTool reminderPeriodMs`) ; un rappel dont l'heure est passée avant
l'ouverture n'est pas rejoué. L'horloge des rappels (`Reminders`) part de l'heure murale et avance
par l'horloge monotone : sous l'horloge virtuelle des tests, elle avance avec elle.

## iCalendar

`c asICalendar` écrit un texte RFC 5545 (VEVENT, RRULE, EXDATE, VALARM, CATEGORIES ; instants en
UTC, jours entiers en dates ; lignes repliées à 75 octets) ; `EventCalendar fromICalendar:` lit ce
sous-ensemble. `TZID` est ignoré (l'heure est prise dans le décalage local), une RRULE est réduite à
FREQ, INTERVAL, COUNT, UNTIL et BYDAY (hebdomadaire) : les autres parties sont ignorées, comme les
VTODO. Le texte est non fiable : seule `CalendarError` en sort.

## IHM native

Les blocs de la vue Heures sont des décorations `#eventblock` (`PixelLook`) : teinte claire de la
couleur du calendrier, barre pleine à gauche, titre et heure dans la police du thème, cadre quand
l'occurrence est choisie. Rien ne change en console.

## Calendrier partagé

« Partager par une session… » (menu Calendriers) ou « agenda (calendrier partagé) » dans le lanceur
des sessions ([croquet.md](croquet.md)) : un calendrier suit une salle d'un réflecteur. Le premier
arrivé y écrit son texte, les suivants le reçoivent (le leur est remplacé). Chaque modification
envoie le texte entier avec la version sur laquelle elle a été faite ; une écriture sur une version
dépassée est refusée et son auteur reprend le texte de la salle (« Conflit ») : rien n'est écrasé
en silence. Le texte reçu est relu par `CalendarReader`, sans rien exécuter. Un changement reçu
s'annule comme un autre (Ctrl-Z) ; l'annulation est alors envoyée.
