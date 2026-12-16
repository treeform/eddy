import
  std/[strutils, tables, unicode],
  languages, markups, nimtokens, tokens

export tokens.Token

const DefaultDelimiters = "(){}[]<>+-*/%=\"'~!@#$^&|\\?:;,."

type
  Region = enum
    Global, Range1, Range2

  Marker = enum
    Outside, Block1, Block2, Multiline, Quote1, Quote2, Quote3, First, Single,
    Start1, Stop1, Start2, Stop2, LightOn, LightOff, DarkOn, DarkOff, Hex

  Rule = object
    marker: Marker
    regions: set[Region]
    text: seq[Rune]

  LexState* = object
    ## A complete checkpoint at the start of a logical line.
    span: Marker
    ranges: set[Region]
    highlighted, shadowed: bool
    depth: int32 # Stores nested comment depth or a signed Markdown fence width.

  Lexer* = ref object
    ## Only compilation writes these tables. Each caller owns its state.
    markup: Markup
    markers: array[char, seq[Rule]]
    endings: array[Marker, seq[Rune]]
    nested: array[Block1 .. Block2, seq[Rune]]
    delimiters, prefixes, variables, specials: set[char]
    escape, suffix: char
    enclose: string
    interpolate, multiline, scoped, nim: bool
    words: array[bool, Table[string, array[Region, Token]]]
    longest: int

proc characters(value: string): set[char] =
  ## Converts a list of punctuation characters into a membership test.
  for rune in value.runes:
    if rune.byte != '\0':
      result.incl(rune.byte)

proc regions(value: string): set[Region] =
  ## Selects the places where a marker can take effect.
  case value.toUpperAscii()
  of "RANGE1":
    {Range1}
  of "RANGE2":
    {Range2}
  of "R1||R2":
    {Range1, Range2}
  else:
    {Global, Range1, Range2}

proc compileLexer*(language: Language): Lexer {.raises: [].} =
  ## Builds one lookup table per case mode and groups markers by first rune.
  let lexer = Lexer()

  template rule(key: string, fallback = ""): string =
    ## Reads optional directives without inserting defaults into the rules.
    language.rules.getOrDefault(key, fallback)

  proc add(marker: Marker, value: string, scope = "", ending = "") =
    ## Tries longer literals first, as in a block opener sharing a prefix.
    if value.len == 0:
      return
    let
      text = value.toLower().toRunes()
      key = text[0].byte
    if marker in {LightOff, DarkOff} and key notin Letters:
      # XML closes processing instructions with ?> after a name.
      lexer.delimiters.incl(key)
    var i = 0
    while i < lexer.markers[key].len and
      lexer.markers[key][i].text.len >= text.len:
        inc i
    lexer.markers[key].insert(
      Rule(marker: marker, text: text, regions: regions(scope)),
      i
    )
    if ending.len > 0:
      lexer.endings[marker] = ending.toLower().toRunes()
    if lexer.nim and marker in {Block1, Block2}:
      lexer.nested[marker] = text

  lexer.markup = compileMarkup(language)
  if lexer.markup.kind != Source:
    return lexer

  let delimiters = rule("DELIMITERS", DefaultDelimiters)
  lexer.nim = rule("DIALECT") == "NIM"
  lexer.delimiters = Whitespace + characters(delimiters)
  lexer.prefixes = characters(rule("KEYWORDPREFIX", rule("PREFIX")))
  lexer.variables = characters(rule("VARIABLEPREFIX"))
  lexer.specials = characters(rule("SPECIALVARIABLECHARS"))
  lexer.enclose = rule("VARIABLEENCLOSEDBY")
  if rule("ESCAPECHAR").len > 0:
    lexer.escape = rule("ESCAPECHAR")[0]
  if rule("NUMBERSUFFIX").len > 0:
    lexer.suffix = rule("NUMBERSUFFIX")[0]
  lexer.multiline = rule("MULTILINESTRINGCONSTANT").toUpperAscii() == "YES"
  lexer.interpolate = rule("VARIABLEHIGHLIGHTINSTRING").toUpperAscii() == "YES"

  let
    scope = rule("QUOTATIONMARKRANGE")
    multiline = rule("MULTILINEQUOTATIONMARK")
    first = rule("LINECOMMENTONFIRSTPOSITION")
    single = rule("LINECOMMENTRANGE")
    blocks = rule("BLOCKCOMMENTRANGE")
  add(Multiline, multiline, scope, multiline)
  for marker in Quote1 .. Quote3:
    let quote = rule("QUOTATIONMARK" & $(marker.ord - Quote1.ord + 1))
    add(marker, quote, scope, quote)
  for marker in Block1 .. Block2:
    let
      key = if marker == Block1: "BLOCKCOMMENT" else: "BLOCKCOMMENT2"
      ending = rule(key & "OFF")
    if ending.len > 0:
      add(marker, rule(key & "ON"), blocks, ending)
  add(First, rule("LINECOMMENT1ONFIRSTPOSITION", first), single)
  add(First, rule("LINECOMMENT2ONFIRSTPOSITION"), single)
  add(Single, rule("LINECOMMENT"), single)
  add(Single, rule("LINECOMMENT2"), single)
  add(Single, rule("LINECOMMENT3"), single)
  add(LightOn, rule("HIGHLIGHTON"))
  add(LightOff, rule("HIGHLIGHTOFF"))
  add(DarkOn, rule("SHADOWON"))
  add(DarkOff, rule("SHADOWOFF"))
  add(Start2, rule("RANGE2BEG"))
  add(Stop2, rule("RANGE2END"))
  add(Start1, rule("RANGE1BEG"))
  add(Stop1, rule("RANGE1END"))
  add(Hex, rule("HEXADECIMALMARK"))

  let ignore = rule("CASESENSITIVE", "YES").toUpperAscii() == "NO"
  for group in language.keywords:
    let
      folded = ignore or group.ignoreCase
      region =
        case group.range
        of "RANGE1": Range1
        of "RANGE2": Range2
        else: Global
      kind = Token(Keyword0.ord + group.group)
    if region != Global:
      lexer.scoped = true
    for word in group.words:
      var key = if folded: word.toLower() else: word
      if lexer.nim:
        key.normalizeNim()
      lexer.longest = max(lexer.longest, key.len)
      let entry = addr lexer.words[folded].mgetOrPut(
        key,
        default(array[Region, Token])
      )
      if entry[][region] == Plain:
        entry[][region] = kind
  if lexer.nim:
    # A valid identifier may contain an underscore between each pair of letters.
    lexer.longest *= 2
  lexer

proc region(state: LexState): Region {.inline.} =
  ## Selects the more specific region when two ranges overlap.
  if Range2 in state.ranges:
    Range2
  elif Range1 in state.ranges:
    Range1
  else:
    Global

proc lower(rune: Rune): Rune {.inline.} =
  ## Keeps ASCII marker matching off the Unicode lookup path.
  if rune.int < 128:
    Rune(rune.byte.toLowerAscii())
  else:
    rune.toLower()

proc matches(line: openArray[Rune], pos: int, text: openArray[Rune]): bool =
  ## Tests a pre-folded literal without allocating a substring.
  if text.len == 0 or pos + text.len > line.len:
    return false
  for i in 0 ..< text.len:
    if line[pos + i].lower != text[i]:
      return false
  true

proc keyword(
  lexer: Lexer,
  line: openArray[Rune],
  start, stop: int,
  region: Region,
  word: var string
): Token =
  ## Reuses a single scratch buffer for every identifier on this line.
  if stop - start > lexer.longest:
    return
  for folded in [false, true]:
    if lexer.words[folded].len == 0:
      continue
    word.setLen(0)
    for i in start ..< stop:
      let rune = if folded: line[i].lower else: line[i]
      if rune.int < 128:
        word.add(rune.byte)
      else:
        word.add(rune)
    if lexer.nim:
      word.normalizeNim()
    # Definitions such as Apache use ranges without separate keyword lists.
    let
      slot = if lexer.scoped: region else: Global
      colors = lexer.words[folded].getOrDefault(word)
    result = colors[slot]
    if lexer.nim and slot == Range1 and result == Plain:
      result = colors[Global]
    if result != Plain:
      return

proc wordEnd(lexer: Lexer, line: openArray[Rune], start: int): int =
  ## Scans to the next space or language-specific delimiter.
  result = start
  while result < line.len and line[result].byte notin lexer.delimiters:
    inc result

proc variableEnd(lexer: Lexer, line: openArray[Rune], start: int): int =
  ## Accepts ordinary names, special variables and optional enclosures.
  var i = start + 1
  if i < line.len and lexer.enclose.len >= 2 and
    line[i].byte == lexer.enclose[0]:
      inc i
      while i < line.len and line[i].byte notin Whitespace:
        if line[i].byte == lexer.enclose[1]:
          return i + 1
        if line[i].byte == lexer.enclose[0]:
          break
        inc i
      return start
  while i < line.len and line[i].byte in lexer.specials:
    inc i
  result = lexer.wordEnd(line, i)
  if result == start + 1:
    result = start

proc marker(
  lexer: Lexer,
  line: openArray[Rune],
  pos: var int,
  state: var LexState
): Token =
  ## Advances only when a marker is active in the current region.
  for rule in lexer.markers[line[pos].lower.byte]:
    if state.region notin rule.regions or not line.matches(pos, rule.text):
      continue
    let stop = pos + rule.text.len
    case rule.marker
    of First, Single:
      if rule.marker == First and pos != 0:
        continue
      if rule.marker == Single and rule.text[0].byte in Letters and
        stop < line.len and line[stop].byte in Letters:
          continue
      pos = line.len
      return Comment
    of Block1 .. Quote3:
      state.span = rule.marker
      result = if state.span in {Block1, Block2}: Comment else: StringLiteral
    of LightOn, LightOff:
      state.highlighted = rule.marker == LightOn
      result = Highlight
    of DarkOn, DarkOff:
      state.shadowed = rule.marker == DarkOn
      result = Shadow
    of Start1 .. Stop2:
      if lexer.nim and rule.marker == Start1 and stop < line.len and
        line[stop].byte == '.':
          continue
      let region = if rule.marker in {Start1, Stop1}: Range1 else: Range2
      if region == Range2 or Range2 notin state.ranges:
        if rule.marker in {Start1, Start2}:
          if region in state.ranges:
            continue
          state.ranges.incl(region)
        else:
          state.ranges.excl(region)
      result = Symbol
    of Hex:
      if stop >= line.len or line[stop].byte notin HexDigits:
        continue
      pos = stop
      while pos < line.len and line[pos].byte in HexDigits:
        inc pos
      return Number
    of Outside:
      discard
    pos = stop
    break

proc decimalEnd(line: openArray[Rune], start: int): int =
  ## Consumes a decimal literal with an optional exponent.
  result = start
  while result < line.len and line[result].byte in Digits:
    inc result
  if result + 1 < line.len and line[result].byte == '.' and
    line[result + 1].byte in Digits:
      inc result
      while result < line.len and line[result].byte in Digits:
        inc result
  if result < line.len and line[result].byte in {'e', 'E'}:
    var i = result + 1
    if i < line.len and line[i].byte in {'+', '-'}:
      inc i
    if i < line.len and line[i].byte in Digits:
      while i < line.len and line[i].byte in Digits:
        inc i
      result = i

proc scanLine*(
  lexer: Lexer,
  line: openArray[Rune],
  state: var LexState,
  tokens: var openArray[Token]
) {.raises: [].} =
  ## Colors one logical line without its LF and returns the next checkpoint.
  doAssert tokens.len == line.len
  if lexer.markup.kind != Source:
    lexer.markup.scanMarkup(line, state.depth, tokens)
    return
  var
    pos = 0
    word: string
  while pos < line.len:
    let
      start = pos
      ch = line[pos].byte
    var kind = Plain
    if state.span != Outside:
      let
        quoted = state.span notin {Block1, Block2}
        raw = lexer.nim and state.span == Multiline
      kind = if quoted: StringLiteral else: Comment
      if not quoted and lexer.nim and
        line.matches(pos, lexer.nested[state.span]):
          inc state.depth
          pos += lexer.nested[state.span].len
      elif quoted and not raw and lexer.escape != '\0' and ch == lexer.escape:
        pos = min(pos + 2, line.len)
      elif line.matches(pos, lexer.endings[state.span]):
        pos += lexer.endings[state.span].len
        if raw:
          while pos < line.len and line[pos].byte == '"':
            inc pos
        if state.depth > 0:
          dec state.depth
        else:
          state.span = Outside
      elif quoted and lexer.interpolate and ch in lexer.variables:
        pos = lexer.variableEnd(line, pos)
        if pos > start:
          kind = Variable
        else:
          inc pos
      else:
        inc pos
    else:
      if lexer.nim:
        kind = line.nimToken(pos)
      if pos == start:
        kind = lexer.marker(line, pos, state)
      if pos == start and ch in Whitespace:
        inc pos
      if pos == start:
        if ch in Digits:
          pos = line.decimalEnd(pos)
          kind = Number
        elif ch in {'+', '-'} and ch notin lexer.delimiters and
          pos + 1 < line.len and line[pos + 1].byte in Digits:
            pos = line.decimalEnd(pos + 1)
            kind = Number
      if kind == Number and lexer.suffix != '\0' and pos + 1 < line.len and
        line[pos].byte == lexer.suffix:
          pos = lexer.wordEnd(line, pos + 1)
      if pos == start and ch in lexer.prefixes:
        var stop = pos
        while stop < line.len and stop - start < lexer.longest and
          line[stop].byte in lexer.prefixes:
            inc stop
            kind = lexer.keyword(line, start, stop, state.region, word)
            if kind != Plain:
              break
        if kind == Plain:
          stop = lexer.wordEnd(line, stop)
          kind = lexer.keyword(line, start, stop, state.region, word)
        if kind != Plain:
          pos = stop
      if pos == start and ch in lexer.variables:
        pos = lexer.variableEnd(line, pos)
        if pos > start:
          kind = Variable
      if pos == start:
        if ch in lexer.delimiters:
          inc pos
          kind = Symbol
        else:
          pos = lexer.wordEnd(line, pos)
          kind = lexer.keyword(line, start, pos, state.region, word)
    if state.highlighted:
      kind = Highlight
    elif state.shadowed:
      kind = Shadow
    for i in start ..< pos:
      tokens[i] = kind
  if not lexer.multiline and state.span in {Quote1, Quote2, Quote3}:
    state.span = Outside

proc scanLine*(
  lexer: Lexer,
  line: openArray[Rune],
  state: var LexState,
  tokens: var seq[Token]
) {.raises: [].} =
  ## Resizes a reusable token buffer to fit one logical line.
  tokens.setLen(line.len)
  lexer.scanLine(line, state, tokens.toOpenArray(0, tokens.high))
