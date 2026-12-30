import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:password_bank_core/password_bank_core.dart';

import 'atomic_file.dart';

final class PickedFile {
  const PickedFile(this.name, this.text);
  final String name;
  final String text;
}

bool get isDesktop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

const vaultFileTypes = XTypeGroup(
  label: 'Password Bank',
  extensions: [vaultFileExtension],
  uniformTypeIdentifiers: ['public.data'],
  mimeTypes: ['application/octet-stream', 'application/json'],
);

const csvFileTypes = XTypeGroup(
  label: 'CSV',
  extensions: ['csv'],
  uniformTypeIdentifiers: ['public.comma-separated-values-text'],
  mimeTypes: ['text/csv', 'text/comma-separated-values', 'text/plain'],
);

const textFileTypes = XTypeGroup(
  label: 'Text',
  extensions: ['txt'],
  uniformTypeIdentifiers: ['public.plain-text'],
  mimeTypes: ['text/plain'],
);

const _mobileFiles = MethodChannel('password_bank/files');

/// Lets the user pick a file and reads it as text (refusing absurdly large files first).
Future<PickedFile?> pickTextFile(XTypeGroup types) async {
  final file = await openFile(
    acceptedTypeGroups: [
      types,
      const XTypeGroup(label: '*'),
    ],
  );
  if (file == null) return null;
  if (await file.length() > maxVaultFileLength) {
    throw PasswordBankException(ErrorCode.vaultFileTooLarge);
  }
  final bytes = await file.readAsBytes();
  return PickedFile(file.name, _decode(bytes));
}

String _decode(List<int> bytes) {
  try {
    final text = const Utf8Decoder().convert(bytes);
    return text.startsWith('﻿') ? text.substring(1) : text;
  } on FormatException {
    // Old CSV exports may be in Windows-1254; Latin-1 keeps ASCII intact at least.
    return String.fromCharCodes(bytes);
  }
}

/// Asks where to save and writes the file. Returns false when the user cancelled.
Future<bool> saveTextFile({
  required String suggestedName,
  required String content,
  required XTypeGroup types,
}) async {
  if (!isDesktop) {
    final saved = await _mobileFiles.invokeMethod<bool>('save', {
      'name': suggestedName,
      'content': content,
      'mimeType': types.mimeTypes?.first ?? 'application/octet-stream',
    });
    return saved ?? false;
  }
  final location = await getSaveLocation(suggestedName: suggestedName, acceptedTypeGroups: [types]);
  if (location == null) return false;
  var path = location.path;
  final extension = types.extensions?.first;
  if (extension != null && !path.toLowerCase().endsWith('.$extension')) path = '$path.$extension';
  await writeFileAtomically(File(path), content, keepBackup: false);
  return true;
}

/// Desktop: a folder for automatic backups.
Future<String?> pickFolder() => getDirectoryPath();
