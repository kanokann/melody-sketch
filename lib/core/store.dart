import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'model.dart';
import 'platform_bridge.dart';

class CorruptedSketchFile {
  const CorruptedSketchFile({
    required this.fileName,
    required this.path,
    required this.reason,
  });

  final String fileName;
  final String path;
  final String reason;
}

class SketchLoadResult {
  const SketchLoadResult({
    required this.projects,
    required this.corruptedFiles,
  });

  final List<SketchProject> projects;
  final List<CorruptedSketchFile> corruptedFiles;
}

class SketchStore {
  SketchStore._(this.rootDir);

  final Directory rootDir;
  Future<void> _writeTail = Future<void>.value();

  static const String _prefsFileName = 'preferences.json';
  static const String _sketchPrefix = 'sketch_';

  static Future<SketchStore> open({
    MelodyPlatformBridge? bridge,
    Directory? directory,
  }) async {
    final dir =
        directory ??
        Directory(
          await (bridge ?? MethodChannelPlatformBridge()).getStorageDir(),
        );
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return SketchStore._(dir);
  }

  Future<void> flush() => _writeTail;

  Future<T> _enqueueWrite<T>(Future<T> Function() action) {
    final next = _writeTail.then((_) => action(), onError: (_) => action());
    _writeTail = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> _atomicWriteText(File target, String content) async {
    final tmp = File(
      '${target.parent.path}/.${target.uri.pathSegments.last}.tmp',
    );
    final raf = await tmp.open(mode: FileMode.write);
    try {
      await raf.writeFrom(utf8.encode(content));
      await raf.flush();
    } finally {
      await raf.close();
    }
    await tmp.rename(target.path);
  }

  Future<GlobalPreferences> loadPreferences() async {
    final file = File('${rootDir.path}/$_prefsFileName');
    if (!await file.exists()) {
      return const GlobalPreferences();
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, Object?>) {
        return const GlobalPreferences();
      }
      return GlobalPreferences.fromJson(decoded);
    } catch (_) {
      return const GlobalPreferences();
    }
  }

  Future<void> savePreferences(GlobalPreferences prefs) {
    return _enqueueWrite(() async {
      final file = File('${rootDir.path}/$_prefsFileName');
      await _atomicWriteText(file, jsonEncode(prefs.toJson()));
    });
  }

  Future<void> saveProject(SketchProject project) {
    return _enqueueWrite(() async {
      final file = File('${rootDir.path}/$_sketchPrefix${project.id}.json');
      await _atomicWriteText(file, jsonEncode(project.toJson()));
    });
  }

  Future<void> deleteProject(String id) {
    return _enqueueWrite(() async {
      final file = File('${rootDir.path}/$_sketchPrefix$id.json');
      if (await file.exists()) {
        await file.delete();
      }
    });
  }

  Future<void> deleteCorruptedFile(String path) {
    return _enqueueWrite(() async {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    });
  }

  Future<SketchLoadResult> listProjects() async {
    await _writeTail;
    if (!await rootDir.exists()) {
      return const SketchLoadResult(
        projects: <SketchProject>[],
        corruptedFiles: <CorruptedSketchFile>[],
      );
    }

    final projects = <SketchProject>[];
    final corrupted = <CorruptedSketchFile>[];
    final entities = await rootDir.list().toList();

    for (final entity in entities) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.startsWith('.') ||
          name == _prefsFileName ||
          !name.endsWith('.json')) {
        continue;
      }
      try {
        final raw = await entity.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, Object?>) {
          throw const FormatException('根节点不是 JSON 对象');
        }
        projects.add(SketchProject.fromJson(decoded));
      } catch (e) {
        corrupted.add(
          CorruptedSketchFile(
            fileName: name,
            path: entity.path,
            reason: e.toString(),
          ),
        );
      }
    }

    projects.sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return SketchLoadResult(projects: projects, corruptedFiles: corrupted);
  }
}
