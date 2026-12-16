import
  std/[algorithm, json, os, strutils, tables],
  jsony,
  ../src/eddy/[documents, languages]

from std/unicode import Rune, add, validateUtf8

proc readSource(path: string): string =
  ## Accepts UTF-8 with or without a BOM and the older Latin-1 definitions.
  let bytes = readFile(path)
  if '\0' in bytes:
    raise newException(EddyError, path & ": Expected a text file.")
  if bytes.validateUtf8() == -1:
    result = bytes
    result.removePrefix("\xEF\xBB\xBF")
  else:
    for c in bytes:
      result.add(Rune(c.ord))

proc assignments(path: string, separator: char): OrderedTable[string, string] =
  ## Splits at the first separator and keeps values literal, including tabs.
  let start = if separator == '=': 1 else: 0
  for line in readSource(path).splitLines():
    if start == 1 and not line.startsWith('$'):
      continue
    let i = line.find(separator)
    if i > start and i < line.high:
      let key = line[start ..< i].toUpperAscii()
      result[key] = line[i + 1 .. ^1]

proc readKeywords(path: string): seq[KeywordGroup] =
  ## Keeps repeated groups in order since the first matching word wins.
  var
    active = false
    number = 0
  for line in readSource(path).splitLines():
    inc number
    if line.len == 0 or line[0] == '#':
      continue
    if line[0] == '[':
      let header = line.toUpperAscii()
      if header.startsWith("[-COMMENT") or header.startsWith("[#COMMENT"):
        active = false
        continue
      if header.startsWith("[KEYWORDS"):
        let stop = header.find(']')
        if stop < 12 or header[9] notin Digits or header[10] != ':' or
          header[11] in {':', ',', ' ', '\t'}:
            raise newException(
              EddyError,
              path & ":" & $number & ": Invalid keyword header " & line
            )
        result.add KeywordGroup(
          group: ord(header[9]) - ord('0'),
          range: header[11 ..< stop].split({':', ',', ' ', '\t'}, 1)[0],
          ignoreCase: "IGNORECASE" in header,
          noEmbolden: "NOEMBOLDEN" in header
        )
        active = true
        continue
    if active:
      for word in line.splitWhitespace():
        result[^1].words.add(word)

proc files(directory: string): seq[string] =
  ## Reads a single directory in a reproducible order.
  for kind, path in walkDir(directory, checkDir = true):
    if kind == pcFile:
      result.add(path)
  result.sort()

proc readLinks(index: var LanguageIndex, directory: string) =
  ## Resolves link targets by name without following paths from link files.
  if not dirExists(directory):
    return
  for path in files(directory):
    let
      file = path.extractFilename().toLowerAscii()
      parts = file.split('.', 1)
    if parts.len != 2 or parts[0] notin ["extension", "firstline", "pathname"]:
      continue
    let
      link = assignments(path, ':')
      spec = link.getOrDefault("LANGSPEC", link.getOrDefault("SPECIFICATION"))
      keys = link.getOrDefault("KEYWORDS")
      pattern = link.getOrDefault("CONTAINS")
    var name = spec.toLowerAscii()
    name.removeSuffix(".spc")
    if spec.toLowerAscii() != name & ".spc" or
      keys.toLowerAscii() != name & ".key":
        raise newException(EddyError, path & ": Expected a .spc and .key pair.")
    # The original firstline.gui4cli refers to the old G4C filenames.
    if file == "firstline.gui4cli" and name == "g4c" and name notin index.names:
      name = "gui4cli"
    if name notin index.names:
      raise newException(EddyError, path & ": Unknown language " & name)
    if parts[0] != "extension" and pattern.len == 0:
      raise newException(EddyError, path & ": Missing CONTAINS pattern.")
    case parts[0]
    of "extension":
      index.extensions[parts[1]] = name
    of "firstline":
      index.firstLines[pattern] = name
    of "pathname":
      index.pathNames[pattern] = name
    else:
      discard

proc formatLanguage(language: Language): string =
  ## Wraps long keyword lists while leaving the individual words searchable.
  let rules = pretty(%language.rules).replace("\n", "\n  ")
  result = "{\n  \"name\": " & language.name.toJson() & ",\n"
  result.add("  \"rules\": " & rules & ",\n  \"keywords\": [")
  for i, section in language.keywords:
    if i > 0:
      result.add(",")
    result.add("\n    {\"group\": " & $section.group)
    result.add(", \"range\": " & section.range.toJson())
    if section.ignoreCase:
      result.add(", \"ignoreCase\": true")
    if section.noEmbolden:
      result.add(", \"noEmbolden\": true")
    result.add(", \"words\": [")
    var column = 0
    for j, word in section.words:
      let token = word.toJson()
      if j > 0:
        result.add(",")
      if j == 0 or column + token.len + 3 > 80:
        result.add("\n      ")
        column = 6
      else:
        result.add(" ")
        column += 2
      result.add(token)
      column += token.len
    if section.words.len > 0:
      result.add("\n    ")
    result.add("]}")
  result.add("\n  ]\n}\n")

proc convert*(source, destination: string): LanguageIndex =
  ## Accepts a Crimson checkout, runtime directory or standalone spec folder.
  let
    runtime =
      if dirExists(source / "runtime" / "spec"):
        source / "runtime"
      else:
        source
    directory = if dirExists(runtime / "spec"): runtime / "spec" else: runtime
  var
    specs, keys: Table[string, string]
    definitions: seq[Language]
  for path in files(directory):
    let (_, name, ext) = splitFile(path.toLowerAscii())
    case ext
    of ".spc":
      if name == "index" or name in specs:
        raise newException(EddyError, path & ": Duplicate or reserved name.")
      specs[name] = path
      result.names.add(name)
    of ".key":
      if name in keys:
        raise newException(EddyError, path & ": Duplicate keyword file.")
      keys[name] = path
    else:
      discard
  if specs.len == 0:
    raise newException(EddyError, "No .spc files found in " & directory)
  for name in keys.keys:
    if name notin specs:
      raise newException(EddyError, keys[name] & ": Missing .spc file.")
  result.names.sort()
  for name in result.names:
    if name notin keys:
      raise newException(EddyError, specs[name] & ": Missing .key file.")
    let language = Language(
      name: name,
      rules: assignments(specs[name], '='),
      keywords: readKeywords(keys[name])
    )
    if language.rules.len == 0:
      raise newException(EddyError, specs[name] & ": Missing language rules.")
    definitions.add(language)
  result.readLinks(runtime / "link")
  createDir(destination)
  for language in definitions:
    writeFile(destination / language.name & ".json", formatLanguage(language))
  writeFile(destination / "index.json", pretty(%result) & "\n")

when isMainModule:
  if paramCount() notin 1 .. 2:
    quit("Usage: gen_languages <CrimsonEditor directory> [output]", 1)
  let
    source = paramStr(1)
    destination = if paramCount() == 2: paramStr(2) else: "data/languages"
  try:
    let index = convert(source, destination)
    echo "Wrote ", index.names.len, " languages and ", index.extensions.len,
      " extensions to ", destination
  except EddyError, IOError, OSError:
    quit(getCurrentExceptionMsg(), 1)
