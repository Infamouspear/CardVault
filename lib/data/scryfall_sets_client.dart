import 'dart:async';
import 'dart:convert';
import 'dart:io';

class CatalogHttpException implements Exception {
  final int status;
  final DateTime? retryAfter;
  const CatalogHttpException(this.status, this.retryAfter);
}

class CatalogResponse {
  final String? body, etag;
  final bool notModified;
  const CatalogResponse({this.body, this.etag, this.notModified = false});
}

abstract class SetCatalogClient {
  Future<CatalogResponse> fetch({String? etag});
  void close();
}

/// Only /sets is requested. Card/search/icon URLs are never followed.
class ScryfallSetsClient implements SetCatalogClient {
  HttpClient? _active;
  bool _closed = false;
  @override
  Future<CatalogResponse> fetch({String? etag}) async {
    if (_closed) throw StateError('Catalog client closed.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    _active = client;
    try {
      return await (() async {
        final request = await client.getUrl(
          Uri.https('api.scryfall.com', '/sets'),
        );
        request.followRedirects = false;
        request.headers.set(
          'User-Agent',
          'CardVault/0.1.1 (MTG booster tracker; set metadata only)',
        );
        request.headers.set('Accept', 'application/json');
        if (etag != null) request.headers.set('If-None-Match', etag);
        final response = await request.close();
        if (response.statusCode == 304) {
          return CatalogResponse(
            notModified: true,
            etag: response.headers.value('etag') ?? etag,
          );
        }
        if (response.statusCode != 200) {
          final value = response.headers.value('retry-after');
          DateTime? retry;
          if (value != null) {
            final seconds = int.tryParse(value);
            if (seconds != null && seconds >= 0) {
              retry = DateTime.now().toUtc().add(Duration(seconds: seconds));
            } else {
              try {
                retry = HttpDate.parse(value).toUtc();
              } catch (_) {}
            }
          }
          throw CatalogHttpException(response.statusCode, retry);
        }
        final bytes = <int>[];
        await for (final chunk in response) {
          bytes.addAll(chunk);
          if (bytes.length > 8 * 1024 * 1024) {
            throw const FormatException('Set catalog is too large.');
          }
        }
        return CatalogResponse(
          body: utf8.decode(bytes),
          etag: response.headers.value('etag'),
        );
      })().timeout(const Duration(seconds: 20));
    } finally {
      client.close(force: true);
      if (identical(_active, client)) _active = null;
    }
  }

  @override
  void close() {
    _closed = true;
    _active?.close(force: true);
  }
}
