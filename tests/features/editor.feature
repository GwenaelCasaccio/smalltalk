Feature: Text editor
  The text editor of the desktop, driven by named keys.

  Background:
    Given a desktop of 100x30
    And I open the application "Editeur de texte"

  Scenario: Undo and redo the typing
    When I type "hello"
    And I press "Ctrl-Z"
    Then the screen does not show "hello"
    When I press "Ctrl-Y"
    Then the screen shows "hello"

  Scenario: Find a word
    When I type "un deux trois"
    And I press "Ctrl-F"
    And I type "deux"
    Then the screen shows "deux"
    When I press "Escape"
    Then the active window title contains "Sans titre"

  Scenario Outline: Typed text is shown, accents included
    When I type "<text>"
    Then the screen shows "<shown>"

    Examples:
      | text      | shown     |
      | abc       | abc       |
      | é et à    | é et à    |
