// 跨平台 SQLite 工厂。
//
// sqflite 只支持 Android/iOS/macOS；Windows/Linux 桌面需要 sqflite_common_ffi。
// 这里在首次访问数据库前完成初始化，并把数据库放到应用支持目录。
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

bool get _isDesktop => Platform.isWindows || Platform.isLinux;

bool _initialized = false;

/// 在打开数据库前调用；重复调用无副作用。
Future<void> ensureDatabaseFactory() async {
  if (_initialized) return;
  if (_isDesktop) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  _initialized = true;
}

/// 数据库文件路径：移动端用 sqflite 默认目录，桌面端用应用支持目录。
Future<String> databasePath(String fileName) async {
  if (_isDesktop) {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return p.join(dir.path, fileName);
  }
  final dir = await getDatabasesPath();
  return p.join(dir, fileName);
}
