import std/unicode

type
  Token* = enum
    Plain, Number, StringLiteral, Comment, Variable, Symbol, Highlight, Shadow,
    Keyword0, Keyword1, Keyword2, Keyword3, Keyword4, Keyword5, Keyword6,
    Keyword7, Keyword8, Keyword9

proc byte*(rune: Rune): char {.inline.} =
  ## Keeps non-Latin characters out of single-byte punctuation sets.
  if rune.int in 0 .. 255:
    char(rune.int)
  else:
    '\0'
