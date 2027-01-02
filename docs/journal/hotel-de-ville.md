# City Hall (epic #734)

An original political city-management game as a desktop application (console and native GUI):
the player is the mayor; the town is districts, population cohorts, services and named people,
never a map to build. Plan (French): the Claude Doc linked from #734. Guide:
[`docs/hotel-de-ville.md`](../hotel-de-ville.md). Code: `st/kernel/99-cityhall.st` (engine),
`99-cityhallevents.st` (events as data), `99-cityhallmodel.st` (village systems),
`99-cityhallui.st` (screens, application, texts); packages *Hôtel de Ville* and *Hôtel de
Ville-outils*. Tests: `tests/sunit/cityhall.st`, `tests/features/cityhall.feature`.

## Decisions

The open questions of the plan (section 11) got provisional defaults, kept as data or settings
(`CountryModel`, `CityOptions`): a generic fictional country with the law as data; faithful
procedures with a simplified setting that halves delays; two terms by default; the player is the
mayor; serious tone with light irony; no map to build; a coarse national model; war and
authoritarian regimes distant by default, in full only behind an option. Two later user decisions
replace defaults:

- **Corruption goes further** than favouritism and clientelism: organised crime, racketeering,
  infiltration of public contracts, threats and physical pressure on the mayor, staff or witnesses,
  as hidden facts with investigations, trials, protection and fear in the population. Serious, not
  glorified; an honest player can still win. It belongs to steps 5 (scandals, `Fact`) and 13.
- **Advisers are both scripted and LLM-written**: scripted rules in a light vat propose and act;
  optional dialogue comes from a local command line (configurable, off by default, no network
  API), sees only the perceived view, picks at most among the scripted effects through `fx`, and is
  recorded in the command journal so replay and multiplayer never call it again; timeout and
  scripted fallback; untrusted, bounded output; tests use a fake command. It comes with step 11.

- **Multiplayer has two modes**, chosen per game: *friends* (replicated model, each replica holds
  the truth) and *arbiter* (one participant or node holds the model and secrets and sends each
  player its perceived view; players send commands). Same engine and journal. Step 14 is done when
  3 participants play without divergence in friends mode and no player can obtain another's hidden
  facts in arbiter mode.

## Step 0 (#717): deterministic skeleton

- **State as a tree of data.** Every model object is a `CityObject`; references between them are
  ids (person ids in the council, district ids in cohorts), never shared pointers. `CityData`
  encodes the state into literal arrays (`#o` objects with named fields, `#a` arrays, `#l` ordered
  collections, `#d` dictionaries sorted by key, `#f` fractions, `#r` random states) and back. Fields
  are matched by name, so a later field reads as nil and a removed one is skipped: saves survive
  class changes without `shapeMigrations`. Reading is bounded (depth 48, 400 000 items) and raises
  only `CityError`: a save is untrusted.
- **Fingerprint** = SHA-256 of the Wire bytes of the data (`Sha256 hexDigestOf:`, native crypto
  when loaded). The Wire encoder is a primitive: encoding the village costs little.
- **Random streams**: `CityRandom` is xorshift128 on 32-bit words (like `ReplicaRandom`); each
  subsystem has its stream, seeded by folding the stream name into the game seed, so streams do not
  depend on identity hashes nor on which stream was used first (test
  `testStreamsAreIndependentOfTheirOrder`). `round:over:` rounds a fraction up or down at random so
  that integer populations keep the right mean. No floats anywhere: money in euros, rates in basis
  points.
- **Decisions and replay**: a `Decision` (kind, literal arguments checked against a signature
  table) is applied when it is given, then kept in the journal with its week and number. A replay
  rebuilds the game from scenario, seed and options, applies each journal entry at its week before
  stepping: the same point as in live play. `CitySim>>step` runs the phases in a fixed order
  (decisions, nation, organization, economy, demography, finances, politics, media, information,
  events); monthly phases run on the first week of a month (52 weeks, month = week × 12 // 52).
- **Save**: one ObjectDB per game, key `#cityhall` = `{#cityhall. version. data. fingerprint}`.
  Storing the data (fresh arrays and string copies) rather than the live objects keeps the game
  mutable outside transactions; reading checks the fingerprint.
- Done when: 520 weeks twice give the same fingerprint (`testTenYearsTwiceGiveTheSameFingerprint`);
  a reloaded save is identical and goes on like the original (`testSaveAndReload`).

## Step 1 (#718): playable village

- **Population**: cohorts district × segment × band (3 districts: the village and two hamlets;
  8 segments; 5 bands: 120 cohorts). Opinions on 10 topics (the plan's 9 plus health) drift a
  sixth of the way each month toward a target computed from services, rates, flags and the
  favouritism risk; events move them at once. Attractiveness per segment uses the same weights as
  approval; monthly migration = scenario drift (−1 ‰) + attractiveness / 30 ‰. Ageing, births
  (5.5 % of family adults) and deaths once a year.
- **Budget**: two sections, three taxes on bases per inhabitant (they follow the population and are
  revalued 1 % a year), fees, the State grant from the `CountryModel`, recurring lines from
  decisions. Monthly cash shares use `x * m // 12 - x * (m - 1) // 12`, exact over a year. The
  council votes the budget; the clerk submits a continuation budget at week 12 when the mayor has
  not (the default path); without a clerk the prefect settles it at week 16 (+10 % property tax).
  Two years breaking the golden rule: trusteeship, the game is lost.
- **Council**: 15 members (11 majority, 4 opposition); score = relation / 2 ± 25 (majority) + stake
  on the pet topic + noise from `#politics`. Quarterly sessions: members whose pet topic goes badly
  lose relation and may defect.
- **Dossiers**: 42 events as literal data (`#(key weight cooldown deadline topic default conditions
  options)`), checked against closed vocabularies (`CityCondition kinds`, `CityEffects kinds`):
  an unknown kind, a wrong argument class, an integer beyond 10^8 or an unknown segment raises
  `CityError` (parameterized test `testBadEventsAreRefused:`). About one event every three weeks;
  scheduled chains open only when their conditions hold (the school verdict: saved at 24 pupils or
  more, closed below).
- **Staff**: clerk, technician, road worker, school assistant, cook; hiring a contract agent is
  immediate and 15 % dearer, a titular comes after a 12-week competition (6 simplified).
- **Election** in the last week of the term (panachage simplified: candidates ranked by list score
  plus their own), then the legacy report (five marks out of 20, four observers).
- **Bots** play through Decisions: austere (cheapest options, raises the property tax when savings
  are thin), spender (most popular options, cuts taxes in the election year), clientelist (favours
  and subsidies), idle. Seed 7 over one term: the idle mayor loses the election with the school
  closed and 453 inhabitants; the three others end between 541 and 560 inhabitants with different
  cash (159 998 to 558 759 €) and favouritism risk (0 to 51).
- **Screens** are lines of text (`CityLine`: text and action), the same in both front ends;
  checksums are SHA-256 of the text. Player-facing texts are `I18n` keys (`city.*`, registered
  with `registerMessage:`, so the French aliases of `I18n ui:` stay untouched); the application
  name, category and menu entries use `register:`.
- **Cost**: the first profile spent 13 M VM instructions a week, a third in `opinionOn:` (a pass
  over the cohorts per call). A census cached per change of the cohorts (transient field `census`,
  excluded from the data) computes population, children, voters, adult opinions and approval in
  one pass: 7.5 M instructions a week, the demography phase being the largest part.
- **Tests**: 61 tests in `tests/sunit/cityhall.st` (engine, village, formats, the application on a
  simulated desktop), about 2 minutes with the ten-year double run; 5 scenarios in
  `tests/features/cityhall.feature` (budget calendar, borrowing). Steps 0 and 1 share the engine
  files and one kernel object, so they land in one commit.
