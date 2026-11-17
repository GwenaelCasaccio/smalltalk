Feature: Calendar dates
  Dates are days since 1970-01-01 in the proleptic Gregorian calendar.

  Scenario: Adding days crosses months and years
    Given the date 2026-12-30
    When I add 3 days
    Then the date is 2027-01-02
    And it is a saturday

  Scenario Outline: Adding months keeps the day in the month
    Given the date <start>
    When I add <n> months
    Then the date is <end>

    Examples:
      | start      | n  | end        |
      | 2026-01-31 | 1  | 2026-02-28 |
      | 2024-01-31 | 1  | 2024-02-29 |
      | 2026-01-31 | 13 | 2027-02-28 |
      | 2026-03-31 | -1 | 2026-02-28 |

  Scenario: Reading dates
    Then these texts are read as:
      | text        | date       |
      | 2024-02-29  | 2024-02-29 |
      | 2023-02-29  | none       |
      | 2026-13-01  | none       |
      | abc         | none       |
