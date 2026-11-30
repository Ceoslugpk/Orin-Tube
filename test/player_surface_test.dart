import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show BoxFit;
import 'package:orintube/data/player_surface.dart';

void main() {
  group('resize', () {
    test('fit letterboxes', () {
      expect(resizeFitFor('fit'), BoxFit.contain);
    });

    test('zoom crops to fill', () {
      expect(resizeFitFor('zoom'), BoxFit.cover);
    });

    test('stretch distorts', () {
      expect(resizeFitFor('stretch'), BoxFit.fill);
    });

    test('unknown and null fall back to fit, never to a crop', () {
      expect(resizeFitFor(null), BoxFit.contain);
      expect(resizeFitFor('letterbox'), BoxFit.contain);
    });

    test('every choice maps to a distinct fit', () {
      final fits = {for (final (id, _) in resizeModeChoices) resizeFitFor(id)};
      expect(fits, hasLength(resizeModeChoices.length));
    });
  });

  group('fullscreen orientation', () {
    test('landscape locks both ways', () {
      expect(fullscreenOrientationsFor('landscape'), [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    });

    test('portrait locks both ways', () {
      expect(fullscreenOrientationsFor('portrait'), [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    });

    test('auto means no lock at all', () {
      expect(fullscreenOrientationsFor('auto'), isNull);
      expect(fullscreenOrientationsFor(null), isNull);
      expect(fullscreenOrientationsFor('sideways'), isNull);
    });
  });
}
