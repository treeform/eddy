import
  std/[typetraits, unicode],
  lexers

const LF = Rune(10)

type
  Line = object
    first: int
    state: LexState

  Highlights* = object
    ## Each document owns its checkpoints and one color index per rune.
    lexer: Lexer
    lines: seq[Line]
    tokens*: seq[Token]
    scanned*: int

proc lineAt(cache: Highlights, position: int): int {.raises: [].} =
  ## Finds the last line starting at or before this rune offset.
  var stop = cache.lines.len
  while result + 1 < stop:
    let mid = (result + stop) div 2
    if cache.lines[mid].first <= position:
      result = mid
    else:
      stop = mid

proc lineColumn*(cache: Highlights, cursor: int): tuple[line, column: int]
    {.raises: [].} =
  ## Returns one-based logical coordinates without counting earlier runes.
  let i = cache.lineAt(cursor)
  (i + 1, cursor - cache.lines[i].first + 1)

proc scan(
  cache: var Highlights,
  text: openArray[Rune],
  line: var Line
) {.raises: [].} =
  ## Writes directly into the token buffer and advances the checkpoint.
  var stop = line.first
  while stop < text.len and text[stop] != LF:
    inc stop
  cache.lexer.scanLine(
    text.toOpenArray(line.first, stop - 1),
    line.state,
    cache.tokens.toOpenArray(line.first, stop - 1)
  )
  if stop < text.len:
    cache.tokens[stop] = Plain
  line.first = stop + 1
  inc cache.scanned

proc reset*(
  cache: var Highlights,
  lexer: Lexer,
  text: openArray[Rune]
) {.raises: [].} =
  ## Starts a fresh document, including its last possibly empty line.
  cache = Highlights(lexer: lexer, tokens: newSeq[Token](text.len))
  var line: Line
  while line.first <= text.len:
    cache.lines.add(line)
    cache.scan(text, line)

proc moveTail[T](items: var seq[T], source, target: int) {.raises: [].} =
  ## Shifts the unchanged suffix in place, allowing overlapping ranges.
  static:
    doAssert supportsCopyMem(T)
  if source == target:
    return
  let count = items.len - source
  if target > source:
    items.setLen(target + count)
  if count > 0:
    moveMem(items[target].addr, items[source].addr, count * sizeof(T))
  if target < source:
    items.setLen(target + count)

proc update*(
  cache: var Highlights,
  text: openArray[Rune],
  first, oldEnd, newEnd: int
) {.raises: [].} =
  ## Replaces [first, oldEnd) with the runes in text[first ..< newEnd].
  ## Stops at the first unchanged line with the same incoming state.
  doAssert first >= 0 and first <= oldEnd and oldEnd <= cache.tokens.len
  doAssert first <= newEnd and newEnd <= text.len
  doAssert cache.tokens.len - oldEnd == text.len - newEnd
  cache.scanned = 0
  if first == oldEnd and first == newEnd:
    return

  let
    start = cache.lineAt(first)
    finish = cache.lineAt(oldEnd)
    aligned = cache.lines[finish].first == oldEnd and
      (newEnd == 0 or text[newEnd - 1] == LF)
    oldTail = if aligned: finish else: finish + 1
  var
    line = cache.lines[start]
    newTail = if aligned: start else: start + 1
  for i in first ..< newEnd:
    if text[i] == LF:
      inc newTail

  cache.tokens.moveTail(oldEnd, newEnd)
  cache.lines.moveTail(oldTail, newTail)
  if newEnd != oldEnd:
    for i in newTail ..< cache.lines.len:
      cache.lines[i].first += newEnd - oldEnd
  for i in start ..< cache.lines.len:
    if i >= newTail and cache.lines[i].state == line.state:
      break
    cache.lines[i] = line
    cache.scan(text, line)
