import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:apollo/updates/domain/desktop_release.dart';
import 'package:apollo/updates/domain/update_platform.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

enum DesktopPackage {
  macOS('macos-universal.dmg'),
  windows('windows-x64.zip');

  new(this.suffix);
  final String suffix;
}

const _corrupt = UpdateFailure(
  'Update verification failed. Download it again.',
);
const _timeout = Duration(seconds: 30);
const _assetHosts = {
  'github.com',
  'release-assets.githubusercontent.com',
  'objects.githubusercontent.com',
};

String _notes(Object? body) {
  if (body is! String) return '';
  final sections = body.split("## What's Changed");
  if (sections.length == 1 && body.startsWith('**Android** · Install')) {
    return '';
  }
  final text = sections.last
      .split('## New Contributors')
      .first
      .split('**Full Changelog**')
      .first
      .trim();
  return text.length > 4000 ? text.substring(0, 4000) : text;
}

final class GitHubDesktopReleases implements DesktopPackages {
  const new({
    required this.package,
    required this.createClient,
    required this.cacheDirectory,
    required this.launch,
  });

  final DesktopPackage package;
  final http.Client Function() createClient;
  final Future<Directory> Function() cacheDirectory;
  final Future<bool> Function(Uri) launch;

  String _name(String version) => 'apollo-v$version-${package.suffix}';

  @override
  bool get browserDownload => package == DesktopPackage.macOS;

  Uri _downloadUri(String version) => Uri.https(
    'github.com',
    '/jeph/apollo/releases/download/v$version/${_name(version)}',
  );

  Future<DesktopRelease?> latest(String installed) async {
    final client = createClient();
    try {
      final uri = Uri.https(
        'api.github.com',
        '/repos/jeph/apollo/releases/latest',
      );
      final response = await _get(client, uri);
      if (response.statusCode == 404) return null;
      if (response.statusCode != 200) {
        throw const HttpException('Release check failed');
      }
      final body = await _bounded(
        response,
        1024 * 1024,
      ).transform(utf8.decoder).join();
      return _parse(jsonDecode(body), installed);
    } on FormatException {
      throw invalidRelease;
    } finally {
      client.close();
    }
  }

  DesktopRelease? _parse(Object? json, String installed) {
    if (json is! Map<String, Object?> ||
        json['draft'] != false ||
        json['prerelease'] != false) {
      throw invalidRelease;
    }
    final tag = json['tag_name'];
    final assets = json['assets'];
    if (tag is! String || !tag.startsWith('v') || assets is! List<Object?>) {
      throw invalidRelease;
    }
    final version = tag.substring(1);
    if (!isNewerRelease(version, installed)) return null;
    final name = _name(version);
    final matches = assets.whereType<Map<String, Object?>>().where(
      (asset) => asset['name'] == name,
    );
    if (matches.singleOrNull case {
      'size': final int size,
      'digest': final String digest,
    }) {
      return DesktopRelease(
        version: version,
        size: size,
        digest: digest,
        notes: _notes(json['body']),
      );
    }
    throw invalidRelease;
  }

  Future<http.StreamedResponse> _get(http.Client client, Uri uri) {
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['User-Agent'] = 'Apollo-Desktop';
    return client.send(request).timeout(_timeout);
  }

  Future<http.StreamedResponse> _asset(
    http.Client client,
    String version,
  ) async {
    var uri = _downloadUri(version);
    for (var attempt = 0; attempt <= 4; attempt++) {
      final response = await _get(client, uri);
      if (response.statusCode == 200) return response;
      final location = response.headers['location'];
      if (!response.isRedirect || location == null) break;
      uri = uri.resolve(location);
      if (uri.scheme != 'https' || !_assetHosts.contains(uri.authority)) {
        throw invalidRelease;
      }
    }
    throw const HttpException('Asset download failed');
  }

  Stream<List<int>> _bounded(
    http.StreamedResponse response,
    int limit, {
    void Function(int)? progress,
  }) async* {
    var total = 0;
    await for (final bytes in response.stream.timeout(_timeout)) {
      total += bytes.length;
      if (total > limit) throw _corrupt;
      progress?.call(total * 100 ~/ limit);
      yield bytes;
    }
  }

  Future<File> _file() async {
    final cache = await cacheDirectory();
    return File.fromUri(cache.uri.resolve('apollo-update-${package.suffix}'));
  }

  @override
  Future<bool> ready(DesktopRelease release) async {
    final file = await _file();
    return file.existsSync() && file.lengthSync() == release.size;
  }

  @override
  Future<void> discard() async {
    final file = await _file();
    if (file.existsSync()) await file.delete();
  }

  Future<void> _verify(File file, DesktopRelease release) async {
    if (await file.length() != release.size ||
        'sha256:${await sha256.bind(file.openRead()).single}' !=
            release.digest) {
      throw _corrupt;
    }
  }

  @override
  Future<void> download(
    DesktopRelease release,
    void Function(int) progress,
  ) async {
    if (browserDownload) {
      if (await launch(_downloadUri(release.version))) return;
      throw const UpdateFailure('Couldn’t open the download in your browser.');
    }
    final file = await _file();
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('apollo-update-');
    final temporary = File.fromUri(staging.uri.resolve('download'));
    final client = createClient();
    try {
      final response = await _asset(client, release.version);
      final sink = temporary.openWrite();
      try {
        await sink.addStream(
          _bounded(response, release.size, progress: progress),
        );
      } finally {
        await sink.close();
      }
      await _verify(temporary, release);
      await temporary.rename(file.path);
    } finally {
      client.close();
      await staging.delete(recursive: true);
    }
  }

  @override
  Future<bool> open(DesktopRelease release) async {
    final file = await _file();
    try {
      await _verify(file, release);
    } on FileSystemException {
      throw _corrupt;
    }
    return await launch(file.uri);
  }
}
