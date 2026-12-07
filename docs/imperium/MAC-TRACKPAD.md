# Native macOS trackpad controls

- Pinch out/in in the tactical viewport to move the camera toward/away from the map.
- Hold **Option** and swipe with two fingers to pan. An Option-modified external
  wheel can also pan. An unmodified mouse wheel retains its original zoom behavior.
- The gestures move only the local camera; they do not simulate mouse buttons or
  send gameplay orders. Activation requires a focused game window and a loaded
  match, and is suppressed during selection drag, mouse capture and text entry.

SDL's Cocoa backend publishes pinch events natively. The reference Apple
fork's iOS touch translator is not used on Mac. SDL wheel events do not
distinguish the source reliably, so intentionally use a modifier for pan.

## Quick physical-device check

1. In a skirmish, pinch both ways slowly and quickly, including at the existing zoom limits.
2. Option-swipe horizontally, vertically and diagonally. Confirm the perceived direction with
   macOS Natural Scrolling enabled and disabled.
3. Check tap/click, two-finger secondary click, unit box selection, normal mouse-wheel zoom,
   and (if equipped) an external mouse. Try windowed, Retina and fullscreen.
4. In a menu/text field or after switching away, confirm the gestures do not move the camera.
   In a multiplayer test, verify camera movement with ordinary match checksum checks.
