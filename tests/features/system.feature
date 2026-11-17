Feature: Files, code and containers

  Scenario: Files are written in the scenario directory
    Given a file "notes.txt" containing:
      """
      première ligne
      seconde ligne
      """
    When I run the command "cat file: 'notes.txt'"
    Then the output contains "seconde ligne"
    And the file "notes.txt" exists
    And the file "absent.txt" does not exist

  Scenario: Evaluating code
    When I evaluate:
      """
      | s |
      s := OrderedCollection new.
      s add: 3; add: 4.
      s inject: 0 into: [:a :b | a + b]
      """
    Then the result is "7"

  Scenario: Errors are reported
    When I evaluate "1 / 0"
    Then an error "division by zero" is signaled

  Scenario: The transcript is captured
    When I evaluate "Transcript show: 'hello'. 42"
    Then the output contains "hello"
    And the result is "42"

  Scenario: A container keeps its changes
    Given a container
    When I evaluate in the container "Smalltalk at: #FeatureLeak put: 3. (Smalltalk at: #FeatureLeak) + 1"
    Then the container answers "4"
    And the host has no global "FeatureLeak"
    When I evaluate in the container "1 / 0"
    Then the container reports "division by zero"
