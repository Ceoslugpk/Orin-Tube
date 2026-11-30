import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Minimal transport so the core stays dependency-free and testable.
///
/// The app injects the same interface backed by dio (retries, proxies,
/// certificate pinning for our own sync server) — nothing in the extractor
/// knows which one it is talking to.
abstract class HttpTransport {
  Future<HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 25),
    bool followRedirects = true,
  });

  /// Opens a byte range. Returning a *stream* (not a buffer) is what lets the
  /// downloader write to disk as bytes arrive instead of holding a 500 MB
  /// video body in RAM.
  Future<RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 25),
  });
}

class HttpResponse {
  const HttpResponse(this.statusCode, this.body, this.headers);
  final int statusCode;
  final String body;
  final Map<String, String> headers;

  bool get ok => statusCode >= 200 && statusCode < 300;
  Map<String, dynamic> get json => jsonDecode(body) as Map<String, dynamic>;
  List<dynamic> get jsonList => jsonDecode(body) as List<dynamic>;
}

/// A ranged response. `totalBytes` is the length of the *whole* resource as
/// reported by `Content-Range`, which is what the resume maths needs.
class RangeResponse {
  const RangeResponse(this.statusCode, this.bytes, this.totalBytes);
  final int statusCode;
  final Stream<List<int>> bytes;
  final int? totalBytes;

  bool get ok => statusCode == 200 || statusCode == 206;

  /// True when the server honoured the Range header, i.e. resuming is safe.
  /// A plain 200 means it ignored us and restarted from byte 0.
  bool get partial => statusCode == 206;
}

class IoHttpTransport implements HttpTransport {
  IoHttpTransport({HttpClient? client})
      : _client = client ??
            (HttpClient()..connectionTimeout = const Duration(seconds: 20));

  final HttpClient _client;

  @override
  Future<HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 25),
    bool followRedirects = true,
  }) async {
    final req = await _client.openUrl(method, uri).timeout(timeout);
    req.followRedirects = followRedirects;
    headers.forEach(req.headers.set);
    if (body != null) {
      final bytes = utf8.encode(body);
      req.headers.contentLength = bytes.length;
      req.add(bytes);
    }
    final res = await req.close().timeout(timeout);
    // NOTE: no gzip.decoder here. HttpClient.autoUncompress is true by default
    // and already decompresses; transforming again corrupts every response.
    final raw = await res
        .fold<List<int>>(<int>[], (a, b) => a..addAll(b))
        .timeout(timeout)
        .catchError((_) async => <int>[]);
    return HttpResponse(
      res.statusCode,
      utf8.decode(raw, allowMalformed: true),
      _mapHeaders(res.headers),
    );
  }

  @override
  Future<RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final req = await _client.getUrl(uri).timeout(timeout);
    req.followRedirects = true;
    // YouTube throttles unbounded GETs; every request is ranged.
    req.headers.set(
      HttpHeaders.rangeHeader,
      end == null ? 'bytes=$start-' : 'bytes=$start-$end',
    );
    headers.forEach(req.headers.set);
    final res = await req.close().timeout(timeout);
    return RangeResponse(
      res.statusCode,
      res,
      _totalFromContentRange(
              res.headers.value(HttpHeaders.contentRangeHeader),) ??
          (res.statusCode == 200 ? res.contentLength : null),
    );
  }

  /// `Content-Range: bytes 0-1023/987654` → 987654 (null when `*` or absent).
  static int? _totalFromContentRange(String? value) {
    if (value == null) return null;
    final slash = value.lastIndexOf('/');
    if (slash < 0) return null;
    final total = value.substring(slash + 1).trim();
    return int.tryParse(total);
  }

  static Map<String, String> _mapHeaders(HttpHeaders headers) {
    final out = <String, String>{};
    headers.forEach((name, values) => out[name] = values.join(','));
    return out;
  }
}

extension RangeProbe on HttpTransport {
  /// Cheap "will this URL actually give me bytes?" check — used by the
  /// verification tool and before starting a long download, so a dead stream
  /// fails in 200 ms instead of after the user waits for a queue slot.
  Future<(int, int)> sendRangeProbe(String url, {int bytes = 1024}) async {
    final res = await openRange(Uri.parse(url), end: bytes - 1);
    var count = 0;
    await for (final chunk in res.bytes) {
      count += chunk.length;
    }
    return (res.statusCode, count);
  }
}
