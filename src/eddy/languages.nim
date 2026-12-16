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

proc loadJson(path: string, kind: typedesc): kind {.raises: [EddyError].} =
  ## Reports file and JSON errors with the path of the offending definition.
  try:
    result = fromJson(readFile(path), kind)
  except IOError, OSError, ValueError:
    raise newException(EddyError, path & ": " & getCurrentExceptionMsg())

proc loadLanguage*(path: string): Language {.raises: [EddyError].} =
  ## Reads one language without loading the rest of the keyword lists.
  result = loadJson(path, Language)
  if result.name.len == 0 or result.rules.len == 0:
    raise newException(EddyError, path & ": Missing language name or rules.")
  for keywords in result.keywords:
    if keywords.group notin 0 .. 9 or keywords.range.len == 0:
      raise newException(EddyError, path & ": Invalid keyword group.")

proc loadLanguageIndex*(path: string): LanguageIndex
    {.raises: [EddyError].} =
  ## Reads the small file association index separately from the definitions.
  result = loadJson(path, LanguageIndex)
  if result.names.len == 0:
    raise newException(EddyError, path & ": Empty language index.")
