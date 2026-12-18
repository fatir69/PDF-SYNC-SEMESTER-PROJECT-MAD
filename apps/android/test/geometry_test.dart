import 'package:flutter_test/flutter_test.dart';
import 'package:pdf_sync/geometry.dart';

void main() {
  test('isNewer: newest updatedAt wins, deviceId breaks ties (same cases as packages/protocol)', () {
    expect(isNewer(2, 'a', thanUpdatedAt: 1, thanDeviceId: 'b'), isTrue);
    expect(isNewer(1, 'b', thanUpdatedAt: 2, thanDeviceId: 'a'), isFalse);
    expect(isNewer(1, 'b'), isTrue);
    expect(isNewer(1, 'b', thanUpdatedAt: 1, thanDeviceId: 'a'), isTrue);
    expect(isNewer(1, 'a', thanUpdatedAt: 1, thanDeviceId: 'b'), isFalse);
    expect(isNewer(1, 'b', thanUpdatedAt: 1, thanDeviceId: 'b'), isFalse);
  });

  test('lineRects merges characters per line and skips zero-size boxes', () {
    CharBox c(double l, double b, double r, double t) => (left: l, top: t, right: r, bottom: b);
    final rects = lineRects([
      c(72, 700, 80, 712), c(80, 700, 88, 712), c(88, 700, 88, 712), // last one has zero width
      c(72, 670, 80, 682.333), // next line
    ]);
    expect(rects, [[72, 700, 88, 712], [72, 670, 80, 682.33]]);
  });

  test('night matrix maps white to near-black and keeps black-on-white readable', () {
    List<double> apply(List<double> rgb) => [
          for (var row = 0; row < 3; row++)
            (nightMatrix[row * 5] * rgb[0] + nightMatrix[row * 5 + 1] * rgb[1] + nightMatrix[row * 5 + 2] * rgb[2] + nightMatrix[row * 5 + 4])
                .clamp(0, 255)
                .toDouble()
        ];
    expect(apply([255, 255, 255]), everyElement(lessThan(1)));
    expect(apply([0, 0, 0]), everyElement(255));
  });
}
