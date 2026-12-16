import
  std/tables,
  jsony,
  documents

type
  KeywordGroup* = object
    ## Groups retain their color number and the range in which they match.
    group*: int
    range*: string
    ignoreCase*, noEmbolden*: bool
    words*: seq[string]

  Language* = object
    ## Rule names are Crimson directives without the leading dollar sign.
    name*: string
    rules*: OrderedTable[string, string]
    keywords*: seq[KeywordGroup]

  LanguageIndex* = object
    ## Detect by extension, then by a substring of the first line or path.
    names*: seq[string]
    extensions*, firstLines*, pathNames*: OrderedTable[string, string]

proc readJson(path: string): string {.raises: [EddyError].} =
  ## Adds the filename to errors while reading external definitions.
  try:
    result = readFile(path)
  except IOError, OSError:
    raise newException(EddyError, path & ": " & getCurrentExceptionMsg())

proc parseLanguage*(json, path: string): Language {.raises: [EddyError].} =
  ## Decodes the same rules from disk or the standalone binary.
  try:
    result = fromJson(json, Language)
  except ValueError:
    raise newException(EddyError, path & ": " & getCurrentExceptionMsg())
  if result.name.len == 0 or result.rules.len == 0:
    raise newException(EddyError, path & ": Missing language name or rules.")
  for keywords in result.keywords:
    if keywords.group notin 0 .. 9 or keywords.range.len == 0:
      raise newException(EddyError, path & ": Invalid keyword group.")

proc parseLanguageIndex*(json, path: string): LanguageIndex
    {.raises: [EddyError].} =
  ## Decodes the file association index separately from the definitions.
  try:
    result = fromJson(json, LanguageIndex)
  except ValueError:
    raise newException(EddyError, path & ": " & getCurrentExceptionMsg())
  if result.names.len == 0:
    raise newException(EddyError, path & ": Empty language index.")

proc loadLanguage*(path: string): Language {.raises: [EddyError].} =
  ## Reads one language without loading the rest of the keyword lists.
  parseLanguage(readJson(path), path)

proc loadLanguageIndex*(path: string): LanguageIndex
    {.raises: [EddyError].} =
  ## Reads only the file association index.
  parseLanguageIndex(readJson(path), path)
