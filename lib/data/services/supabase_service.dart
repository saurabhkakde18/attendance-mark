import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Connection parameters for the Attendence Mark Supabase backend and Storage bucket.
class SupabaseConfig {
  const SupabaseConfig({
    this.url = defaultUrl,
    this.publishableKey = defaultPublishableKey,
    this.bucketName = defaultBucket,
  });

  static const String defaultUrl = 'https://mnwglrukhxqttxrdftav.supabase.co';
  static const String defaultPublishableKey =
      'sb_publishable_pmAA3PQ1vEXE3vJAeshIWw_mlVtDtDr';
  static const String defaultBucket = 'attendence-mark-files';

  final String url;
  final String publishableKey;
  final String bucketName;

  String get normalizedUrl => url.trim().replaceAll(RegExp(r'/+$'), '');
  String get normalizedKey => publishableKey.trim();
  String get normalizedBucket =>
      bucketName.trim().isEmpty ? defaultBucket : bucketName.trim();

  bool get isConfigured =>
      normalizedUrl.startsWith('http') && normalizedKey.isNotEmpty;
}

/// Diagnostic result returned by [SupabaseService.testConnection].
class SupabaseConnectionStatus {
  const SupabaseConnectionStatus({
    required this.ok,
    required this.tablesReady,
    required this.bucketReady,
    required this.message,
  });

  final bool ok;
  final bool tablesReady;
  final bool bucketReady;
  final String message;
}

/// Exception thrown when a Supabase PostgREST or Storage API call fails.
class SupabaseException implements Exception {
  const SupabaseException({
    required this.statusCode,
    required this.message,
    this.code,
  });

  final int statusCode;
  final String message;
  final String? code;

  bool get isMissingTable =>
      code == 'PGRST205' ||
      message.contains('Could not find the table') ||
      (statusCode == 404 && code != 'BucketNotFound');

  @override
  String toString() =>
      code != null ? 'Supabase ($statusCode/$code): $message' : 'Supabase ($statusCode): $message';
}

/// Lightweight REST & Storage client targeting Supabase without extra native plugins.
class SupabaseService {
  SupabaseService({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;

  static const Duration _timeout = Duration(seconds: 20);

  Map<String, String> _headers(
    SupabaseConfig config, {
    Map<String, String>? extra,
  }) {
    final key = config.normalizedKey;
    final headers = <String, String>{
      'apikey': key,
      // Legacy anon JWT keys expect Authorization: Bearer; sb_publishable_ keys use apikey only.
      if (key.startsWith('eyJ')) 'Authorization': 'Bearer $key',
    };
    if (extra != null) {
      headers.addAll(extra);
    }
    return headers;
  }

  /// Checks both PostgREST table availability and Storage bucket access.
  Future<SupabaseConnectionStatus> testConnection(SupabaseConfig config) async {
    if (!config.isConfigured) {
      return const SupabaseConnectionStatus(
        ok: false,
        tablesReady: false,
        bucketReady: false,
        message: 'Supabase URL and Publishable Key are not configured.',
      );
    }

    var tablesReady = false;
    var bucketReady = false;
    String? detail;

    try {
      final tableRes = await _httpClient
          .get(
            Uri.parse(
              '${config.normalizedUrl}/rest/v1/company_settings?select=id&limit=1',
            ),
            headers: _headers(config),
          )
          .timeout(_timeout);

      if (tableRes.statusCode >= 200 && tableRes.statusCode < 300) {
        tablesReady = true;
      } else {
        detail = _extractErrorMessage(tableRes.body) ??
            'Tables HTTP ${tableRes.statusCode}';
      }
    } catch (e) {
      detail = 'Network error: $e';
    }

    try {
      final bucketRes = await _httpClient
          .post(
            Uri.parse(
              '${config.normalizedUrl}/storage/v1/object/list/${Uri.encodeComponent(config.normalizedBucket)}',
            ),
            headers: _headers(config, extra: {
              'Content-Type': 'application/json',
            }),
            body: jsonEncode({'prefix': '', 'limit': 1, 'offset': 0}),
          )
          .timeout(_timeout);

      if (bucketRes.statusCode >= 200 && bucketRes.statusCode < 300) {
        bucketReady = true;
      } else {
        final msg = _extractErrorMessage(bucketRes.body) ??
            'Bucket HTTP ${bucketRes.statusCode}';
        detail = detail == null ? msg : '$detail | $msg';
      }
    } catch (e) {
      final msg = 'Bucket network error: $e';
      detail = detail == null ? msg : '$detail | $msg';
    }

    if (tablesReady && bucketReady) {
      return SupabaseConnectionStatus(
        ok: true,
        tablesReady: true,
        bucketReady: true,
        message:
            'Connected to Supabase & bucket "${config.normalizedBucket}".',
      );
    }

    if (!tablesReady && !bucketReady) {
      return SupabaseConnectionStatus(
        ok: false,
        tablesReady: false,
        bucketReady: false,
        message:
            'Reachable, but database tables & bucket "${config.normalizedBucket}" are not set up yet. Run supabase/setup.sql in Supabase SQL Editor. (${detail ?? ''})',
      );
    }

    return SupabaseConnectionStatus(
      ok: false,
      tablesReady: tablesReady,
      bucketReady: bucketReady,
      message: tablesReady
          ? 'Tables connected, but bucket "${config.normalizedBucket}" missing/inaccessible (${detail ?? ''}). Run supabase/setup.sql.'
          : 'Bucket ready, but database tables not found (${detail ?? ''}). Run supabase/setup.sql.',
    );
  }

  /// Inserts or updates a row in [table] via PostgREST `on_conflict=id`.
  Future<void> upsertRow({
    required SupabaseConfig config,
    required String table,
    required Map<String, Object?> payload,
  }) async {
    final bodyPayload = Map<String, Object?>.from(payload);
    for (var attempt = 0; attempt < 5; attempt++) {
      final res = await _httpClient
          .post(
            Uri.parse('${config.normalizedUrl}/rest/v1/$table?on_conflict=id'),
            headers: _headers(config, extra: {
              'Content-Type': 'application/json',
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            }),
            body: jsonEncode(bodyPayload),
          )
          .timeout(_timeout);

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return;
      }

      final ex = _buildException(res);
      if (ex.code == 'PGRST204') {
        final match = RegExp(r"Could not find the '([^']+)' column")
            .firstMatch(ex.message);
        final missingCol = match?.group(1);
        if (missingCol != null && bodyPayload.containsKey(missingCol)) {
          bodyPayload.remove(missingCol);
          continue;
        }
      }
      throw ex;
    }
  }

  /// Deletes a row by primary key [id] from [table].
  Future<void> deleteRow({
    required SupabaseConfig config,
    required String table,
    required String id,
  }) async {
    final res = await _httpClient
        .delete(
          Uri.parse(
            '${config.normalizedUrl}/rest/v1/$table?id=eq.${Uri.encodeComponent(id)}',
          ),
          headers: _headers(config),
        )
        .timeout(_timeout);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _buildException(res);
    }
  }

  /// Fetches all rows from a Supabase Postgres [table].
  Future<List<Map<String, dynamic>>> fetchTable({
    required SupabaseConfig config,
    required String table,
    String? orderBy,
  }) async {
    final query = orderBy == null ? 'select=*' : 'select=*&order=$orderBy';
    final res = await _httpClient
        .get(
          Uri.parse('${config.normalizedUrl}/rest/v1/$table?$query'),
          headers: _headers(config),
        )
        .timeout(_timeout);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _buildException(res);
    }

    final decoded = jsonDecode(res.body);
    if (decoded is! List) return const [];
    return decoded.whereType<Map<String, dynamic>>().toList();
  }

  /// Uploads or replaces a file inside the configured Storage bucket.
  Future<String> uploadFile({
    required SupabaseConfig config,
    required String objectPath,
    required List<int> bytes,
    required String contentType,
  }) async {
    final encodedPath = _encodeObjectPath(objectPath);
    final uri = Uri.parse(
      '${config.normalizedUrl}/storage/v1/object/${Uri.encodeComponent(config.normalizedBucket)}/$encodedPath',
    );
    final res = await _httpClient
        .post(
          uri,
          headers: _headers(config, extra: {
            'Content-Type': contentType,
            'x-upsert': 'true',
            'cache-control': '3600',
          }),
          body: bytes,
        )
        .timeout(_timeout);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _buildException(res);
    }
    return objectPath.replaceAll(RegExp(r'^/+'), '');
  }

  /// Downloads file bytes from the configured Storage bucket.
  Future<Uint8List> downloadFile({
    required SupabaseConfig config,
    required String objectPath,
  }) async {
    final encodedPath = _encodeObjectPath(objectPath);
    final uri = Uri.parse(
      '${config.normalizedUrl}/storage/v1/object/${Uri.encodeComponent(config.normalizedBucket)}/$encodedPath',
    );
    final res = await _httpClient
        .get(uri, headers: _headers(config))
        .timeout(_timeout);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _buildException(res);
    }
    return res.bodyBytes;
  }

  /// Lists object names under [prefix] inside the configured Storage bucket.
  Future<List<String>> listFiles({
    required SupabaseConfig config,
    String prefix = '',
  }) async {
    final res = await _httpClient
        .post(
          Uri.parse(
            '${config.normalizedUrl}/storage/v1/object/list/${Uri.encodeComponent(config.normalizedBucket)}',
          ),
          headers: _headers(config, extra: {'Content-Type': 'application/json'}),
          body: jsonEncode({
            'prefix': prefix,
            'limit': 100,
            'offset': 0,
            'sortBy': {'column': 'created_at', 'order': 'desc'},
          }),
        )
        .timeout(_timeout);

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw _buildException(res);
    }

    final decoded = jsonDecode(res.body);
    if (decoded is! List) return const [];
    final names = <String>[];
    for (final item in decoded) {
      if (item is Map<String, dynamic>) {
        final name = item['name'] as String?;
        final id = item['id'];
        if (name != null && id != null) {
          names.add(prefix.isEmpty ? name : '$prefix/$name');
        }
      }
    }
    return names;
  }

  static String _encodeObjectPath(String objectPath) {
    final clean = objectPath.replaceAll(RegExp(r'^/+'), '');
    return clean.split('/').map(Uri.encodeComponent).join('/');
  }

  SupabaseException _buildException(http.Response res) {
    String? code;
    String msg = 'HTTP ${res.statusCode}';
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map<String, dynamic>) {
        code = (decoded['code'] ?? decoded['error'])?.toString();
        msg = (decoded['message'] ?? decoded['error'] ?? res.body).toString();
      } else if (res.body.isNotEmpty) {
        msg = res.body;
      }
    } catch (_) {
      if (res.body.isNotEmpty) msg = res.body;
    }
    return SupabaseException(
      statusCode: res.statusCode,
      code: code,
      message: msg,
    );
  }

  String? _extractErrorMessage(String body) {
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final code = decoded['code'] ?? decoded['error'];
        final message = decoded['message'];
        if (code != null && message != null) return '$code: $message';
        if (message != null) return message.toString();
        if (code != null) return code.toString();
      }
    } catch (_) {}
    return body;
  }
}
