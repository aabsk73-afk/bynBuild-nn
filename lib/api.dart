import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const _netError = 'تعذّر الوصول للخادم، تحقق من الإنترنت والرابط';

class ApiException implements Exception {
  ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class RemoteFile {
  RemoteFile({required this.name, required this.size, required this.modified});

  final String name;
  final int size;
  final DateTime modified;

  factory RemoteFile.fromJson(Map<String, dynamic> j) => RemoteFile(
        name: j['name'] as String,
        size: (j['size'] as num).toInt(),
        modified: DateTime.parse(j['modified'] as String).toLocal(),
      );
}

class Settings {
  static const _urlKey = 'server_url';
  static const _tokenKey = 'token';

  static Future<({String url, String token})> load() async {
    final p = await SharedPreferences.getInstance();
    return (
      url: p.getString(_urlKey) ?? '',
      token: p.getString(_tokenKey) ?? '',
    );
  }

  static Future<void> save(String url, String token) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_urlKey, url.trim());
    await p.setString(_tokenKey, token.trim());
  }
}

class FileApi {
  FileApi(this.baseUrl, this.token);

  final String baseUrl;
  final String token;

  Map<String, String> get _auth => {'Authorization': 'Bearer $token'};

  Uri _uri(String path, [Map<String, String>? query]) {
    if (!baseUrl.startsWith('http')) {
      throw ApiException('رابط الخادم غير صالح، يجب أن يبدأ بـ http أو https');
    }
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    return Uri.parse('$base$path').replace(queryParameters: query);
  }

  void _checkStatus(int code) {
    if (code == 200) return;
    if (code == 401) throw ApiException('الرمز السري غير صحيح');
    if (code == 413) throw ApiException('حجم الملف أكبر من المسموح');
    throw ApiException('الخادم أعاد خطأ ($code)');
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException('انتهت مهلة الاتصال بالخادم');
    } on SocketException {
      throw ApiException(_netError);
    } on http.ClientException {
      throw ApiException(_netError);
    } on FormatException {
      throw ApiException('ردّ الخادم غير صالح');
    }
  }

  Future<List<RemoteFile>> list() => _guard(() async {
        final res = await http
            .get(_uri('/list'), headers: _auth)
            .timeout(const Duration(seconds: 20));
        _checkStatus(res.statusCode);
        final data =
            jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final files = (data['files'] as List)
            .map((e) => RemoteFile.fromJson(e as Map<String, dynamic>))
            .toList();
        files.sort((a, b) => b.modified.compareTo(a.modified));
        return files;
      });

  Future<void> upload(File file, String name,
          {void Function(double)? onProgress}) =>
      _guard(() async {
        final total = await file.length();
        final req = http.StreamedRequest('POST', _uri('/upload'))
          ..headers.addAll({
            ..._auth,
            'Content-Type': 'application/octet-stream',
            'X-Filename': Uri.encodeComponent(name),
          })
          ..contentLength = total;

        var sent = 0;
        final body = file.openRead().map((chunk) {
          sent += chunk.length;
          onProgress?.call(total == 0 ? 1 : sent / total);
          return chunk;
        });
        final sending = req.sink
            .addStream(body)
            .then((_) => req.sink.close())
            .catchError((_) {});

        final streamed =
            await req.send().timeout(const Duration(minutes: 15));
        final res = await http.Response.fromStream(streamed);
        await sending;
        _checkStatus(res.statusCode);
      });

  Future<File> download(String name, Directory dir) => _guard(() async {
        final client = http.Client();
        try {
          final req = http.Request('GET', _uri('/file', {'name': name}))
            ..headers.addAll(_auth);
          final res =
              await client.send(req).timeout(const Duration(minutes: 10));
          _checkStatus(res.statusCode);
          final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
          final file = File('${dir.path}/$safe');
          await res.stream.pipe(file.openWrite());
          return file;
        } finally {
          client.close();
        }
      });
}
