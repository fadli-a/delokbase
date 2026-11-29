import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';

Future<Uint8List?> readStorageBytes(Reference ref, int maxSize) => ref.getData(maxSize);
