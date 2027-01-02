Feature: Files through the I/O manager (epic #573)

  Scenario: Copy with a conflict, then undo
    Given a directory "src"
    And a file "src/a.txt" containing "one"
    And a directory "dst"
    And a file "dst/a.txt" containing "old"
    When I evaluate "Cp new from: 'src/a.txt' to: 'dst' onConflict: #rename. Fs read: 'dst/a 2.txt'"
    Then the result is "'one'"
    When I run the command "io undoable"
    Then the result is "'Undo Copy a.txt'"
    When I run the command "io undo"
    Then the file "dst/a 2.txt" does not exist
    And the file "dst/a.txt" contains "old"

  Scenario: Pause, resume and cancel a job
    Given a directory "src"
    And a file "src/a.txt" containing "one"
    And a file "src/b.txt" containing "two"
    And a directory "dst"
    When I evaluate:
      """
      | m j paused slice |
      "the worker has this process's priority: without slices it cannot run between resume: and cancel:"
      slice := Processor timeSlice: 0.
      m := IoManager default.
      j := IoCopyJob from: 'src' to: 'dst'.
      j checkpointHook: [:job :n | n = 1 ifTrue: [job pause]].
      paused := Semaphore new.
      j when: [:event :job | event == #paused ifTrue: [paused signal]].
      m submit: j.
      paused wait.
      m resume: j.
      m cancel: j.
      m waitFor: j.
      Processor timeSlice: slice.
      {j state. Fs exists: 'dst/src'}
      """
    Then the result is "(#cancelled false )"

  Scenario: Trash a file, then undo
    Given a directory "src"
    And a file "src/a.txt" containing "one"
    When I run the command "rm path: 'src/a.txt'"
    Then the file "src/a.txt" does not exist
    When I run the command "io undo"
    Then the file "src/a.txt" contains "one"

  Scenario: Compress a folder, then extract the archive
    Given a directory "src"
    And a file "src/a.txt" containing "one"
    And a directory "out"
    When I run the command "io compress: 'src' to: 'src.zip'"
    Then the file "src.zip" exists
    When I run the command "io extract: 'src.zip' into: 'out'"
    Then the file "out/src/src/a.txt" contains "one"

  Scenario: A hostile archive writes nothing outside its folder
    Given a directory "out"
    When I evaluate "Fs write: 'bad.tar' with: (TarWriter headerFor: '../escaped' type: $0 size: 1 mode: 420 mtime: 0 link: nil) , (TarWriter padded: 'x') , TarWriter end. (IoExtractJob archive: 'bad.tar' into: 'out') runInShell; refusals"
    Then the result is "(('../escaped' 'unsafe name' ) )"
    And the file "escaped" does not exist
