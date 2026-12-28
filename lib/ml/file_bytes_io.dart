import 'dart:io';
import 'dart:typed_data';

Future<Uint8List> readImageBytes(String path) => File(path).readAsBytes();
