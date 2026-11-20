"Caractères de contrôle de Character (cr lf nl newline linefeed tab space null bell backspace
 verticalTab newPage escape delete) et chaînes de String (cr lf newline crlf tab space)"
Eval [
  (#(#null #bell #backspace #tab #lf #nl #newline #linefeed #verticalTab #newPage #cr #escape #space #delete)
    collect: [:s | (Character perform: s) value]) printNl.
  (Character lf == Character nl) printNl.
  (#(#cr #lf #newline #crlf #tab #space) collect: [:s | (String perform: s) asArray collect: [:c | c value]]) printNl.
  (String perform: #crlf) class printNl.
  ('a' , String lf , 'b') lines size printNl.
  ('a' , String lf , 'b') splitLines asArray printNl
]
