import
  std/[random, strutils, unicode],
  ../src/eddy/[catalogs, highlights, lexers]

proc replace(
  cache: var Highlights,
  text: var seq[Rune],
  first, oldEnd: int,
  value: string
) =
  ## Applies the same half-open replacement to the document and its cache.
  let inserted = value.toRunes()
  text = text[0 ..< first] & inserted & text[oldEnd .. ^1]
  cache.update(text, first, oldEnd, first + inserted.len)

block:
  let cpp = compileLexer(definition("cplusplus"))
  echo "Testing local edits in a large document"
  const
    Row = "int x = 0;\n"
    Middle = Row.len * 5000
    Added = "int a;\nint b;\n"
  var
    cache: Highlights
    text = Row.repeat(10000).toRunes()
  cache.reset(cpp, text)
  doAssert cache.scanned == 10001
  cache.replace(text, Middle + 4, Middle + 5, "counter")
  doAssert cache.scanned == 1
  doAssert cache.lineColumn(Middle + 11) == (5001, 12)
  doAssert cache.lineColumn(text.len) == (10001, 1)
  cache.replace(text, Middle, Middle, Added)
  doAssert cache.scanned == 2
  doAssert cache.lineColumn(text.len) == (10003, 1)
  cache.replace(text, Middle, Middle + Added.len, "")
  doAssert cache.scanned == 0
  doAssert cache.lineColumn(text.len) == (10001, 1)

  echo "Testing state propagation and independent documents"
  var
    other: Highlights
    second = "/*\nint\n*/\nint".toRunes()
  other.reset(cpp, second)
  let stop = Middle + "/*int counter = 0;\n".len + 2 * Row.len
  cache.replace(text, Middle, Middle, "/*")
  doAssert cache.scanned == 5001
  doAssert cache.tokens[stop] == Comment
  doAssert other.tokens[3] == Comment
  other.replace(second, 0, 2, "")
  doAssert other.scanned == 3
  doAssert other.tokens[1] == Keyword0
  doAssert cache.tokens[Middle + 2] == Comment
  cache.replace(text, stop, stop, "*/")
  doAssert cache.tokens[stop + 2] == Keyword0
  cache.replace(text, Middle, Middle + 2, "")
  doAssert cache.scanned == 4
  doAssert cache.tokens[Middle] == Keyword0
  doAssert cache.tokens[stop] == Keyword0

  echo "Testing empty lines and replacements at the document boundary"
  cache.replace(text, 0, text.len, "")
  doAssert cache.tokens.len == 0 and cache.lineColumn(0) == (1, 1)
  cache.replace(text, 0, 0, "\n\n")
  doAssert cache.lineColumn(text.len) == (3, 1)
  cache.replace(text, text.len, text.len, "int")
  doAssert cache.scanned == 1 and cache.tokens[^1] == Keyword0
  cache.replace(text, 2, text.len, "")
  doAssert cache.lineColumn(text.len) == (3, 1)

block:
  echo "Testing propagation to the matching Markdown fence"
  const
    Intro = "# Notes\n\n"
    Code = "```nim\n# A\n# B\n````\n"
    Middle = Intro.len + "```nim\n# ".len
  var
    cache: Highlights
    text = (Intro & Code & "# Next\n").toRunes()
  cache.reset(compileLexer(definition("markdown")), text)
  cache.replace(text, Middle, Middle + 1, "C")
  doAssert cache.scanned == 1 and cache.tokens[Middle] == StringLiteral
  cache.replace(text, Intro.len, Intro.len, "`")
  doAssert cache.scanned == 4
  doAssert cache.tokens[Intro.len + Code.len + 1] == Keyword0
  cache.replace(text, Intro.len, Intro.len, "`")
  doAssert cache.tokens[Intro.len + Code.len + 2] == StringLiteral

block:
  echo "Testing incremental depth changes in Nim comments"
  const
    Intro = "let a = 1\n#[ outer\n"
    Body = "inner\n]#\nlet b = 2\n]#\n"
  var
    cache: Highlights
    text = (Intro & Body & "let c = 3").toRunes()
  cache.reset(compileLexer(definition("nim")), text)
  let middle = Intro.len + Body.find("let")
  doAssert cache.tokens[middle] == Keyword0
  cache.replace(text, Intro.len, Intro.len, "#[")
  doAssert cache.tokens[middle + 2] == Comment
  doAssert cache.scanned == 4
  cache.replace(text, middle + 2, middle + 5, "var")
  doAssert cache.scanned == 1
  cache.replace(text, Intro.len, Intro.len + 2, "")
  doAssert cache.tokens[middle] == Keyword0
  doAssert cache.scanned == 4

block:
  echo "Testing incremental highlighting against fresh scans"
  const Fragments = [
    "", "\n", "\n\n", "int", " ", "/*", "*/", "//", "'", "\"",
    "π", "🍎", "\\", "42", "猫\n", "\nreturn ", "<tag>", ">", "\n/*\n",
    "```", "\n~~~\n", "# ", " _", "*", "(", ")", "](", "[", "**",
    "#[", "##[", "]#", "]##", "{.", ".}", "proc", "r\"", "\"\"\""
  ]
  var random = initRand(1701)
  for name in ["cplusplus", "html", "python", "markdown", "diff", "vue", "nim"]:
    let lexer = compileLexer(definition(name))
    var
      cache, fresh: Highlights
      text: seq[Rune]
    cache.reset(lexer, text)
    for i in 0 ..< 1000:
      let
        first = random.rand(text.len)
        stop = first + random.rand(min(text.len - first, 6))
      cache.replace(text, first, stop, random.sample(Fragments))
      fresh.reset(lexer, text)
      doAssert cache.tokens == fresh.tokens
      for j in 0 .. text.len:
        doAssert cache.lineColumn(j) == fresh.lineColumn(j)
