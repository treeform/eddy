import
  std/[algorithm, strutils, tables, unicode],
  languages, tokens

type
  MarkupKind* = enum
    Source, Markdown, ReStructuredText, Lines

  Markup* = object
    kind*: MarkupKind
    prefixes: seq[tuple[text: seq[Rune], color: Token]]

proc compileMarkup*(language: Language): Markup {.raises: [].} =
  ## Preserves prefix order so diff headers take priority over additions.
  case language.rules.getOrDefault("MARKUP")
  of "MARKDOWN":
    result.kind = Markdown
  of "RST":
    result.kind = ReStructuredText
  of "LINES":
    result.kind = Lines
  else:
    return
  for group in language.keywords:
    if group.range == "LINE":
      let color = Token(Keyword0.ord + group.group)
      for word in group.words:
        if word.len > 0:
          result.prefixes.add((word.toRunes(), color))

proc starts(line: openArray[Rune], first: int, text: openArray[Rune]): bool =
  ## Compares a literal prefix without slicing or allocating.
  if first + text.len > line.len:
    return false
  for i in 0 ..< text.len:
    if line[first + i] != text[i]:
      return false
  true

proc runEnd(line: openArray[Rune], first: int): int =
  ## Finds the end of a run of identical punctuation.
  result = first + 1
  while result < line.len and line[result] == line[first]:
    inc result

proc wordChar(rune: Rune): bool =
  ## Keeps underscores in names like file_name from opening emphasis.
  rune.byte in Digits or rune.isAlpha()

proc scanInline(
  line: openArray[Rune],
  first: int,
  tokens: var openArray[Token]
) =
  ## Pairs delimiters in one pass and leaves unmatched punctuation plain.
  var
    pos = first
    ticks, code, depth: int
    label = -1
    target = -1
    emphasis: array[3, tuple[start, width: int]]
  while pos < line.len:
    let ch = line[pos].byte
    if ch == '`':
      let
        stop = line.runEnd(pos)
        count = stop - pos
      if ticks == 0:
        ticks = count
        code = pos
      elif ticks == count:
        tokens.fill(code, stop - 1, StringLiteral)
        ticks = 0
      pos = stop
    elif ticks > 0:
      inc pos
    elif ch == '\\':
      pos += 2
    elif depth > 0:
      if ch == '(':
        inc depth
      elif ch == ')':
        dec depth
        if depth == 0:
          tokens.fill(label, target - 1, Keyword2)
          tokens.fill(target, pos, Keyword1)
          label = -1
      inc pos
    elif ch == '[':
      label = pos
      if pos > first and line[pos - 1].byte == '!':
        dec label
      inc pos
    elif ch == ']' and label >= 0 and pos + 1 < line.len and
      line[pos + 1].byte == '(':
        target = pos + 1
        depth = 1
        pos += 2
    elif ch in {'*', '_', '~'}:
      let
        stop = line.runEnd(pos)
        count = stop - pos
        before = pos > first and line[pos - 1].byte notin Whitespace
        after = stop < line.len and line[stop].byte notin Whitespace
        inWord = ch == '_' and before and after and
          line[pos - 1].wordChar and line[stop].wordChar
      if (ch != '~' or count == 2) and not inWord:
        let
          index =
            case ch
            of '*': 0
            of '_': 1
            else: 2
          opening = emphasis[index]
        if opening.width == count and before:
          let color =
            if ch == '~': Shadow
            elif count > 1: Highlight
            else: Keyword4
          for i in opening.start ..< stop:
            if tokens[i] == Plain:
              tokens[i] = color
          emphasis[index].width = 0
        elif after:
          emphasis[index] = (pos, count)
      pos = stop
    else:
      inc pos

proc scanMarkup*(
  markup: Markup,
  line: openArray[Rune],
  fence: var int32,
  tokens: var openArray[Token]
) {.raises: [].} =
  ## Tracks only the opening fence across lines, with negative widths for ~.
  tokens.fill(Plain)
  var
    first = 0
    stop = line.len
  if markup.kind != Lines:
    while first < stop and line[first].byte in Whitespace:
      inc first
    while stop > first and line[stop - 1].byte in Whitespace:
      dec stop
  if first == stop:
    if fence != 0:
      tokens.fill(StringLiteral)
    return

  let ch = line[first].byte
  if markup.kind == Markdown:
    if first <= 3 and ch in {'`', '~'}:
      let
        last = line.runEnd(first)
        width = (last - first).int32
        marker = if ch == '`': width else: -width
      if width >= 3:
        if fence == 0 and
          (ch == '~' or Rune('`') notin line.toOpenArray(last, stop - 1)):
            fence = marker
            tokens.fill(Keyword1)
            return
        if fence != 0 and last == stop and (marker > 0) == (fence > 0) and
          width >= abs(fence):
            fence = 0
            tokens.fill(Keyword1)
            return
    if fence != 0:
      tokens.fill(StringLiteral)
      return
    if ch == '#' and first <= 3:
      let last = line.runEnd(first)
      if last - first <= 6 and (last == stop or line[last].byte in Whitespace):
        tokens.fill(Keyword0)
        return
    if ch == '>':
      tokens.fill(Comment)
      return

  for prefix in markup.prefixes:
    if line.starts(first, prefix.text):
      tokens.fill(prefix.color)
      return
  if markup.kind == Lines:
    return

  if stop - first >= 3 and line.runEnd(first) == stop and
    (ch in {'-', '=', '*', '_'} or
    (markup.kind == ReStructuredText and ch in {'~', '^', '"', '#', '+'})):
      tokens.fill(Keyword0)
      return
  var marker = first
  if ch in {'-', '+', '*'}:
    inc marker
  elif ch in Digits:
    while marker < stop and line[marker].byte in Digits:
      inc marker
    if marker < stop and line[marker].byte in {'.', ')'}:
      inc marker
    else:
      marker = first
  if marker > first and marker < stop and line[marker].byte in Whitespace:
    tokens.fill(first, marker - 1, Highlight)
    first = marker
  line.scanInline(first, tokens)
