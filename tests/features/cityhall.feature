Feature: City Hall village finances
  The tutorial village of Saint-Aubrac (640 inhabitants), a deterministic game per seed.

  Scenario: A large loan strains the budget
    Given the village of Saint-Aubrac with seed 1
    When the mayor borrows 400000 euros over 15 years
    Then the council adopts it
    And the debt is 662500 euros
    And repaying the debt takes more than 8 years of gross savings

  Scenario: The budget must keep the golden rule
    Given the village of Saint-Aubrac with seed 1
    When the general charges are set to 600000 euros
    Then the budget is sent back

  Scenario Outline: Without a town clerk the State settles the budget
    Given the village of Saint-Aubrac with seed <seed>
    And the post of town clerk is vacant
    When <weeks> weeks pass
    Then the State has settled <n> budget

    Examples:
      | seed | weeks | n |
      | 1    | 17    | 1 |
      | 2    | 17    | 1 |
      | 3    | 10    | 0 |

  Scenario Outline: A commuter town changes category past 2000 inhabitants
    Given the commuter town of Val-de-Serre with seed <seed>
    And <n> young workers move in
    When 4 weeks pass
    Then the town is a <tier>

    Examples:
      | seed | n   | tier      |
      | 1    | 120 | smallTown |
      | 2    | 0   | village   |

  Scenario Outline: Merging between the rounds decides the election
    Given the commuter town of Val-de-Serre with seed 3 and one-year terms
    When the first round is held
    And the mayor <merges> with the citizens' list
    And 1 weeks pass
    Then the mayor's list <result> the election

    Examples:
      | merges         | result |
      | merges         | wins   |
      | does not merge | loses  |

  Scenario Outline: Opening land for building brings housing prices down
    Given the mid-size town of Sainte-Claire with seed 3
    And the zoning plan is <zoning>
    When the local economy runs for 48 months
    Then the housing price index is <side> <n>

    Examples:
      | zoning | side  | n   |
      | dense  | below | 90  |
      | green  | above | 100 |

  Scenario Outline: A rate rise puts an indebted town on alert
    Given the mid-size town of Sainte-Claire with seed 3
    And the town borrows 12000000 euros at a variable rate
    When the central bank sets its rate at <rate> basis points
    And the local economy runs for 12 months
    Then the finance alert is <alert>

    Examples:
      | rate | alert |
      | 100  | watch |
      | 600  | alert |

  Scenario Outline: The tram drifts when the neighbourhood councils are ignored
    Given the industrial city of Fonderange with seed 3
    And the council votes the tram
    And the neighbourhood councils are <councils>
    When the tram advances for 30 months
    Then the tram is <state>

    Examples:
      | councils  | state    |
      | consulted | running  |
      | ignored   | drifting |

  Scenario Outline: The copper mine closes when its price stays below break-even
    Given the mine town of Cuivreville with seed 3
    When the copper price stays at <price> for 6 months
    Then the mine is <state>

    Examples:
      | price | state  |
      | 50    | closed |
      | 90    | active |

  Scenario Outline: The metropolitan council is paralysed after two weak quarters
    Given the barons' metropolis with seed 3
    And every member town's relation is <relation>
    When two quarters pass
    Then the metropolitan council is <state>

    Examples:
      | relation | state     |
      | -50      | paralysed |
      | 50       | working   |

  Scenario Outline: The transition re-reads the mayor's stance under the regime
    Given the home-front town with seed 1
    And the regime turns authoritarian
    And the mayor chooses to <stance> for 10 months
    When the democratic transition comes
    Then the integrity opinion has <direction>

    Examples:
      | stance       | direction |
      | collaborate  | fallen    |
      | resistInside | risen     |

  Scenario Outline: A mod proposes effects only from the fx vocabulary
    Given a mod whose event has the effect <effect>
    Then the mod is <state>

    Examples:
      | effect                 | state    |
      | ["cash",-5000]         | accepted |
      | ["service","roads",5]  | accepted |
      | ["affair","bribe",9]   | refused  |
      | ["popAbove",10]        | refused  |
