// Pure helpers shared by the reader and sync; no Flutter or pdfrx imports, so they are unit-testable.

/// Newest edit wins; deviceId breaks ties so every device picks the same winner (same rule as the web app).
bool isNewer(int updatedAt, String deviceId, {int? thanUpdatedAt, String? thanDeviceId}) =>
    thanUpdatedAt == null ||
    updatedAt > thanUpdatedAt ||
    (updatedAt == thanUpdatedAt && deviceId.compareTo(thanDeviceId ?? '') > 0);

/// A character box in PDF points (origin bottom-left, so top > bottom).
typedef CharBox = ({double left, double top, double right, double bottom});

/// Merge selected characters into one rectangle per line, as [x1, y1, x2, y2] in PDF points —
/// the same renderer-neutral form the web app stores.
List<List<double>> lineRects(Iterable<CharBox> chars) {
  final lines = <List<double>>[];
  for (final c in chars) {
    if (c.right <= c.left || c.top <= c.bottom) continue; // zero-size boxes (spaces in some PDFs)
    final last = lines.isEmpty ? null : lines.last;
    final overlap = last == null ? 0.0 : (c.top < last[3] ? c.top : last[3]) - (c.bottom > last[1] ? c.bottom : last[1]);
    final minHeight = last == null ? 0.0 : ((c.top - c.bottom) < (last[3] - last[1]) ? c.top - c.bottom : last[3] - last[1]);
    if (last != null && overlap > minHeight / 2) {
      last[0] = c.left < last[0] ? c.left : last[0];
      last[1] = c.bottom < last[1] ? c.bottom : last[1];
      last[2] = c.right > last[2] ? c.right : last[2];
      last[3] = c.top > last[3] ? c.top : last[3];
    } else {
      lines.add([c.left, c.bottom, c.right, c.top]);
    }
  }
  return [for (final l in lines) [for (final v in l) (v * 100).roundToDouble() / 100]];
}

/// Night reading: invert lightness but keep hue — CSS `invert(1) hue-rotate(180deg)`, as a 5x4 color matrix.
const nightMatrix = <double>[
  0.574, -1.43, -0.144, 0, 255,
  -0.426, -0.43, -0.144, 0, 255,
  -0.426, -1.43, 0.856, 0, 255,
  0, 0, 0, 1, 0,
];
