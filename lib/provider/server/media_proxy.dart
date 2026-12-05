import 'dart:collection';
import 'dart:io';

import 'package:dio/dio.dart' hide Response;
import 'package:dio/dio.dart' as dio_lib;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shelf/shelf.dart';
import 'package:spotube/provider/dio/dio_provider.dart';
import 'package:spotube/utils/platform.dart';

/// One tokenized upstream. Real URL + headers; loopback hands mpv `/media/<token>`.
class MediaProxyEntry {
  final Uri origin;
  final Map<String, String> headers;

  const MediaProxyEntry(
      {required this.origin, this.headers = const <String, String>{}});
}

/// Token registry for video/audio rows. Bounded; no synthetic.
/// mpv applies headers only to the media it opened; picture + external audio
/// need separate tokenized loopback URLs.
class MediaProxyRegistry {
  static const defaultCapacity = 256;
  static String get loopbackHost =>
      kIsWindows ? 'localhost' : InternetAddress.loopbackIPv4.address;

  final int capacity;
  final LinkedHashMap<String, MediaProxyEntry> _entries =
      LinkedHashMap<String, MediaProxyEntry>();
  int _counter = 0;

  MediaProxyRegistry({this.capacity = defaultCapacity});

  Uri proxied({
    required Uri origin,
    required int port,
    String? userAgent,
    Map<String, String> headers = const <String, String>{},
  }) {
    final token = _register(origin, headers, userAgent: userAgent);
    return Uri.parse('http://$loopbackHost:$port/media/$token');
  }

  Uri proxiedStream({
    required Uri origin,
    required int port,
    String? userAgent,
    Map<String, String> headers = const <String, String>{},
  }) =>
      proxied(
          origin: origin, port: port, userAgent: userAgent, headers: headers);

  String _register(
    Uri origin,
    Map<String, String> headers, {
    String? userAgent,
  }) {
    _counter = (_counter + 1) & 0x7fffffff;
    final token =
        '${_counter.toRadixString(36)}${_entries.length.toRadixString(36)}';
    final merged = <String, String>{
      ...headers,
      if (userAgent != null && userAgent.isNotEmpty) 'user-agent': userAgent,
    };
    _entries[token] = MediaProxyEntry(origin: origin, headers: merged);
    while (_entries.length > capacity) {
      _entries.remove(_entries.keys.first);
    }
    return token;
  }

  MediaProxyEntry? resolve(String token) => _entries[token];
  bool contains(String token) => _entries.containsKey(token);
  void remove(String token) => _entries.remove(token);
  void clear() => _entries.clear();
}

final mediaProxyRegistryProvider =
    Provider<MediaProxyRegistry>((ref) => MediaProxyRegistry());

/// `GET` + `HEAD` `/media/<token>`. Range/seek; signed-URL expiry -> re-resolve
/// upstream. `googlevideoRedirectUri` rescue; no synthetic.
class MediaProxyRoutes {
  final Ref ref;
  final MediaProxyRegistry registry;

  MediaProxyRoutes(this.ref, {MediaProxyRegistry? registry})
      : registry = registry ?? ref.read(mediaProxyRegistryProvider);

  Future<Response> head(Request request, String token) =>
      _serve(request, token, method: 'HEAD');

  Future<Response> get(Request request, String token) =>
      _serve(request, token, method: 'GET');

  Future<Response> _serve(
    Request request,
    String token, {
    required String method,
  }) async {
    final entry = registry.resolve(token);
    if (entry == null) return Response.notFound('unknown media token');

    final range = request.headers['range'];
    final baseHeaders = <String, String>{
      ...entry.headers,
      if (range != null) 'Range': range,
      'Accept-Encoding': 'identity',
    };

    final dio = ref.read(appDioProvider);

    if (method == 'HEAD') {
      try {
        final resp = await dio.headUri<void>(
          entry.origin,
          options: Options(headers: baseHeaders, validateStatus: (_) => true),
        );
        final headers = _forwardHeaders(resp.headers.map);
        return Response(resp.statusCode ?? 200, headers: headers);
      } on DioException {
        // Retry via googlevideo redirector once, then 404 honestly.
        final rescue = googlevideoRedirectUri(entry.origin);
        if (rescue != entry.origin) {
          try {
            final resp = await dio.headUri<void>(
              rescue,
              options: Options(
                headers: baseHeaders,
                validateStatus: (_) => true,
              ),
            );
            return Response(resp.statusCode ?? 200,
                headers: _forwardHeaders(resp.headers.map));
          } on DioException {
            // fall through
          }
        }
        return Response.notFound('upstream unreachable');
      }
    }

    final upstreamRange = range ?? boundedMediaRange(entry.origin);

    Future<dio_lib.Response<dio_lib.ResponseBody>> fetch(
            Uri uri, String? rangeHeader) =>
        dio.getUri<dio_lib.ResponseBody>(
          uri,
          options: Options(
            headers: <String, String>{
              ...baseHeaders,
              if (rangeHeader != null) 'Range': rangeHeader,
            },
            responseType: ResponseType.stream,
            validateStatus: (_) => true,
          ),
        );

    dio_lib.Response<dio_lib.ResponseBody> resp;
    try {
      resp = await fetch(entry.origin, upstreamRange);
      if (resp.statusCode == 403 || resp.statusCode == 410) {
        final rescue = googlevideoRedirectUri(entry.origin);
        if (rescue != entry.origin) {
          resp = await fetch(rescue, upstreamRange)
              .timeout(const Duration(seconds: 4));
        }
      }
    } on DioException {
      final rescue = googlevideoRedirectUri(entry.origin);
      if (rescue != entry.origin) {
        try {
          resp = await fetch(rescue, upstreamRange)
              .timeout(const Duration(seconds: 4));
        } on DioException {
          return Response.notFound('upstream unreachable');
        }
      } else {
        return Response.notFound('upstream unreachable');
      }
    }

    final body = resp.data;
    final stream = body?.stream ?? const Stream<List<int>>.empty();
    return Response(
      resp.statusCode ?? 200,
      body: stream,
      headers: _forwardHeaders(resp.headers.map),
    );
  }

  Map<String, String> _forwardHeaders(Map<String, List<String>> headers) {
    const hopByHop = <String>{
      'connection',
      'keep-alive',
      'proxy-authenticate',
      'proxy-authorization',
      'te',
      'trailer',
      'transfer-encoding',
      'upgrade',
      'host',
      'content-length',
    };
    final out = <String, String>{};
    headers.forEach((key, values) {
      if (hopByHop.contains(key.toLowerCase())) return;
      if (values.isEmpty) return;
      out[key] = values.first;
    });
    return out;
  }

  MediaProxyEntry? resolveToken(String token) => registry.resolve(token);
}

Uri googlevideoRedirectUri(Uri url) {
  if (!url.host.endsWith('googlevideo.com')) return url;
  if (url.path != '/videoplayback') return url;
  return url.replace(host: 'redirector.googlevideo.com');
}

String? boundedMediaRange(Uri url) {
  // Open-ended `bytes=0-` can 403 on signed YouTube URLs. Bound using signed `clen`.
  final clen = int.tryParse(url.queryParameters['clen'] ?? '');
  if (clen == null || clen <= 0) return null;
  return 'bytes=0-${clen - 1}';
}
