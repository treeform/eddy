import
  std/[os, strutils, tables, unicode],
  ../src/eddy/[catalogs, languages, lexers]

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
  echo "Testing the complete Nim 2.2 and 2.4 reserved word set"
  const Reserved = """addr and as asm bind block break case cast concept const
    continue converter defer discard distinct div do elif else end enum except
    export finally for from func if import in include interface is isnot
    iterator let macro method mixin mod nil not notin object of or out proc ptr
    raise ref return shl shr static template try tuple type using var when while
    xor yield"""
  let
    language = definition("nim")
    nim = compileLexer(language)
    words = strutils.splitWhitespace(Reserved)
  var state: LexState
  doAssert words.len == 66
  doAssert language.keywords[0].words == words
  for word in words:
    nim.expect(state, [
      (word, Keyword0),
      (" " & word.capitalizeAscii() & " " & word & "π", Plain)
    ])
    nim.expect(state, [("`" & word & "`", Symbol)])
  nim.expect(state, [("with without Proc iffy _if if_ i__f objectId", Plain)])
  nim.expect(state, [
    ("pROC", Keyword0), (" ", Plain), ("not_in", Keyword0), (" ", Plain),
    ("isNot", Keyword0), (" ", Plain), ("open_array", Keyword1), (" ", Plain),
    ("is_main_module", Keyword2), (" ", Plain), ("do_assert", Keyword2)
  ])
  nim.expect(state, [
    ("`'kg`", Symbol), (" ", Plain), ("string", Keyword1), (" ", Plain),
    ("# type proc", Comment)
  ])

block:
  echo "Testing the Nifty thread keyword and pragma"
  var state: LexState
  compileLexer(definition("nifty")).expect(state, [
    ("thread", Keyword0), (" threadCount ", Plain), ("{.", Symbol),
    ("thread", Keyword3), (".}", Symbol)
  ])
  compileLexer(definition("nim")).expect(state, [("thread", Plain)])

block:
  echo "Testing Nim builtins and scoped pragmas"
  let
    language = definition("nim")
    nim = compileLexer(language)
  var state: LexState
  for group in language.keywords:
    if group.range == "RANGE1":
      nim.expect(state, [("{.", Symbol)])
    for word in group.words:
      nim.expect(state, [(word, Token(Keyword0.ord + group.group))])
    if group.range == "RANGE1":
      nim.expect(state, [(".}", Symbol)])
    doAssert state == default(LexState)
  nim.expect(state, [
    ("SomeInteger", Keyword1), (" ", Plain), ("lent", Keyword1),
    (" ", Plain), ("csize_t", Keyword1), (" ", Plain), ("nimvm", Keyword2),
    (" ", Plain), ("newSeqOfCap", Keyword2), (" inline raises error ", Plain),
    ("{.", Symbol), ("no_side_effect", Keyword3), (",", Symbol)
  ])
  nim.expect(state, [
    ("  ", Plain), ("raises", Keyword3), (":", Symbol), (" ", Plain),
    ("[", Symbol), ("IOError", Keyword1), ("],", Symbol), (" ", Plain),
    ("inline", Keyword3), (".}", Symbol), (" inline", Plain)
  ])
  doAssert state == default(LexState)
  nim.expect(state, [
    ("{.", Symbol), ("checks", Keyword3), (":", Symbol), (" ", Plain),
    ("off", Keyword2), ("}", Symbol), (" checks", Plain)
  ])
  nim.expect(state, [("{..}", Symbol), (" error", Plain)])
  doAssert state == default(LexState)

block:
  echo "Testing Nim strings, numeric separators, bases and suffixes"
  let nim = compileLexer(definition("nim"))
  var state: LexState
  for literal in [
    "1_000.2_5e-1_0'f", "-128'i8", "0b1010_0001'u8", "0o755", "0XFE_DC",
    "0B10u32", "42u8", "0.5f32", "1e9", "5'kg"
  ]:
    nim.expect(state, [(literal, Number), (" ", Plain), ("let", Keyword0)])
  nim.expect(state, [
    ("x", Plain), ("-", Symbol), ("1", Number), ("..", Symbol), ("3", Number)
  ])
  nim.expect(state, [
    ("r\"C:\\\"", StringLiteral), (" ", Plain), ("# note", Comment)
  ])
  nim.expect(state, [
    ("re", Plain), ("\"a\\\"", StringLiteral), (" ", Plain), ("and", Keyword0)
  ])
  nim.expect(state, [
    ("R\"a\"\"b\"", StringLiteral), (" ", Plain), ("'\"'", StringLiteral),
    (" ", Plain), ("\"a\\\"#b\"", StringLiteral)
  ])
  nim.expect(state, [("\"\"\"path", StringLiteral)])
  nim.expect(state, [
    ("\\\"\"\"", StringLiteral), (" ", Plain), ("return", Keyword0)
  ])
  nim.expect(state, [
    ("\"\"\"\"quoted\"\"\"\"", StringLiteral), (" ", Plain), ("# doc", Comment)
  ])
  doAssert state == default(LexState)

block:
  echo "Testing independent checkpoints for nested Nim comments"
  let nim = compileLexer(definition("nim"))
  for (opening, closing) in [("#[", "]#"), ("##[", "]##")]:
    var state: LexState
    nim.expect(state, [(opening & " outer", Comment)])
    let outer = state
    nim.expect(state, [(opening & " inner", Comment)])
    doAssert state != outer
    var copy = state
    nim.expect(state, [(closing & " let", Comment)])
    doAssert state == outer
    nim.expect(state, [(closing, Comment), (" ", Plain), ("let", Keyword0)])
    doAssert state == default(LexState)
    nim.expect(copy, [(closing & " var", Comment)])
    doAssert copy == outer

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
  echo "Testing modern language keywords and variables"
  for (name, word, kind) in [
    ("rust", "fn", Keyword0), ("zig", "@import", Keyword2),
    ("swift", "#if", Keyword0), ("powershell", "Get-ChildItem", Keyword2),
    ("dart", "@override", Keyword2), ("elixir", ":ok", Variable),
    ("julia", "Int64", Keyword1), ("scala", "given", Keyword0),
    ("groovy", "def", Keyword0), ("cmake", "ADD_EXECUTABLE", Keyword0),
    ("dockerfile", "from", Keyword0), ("nix", "builtins", Keyword2),
    ("graphql", "query", Keyword0), ("protobuf", "message", Keyword0),
    ("terraform", "resource", Keyword0), ("glsl", "#version", Keyword0),
    ("wgsl", "@vertex", Keyword0)
  ]:
    var state: LexState
    load(name, "extra").expect(state, [(word, kind)])
    doAssert state == default(LexState)
  var state: LexState
  let go = load("go", "extra")
  go.expect(state, [("func", Keyword0), (" ", Plain), ("`raw", StringLiteral)])
  go.expect(state, [("//`", StringLiteral), (" ", Plain), ("//", Comment)])
  load("rust", "extra").expect(state, [
    ("&'", Symbol), ("a ", Plain), ("str", Keyword1)
  ])
  load("kotlin", "extra").expect(state, [
    ("val", Keyword0), (" ", Plain), ("\"", StringLiteral), ("$name", Variable),
    ("\"", StringLiteral)
  ])
  load("graphql", "extra").expect(state, [
    ("$id", Variable), (" ", Plain), ("@skip", Keyword3)
  ])

block:
  echo "Testing template regions and CSS preprocessors"
  var state: LexState
  for name in ["vue", "svelte"]:
    let lexer = load(name, "extra")
    lexer.expect(state, [("<!-- <script> -->", Comment)])
    lexer.expect(state, [("<script>", Symbol)])
    lexer.expect(state, [
      ("const", Keyword0), (" a ", Plain), ("=", Symbol), (" b ", Plain),
      ("<", Symbol), (" c ", Plain), ("// test", Comment)
    ])
    lexer.expect(state, [("</script>", Symbol)])
    doAssert state == default(LexState)
  load("vue", "extra").expect(state, [
    ("<", Symbol), ("template", Keyword5), (" ", Plain), ("v-if", Keyword0),
    ("=", Symbol), ("\"ok\"", StringLiteral), (">", Symbol)
  ])
  load("svelte", "extra").expect(state, [
    ("{", Symbol), ("#if", Keyword0), (" ok", Plain), ("}", Symbol)
  ])
  for (name, rule, variable) in [
    ("scss", "@mixin", "$brand"), ("less", "@media", "@brand")
  ]:
    let lexer = load(name, "extra")
    lexer.expect(state, [(rule, Keyword0), (" ", Plain), (variable, Variable)])
    lexer.expect(state, [("color", Keyword6), (":", Symbol), ("#abc", Number)])

block:
  echo "Testing Markdown blocks, spans, links and independent fences"
  let md = load("markdown", "extra")
  var state, other: LexState
  md.expect(state, [("## Notes", Keyword0)])
  md.expect(state, [("#tag isn't a heading", Plain)])
  md.expect(state, [("> Quoted", Comment)])
  md.expect(state, [
    ("(", Plain), ("_italic_", Keyword4), ("). café_au_lait", Plain)
  ])
  md.expect(state, [
    ("-", Highlight), (" ", Plain), ("**bold**", Highlight), (" and ", Plain),
    ("_italic_", Keyword4), (" in ", Plain), ("`a*b`", StringLiteral)
  ])
  md.expect(state, [
    ("12.", Highlight), (" ", Plain), ("[猫]", Keyword2),
    ("(a(b).md)", Keyword1), (" a_b_c \\*text* ", Plain), ("~~old~~", Shadow)
  ])
  md.expect(state, [("```inline```", StringLiteral)])
  md.expect(state, [("````nim", Keyword1)])
  let saved = state
  md.expect(other, [("~~~js", Keyword1)])
  doAssert other != saved
  md.expect(state, [])
  md.expect(state, [("   ", StringLiteral)])
  md.expect(state, [("```", StringLiteral)])
  md.expect(state, [("~~~~", StringLiteral)])
  md.expect(state, [("```` trailing text", StringLiteral)])
  md.expect(state, [("# Still code", StringLiteral)])
  doAssert state == saved
  md.expect(state, [("  `````  ", Keyword1)])
  doAssert state == default(LexState)
  md.expect(other, [("~~~", Keyword1)])
  doAssert other == state

block:
  echo "Testing MDX, reStructuredText and diff prefixes"
  let
    mdx = load("markdown-mdx", "extra")
    rst = load("restructuredtext", "extra")
    diff = load("diff", "extra")
  var state: LexState
  mdx.expect(state, [("import Chart from './chart'", Keyword0)])
  mdx.expect(state, [("<Chart />", Keyword5)])
  mdx.expect(state, [("```", Keyword1)])
  mdx.expect(state, [("<Chart />", StringLiteral)])
  mdx.expect(state, [("```", Keyword1)])
  rst.expect(state, [("========", Keyword0)])
  rst.expect(state, [(".. code-block:: nim", Keyword0)])
  rst.expect(state, [("Use ", Plain), ("``nim``", StringLiteral)])
  diff.expect(state, [("--- a/file", Keyword2)])
  diff.expect(state, [("+++ b/file", Keyword2)])
  diff.expect(state, [("@@ -1 +1 @@", Keyword0)])
  diff.expect(state, [("-old", Keyword4)])
  diff.expect(state, [("+new", Keyword7)])
  diff.expect(state, [(" +context", Plain)])

block:
  echo "Testing every shipped lexer with punctuation and Unicode"
  let
    index = catalog()
    line = "\tAπ猫🙂 B-17!#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".toRunes()
  var tokens = newSeq[Token](line.len)
  for name in index.names:
    let
      language = definition(name)
      lexer = compileLexer(language)
    doAssert language.name == name
    var state: LexState
    lexer.scanLine(line, state, tokens)
    lexer.scanLine(line, state, tokens)
    doAssert tokens.len == line.len
