import
  std/[strutils, unicode],
  tokens

const
  BeforeMinus = Whitespace + {',', ';', '(', '[', '{'}
  TypeSuffixes = {'f', 'F', 'd', 'D', 'i', 'I', 'u', 'U'}

proc normalizeNim*(word: var string) {.raises: [].} =
  ## Preserves the first letter and folds ASCII case after it in place.
  if word.len < 2:
    return
  var stop = 1
  for i in 1 ..< word.len:
    if word[i] == '_':
      if i == word.high or word[i + 1] == '_':
        word.setLen(0)
        return
    else:
      word[stop] = word[i].toLowerAscii()
      inc stop
  word.setLen(stop)

proc digitsEnd(line: openArray[Rune], first: int, digits: set[char]): int =
  ## Consumes digit separators only between digits of the same base.
  result = first
  while result < line.len and line[result].byte in digits:
    inc result
    if result + 1 < line.len and line[result].byte == '_' and
      line[result + 1].byte in digits:
        inc result

proc numberEnd(line: openArray[Rune], start: int): int =
  ## Matches Nim radices, fractional parts, exponents and bare type suffixes.
  var digits = Digits
  if start + 2 < line.len and line[start].byte == '0':
    case line[start + 1].byte
    of 'x', 'X': digits = HexDigits
    of 'b', 'B': digits = {'0', '1'}
    of 'o': digits = {'0' .. '7'}
    else: discard
    if line[start + 2].byte notin digits:
      digits = Digits
  if digits == Digits:
    result = line.digitsEnd(start, digits)
    if result + 1 < line.len and line[result].byte == '.' and
      line[result + 1].byte in Digits:
        result = line.digitsEnd(result + 1, digits)
    if result < line.len and line[result].byte in {'e', 'E'}:
      var i = result + 1
      if i < line.len and line[i].byte in {'+', '-'}:
        inc i
      if i < line.len and line[i].byte in Digits:
        result = line.digitsEnd(i, digits)
  else:
    result = line.digitsEnd(start + 2, digits)
  if result < line.len and line[result].byte in TypeSuffixes:
    inc result
    while result < line.len and line[result].byte in Digits:
      inc result

proc nimToken*(line: openArray[Rune], pos: var int): Token {.raises: [].} =
  ## Handles Nim literals and quoted identifiers before ordinary rule lookup.
  let ch = line[pos].byte
  case ch
  of '`':
    inc pos
    while pos < line.len and line[pos].byte != '`':
      inc pos
    pos = min(pos + 1, line.len)
    return Symbol
  of 'r', 'R':
    if pos + 1 < line.len and line[pos + 1].byte == '"':
      inc pos
      return StringLiteral
  of '"':
    # An adjacent identifier makes the string raw, including fmt and re.
    if pos == 0 or
      (line[pos - 1].int < 128 and line[pos - 1].byte notin Letters + Digits):
        return
    if pos + 2 < line.len and line[pos + 1].byte == '"' and
      line[pos + 2].byte == '"':
        return
    inc pos
    while pos < line.len:
      inc pos
      if line[pos - 1].byte == '"':
        if pos == line.len or line[pos].byte != '"':
          break
        inc pos
    return StringLiteral
  of '-':
    if pos + 1 < line.len and line[pos + 1].byte in Digits and
      (pos == 0 or line[pos - 1].byte in BeforeMinus):
        pos = line.numberEnd(pos + 1)
        return Number
  of Digits:
    pos = line.numberEnd(pos)
    return Number
  else:
    discard
