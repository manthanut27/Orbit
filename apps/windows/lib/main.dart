import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tray_manager/tray_manager.dart';
import 'app/orbit_providers.dart';
import 'core/persistence/encrypted_db.dart';
import 'core/security/secure_storage_service.dart';
import 'core/theme/orbit_tokens.dart';
import 'features/overlay/orbit_shell.dart';
import 'platform/windows/win32_native_bridge.dart';

// Retained for the process lifetime so NativeFinalizer does not release handles.
TrayIcon? appTrayIcon;
Menu? appTrayMenu;
Object? appTrayImage;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final secureStorage = WindowsSecureStorageService();
  final dbKey = await secureStorage.getOrCreateDatabaseKey();
  final localDb = await OrbitLocalDb.openEncrypted(hexKey: dbKey);

  final nativeBridge = Win32NativeBridge();
  await nativeBridge.initializeOverlay();

  try {
    if (TrayManager.instance.isSupported()) {
      final trayIcon = TrayIcon.createWithIdentifier('orbit_tray');
      if (trayIcon != null) {
        appTrayIcon = trayIcon;
        final iconImage = ImageAsset.fromAsset('assets/app_icon.ico');
        if (iconImage != null) {
          appTrayImage = iconImage;
          trayIcon.icon = iconImage;
        }
        trayIcon.setTooltip('Orbit Productivity Companion');
        final menu = Menu.create();
        if (menu != null) {
          appTrayMenu = menu;
          final openItem = MenuItem.createWithLabelAndType(
            'Open Dashboard',
            MenuItemType.normal,
          );
          final settingsItem = MenuItem.createWithLabelAndType(
            'Open Settings',
            MenuItemType.normal,
          );
          final exitItem = MenuItem.createWithLabelAndType(
            'Exit Orbit',
            MenuItemType.normal,
          );
          if (openItem != null) menu.addItem(openItem);
          if (settingsItem != null) menu.addItem(settingsItem);
          menu.addSeparator();
          if (exitItem != null) menu.addItem(exitItem);
          trayIcon.setContextMenu(menu);
        }
        trayIcon.setVisible(true);
      }
    }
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
