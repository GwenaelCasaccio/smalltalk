"Framework de tests, étape 7 : définitions d'étapes, expressions de Cucumber, scénarios exécutés
 comme des tests (états des étapes, étapes manquantes, ambiguës, en attente, isolation, tags)"
StepDefinitions subclass: XgCartSteps [
  | cart |
  emptyCart [ <given: 'an empty cart'> cart := OrderedCollection new. context at: #cart put: cart ]
  add: n of: fruit [ <when: 'I add {int} {string}'> n timesRepeat: [cart add: fruit] ]
  addOne: fruit [ <when: 'I add a/an {word}'> cart add: fruit ]
  check: n [ <then: 'the cart has {int} item(s)'> (self expect: cart) to haveSize: n ]
  checkTotal: n [ <then: 'the total is {int}'> (self expect: ((self stepsOf: XgPriceSteps) totalOf: cart)) to equal: n ]
  prices: table [ <given: 'the prices:'> (self stepsOf: XgPriceSteps) prices: table hashes ]
  receipt: text [ <then: 'the receipt is:'> (self expect: text) to equal: 'Total: ' , ((self stepsOf: XgPriceSteps) totalOf: cart) printString ]
  later [ <when: 'something not written yet'> self pending ]
  twice [ <given: 'twice'> ]
  explode [ <when: 'it explodes'> ^1 / 0 ]
  leak [ <when: 'I change the system'> Smalltalk at: #XgLeak put: 1 ]
]
StepDefinitions subclass: XgPriceSteps [
  | prices |
  setUp [ prices := Dictionary new. prices at: 'apple' put: 2; at: 'banana' put: 1 ]
  prices: rows [ rows do: [:r | prices at: (r at: 'fruit') put: (r at: 'price') asNumber] ]
  totalOf: aCart [ ^aCart inject: 0 into: [:t :f | t + (prices at: f)] ]
  twiceToo [ <given: 'twice'> ]
]
XgCartSteps given: 'a cart with {int} apple(s)' do: [:steps :n | steps emptyCart. n timesRepeat: [steps context at: #cart]. (steps context at: #cart) addAll: (Array new: n withAll: 'apple')].

Eval [ | src r e o |
  "expressions"
  e := StepExpression on: 'I have {int} cucumber(s) in my {word} for {string}'.
  (e match: 'I have 3 cucumbers in my belly for "lunch"') printNl.
  (e match: 'I have 1 cucumber in my bag for ''tea''') printNl.
  (e match: 'I have -2 cucumbers in my belly for "x"') printNl.
  (e match: 'I have many cucumbers in my belly for "x"') printNl.
  ((StepExpression on: 'it is red/green/blue') match: 'it is green') printNl.
  ((StepExpression on: 'it is red/green/blue') match: 'it is pink') printNl.
  ((StepExpression on: 'say {}!') match: 'say hello world!') printNl.
  ((StepExpression on: 'a \{literal\} \(x\)') match: 'a {literal} (x)') printNl.
  StepParameterType register: (StepParameterType name: 'color' regex: 'red|green' transformer: [:s | s asSymbol]).
  ((StepExpression on: 'a {color} light') match: 'a green light') printNl.
  ((StepExpression on: 'a {color} light') match: 'a blue light') printNl.
  [StepExpression on: 'a {nope}'] on: Error do: [:x | x messageText displayNl].
  "scénarios"
  src := 'Feature: Cart
  Background:
    Given an empty cart

  Scenario: Add items
    When I add 2 "apple"
    And I add an banana
    Then the cart has 3 items
    And the total is 5

  Scenario Outline: Several
    When I add <n> "apple"
    Then the cart has <n> item
    Examples:
      | n |
      | 1 |
      | 2 |

  Scenario: Table and doc string
    Given the prices:
      | fruit | price |
      | apple | 10    |
    When I add 1 "apple"
    Then the receipt is:
      """
      Total: 10
      """

  Scenario: Block step
    Given a cart with 2 apples
    Then the cart has 2 items

  Scenario: Wrong total
    When I add 1 "banana"
    Then the total is 7
    And the cart has 1 item

  Scenario: Missing step
    When I buy 3 "pears" for the party
    Then the cart has 3 items

  @wip
  Scenario: Pending
    When something not written yet

  Scenario: Ambiguous
    Given twice

  Scenario: Error
    When it explodes

  @isolated
  Scenario: Isolated
    When I change the system
    Then the cart has 0 items
'.
  r := FeatureRunner new runSource: src uri: 'cart.feature'.
  r report displayNl.
  (r outcomes collect: [:x | x testName -> x status]) asArray printNl.
  (r outcomeFor: 'Cart>>Several (ligne 16)') details printNl.
  (Smalltalk includesKey: #XgLeak) printNl.
  "tags"
  r := (FeatureRunner new tags: '@wip or @isolated'; yourself) runSource: src uri: 'cart.feature'.
  (r outcomes collect: [:x | x selector]) asArray printNl.
  r := (FeatureRunner new tags: 'not (@wip or @isolated)'; yourself) runSource: src uri: 'cart.feature'.
  r runCount printNl.
  ((TagExpression parse: '@a and not @b') matches: #('@a')) printNl.
  ((TagExpression parse: '@a and not @b') matches: #('@a' '@b')) printNl.
  [TagExpression parse: '@a and'] on: Error do: [:x | x messageText displayNl].
  "suites et motifs"
  ((FeatureRunner new suiteForSource: src uri: 'c.feature') matching: 'Cart>>Add*') size printNl.
  "rien de ces classes dans les tests ordinaires"
  ((TestCase allTestClasses includes: XgCartSteps) or: [TestCase allTestClasses includes: ScenarioTest]) printNl.
  "JUnit"
  ((((FeatureRunner new tags: '@wip'; yourself) runSource: src uri: 'cart.feature') junitXml indexOfSubstring: '<testcase classname="Cart" name="Pending"') > 0) printNl
]
