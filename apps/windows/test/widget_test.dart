import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:orbit_windows/app/orbit_providers.dart';
import 'package:orbit_windows/core/networking/api_client.dart';
import 'package:orbit_windows/core/persistence/encrypted_db.dart';
import 'package:orbit_windows/core/security/secure_storage_service.dart';
import 'package:orbit_windows/features/ai/action_approval_dialog.dart';
import 'package:orbit_windows/features/ai/desktop_tools.dart';
import 'package:orbit_windows/main.dart';
import 'package:orbit_windows/platform/windows/mock_windows_native_bridge.dart';
import 'package:orbit_windows/platform/windows/windows_native_bridge.dart';

void main() {
  group('Offline SQLite cache & outbox', () {
    test('atomically writes entity and enqueues outbox mutation', () {
      final db = OrbitLocalDb.openInMemory();
      addTearDown(db.close);

      db.writeEntityAndEnqueue(
        entityType: 'task',
        entityId: 'task-1',
        operation: 'upsert',
        entityData: {'id': 'task-1', 'title': 'Offline task', 'status': 'todo'},
      );

      final tasks = db.listEntities('task');
      expect(tasks.length, 1);
      expect(tasks.first['title'], 'Offline task');

      final outbox = db.getPendingOutbox();
      expect(outbox.length, 1);
      expect(outbox.first.entityId, 'task-1');

      db.markOutboxAcknowledged(outbox.first.mutationId);
      expect(db.countPendingOutbox(), 0);
    });

    test('sqlite3mc cipher is active and rejects unkeyed reads on keyed file', () {
      final tmpDir = Directory.systemTemp.createTempSync('orbit_cipher_test_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final dbPath = p.join(tmpDir.path, 'cipher_test.db');

      final keyed = sqlite3.open(dbPath);
      keyed.execute("PRAGMA key = \"x'0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef'\";");
      final cipherRows = keyed.select('PRAGMA cipher;');
      final cipherVersionRows = keyed.select('PRAGMA cipher_version;');
      final hasCipher = (cipherRows.isNotEmpty &&
              (cipherRows.first.values.first?.toString().isNotEmpty ?? false)) ||
          (cipherVersionRows.isNotEmpty &&
              (cipherVersionRows.first.values.first?.toString().isNotEmpty ?? false));
      expect(hasCipher, isTrue);
      keyed.execute('CREATE TABLE secrets (v TEXT);');
      keyed.execute("INSERT INTO secrets VALUES ('top-secret');");
      keyed.close();

      final unkeyed = sqlite3.open(dbPath);
      addTearDown(unkeyed.close);
      expect(() => unkeyed.select('SELECT * FROM secrets;'), throwsA(isA<SqliteException>()));
    });
  });

  group('AI desktop tool allowlist & approval gate', () {
    test('rejects unallowlisted tools and path traversal', () {
      expect(
        () => DesktopToolValidator.validateProposal('run_powershell', {'cmd': 'whoami'}),
        throwsArgumentError,
      );
      expect(
        () => DesktopToolValidator.validateProposal('open_application', {'target': '..\\..\\cmd.exe'}),
        throwsArgumentError,
      );
    });

    test('never executes desktop action without explicit user approval', () async {
      final mockBridge = MockWindowsNativeBridge();
      final api = OrbitApiClient(tokenProvider: () async => null);
      var createdCount = 0;

      final executor = DesktopActionExecutor(
        native: mockBridge,
        api: api,
        onCreateTask: (title, priority) async {
          createdCount++;
        },
        onUpdateTask: (_) async {},
      );

      final proposal = DesktopToolValidator.validateProposal('create_task', {
        'title': 'Review PR',
        'priority': 'high',
      });

      final rejected = await executor.executeApproved(proposal, userApproved: false);
      expect(rejected.executed, false);
      expect(rejected.approved, false);
      expect(createdCount, 0);

      final approved = await executor.executeApproved(proposal, userApproved: true);
      expect(approved.executed, true);
      expect(approved.approved, true);
      expect(createdCount, 1);
    });
  });

  group('Orbit UI widget tests', () {
    testWidgets('ActionApprovalDialog displays details and returns false on Reject', (tester) async {
      final action = DesktopToolValidator.validateProposal('media_control', {'action': 'playPause'});
      bool? dialogResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                dialogResult = await ActionApprovalDialog.requestApproval(context, action);
              },
              child: const Text('Ask'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Ask'));
      await tester.pumpAndSettle();

      expect(find.text('Approve Desktop Action'), findsOneWidget);
      expect(find.text('media_control'), findsOneWidget);
      expect(find.text('playPause'), findsOneWidget);

      await tester.tap(find.text('Reject'));
      await tester.pumpAndSettle();
      expect(dialogResult, false);
    });

    testWidgets('Dashboard renders widgets and creates offline task', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = OrbitLocalDb.openInMemory();
      addTearDown(db.close);
      final mockBridge = MockWindowsNativeBridge();
      final mockStorage = InMemorySecureStorageService();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(mockStorage),
            localDbProvider.overrideWithValue(db),
            nativeBridgeProvider.overrideWithValue(mockBridge),
          ],
          child: const OrbitApp(enableNativePolling: false),
        ),
      );

      // Starts in top-edge indicator mode
      final container = ProviderScope.containerOf(tester.element(find.byType(OrbitApp)));
      await container.read(overlayModeProvider.notifier).setMode(OverlayMode.dashboard);
      await tester.pumpAndSettle();

      expect(find.text('Orbit'), findsOneWidget);
      expect(find.text('TASKS'), findsOneWidget);
      expect(find.text('FOCUS TIMER'), findsOneWidget);
      expect(find.text('NOTES'), findsOneWidget);
      expect(find.text('ORBIT AI'), findsOneWidget);

      // Add a task offline
      await tester.enterText(find.widgetWithText(TextField, 'Add a task...'), 'Test offline Flutter task');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(find.text('Test offline Flutter task'), findsOneWidget);
      expect(db.countPendingOutbox(), greaterThanOrEqualTo(1));
    });
  });
}
