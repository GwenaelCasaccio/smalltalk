"Framework de tests, étape 6 : lecture de Gherkin (anglais) et scénarios à exécuter (pickles)"
Eval [ | src doc f p e nl |
  nl := String with: (Character value: 10).
  src := '# language: en
@shop @web
Feature: Shopping cart
  As a customer
  I want a cart

  Background:
    Given an empty cart

  Scenario: Add one item
    When I add "apple" to the cart
    Then the cart has 1 item

  @slow
  Scenario Outline: Add several items
    When I add <n> "<fruit>"
    Then the cart has <n> items
    And the total is <total>

    @prices
    Examples: cheap
      | n | fruit  | total |
      | 2 | apple  | 4     |
      | 3 | banana | 3     |

  Rule: Discounts
    Background:
      Given a discount of 10

    Example: Discount applies
      Given the following prices:
        | fruit | price |
        | apple | 2     |
        | pipe \| a \\ b | 1 |
      When I check out
      Then I get the receipt:
        """text
        Total: 1.80
          (with \"\"\"discount\"\"\")
        """
      * nothing else
      But no error
'.
  doc := GherkinParser parse: src uri: 'cart.feature'.
  f := doc feature.
  f name printNl. f description printNl. f tags printNl. f language printNl.
  f background steps printNl.
  (f children collect: [:c | c keyword -> c name]) asArray printNl.
  (f scenarios first steps collect: [:s | s keywordType]) asArray printNl.
  e := (f scenarios at: 2) examples first.
  e name printNl. e tags printNl. e table header printNl. e table rows printNl. e table hashes first printNl.
  p := f rules first scenarios first steps first argument.
  p raw printNl. p rowsHash printNl.
  p := (f rules first scenarios first steps at: 3) argument.
  p content displayNl. p mediaType printNl.
  "pickles : contexte compris, plans dépliés"
  doc pickles do: [:k |
    (k name , ' ' , k tags printString , ' ' , k location) displayNl.
    k steps do: [:s | ('  ' , s keyword , ' ' , s text) displayNl]].
  (doc pickles at: 2) steps first argument printNl.
  ((doc pickles at: 4) steps at: 3) argument raw printNl.
  "erreurs"
  #('Scenario: x' 'Feature: a
  Scenario: s
    Given x
  Examples:
    | a |' 'Feature: a
  Scenario Outline: s
    Given <a>' 'Feature: a
  Scenario: s
    Given t
      | a | b |
      | c |' 'Feature: a
  Scenario: s
    Given t
      """
      jamais fermé' 'Feature: a
Feature: b' '# language: fr
Fonctionnalité: x' 'Feature: a
  Scenario: s
    Given x
  Background:
    Given y' 'Feature: a
  Bonjour: x
  Scenario: s' 'Feature: a
  Scenario: s
    @t
    Given x') do: [:s |
      ([GherkinParser parse: s. 'accepté'] on: GherkinError do: [:x | x messageText]) displayNl].
  "vide"
  (GherkinParser parse: '# rien') pickles printNl
]
