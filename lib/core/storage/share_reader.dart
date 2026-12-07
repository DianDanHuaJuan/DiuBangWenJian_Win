import 'dart:io';

import 'package:path/path.dart' as p;

import 'storage_root.dart';
import 'storage_root_store.dart';

/// 共享区列举 / 删除（当前根 ∪ 历史 path 根；SAF 阶段后续）。
class ShareReader {
  ShareReader({required StorageRootStore rootStore}) : _roots = rootStore;

  final StorageRootStore _roots;

  /// 兼容旧调用：当前根（+可选历史）顶层仅文件扁平列表。
  Future<List<ShareEntry>> listFiles({bool includeHistory = true}) async {
    final current = await _roots.ensureCurrent();
    final roots = <StorageRoot>[current];
    if (includeHistory) {
      roots.addAll(await _roots.historyRoots());
    }
    final out = <ShareEntry>[];
    for (final root in roots) {
      if (root.revoked || root.kind != StorageRootKind.path) continue;
      out.addAll(
        await listDirectory(rootId: root.id, relativePath: '', filesOnly: true),
      );
    }
    out.sort((a, b) => b.modifiedAtMs.compareTo(a.modifiedAtMs));
    return out;
  }

  /// 列举某根下相对目录的直接子项（文件+文件夹）。
  Future<List<ShareEntry>> listDirectory({
    required String rootId,
    String relativePath = '',
    bool filesOnly = false,
  }) async {
    final root = await _findRoot(rootId);
    if (root == null || root.revoked || root.kind != StorageRootKind.path) {
      return const [];
    }
    // 空相对路径 = 共享根本身，必须可列；非空才做安全校验。
    if (relativePath.isNotEmpty && !_isSafeRelative(relativePath)) {
      return const [];
    }

    final dirPath = relativePath.isEmpty
        ? root.uriOrPath
        : p.join(root.uriOrPath, relativePath);
    final canonicalRoot = p.normalize(root.uriOrPath);
    final canonicalDir = p.normalize(dirPath);
    if (!p.isWithin(canonicalRoot, canonicalDir) &&
        canonicalDir != canonicalRoot) {
      return const [];
    }

    final dir = Directory(canonicalDir);
    if (!await dir.exists()) return const [];

    final out = <ShareEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (name.startsWith('.')) continue;
      final isDir = entity is Directory;
      if (filesOnly && isDir) continue;
      if (entity is! File && entity is! Directory) continue;

      final rel = relativePath.isEmpty ? name : p.join(relativePath, name);
      final stat = await entity.stat();
      out.add(
        ShareEntry(
          rootId: root.id,
          rootDisplayName: root.displayName,
          fileName: name,
          relativePath: rel.replaceAll('\\', '/'),
          absolutePath: entity.path,
          sizeBytes: isDir ? 0 : stat.size,
          modifiedAtMs: stat.modified.millisecondsSinceEpoch,
          isDirectory: isDir,
        ),
      );
    }

    out.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      return b.modifiedAtMs.compareTo(a.modifiedAtMs);
    });
    return out;
  }

  /// 可用根列表（当前 + 未吊销历史）。
  Future<List<StorageRoot>> listAccessibleRoots({
    bool includeHistory = true,
  }) async {
    final current = await _roots.ensureCurrent();
    final out = <StorageRoot>[];
    if (!current.revoked && current.kind == StorageRootKind.path) {
      out.add(current);
    }
    if (includeHistory) {
      for (final r in await _roots.historyRoots()) {
        if (!r.revoked && r.kind == StorageRootKind.path) out.add(r);
      }
    }
    return out;
  }

  Future<bool> deleteEntry({
    required String rootId,
    required String relativePath,
  }) async {
    final root = await _findRoot(rootId);
    if (root == null || root.revoked || root.kind != StorageRootKind.path) {
      return false;
    }
    if (!_isSafeRelative(relativePath) || relativePath.isEmpty) return false;

    final joined = p.normalize(p.join(root.uriOrPath, relativePath));
    final canonicalRoot = p.normalize(root.uriOrPath);
    if (!p.isWithin(canonicalRoot, joined)) return false;

    final type = await FileSystemEntity.type(joined, followLinks: false);
    if (type == FileSystemEntityType.file) {
      await File(joined).delete();
      return true;
    }
    if (type == FileSystemEntityType.directory) {
      await Directory(joined).delete(recursive: true);
      return true;
    }
    return false;
  }

  /// 在共享根下创建子目录。父目录须已存在；同名已存在返回 `exists`。
  Future<({bool ok, String? relativePath, String? error})> createDirectory({
    required String rootId,
    required String parentRelativePath,
    required String name,
  }) async {
    final root = await _findRoot(rootId);
    if (root == null || root.revoked || root.kind != StorageRootKind.path) {
      return (ok: false, relativePath: null, error: 'root unavailable');
    }
    final parent = parentRelativePath.replaceAll('\\', '/').trim();
    if (parent.isNotEmpty && !_isSafeRelative(parent)) {
      return (ok: false, relativePath: null, error: 'invalid path');
    }
    final folderName = name.trim();
    if (folderName.isEmpty ||
        folderName == '.' ||
        folderName == '..' ||
        folderName.contains('/') ||
        folderName.contains('\\') ||
        folderName.contains('\x00') ||
        !_isSafeRelative(folderName)) {
      return (ok: false, relativePath: null, error: 'invalid name');
    }

    final parentAbs = parent.isEmpty
        ? p.normalize(root.uriOrPath)
        : p.normalize(p.join(root.uriOrPath, parent));
    final canonicalRoot = p.normalize(root.uriOrPath);
    if (!p.isWithin(canonicalRoot, parentAbs) && parentAbs != canonicalRoot) {
      return (ok: false, relativePath: null, error: 'out of scope');
    }
    final parentDir = Directory(parentAbs);
    if (!await parentDir.exists()) {
      return (ok: false, relativePath: null, error: 'parent missing');
    }
    final joined = p.normalize(p.join(parentAbs, folderName));
    if (!p.isWithin(canonicalRoot, joined)) {
      return (ok: false, relativePath: null, error: 'out of scope');
    }
    final rel = parent.isEmpty ? folderName : '$parent/$folderName';
    final existing = await FileSystemEntity.type(joined, followLinks: false);
    if (existing != FileSystemEntityType.notFound) {
      return (ok: false, relativePath: rel.replaceAll('\\', '/'), error: 'exists');
    }
    await Directory(joined).create(recursive: false);
    return (ok: true, relativePath: rel.replaceAll('\\', '/'), error: null);
  }

  /// 同目录重命名文件或文件夹；不覆盖已存在目标。
  Future<({bool ok, String? relativePath, String? error})> renameEntry({
    required String rootId,
    required String parentRelativePath,
    required String fromName,
    required String toName,
  }) async {
    final root = await _findRoot(rootId);
    if (root == null || root.revoked || root.kind != StorageRootKind.path) {
      return (ok: false, relativePath: null, error: 'root unavailable');
    }
    final parent = parentRelativePath.replaceAll('\\', '/').trim();
    if (parent.isNotEmpty && !_isSafeRelative(parent)) {
      return (ok: false, relativePath: null, error: 'invalid path');
    }
    final from = fromName.trim();
    final to = toName.trim();
    final nameErr = _validateBareName(from) ?? _validateBareName(to);
    if (nameErr != null) {
      return (ok: false, relativePath: null, error: nameErr);
    }
    if (from == to) {
      final rel = parent.isEmpty ? from : '$parent/$from';
      return (ok: true, relativePath: rel.replaceAll('\\', '/'), error: null);
    }

    final parentAbs = parent.isEmpty
        ? p.normalize(root.uriOrPath)
        : p.normalize(p.join(root.uriOrPath, parent));
    final canonicalRoot = p.normalize(root.uriOrPath);
    if (!p.isWithin(canonicalRoot, parentAbs) && parentAbs != canonicalRoot) {
      return (ok: false, relativePath: null, error: 'out of scope');
    }
    final fromAbs = p.normalize(p.join(parentAbs, from));
    final toAbs = p.normalize(p.join(parentAbs, to));
    if (!p.isWithin(canonicalRoot, fromAbs) ||
        !p.isWithin(canonicalRoot, toAbs)) {
      return (ok: false, relativePath: null, error: 'out of scope');
    }
    final fromType = await FileSystemEntity.type(fromAbs, followLinks: false);
    if (fromType == FileSystemEntityType.notFound) {
      return (ok: false, relativePath: null, error: 'not found');
    }
    final toType = await FileSystemEntity.type(toAbs, followLinks: false);
    final caseOnly = from.toLowerCase() == to.toLowerCase() && from != to;
    if (toType != FileSystemEntityType.notFound && !caseOnly) {
      final rel = parent.isEmpty ? to : '$parent/$to';
      return (
        ok: false,
        relativePath: rel.replaceAll('\\', '/'),
        error: 'exists',
      );
    }
    try {
      if (fromType == FileSystemEntityType.directory) {
        await Directory(fromAbs).rename(toAbs);
      } else {
        await File(fromAbs).rename(toAbs);
      }
      final rel = parent.isEmpty ? to : '$parent/$to';
      return (ok: true, relativePath: rel.replaceAll('\\', '/'), error: null);
    } catch (_) {
      return (ok: false, relativePath: null, error: 'rename failed');
    }
  }

  static String? _validateBareName(String name) {
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains('/') ||
        name.contains('\\') ||
        name.contains('\x00') ||
        !_isSafeRelative(name)) {
      return 'invalid name';
    }
    return null;
  }

  Future<StorageRoot?> _findRoot(String rootId) async {
    final current = await _roots.ensureCurrent();
    if (current.id == rootId) return current;
    for (final root in await _roots.historyRoots()) {
      if (root.id == rootId) return root;
    }
    return null;
  }

  static bool _isSafeRelative(String relativePath) {
    if (relativePath.contains('..')) return false;
    if (relativePath.contains('\\')) return false;
    if (relativePath.startsWith('/')) return false;
    return true;
  }
}

class ShareEntry {
  const ShareEntry({
    required this.rootId,
    required this.rootDisplayName,
    required this.fileName,
    required this.absolutePath,
    required this.sizeBytes,
    required this.modifiedAtMs,
    this.relativePath = '',
    this.isDirectory = false,
  });

  final String rootId;
  final String rootDisplayName;
  final String fileName;

  /// 相对共享根的路径（`a/b.txt`）；顶层文件即文件名。
  final String relativePath;
  final String absolutePath;
  final int sizeBytes;
  final int modifiedAtMs;
  final bool isDirectory;
}
