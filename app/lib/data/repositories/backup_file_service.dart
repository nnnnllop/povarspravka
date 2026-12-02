import 'dart:convert';

import 'package:flutter/services.dart';

/// Native document selection only reads bytes; applying a backup is a UI action.
class BackupFileService {
  static const channel = MethodChannel('ru.povarspravka.app/backup_file');
  static const maxBytes = 2 * 1024 * 1024;

  /// A cancelled picker returns null. Invalid encoding and native errors surface
  /// to the restore sheet without changing the library or the current preview.
  Future<String?> pickJson() async {
    final bytes = await channel.invokeMethod<Uint8List>('pickJson');
    if (bytes == null) return null;
    if (bytes.length > maxBytes) {
      throw const FormatException('Файл слишком большой. Максимум — 2 МБ.');
    }
    final text = utf8.decode(bytes);
    return text.startsWith('﻿') ? text.substring(1) : text;
  }
}
