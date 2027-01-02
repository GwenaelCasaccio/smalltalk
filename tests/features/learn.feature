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
