import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/models.dart';

/// The placeholder is not the content.
///
/// `Video.art` used to hash the id into a hue pair, so a feed that had not
/// arrived yet showed twenty unrelated gradients — a colour chart where a
/// loading state belonged. One neutral grey, the same for every card.
void main() {
  Video video(String id, double h1, double h2, {String thumbnail = ''}) => Video(
        id: id,
        title: 't',
        channel: 'c',
        views: '1 view',
        when: 'now',
        duration: '1:00',
        h1: h1,
        h2: h2,
        thumbnail: thumbnail,
      );

  test('every video waits in the same grey', () {
    final a = video('aaaaaaaaaaa', .12, .88);
    final b = video('zzzzzzzzzzz', .94, .31);
    final c = video('dQw4w9WgXcQ', 0, 0);

    expect(a.art.colors, b.art.colors);
    expect(b.art.colors, c.art.colors);
    expect(a.art.begin, b.art.begin);
    expect(a.art.end, b.art.end);
  });

  test('the grey does not depend on the id at all', () {
    // The hues are still on the model — several surfaces construct a Video with
    // them — but the artwork must ignore them.
    final sameHues = video('one', .62, .38);
    final otherHues = video('one', .20, .80);
    expect(sameHues.art.colors, otherHues.art.colors);
  });

  test('a live or long video waits in the same grey too', () {
    final thumbed = video('x', .3, .6, thumbnail: 'https://i.ytimg.com/x.jpg');
    expect(thumbed.art.colors, video('y', .3, .6).art.colors);
  });
}
