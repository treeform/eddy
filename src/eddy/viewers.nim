import
  silky,
  documents, searches, slices

const
  EstimatedColumns* = 80
  Margin = WindowBytes div 8

type
  Placement* = enum
    Stationary, AtTop, AtMatch

  Viewer* = object
    ## All positions outside Silky's local text box are file byte offsets.
    page*: SliceText
    offset*: int
    placement*: Placement
    dragging*: bool
    grab*: float32
    search*: Search
    current*: int
    waiting: bool
    origin: int

proc nearEdge(view: Viewer, doc: Document, first, last: int): bool =
  ## Keeps the displayed range away from artificial window boundaries.
  if view.page.offsets.len == 0:
    return true
  let
    low = view.page.offsets[0]
    high = view.page.offsets[^1]
    start = if doc.bom: 3 else: 0
  (low > start and first - low < Margin) or
    (high < doc.byteSize and high - last < Margin)

proc recenter*(
  view: var Viewer,
  doc: Document,
  state: TextBoxState,
  rows: HSlice[int, int]
): bool =
  ## Anchors the visible range and selection across a new mapped window.
  let
    first = view.page.offsets[rows.a]
    last = view.page.offsets[rows.b]
  view.offset = first
  if not view.nearEdge(doc, first, last):
    return false
  let
    cursor = view.page.offsets[state.cursor]
    selector = view.page.offsets[state.selector]
  view.page = doc.readWindow(first + (last - first) div 2)
  state.setText(view.page.text)
  state.cursor = view.page.runeIndex(cursor)
  state.selector = view.page.runeIndex(selector)
  true

proc seek*(
  view: var Viewer,
  doc: Document,
  state: TextBoxState,
  offset: int,
  length = 0
) =
  ## Requests a top row or a centered selection after the next layout pass.
  view.offset = clamp(offset, 0, doc.byteSize)
  if view.nearEdge(doc, view.offset, view.offset + length):
    view.page = doc.readWindow(view.offset)
    state.setText(view.page.text)
  state.selector = view.page.runeIndex(view.offset)
  state.cursor = view.page.runeIndex(view.offset + length)
  view.placement = if length > 0: AtMatch else: AtTop

proc searching*(view: Viewer): bool =
  ## Indicates that another frame can continue scanning the file.
  view.search.query.len > 0 and not view.search.done

proc cancel*(view: var Viewer) =
  ## Drops query state and all saved hits without touching the display.
  view.search = Search()
  view.current = 0
  view.waiting = false

proc reveal(view: var Viewer, doc: Document, state: TextBoxState) =
  ## Moves only when a requested result becomes available.
  if view.waiting and view.current < view.search.hits.len:
    let offset = view.search.hits[view.current]
    view.seek(doc, state, offset, view.search.query.len)
    view.waiting = false

proc tick*(view: var Viewer, doc: Document, state: TextBoxState) =
  ## Runs one bounded search step and wraps an outstanding next request.
  if view.searching:
    doc.scan(view.search)
    if view.search.done and view.current >= view.search.hits.len:
      view.current = 0
    view.reveal(doc, state)

proc find*(
  view: var Viewer,
  doc: Document,
  state: TextBoxState,
  query: string,
  backwards = false
) =
  ## Uses saved hits in either direction and resumes beyond a capped batch.
  if query != view.search.query:
    state.selector = state.cursor
  if query.len == 0:
    view.cancel()
    return
  if view.search.query.len == 0:
    view.origin = view.offset
  var start = view.origin
  if query == view.search.query:
    let
      count = view.search.hits.len
      same = view.search.backwards == backwards
      next = view.current + (if same: 1 else: -1)
    if count > 0 and view.current < count:
      if next in 0 ..< count or (view.search.done and not view.search.limited):
        view.current = (next + count) mod count
        view.waiting = true
        view.reveal(doc, state)
        return
      if same and view.searching:
        view.current = next
        view.waiting = true
        return
      let offset = view.search.hits[view.current]
      start = if backwards: offset + query.len - 1 else: offset + 1
    elif same:
      return
  view.search.start(query, start, backwards)
  view.current = 0
  view.waiting = true
  view.tick(doc, state)
