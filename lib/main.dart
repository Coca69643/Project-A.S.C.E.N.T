// Project A.S.C.E.N.T — ponto de entrada.
//
// Compilação AOT ARM64 (flutter build apk --release). Orientação travada
// em landscape pelo AndroidManifest; UI imersiva sem barra de sistema.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:project_ascent/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const AscentApp());
}
