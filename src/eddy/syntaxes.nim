import
  std/[algorithm, strutils, unicode],
  associations, catalogs, highlights, languages, lexers

type
  FileChange* = enum
    Opened, Reloaded, Saved

  Syntax* = object
    ## A manual choice belongs to a document and survives toggling colors.
    index: LanguageIndex
    enabled*: bool
    matches*: seq[string]
    manual*, active*: string
    cache*: Highlights

proc newSyntax*(): Syntax =
  ## Starts in automatic mode with an empty plain text document.
  result.enabled = true
  result.index = catalog()
  result.index.names.sort(
    proc(a, b: string): int =
      ## Sorts the language list by its visible labels.
      cmpIgnoreCase(displayName(a), displayName(b))
  )

proc detected*(syntax: Syntax): string =
  ## Returns the preferred association, or plain text if none matched.
  if syntax.matches.len > 0:
    return syntax.matches[0]

proc language*(syntax: Syntax): string =
  ## Remembers the selected language even when colors are disabled.
  if syntax.manual.len > 0:
    syntax.manual
  else:
    syntax.detected

proc refresh(syntax: var Syntax, text: openArray[Rune], force = false) =
  ## Builds one lexer on demand and drops its cache when turned off.
  let name = if syntax.enabled: syntax.language else: ""
  if not force and syntax.active == name:
    return
  if name.len > 0:
    syntax.cache.reset(compileLexer(definition(name)), text)
  else:
    syntax.cache = Highlights()
  syntax.active = name

proc associate*(
  syntax: var Syntax,
  path, text: string,
  runes: openArray[Rune],
  change: FileChange
) =
  ## Rebuilds tokens on reload while keeping the current language override.
  let stop = text.find('\n')
  syntax.matches = syntax.index.candidates(
    path,
    if stop < 0: text else: text[0 ..< stop]
  )
  if change == Opened:
    syntax.manual = ""
  syntax.refresh(runes, change != Saved)

proc choose*(syntax: var Syntax, id: string, text: openArray[Rune]) =
  ## Uses an explicit language or restores detection with an empty ID.
  syntax.enabled = true
  syntax.manual = id
  syntax.refresh(text)

proc toggle*(syntax: var Syntax, text: openArray[Rune]) =
  ## Restores the previous automatic or manual choice when reenabled.
  syntax.enabled = not syntax.enabled
  syntax.refresh(text)

proc choices*(syntax: Syntax, query: string): seq[string] =
  ## Places matching formats first while allowing any language for any file.
  let needle = query.toLowerAscii()
  template matches(id: string): bool =
    ## Accepts a display label or a language file stem.
    needle in id or needle in displayName(id).toLowerAscii()

  for id in syntax.matches:
    if matches(id):
      result.add(id)
  for id in syntax.index.names:
    if id notin syntax.matches and matches(id):
      result.add(id)

proc edited*(
  syntax: var Syntax,
  text: openArray[Rune],
  selection: HSlice[int, int],
  cursor: int
) =
  ## Derives the exact splice for typing, selection edits and word deletion.
  if syntax.active.len == 0:
    return
  let
    delta = text.len - syntax.cache.tokens.len
    first = min(selection.a, cursor)
    last = max(selection.b, cursor - delta)
  syntax.cache.update(text, first, last, last + delta)

proc restored*(syntax: var Syntax, previous, text: openArray[Rune]) =
  ## Undo and Replace All can restore arbitrary ranges without edit offsets.
  if syntax.active.len == 0:
    return
  var
    first = 0
    oldEnd = previous.len
    newEnd = text.len
  while first < min(oldEnd, newEnd) and previous[first] == text[first]:
    inc first
  while oldEnd > first and newEnd > first and
    previous[oldEnd - 1] == text[newEnd - 1]:
      dec oldEnd
      dec newEnd
  syntax.cache.update(text, first, oldEnd, newEnd)
