import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tray_manager/legacy.dart';
import 'app/orbit_providers.dart';
import 'core/config/app_config.dart';
import 'core/persistence/encrypted_db.dart';
import 'core/security/secure_storage_service.dart';
import 'core/theme/orbit_tokens.dart';
import 'features/overlay/orbit_shell.dart';
import 'platform/windows/win32_native_bridge.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final secureStorage = WindowsSecureStorageService();
  final dbKey = await secureStorage.getOrCreateDatabaseKey();
  final localDb = await OrbitLocalDb.openEncrypted(hexKey: dbKey);

  if (AppConfig.supabaseAnonKey.isNotEmpty) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabaseAnonKey,
    );
  }

  final nativeBridge = Win32NativeBridge();
  await nativeBridge.initializeOverlay();

  try {
    await trayManager.setToolTip('Orbit Productivity Companion');
    await trayManager.setContextMenu(
      Menu(
        items: [
          MenuItem(key: 'open', label: 'Open Dashboard'),
          MenuItem(key: 'sync', label: 'Sync Now'),
          MenuItem.separator(),
          MenuItem(key: 'exit', label: 'Exit Orbit'),
        ],
      ),
    );
  } catch (_) {
    // Tray icon asset optional in dev; menu still wired when icon is present.
  }

  runApp(
    ProviderScope(
      overrides: [
        secureStorageProvider.overrideWithValue(secureStorage),
        localDbProvider.overrideWithValue(localDb),
        nativeBridgeProvider.overrideWithValue(nativeBridge),
      ],
      child: const OrbitApp(),
    ),
  );
}

class OrbitApp extends ConsumerWidget {
  final bool enableNativePolling;

  const OrbitApp({super.key, this.enableNativePolling = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opacity = ref.watch(appearanceOpacityProvider);
    return MaterialApp(
      title: 'Orbit',
      debugShowCheckedModeBanner: false,
      theme: OrbitTokens.darkTheme(surfaceOpacity: opacity),
      home: OrbitShell(enableNativePolling: enableNativePolling),
    );
  }
}
