"Framework de tests, étape 8 : messages d'échec des étapes de la bibliothèque (écran, fichiers,
 évaluation, conteneur) ; le répertoire temporaire d'un scénario est retiré"
Eval [ | r dirs |
  r := FeatureRunner new runSource: 'Feature: Failures
  Scenario: Screen
    Given a desktop of 40x6
    When I open the application "Workspace"
    Then the screen shows "absent"

  Scenario: File
    Given a file "a.txt" containing "x"
    Then the file "a.txt" contains "y"

  Scenario: Evaluation
    When I evaluate "3 + 4"
    Then the result is "8"

  Scenario: Unexpected error
    When I evaluate "nil foo"
    Then the result is "nil"

  Scenario: Missing error
    When I evaluate "3"
    Then an error "boom" is signaled

  Scenario: Window
    Given a desktop
    Then there is 1 window
' uri: 'failures.feature'.
  r report displayNl.
  dirs := (Fs names: '/tmp') select: [:n | n startsWith: 'st-scenario-'].
  dirs printNl
]
