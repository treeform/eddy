# Large files

Eddy checks the file size before opening it. Files over 2 MiB open in a
read-only memory map. Smaller files and files exactly at the threshold
remain editable by default. To change the threshold at build time, set
`-d:LargeFileThreshold=8388608` for 8 MiB, for example.

To open files of any size read-only, run `eddy --read-only file.txt` or
`eddy -r file.txt`. This applies to every file opened in that session.
Small files keep syntax highlighting, word wrap, search and copy.

## Navigation

Drag the scrollbar to jump by byte offset. Eddy estimates 80 bytes per row
for the thumb size. The status bar shows the byte offset of the first
visible row and the percentage through the file. There is no line index.

Use the wheel, arrow keys, Page Up and Page Down to scroll. Home and End
jump to the beginning and end of the file. Long lines wrap to fit the
window. Syntax highlighting stays off. Copy and Select Loaded Text operate
on the current window. Editing, replacing and saving are disabled.

## Search

Press Cmd+F on macOS or Ctrl+F on Windows and Linux. Literal, case-sensitive
search starts at the current position and wraps once. Press Enter or F3 for
the next hit and Shift+Enter or Shift+F3 for the previous one. Escape closes
Find and cancels the scan.

Eddy scans up to 2 MiB per frame and keeps at most 1,000 byte offsets. A
plus sign means more matches may exist. Continuing past the last result
starts another batch. A rare or missing query may still need to scan the
entire mapping.

## Memory and file changes

The operating system pages in mapped bytes on demand. Eddy decodes at most
64 KiB of source text per window. It normalizes line endings for display
and shows a replacement character for malformed UTF-8 or NUL bytes.
Search compares the original bytes.

The mapping has the size the file had when opened. Reopen a growing log to
see new data. Avoid truncating or rewriting a file while viewing it. Eddy
checks for truncation before accessing another window or search chunk,
but a concurrent write can race that check.
