import
  std/[algorithm, os],
  documents, languages

const
  Data = currentSourcePath.parentDir.parentDir.parentDir / "data"
  Index = Data / "languages" / "index.json"
  IndexJson = staticRead(Index)
  Definitions = block:
    var
      paths: seq[string]
      files: seq[tuple[name, json: string]]
    for folder in ["languages", "extra"]:
      for kind, path in walkDir(Data / folder):
        if kind == pcFile and path != Index and path.splitFile.ext == ".json":
          paths.add(path)
    paths.sort()
    for path in paths:
      files.add((path.splitFile.name, staticRead(path)))
    files

proc catalog*(): LanguageIndex =
  ## Loads associations without parsing any keyword lists.
  result = parseLanguageIndex(IndexJson, "index.json")
  result.names.setLen(0)
  for i in 0 ..< Definitions.len:
    result.names.add(Definitions[i].name)

proc definition*(id: string): Language {.raises: [EddyError].} =
  ## Reads only the selected language from Eddy's bundled data.
  for i in 0 ..< Definitions.len:
    if Definitions[i].name == id:
      return parseLanguage(Definitions[i].json, id & ".json")
  raise newException(EddyError, "Unknown language: " & id)
