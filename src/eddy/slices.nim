import std/algorithm

const
  WindowBytes* = 64 * 1024
  LineLookahead = 4 * 1024
  Replacement = "\xEF\xBF\xBD"

type SliceText* = object
  ## Offsets map each displayed rune and its end sentinel to file bytes.
  text*: string
  offsets*: seq[int]

proc width(source: openArray[char], pos: int): int {.raises: [].} =
  ## Counts bytes in a multibyte Unicode scalar, returning zero on bad input.
  let lead = source[pos]
  case lead
  of '\xC2' .. '\xDF':
    result = 2
  of '\xE0' .. '\xEF':
    result = 3
  of '\xF0' .. '\xF4':
    result = 4
  else:
    return 0
  if source.len - pos < result:
    return 0
  for i in 1 ..< result:
    if source[pos + i] notin '\x80' .. '\xBF':
      return 0
  let next = source[pos + 1]
  if (lead == '\xE0' and next < '\xA0') or
    (lead == '\xED' and next >= '\xA0') or
    (lead == '\xF0' and next < '\x90') or
    (lead == '\xF4' and next >= '\x90'):
      return 0

proc windowStart(source: openArray[char], target: int): int {.raises: [].} =
  ## Aligns to a nearby row without chasing a long line through the file.
  result = clamp(
    clamp(target, 0, source.len) - WindowBytes div 2,
    0,
    max(0, source.len - WindowBytes)
  )
  if result == 0:
    if source.len >= 3 and source[0] == '\xEF' and
      source[1] == '\xBB' and source[2] == '\xBF':
        return 3
    return
  if source[result - 1] in {'\r', '\n'}:
    if source[result - 1] == '\r' and source[result] == '\n':
      inc result
    return
  for i in result ..< result + LineLookahead:
    if source[i] == '\n':
      return i + 1
    if source[i] == '\r':
      return i + 1 + ord(source[i + 1] == '\n')
  if source[result] in '\x80' .. '\xBF':
    for i in max(0, result - 3) ..< result:
      let stop = i + source.width(i)
      if stop > result:
        return stop

proc decode*(source: openArray[char], target: int): SliceText {.raises: [].} =
  ## Decodes at most one window and never splits a UTF-8 scalar or CRLF.
  var i = source.windowStart(target)
  let
    count = min(source.len - i, WindowBytes)
    stop = i + count
  result.text = newStringOfCap(count)
  result.offsets = newSeqOfCap[int](count + 1)
  while i < stop:
    let ch = source[i]
    if ch == '\r':
      let size = 1 + ord(i + 1 < source.len and source[i + 1] == '\n')
      if size > stop - i:
        break
      result.offsets.add(i)
      result.text.add('\n')
      i += size
    elif ch in '\x01' .. '\x7F':
      result.offsets.add(i)
      result.text.add(ch)
      inc i
    else:
      let size = source.width(i)
      if size > stop - i:
        break
      result.offsets.add(i)
      if size == 0:
        result.text.add(Replacement)
        inc i
      else:
        for j in 0 ..< size:
          result.text.add(source[i + j])
        i += size
  result.offsets.add(i)

proc runeIndex*(slice: SliceText, offset: int): int {.raises: [].} =
  ## Finds the rune containing a file byte, clamped to the visible buffer.
  max(0, slice.offsets.upperBound(offset) - 1)
