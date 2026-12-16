import
  std/[os, strutils, tables, tempfiles],
  ../src/eddy, ../tools/gen_languages

const Languages = currentSourcePath.parentDir.parentDir / "data" / "languages"

block:
  echo "Testing Crimson Editor file associations and definitions"
  let index = loadLanguageIndex(Languages / "index.json")
  doAssert index.names.len == 195
  doAssert index.extensions.len == 258
  doAssert index.extensions["c++"] == "cplusplus"
  doAssert index.extensions["py"] == "python"
  doAssert index.firstLines.len == 10
  doAssert index.firstLines["G4C"] == "gui4cli"
  doAssert index.pathNames.len == 2
  doAssert index.pathNames["MAKEFILE"] == "makefile"
  for links in [index.extensions, index.firstLines, index.pathNames]:
    for name in links.values:
      doAssert name in index.names
  var
    rules, groups, words: int
  for name in index.names:
    let language = loadLanguage(Languages / name & ".json")
    doAssert language.name == name
    rules += language.rules.len
    groups += language.keywords.len
    for section in language.keywords:
      words += section.words.len
    case name
    of "cplusplus":
      doAssert language.rules["BLOCKCOMMENTON"] == "/*"
      doAssert "#define" in language.keywords[0].words
    of "lingo":
      doAssert language.rules["DELIMITERS"].endsWith("¬")
    of "html":
      doAssert language.keywords[5].range == "RANGE2"
      doAssert "body" in language.keywords[5].words
    of "pod":
      doAssert language.rules["LINECOMMENT"] == "\t"
    else:
      discard
  doAssert (rules, groups, words) == (2378, 1576, 92312)

block:
  echo "Testing conversion of literal rules and ordered keyword sections"
  let
    root = createTempDir("crimson-", "", currentSourcePath.parentDir)
    spec = root / "spec"
    links = root / "link"
    output = root / "output"
    path = output / "sample.json"
  defer:
    removeDir(root)
  createDir(spec)
  createDir(links)
  writeFile(
    spec / "Sample.SPC",
    "\xEF\xBB\xBF$CaseSensitive=No\r\n" &
    "$DELIMITERS=old\r\n$DELIMITERS=a=\\#\t \r\n$DELIMITERS=\r\n" &
    "#$IGNORED=YES\r\n$LINECOMMENT=#"
  )
  writeFile(
    spec / "sample.key",
    "intro\n[Keywords2:Range1:IgnoreCase:NoEmbolden]\n" &
    "#comment\n #if #else\tx x\n[-COMMENT-:GLOBAL]\nignored\n" &
    "[KEYWORDS2:RANGE2]\nπ \" \\"
  )
  writeFile(
    links / "extension.Test",
    "SPECIFICATION:SAMPLE.spc\nKEYWORDS:Sample.KEY"
  )
  let
    index = convert(root, output)
    sample = loadLanguage(path)
    original = readFile(path)
  doAssert index.extensions["test"] == "sample"
  doAssert index == loadLanguageIndex(output / "index.json")
  doAssert sample.rules.len == 3
  doAssert sample.rules["CASESENSITIVE"] == "No"
  doAssert sample.rules["DELIMITERS"] == "a=\\#\t "
  doAssert sample.rules["LINECOMMENT"] == "#"
  doAssert sample.keywords.len == 2
  let
    first = sample.keywords[0]
    second = sample.keywords[1]
  doAssert first.group == 2 and first.range == "RANGE1"
  doAssert first.ignoreCase and first.noEmbolden
  doAssert first.words == @["#if", "#else", "x", "x"]
  doAssert second.group == 2 and second.range == "RANGE2"
  doAssert second.words == @["π", "\"", "\\"]
  discard convert(root, output)
  doAssert readFile(path) == original

  echo "Testing malformed headers, missing pairs and invalid JSON"
  writeFile(spec / "sample.key", "[KEYWORDS0:]")
  doAssertRaises(EddyError):
    discard convert(root, output)
  removeFile(spec / "sample.key")
  doAssertRaises(EddyError):
    discard convert(root, output)
  doAssert readFile(path) == original
  writeFile(path, "{")
  doAssertRaises(EddyError):
    discard loadLanguage(path)
