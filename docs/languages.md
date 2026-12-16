# Crimson Editor language files

Eddy keeps one JSON file per language in [data/languages](../data/languages).
The [index](../data/languages/index.json) lets an editor choose a language
before loading its keywords.

The definitions come from [Crimson Editor at 75d3567](https://github.com/igkang00/CrimsonEditor/tree/75d3567202d97e0fee3585a944c965e33623e2e8/runtime).
The [original MIT license](../data/languages/LICENSE.txt) accompanies the data.

## Eddy additions

Eddy bundles [additional definitions](../data/extra) alongside the converted
ones. Regenerating the Crimson files leaves these additions intact. To add a
language, put its JSON file in that directory, give it the same name as the
file stem, and add a match in [associations.nim](../src/eddy/associations.nim).
Rebuild the app to include the new definition.

Click the language in the status bar to see alternatives or turn colors off.
For example, `.mdx` defaults to database MDX and also offers MDX (Markdown)
and Markdown. The `.ex` list starts with Euphoria and includes Elixir.

For text formats, the optional `MARKUP` rule selects `MARKDOWN`, `RST`, or
`LINES`. Keyword groups with the range `LINE` color the whole line when a
literal prefix matches. The first match wins. Put specific prefixes such as
`+++ ` before `+` as in [diff.json](../data/extra/diff.json). The `LINES`
mode checks column one. Markdown and reStructuredText skip indentation.

Markdown tracks the character and width of each opening code fence.
Fenced code uses one color regardless of the language tag. Inline spans
and links are matched within a single line.

The [Nim definition](../data/extra/nim.json) uses `DIALECT` set to `NIM`.
Group 0 follows the [compiler's reserved words](https://github.com/nim-lang/Nim/blob/v2.4.0/compiler/lexer.nim#L34-L51).
Groups 1 and 2 cover common types and built-ins. Group 3 matches pragma
names inside `{. ... .}`. Eddy ignores underscores and ASCII case after
the first letter when matching Nim identifiers. Backticks protect quoted
names. Each line remembers the nesting depth of block comments.

## Regenerate

Run these commands from the Eddy repository.

```sh
git clone https://github.com/igkang00/CrimsonEditor.git tmp/CrimsonEditor
git -C tmp/CrimsonEditor checkout 75d3567202d97e0fee3585a944c965e33623e2e8
nim r tools/gen_languages.nim tmp/CrimsonEditor
nim r tests/tests.nim
```

The converter also accepts a runtime directory or a folder of matching
`.spc` and `.key` files. Pass a second path to write to a different folder.
It reads UTF-8 and falls back to Latin-1 for legacy files.

## Format

A small example shows how [Python](../data/languages/python.json) is stored.

```json
{
  "name": "python",
  "rules": {
    "CASESENSITIVE": "YES",
    "LINECOMMENT": "#",
    "QUOTATIONMARK1": "\""
  },
  "keywords": [
    {"group": 0, "range": "GLOBAL", "words": ["def", "if", "return"]}
  ]
}
```

- Rules come from `$NAME=value` at the start of a line. Names are uppercase.
  The last nonempty value wins. Spaces, tabs, backslashes and additional
  equals signs are literal. Omitted rules use Crimson defaults at highlight time.
- Each `[KEYWORDS0:GLOBAL]` section keeps its group number, range and words.
  Groups can repeat. Keep their order when building a lookup table. Only a
  `#` in the first column starts a comment, so indented `#define` survives.
  The optional `ignoreCase` and `noEmbolden` flags default to false.
- Range names are preserved verbatim in uppercase. Crimson treats keyword
  ranges other than `RANGE1` and `RANGE2` as global.
- The index lists all languages, including ones with no links. Try a lowercase
  extension without its dot first. Then check the first line and path for
  case-insensitive substrings, in order. The upstream `firstline.gui4cli`
  references missing `G4C` files. Eddy maps that pattern to `gui4cli`.

## Read a definition

```nim
import std/tables, eddy

let
  index = loadLanguageIndex("data/languages/index.json")
  name = index.extensions["py"]
  language = loadLanguage("data/languages/" & name & ".json")

doAssert language.rules["LINECOMMENT"] == "#"
```
