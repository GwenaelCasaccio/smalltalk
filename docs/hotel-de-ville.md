# City Hall (Hôtel de Ville)

A game of political, administrative and financial management of a town, played on the desktop
(console or native GUI). You are the mayor: you decide, delegate, negotiate and finance. The map is
not the point: the town is a set of districts, population groups, services and named people.
Epic #734; history and measurements in [journal/hotel-de-ville.md](journal/hotel-de-ville.md).

## Playing

- Desktop: menu **Applications → Jeux → Hôtel de Ville** (English UI: *Games → City Hall*), or the
  shell command `cityhall`.
- The window lists four screens on the left; the right side shows the chosen screen. Enter on a
  line acts on it.

| Screen | Content | Enter does |
|---|---|---|
| Mayor's desk | date, population, pupils, cash, approval, signature book, budget and council status, the town clerk's tip, what people say | — |
| Signature book | open dossiers: title, brief, options `a)`, `b)`…, deadline and default | choose an option by its letter |
| Budget | operating section (revenue and expense lines), gross and net savings, golden rule, debt, years to repay, cash, works in progress, tax rates, past accounts | change a tax rate (in %) or a spending line (euros a year) |
| Council | the 15 members: role, majority or opposition, hamlet, relation to you, pet topic; forecast of the budget vote | — |

| Key or menu | Action |
|---|---|
| Ctrl-N (Partie → Semaine suivante) | play one week |
| Ctrl-M (Partie → Quatre semaines) | play four weeks |
| Ctrl-S (Partie → Enregistrer…) | save the game in a directory (one ObjectDB) |
| Partie → Ouvrir… / Nouvelle partie | open a saved game / start again |
| Mairie → Voter le budget | put this year's budget to the council |
| Mairie → Emprunter… | borrow: amount and years (the council votes) |
| Mairie → Recruter… | fill a vacant post: contract (at once, 15 % dearer) or titular (after a competition) |

## Rules of the village (step 1)

- **Time**: one turn is a week; 52 weeks a year; a term is 6 years (312 weeks). Economy and
  population move monthly, accounts close yearly.
- **Budget**: two sections. Operating revenue: property tax, second-homes tax, business tax
  (rate × base per inhabitant × population), the State grant (40 000 € + 190 € per inhabitant),
  school meals, hall rental, recurring revenue from decisions. Operating expenses: staff,
  maintenance, general charges, subsidies, intercommunal bodies, interest, recurring expenses.
  *Gross savings* = revenue − expenses; *golden rule*: they must cover the capital repaid.
- **Budget calendar**: rates change only before the yearly vote. Submit the budget before week 15.
  If you have not, the town clerk puts a continuation budget to the council at week 12; with no
  clerk, the prefect settles the budget at week 16 and raises the property tax by 10 %. A budget
  that breaks the golden rule is sent back. Two closed years in a row that break it put the town
  under State trusteeship: the game is lost.
- **Council**: each member votes by relation to you, majority or opposition, pet topic and a little
  chance. Options marked *(vote du conseil)*, loans and the budget need a majority.
- **Dossiers**: events arrive in the signature book with a deadline; an unanswered dossier takes its
  default option. Some options start works (paid week by week, stopped when cash runs out), add a
  yearly line for some years, move opinions, relations, services or population, or schedule a
  later dossier.
- **Population**: 8 segments × 5 age bands per district (the village and two hamlets). Opinions
  on 10 topics drift toward what the services and taxes justify; events move them at once.
  Migration follows how attractive the town is to each segment; births, deaths and ageing once a
  year.
- **Election**: in the last week of the term. Each adult group votes for your list in proportion
  to its approval; candidates are ranked by their list's score plus their own. You stay mayor if you
  keep your seat and a majority. Then the legacy report: finances, quality of life, cohesion,
  integrity and facilities (each out of 20), judged by four observers.
- **Staff**: a town clerk and four agents. Without a technician roads decay faster; without a clerk,
  nobody prepares the budget.

## Tutorial: The dying village

Saint-Aubrac, 640 inhabitants, a slow exodus, a one-class school that the inspectorate threatens in
week 6 (it closes under 24 pupils at the verdict), a fragile budget. The clerk's tips on the desk
guide the first moves: decide on a dossier, have the budget voted, bring families back, finish a
first project.

## Settings

`CityOptions` (data, saved with the game):

| Setting | Values | Default |
|---|---|---|
| `realism:` | `#faithful` (real procedures and delays), `#simplified` (delays halved) | `#faithful` |
| `terms:` | 1 to 6 | 2 (12 years) |
| `darkTimes:` | regime change and war in full (later steps) | off |

The law is data too (`CountryModel generic`: term length, council size by population, list vote
threshold, budget deadline, grant formula, rate ceilings, loan rate).

## Design decisions

The plan's open questions, as decided so far (provisional defaults are data or settings, so they
can change):

- Country: a generic fictional country, law as data; other `CountryModel`s can be added.
- Realism: faithful by default, a simplified setting compresses delays.
- Length: a game starts at a chosen tier; two terms by default.
- Role: the player is the mayor.
- Tone: serious, with light irony.
- Map: none to build; the town is a district graph, watched and never built.
- National simulation: coarse-grained (step 7).
- War and authoritarian regimes: distant by default; in full only behind an explicit option and
  dedicated scenarios (step 13).
- **Corruption** (user decision): beyond favouritism and clientelism, organised crime, racketeering,
  infiltration of public contracts, threats and physical pressure on the mayor, staff or witnesses,
  as hidden facts with consequences (investigations, trials, protection, fear in the population);
  treated seriously, never glorified; an honest player can still win, with more difficulty (steps 5
  and 13). The village has only favouritism (the land sale, the nephew's job) as a hidden risk
  that surfaces as talk of favouritism.
- **Advisers** (user decision): scripted advisers (rules in a light vat) propose and act; on top,
  optional dialogue written by a language model through a *local command line* (configurable, off
  by default), never a network API. The model sees only the perceived view, can at most pick among
  the effects the scripted side offers, and its answers are recorded in the command journal, so a
  replay never calls it again. Timeout and fallback to the scripted text; its output is untrusted
  (bounded, checked). Tests use a fake command (with step 11).
- **Multiplayer secrets** (user decision): both modes, a setting fixed when the game is created
  (step 14). *Friends*: a plain replicated model, every participant simulates the whole town and
  could read the truth in its replica; no server. *Arbiter*: one participant or a node holds the
  full model and its secrets, runs the simulation and sends each player only its perceived view
  (a verified format); players send commands, so reading a replica reveals nothing. Both share the
  deterministic engine and the command journal.
- Language: code and docs in English; player-facing text through `I18n`, French first.

## For developers

- Engine (`st/kernel/99-cityhall.st`): `City` (the state), `CitySim` (`step`: phases in a fixed
  order: decisions, nation, organization, economy, demography, finances, politics, media,
  information, events), `CityRandom` (one stream per subsystem: `city random: #events`),
  `Decision` (the only input; the journal), `CitySim replay:`, `City>>fingerprint` (SHA-256 of
  the Wire bytes of `asData`), `CitySave write:to:` / `read:` (one ObjectDB per game).
- Model state is a tree of plain data: references between model objects are ids. `CityData`
  encodes and decodes it; reading is bounded and raises only `CityError`.
- Village systems: `st/kernel/99-cityhallmodel.st`; events: `99-cityhallevents.st` (literal data
  checked against the closed vocabularies of `CityCondition` and `CityEffects`); screens and
  application: `99-cityhallui.st` (`CityScreens`, `CityHallTool`, texts in `CityTexts`).
- A scripted game: `(CitySim scenario: #dyingVillage seed: 7) run: 312 with: (CityBot named: #spender)`.
  Bots: `#idle`, `#austere`, `#spender`, `#clientelist`.
- Tests: `tests/sunit/cityhall.st`, `tests/features/cityhall.feature`.
