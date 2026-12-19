import std/math, windy, windy/platforms/win32/windefs

type WindowIcons* = array[2, HICON]

proc installIcons*(window: Window): WindowIcons =
  ## Use the executable's icon group for both the caption and the task switcher.
  let instance = GetModuleHandleW(nil)
  for kind, size in [ICON_SMALL: 16, ICON_BIG: 32]:
    let pixels = round(size.float32 * window.contentScale).int32
    let icon = LoadImageW(instance, MAKEINTRESOURCE(1), IMAGE_ICON, pixels, pixels, 0)
    if icon != 0:
      result[kind] = icon
      discard SendMessageW(window.getHWND(), WM_SETICON, kind, icon)

proc close*(icons: WindowIcons) =
  for icon in icons:
    if icon != 0:
      discard DestroyIcon(icon)
