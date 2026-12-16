const MatchLimit* = 1000

type
  Search* = object
    ## Keeps only the pattern, its prefix table and bounded match offsets.
    query*: string
    hits*: seq[int]
    backwards*, limited*, done*: bool
    prefix: seq[int]
    origin, position, stop, matched: int

proc pattern(search: Search, i: int): char {.inline, raises: [].} =
  ## Indexes the query in scan order without copying or reversing it.
  if search.backwards:
    search.query[search.query.high - i]
  else:
    search.query[i]

proc advance(search: Search, matched: int, ch: char): int
    {.inline, raises: [].} =
  ## Falls back to the longest matching prefix instead of rereading input.
  result = matched
  while result > 0 and ch != search.pattern(result):
    result = search.prefix[result - 1]
  if ch == search.pattern(result):
    inc result

proc start*(
  search: var Search,
  query: string,
  origin: int,
  backwards = false
) {.raises: [].} =
  ## Starts at a byte boundary. Reverse matches end at or before the origin.
  search = Search(
    query: query,
    origin: origin,
    backwards: backwards,
    done: query.len == 0,
    prefix: newSeq[int](query.len)
  )
  for i in 1 ..< query.len:
    search.prefix[i] = search.advance(search.prefix[i - 1], search.pattern(i))

proc findByte(bytes: pointer, value: cint, size: csize_t): pointer
    {.importc: "memchr", header: "<string.h>", raises: [].}
  ## Skips regions without the first query byte using the platform C library.

proc scan(search: var Search, text: openArray[char], stop: int) {.raises: [].} =
  ## Consumes one contiguous span, keeping partial matches for the next step.
  let first = search.pattern(0)
  var i = search.position
  while i < stop:
    if search.matched == 0:
      if search.backwards:
        while i < stop and text[text.high - i] != first:
          inc i
        if i == stop:
          break
      elif text[i] != first:
        let p = findByte(text[i].addr, first.ord.cint, (stop - i).csize_t)
        if p == nil:
          i = stop
          break
        i = cast[int](p) - cast[int](text[0].addr)
    let ch = if search.backwards: text[text.high - i] else: text[i]
    search.matched = search.advance(search.matched, ch)
    inc i
    if search.matched == search.query.len:
      let offset = if search.backwards: text.len - i else: i - search.query.len
      search.hits.add(offset)
      search.matched = search.prefix[^1]
      if search.hits.len == MatchLimit:
        search.limited = true
        search.done = true
        break
  search.position = i

proc step*(
  search: var Search,
  text: openArray[char],
  budget = 2 * 1024 * 1024
) {.raises: [].} =
  ## Reads up to budget bytes from the same mapping and wraps at most once.
  if search.done or search.query.len == 0 or text.len < search.query.len:
    search.done = true
    return
  if search.stop == 0:
    let origin = clamp(search.origin, 0, text.len)
    search.origin = if search.backwards: text.len - origin else: origin
    if search.origin > text.len - search.query.len:
      search.origin = 0
    search.position = search.origin
    search.stop = text.len
  var remaining = budget
  while remaining > 0 and not search.done:
    let count = min(remaining, search.stop - search.position)
    search.scan(text, search.position + count)
    remaining -= count
    if search.position == search.stop:
      if search.origin == 0:
        search.done = true
      else:
        # Include starts before the origin whose matches continue past it.
        search.stop = search.origin + search.query.len - 1
        search.origin = 0
        search.position = 0
        search.matched = 0
