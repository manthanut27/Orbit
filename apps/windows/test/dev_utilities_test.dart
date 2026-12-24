import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orbit_windows/core/theme/orbit_tokens.dart';
import 'package:orbit_windows/features/dev_utilities/dev_utilities_widgets.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: OrbitTokens.darkTheme(),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  group('Opt-in Local Git Repo Status', () {
    test('validates opted-in paths and rejects traversal / null bytes', () {
      expect(isValidOptInGitPath(r'C:\dev\orbit'), isTrue);
      expect(isValidOptInGitPath('  '), isFalse);
      expect(isValidOptInGitPath(r'C:\dev\..\secret'), isFalse);
      expect(isValidOptInGitPath('C:\\dev\\repo\u0000'), isFalse);
    });

    testWidgets('shows opt-in empty state when no folders selected', (tester) async {
      await tester.pumpWidget(_wrap(const GitRepoStatusWidget(optedInRepos: [])));
      expect(find.textContaining('No folders opted in'), findsOneWidget);
      expect(find.text('Local-only'), findsOneWidget);
    });

    testWidgets('renders clean, revoked, and permissionDenied states honestly', (tester) async {
      const repos = [
        GitRepoEntry(
          alias: 'Orbit',
          path: r'C:\dev\orbit',
          status: LocalGitRepoStatus(
            alias: 'Orbit',
            path: r'C:\dev\orbit',
            branch: 'main',
            state: LocalGitRepoState.clean,
            ahead: 1,
            behind: 0,
          ),
        ),
        GitRepoEntry(
          alias: 'OldRepo',
          path: r'C:\dev\..\escaped',
          status: LocalGitRepoStatus(
            alias: 'OldRepo',
            path: r'C:\dev\..\escaped',
            state: LocalGitRepoState.clean,
          ),
        ),
        GitRepoEntry(
          alias: 'LockedRepo',
          path: r'C:\dev\locked',
          status: LocalGitRepoStatus(
            alias: 'LockedRepo',
            path: r'C:\dev\locked',
            state: LocalGitRepoState.permissionDenied,
          ),
        ),
      ];

      await tester.pumpWidget(_wrap(const GitRepoStatusWidget(optedInRepos: repos)));
      expect(find.textContaining('main · Clean'), findsOneWidget);
      expect(find.text('Access revoked / missing'), findsOneWidget);
      expect(find.text('Permission denied'), findsOneWidget);
    });
  });

  group('Loopback-Only Localhost Port Monitor', () {
    test('filterLoopbackPorts strictly drops non-loopback and invalid ports', () {
      const all = [
        LocalPortEntry(host: '127.0.0.1', port: 3000, label: 'Vite'),
        LocalPortEntry(host: '::1', port: 5173, label: 'IPv6 dev'),
        LocalPortEntry(host: 'localhost', port: 8080, label: 'Fastify'),
        LocalPortEntry(host: '0.0.0.0', port: 4000, label: 'Exposed'),
        LocalPortEntry(host: '192.168.1.25', port: 9000, label: 'LAN'),
        LocalPortEntry(host: 'example.com', port: 443, label: 'External'),
        LocalPortEntry(host: '127.0.0.1', port: 0, label: 'Invalid'),
      ];

      final filtered = filterLoopbackPorts(all);
      expect(filtered.map((e) => e.port), [3000, 5173, 8080]);
    });

    testWidgets('displays only loopback entries and copies URL locally', (tester) async {
      String? copied;
      await tester.pumpWidget(
        _wrap(
          LocalhostPortMonitorWidget(
            entries: const [
              LocalPortEntry(host: '127.0.0.1', port: 3000, label: 'API'),
              LocalPortEntry(host: '10.0.0.5', port: 9999, label: 'Hidden External'),
            ],
            onCopyUrl: (url) => copied = url,
          ),
        ),
      );
      expect(find.text(':3000'), findsOneWidget);
      expect(find.text(':9999'), findsNothing);
      await tester.tap(find.byIcon(Icons.copy_outlined));
      expect(copied, 'http://127.0.0.1:3000');
    });
  });

  group('Network & VPN Indicator', () {
    testWidgets('shows honest unavailable state when ambiguous or unsupported', (tester) async {
      await tester.pumpWidget(
        _wrap(const NetworkVpnWidget(snapshot: NetworkInterfaceSnapshot.unavailable())),
      );
      expect(find.text('Network metrics unavailable.'), findsOneWidget);
      expect(find.text('VPN Unavailable'), findsOneWidget);
    });

    testWidgets('renders interface throughput and VPN connected badge', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const NetworkVpnWidget(
            snapshot: NetworkInterfaceSnapshot(
              isAvailable: true,
              interfaceName: 'Wi-Fi 6',
              downloadKbps: 2048,
              uploadKbps: 512,
              vpnStatus: VpnStatus.connected,
            ),
          ),
        ),
      );
      expect(find.text('Wi-Fi 6'), findsOneWidget);
      expect(find.text('↓ 2.0 MB/s'), findsOneWidget);
      expect(find.text('↑ 512 KB/s'), findsOneWidget);
      expect(find.text('VPN Connected'), findsOneWidget);
    });
  });

  group('Deterministic Local-Only Smart Clipboard Transforms', () {
    test('handles every ClipboardTransformType accurately and deterministically', () {
      expect(applyLocalClipboardTransform('  hi  ', ClipboardTransformType.trim).output, 'hi');
      expect(applyLocalClipboardTransform('hi', ClipboardTransformType.uppercase).output, 'HI');
      expect(applyLocalClipboardTransform('HI', ClipboardTransformType.lowercase).output, 'hi');
      expect(
        applyLocalClipboardTransform('hello ORBIT world', ClipboardTransformType.titleCase).output,
        'Hello Orbit World',
      );
      expect(
        applyLocalClipboardTransform('{"a":1}', ClipboardTransformType.prettyJson).output,
        '{\n  "a": 1\n}',
      );
      expect(
        applyLocalClipboardTransform('{ "a" : 1 }', ClipboardTransformType.minifyJson).output,
        '{"a":1}',
      );
      expect(
        applyLocalClipboardTransform('a b&c', ClipboardTransformType.urlEncode).output,
        'a%20b%26c',
      );
      expect(
        applyLocalClipboardTransform('a%20b%26c', ClipboardTransformType.urlDecode).output,
        'a b&c',
      );
      final encoded = applyLocalClipboardTransform('orbit', ClipboardTransformType.base64Encode);
      expect(encoded.success, isTrue);
      expect(encoded.output, 'b3JiaXQ=');
      expect(
        applyLocalClipboardTransform('b3JiaXQ=', ClipboardTransformType.base64Decode).output,
        'orbit',
      );
    });

    test('returns non-destructive errors for malformed JSON, Base64, and URL input', () {
      expect(applyLocalClipboardTransform('{bad', ClipboardTransformType.prettyJson).success, isFalse);
      expect(applyLocalClipboardTransform('{bad', ClipboardTransformType.minifyJson).success, isFalse);
      expect(
        applyLocalClipboardTransform('%%%not-base64%%%', ClipboardTransformType.base64Decode).success,
        isFalse,
      );
      expect(
        applyLocalClipboardTransform('%E0%A4%A', ClipboardTransformType.urlDecode).success,
        isFalse,
      );
    });

    testWidgets('SmartClipboardTransformsWidget runs locally and shows Local-only badge', (tester) async {
      String? applied;
      await tester.pumpWidget(
        _wrap(
          SmartClipboardTransformsWidget(
            initialText: '  orbit  ',
            onApplyOutput: (out) => applied = out,
          ),
        ),
      );
      expect(find.text('Local-only'), findsOneWidget);
      await tester.tap(find.text('trim'));
      await tester.pump();
      expect(applied, 'orbit');
    });
  });
}
