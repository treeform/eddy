import
  std/[os, tables, unicode],
  ../src/eddy/[languages, lexers]

const Data = currentSourcePath.parentDir.parentDir / "data"

proc load(name: string, folder = "languages"): Lexer =
  ## Compiles a shipped definition for a small example.
  compileLexer(loadLanguage(Data / folder / name & ".json"))

proc expect(
  lexer: Lexer,
  state: var LexState,
  parts: openArray[(string, Token)]
) =
  ## Checks every rune on the line, including delimiters and spaces.
  var
    line: seq[Rune]
    expected, actual: seq[Token]
  for part in parts:
    for rune in part[0].toRunes():
      line.add(rune)
      expected.add(part[1])
  lexer.scanLine(line, state, actual)
  doAssert actual == expected, $line & " produced " & $actual

block:
  echo "Testing independent lexer checkpoints and Unicode positions"
  let lexer = load("cplusplus")
  var first, second: LexState
  lexer.expect(first, [
    ("#include", Keyword0), (" ", Plain), ("\"a\\\"//b\"", StringLiteral),
    (" ", Plain), ("/* π", Comment)
  ])
  let saved = first
  lexer.expect(second, [
    ("int", Keyword0), (" intπ ", Plain), ("=", Symbol), (" ", Plain),
    ("0X2e", Number), ("+", Symbol), ("3.25e-10", Number), (";", Symbol),
    (" ", Plain), ("// /*", Comment)
  ])
  doAssert saved != second
  lexer.expect(first, [])
  doAssert first == saved
  lexer.expect(first, [("🙂 */", Comment), (" ", Plain), ("if", Keyword0)])
  doAssert first == second
  first = saved
  lexer.expect(first, [("return", Comment)])
  lexer.expect(second, [("return", Keyword0), (" IF", Plain)])
  lexer.expect(second, [("\"unfinished", StringLiteral)])
  doAssert second == default(LexState)

block:
  echo "Testing long delimiters, string continuation and numeric suffixes"
  let
    nim = load("nim", "extra")
    python = load("python")
  var state: LexState
  nim.expect(state, [
    ("let", Keyword0), (" x ", Plain), ("=", Symbol), (" ", Plain),
    ("1.0'f", Number), (" ", Plain), ("0xFF'u8", Number), (" ", Plain),
    ("##[ doc", Comment)
  ])
  nim.expect(state, [("]# stays in comment", Comment)])
  nim.expect(state, [
    ("]##", Comment), (" ", Plain), ("\"\"\"abc", StringLiteral)
  ])
  nim.expect(state, [
    ("# \" \"\"\"", StringLiteral), (" ", Plain), ("# note", Comment)
  ])
  doAssert state == default(LexState)
  load("json", "extra").expect(state, [
    ("[", Symbol), ("-12.4E-6", Number), (",", Symbol), ("true", Keyword0),
    ("]", Symbol)
  ])
  python.expect(state, [("'line", StringLiteral)])
  python.expect(state, [
    ("# two'", StringLiteral), (" ", Plain), ("if", Keyword0)
  ])

block:
  echo "Testing Crimson ranges, variables and comment markers"
  var state: LexState
  let
    html = load("html")
    php = load("php")
    bash = load("bash")
    xml = load("xml")
  load("apache-conf").expect(state, [
    ("<", Symbol), ("VirtualHost", Keyword6), (">", Symbol)
  ])
  html.expect(state, [
    ("body ", Plain), ("<", Symbol), ("BODY", Keyword5), (" ", Plain)
  ])
  html.expect(state, [
    ("\"x>y\"", StringLiteral), (">", Symbol), ("body ", Plain),
    ("<!--abc-->", Comment), ("&amp", Keyword8), (";", Symbol)
  ])
  php.expect(state, [
    ("//", Symbol), (" ", Plain), ("<?", Symbol), (" ", Plain),
    ("echo", Keyword0), (" ", Plain), ("// ?>", Comment)
  ])
  php.expect(state, [("?>", Symbol)])
  bash.expect(state, [
    ("echo", Keyword0), (" ", Plain), ("\"Hi ", StringLiteral),
    ("${USER}", Variable), (" \\$x ", StringLiteral), ("$#", Variable),
    ("\"", StringLiteral)
  ])
  xml.expect(state, [
    ("<?xml?>", Highlight), ("<item>", Shadow), ("text", Plain),
    ("</item>", Shadow)
  ])
  doAssert state == default(LexState)

block:
  echo "Testing ordered keywords, case modes and first-column comments"
  let lexer = compileLexer(Language(
    rules: {
      "LINECOMMENTONFIRSTPOSITION": "*",
      "LINECOMMENT": "REM"
    }.toOrderedTable(),
    keywords: @[
      KeywordGroup(group: 3, range: "GLOBAL", words: @["test"]),
      KeywordGroup(group: 9, range: "GLOBAL", words: @["test"]),
      KeywordGroup(
        group: 5,
        range: "GLOBAL",
        words: @["TEST", "Écho"],
        ignoreCase: true
      )
    ]
  ))
  var state: LexState
  lexer.expect(state, [("* test", Comment)])
  lexer.expect(state, [
    (" ", Plain), ("*", Symbol), (" remember ", Plain), ("test", Keyword3),
    (" ", Plain), ("Test", Keyword5), (" ", Plain), ("écho", Keyword5),
    (" ", Plain), ("rem test", Comment)
  ])

block:
  echo "Testing every shipped lexer with punctuation and Unicode"
  let
    index = loadLanguageIndex(Data / "languages" / "index.json")
    line = "\tAπ猫🙂 B-17!#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".toRunes()
  var tokens = newSeq[Token](line.len)
  for name in index.names:
    let lexer = load(name)
    var state: LexState
    lexer.scanLine(line, state, tokens)
    lexer.scanLine(line, state, tokens)
    doAssert tokens.len == line.len
