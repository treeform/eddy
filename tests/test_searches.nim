import
  std/[random, strutils],
  ../src/eddy/searches

proc collect(
  text, query: string,
  origin: int,
  backwards = false,
  budget = 1
): seq[int] =
  ## Finishes a search in tiny steps and checks the progress bound.
  var
    search: Search
    steps = 0
  search.start(query, origin, backwards)
  while not search.done:
    search.step(text, budget)
    inc steps
    doAssert steps <= text.len + query.len + 1
  result = search.hits

block:
  echo "Testing literal byte search across small chunks and one wrap"
  const Text = "xxabcxxxabcxxxabc"
  doAssert collect(Text, "abc", 3) == @[8, 14, 2]
  doAssert collect(Text, "abc", 10, true) == @[2, 14, 8]
  doAssert collect(Text, "abc", 11, true) == @[8, 2, 14]
  doAssert collect(Text, "abc", -1, true) == @[14, 8, 2]
  doAssert collect(Text, "abc", 999) == @[2, 8, 14]
  doAssert collect(Text, "abc", Text.len - 1) == @[2, 8, 14]
  doAssert collect(Text, "abc", 2, true) == @[14, 8, 2]
  doAssert collect(Text, "cx", 0) == @[4, 10]
  doAssert collect(Text, "ABC", 0).len == 0
  doAssert collect(Text, "", 0).len == 0
  doAssert collect("", "x", 1).len == 0
  doAssert collect("a", "aa", 0).len == 0
  doAssert collect("猫π猫", "猫", 1) == @[5, 0]
  doAssert collect("aaaaa", "aaa", 1) == @[1, 2, 0]
  doAssert collect("aaaaa", "aaa", 4, true) == @[1, 0, 2]
  doAssert collect("hi\0abc", "\0a", 0) == @[2]

block:
  echo "Testing bounded search and resuming past a full match batch"
  let text = repeat('A', MatchLimit * 5)
  var search: Search
  search.start("A", 0)
  search.step(text, 0)
  doAssert search.hits.len == 0 and not search.done
  search.step(text, MatchLimit - 1)
  doAssert search.hits.len == MatchLimit - 1 and not search.done
  search.step(text)
  doAssert search.done and search.limited
  doAssert search.hits.len == MatchLimit and search.hits[^1] == MatchLimit - 1
  search.step(text)
  doAssert search.hits.len == MatchLimit
  search.start("A", search.hits[^1] + 1)
  search.step(text)
  doAssert search.hits[0] == MatchLimit and search.limited
  search.start("A", text.len, true)
  search.step(text)
  doAssert search.hits[0] == text.high and search.limited
  doAssert search.hits[^1] == text.len - MatchLimit
  search.start("", 0)
  doAssert search.done and not search.limited and search.hits.len == 0

block:
  echo "Testing sparse data and long partial matches"
  const Size = 2 * 1024 * 1024
  let text = repeat('x', Size - 2) & "Apple" & repeat('x', 40)
  var search: Search
  search.start("Apple", 0)
  search.step(text)
  doAssert search.hits.len == 0 and not search.done
  search.step(text)
  doAssert search.hits == @[Size - 2] and search.done
  let query = repeat('x', 16384) & "A"
  doAssert collect(text, query, 0, false, 4096) == @[Size - 2 - 16384]

block:
  echo "Testing incremental forward and reverse results against all offsets"
  var random = initRand(1729)
  for trial in 0 ..< 500:
    var text, query: string
    for i in 0 ..< random.rand(100):
      text.add(random.sample("abca"))
    for i in 0 .. random.rand(5):
      query.add(random.sample("aba"))
    let
      origin = random.rand(text.len)
      budget = 1 + random.rand(12)
    for backwards in [false, true]:
      var before, after: seq[int]
      for i in 0 .. text.len - query.len:
        let
          index = if backwards: text.len - query.len - i else: i
          wrapped =
            if backwards:
              index + query.len > origin
            else:
              index < origin
        if text[index ..< index + query.len] == query:
          if wrapped:
            after.add(index)
          else:
            before.add(index)
      doAssert collect(text, query, origin, backwards, budget) == before & after
