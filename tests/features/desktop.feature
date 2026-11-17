Feature: Desktop applications
  The desktop runs on an in-memory screen; keys are named like in the menus.

  Background:
    Given a desktop of 110x34

  Scenario: The text editor edits a document
    When I open the application "Editeur de texte"
    Then the active window title contains "Sans titre"
    When I type "Bonjour le monde"
    Then the screen shows "Bonjour le monde"
    And the active window title contains "*"

  Scenario: The workspace prints a result
    When I open the application "Workspace"
    And I type "3 + 4"
    And I press "Ctrl-P"
    Then the screen shows "3 + 4 7"

  Scenario: The launcher lists applications
    When I press "Alt-L"
    Then the screen shows "Lanceur"
    When I press "F4"
    Then there are 0 windows
