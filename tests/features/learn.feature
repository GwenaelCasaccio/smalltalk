Feature: Apprendre, exercises checked by computer algebra
  An exercise is replayed from its seed; an answer is judged on its value, then its form, then the
  misconception a known wrong answer reveals.

  Background:
    Given the maths knowledge graph

  Scenario: The programme of the last two collège years is loaded
    Then it has at least 50 notions
    And "zero-product" needs "factorisation" and "linear-equation"

  Scenario: An exercise is replayed from its seed
    When I draw the "linear-equation" exercise with seed 42
    Then drawing it again with seed 42 gives the same statement

  Scenario Outline: Answers to "Développer et réduire : 2(x + 1)"
    Given the exercise "2(x + 1)" to expand and reduce
    When I answer "<answer>"
    Then the verdict is <verdict>

    Examples:
      | answer    | verdict    |
      | 2x + 2    | correct    |
      | 2 + 2x    | correct    |
      | 2(x + 1)  | wrongForm  |
      | 2x + 1    | wrong      |
      | 2x +      | unreadable |

  Scenario: A wrong answer names its misconception
    Given the exercise "1/2 + 1/3" to compute
    When I answer "2/5"
    Then the verdict is wrong
    And the misconception is "add-denominators"

  Scenario: A geometry figure keeps its constraints when a point is moved
    Given a triangle ABC with I the midpoint of [BC]
    When I move "C" to 60, 30
    Then "I" is at 85, 55
    And every constraint of the figure holds

  Scenario: An explanation with a wrong calculation is rejected and asked again
    Given the exercise "2(x + 3)" to expand and reduce
    And a model that first explains "2(x + 3) = 2x + 7" then "2(x + 3) = 2x + 6"
    When I ask for an explanation
    Then the explanations are "rejected accepted"
    And the explanation shown computes "2(x + 3) = 2x + 6"

  Scenario: The teacher never gives the solution before an attempt
    Given the exercise "2(x + 3)" to expand and reduce
    And a model that gives the answer away
    When I open the teacher
    And I say "donne-moi la solution"
    Then the teacher answers with "refusal hint"
    When I say "pourquoi ?"
    And I say "et alors ?"
    Then no turn of the teacher gives the answer

  Scenario: A generated 4e test has a fully recomputed answer key
    When I generate a brevet test of level "4e" with seed 11
    Then every answer of its key is recomputed

  Scenario: A free-fall simulation is a question checked with units
    Given a ball dropped from 20 m
    When I answer "2,02 s"
    Then the verdict is correct
    When I answer "2,02"
    Then the verdict is wrongForm
    When I answer "2020 ms"
    Then the verdict is correct
    When I answer "2,02 m"
    Then the misconception is "unit-dimension"

  Scenario: A reaction is balanced with the smallest integers
    Given the reaction "C3H8 + O2 -> CO2 + H2O" to balance
    Then its balance is "C3H8 + 5 O2 → 3 CO2 + 4 H2O"
    When I answer "C3H8 + 5 O2 -> 3 CO2 + 4 H2O"
    Then the verdict is correct
    When I answer "2 10 6 8"
    Then the verdict is wrongForm
    When I answer "C3H8 + O10 -> CO2 + H2O"
    Then the misconception is "balance-subscripts"

  Scenario: A virtual titration is played drop by drop
    Given a virtual titration of 20 mL of hydrochloric acid
    When I pour 10 mL of sodium hydroxide
    Then the indicator is jaune
    When I pour 10 mL of sodium hydroxide
    Then the indicator is vert
    When I pour 5 mL of sodium hydroxide
    Then the indicator is bleu
    And the pH is above 12

  Scenario: A history date is read in the learner's words
    Given the question of the date of "alesia"
    When I answer "52 av. J.-C."
    Then the verdict is correct
    When I answer "52"
    Then the misconception is "bc-sign"
    When I answer "Ier siècle av. J.-C."
    Then the verdict is wrongForm

  Scenario: An essay is corrected with the sources of the corpus
    When my essay says "Le débarquement de Normandie a lieu en 1945. La loi Ferry date de 1882."
    Then it finds 1 wrong date
    And the correction cites the source of "overlord"
    And the correction cites the source of "ferry"

  Scenario: The same chapter yields a path for each audience
    When I build the paths of the chapter "Les fractions" for every profile
    Then there are 4 distinct paths
    And the child path starts with a figure step
    And the adult path starts with a placement step
    And the student path starts with a lesson step

  Scenario: A teacher assigns a notion and sees the group's frequent errors
    Given the group "4e-b" of the teacher "prof" with the learners ada and bob
    When the teacher "prof" assigns "fraction-sum" to the group "4e-b"
    And every learner answers with the misconception "add-denominators"
    Then the teacher "prof" sees the error "add-denominators" for 2 learners
