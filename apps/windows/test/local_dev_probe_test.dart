import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_windows/features/dev_utilities/dev_utilities_widgets.dart';
import 'package:orbit_windows/platform/windows/local_dev_probe.dart';

void main() {
  group('local_dev_probe', () {
    test('networkPortToHost converts network byte order to host port', () {
      // 3000 = 0x0BB8 -> network bytes 0xB80B (little-endian DWORD = 0xB80B)
      expect(networkPortToHost(0xB80B), 3000);
      // 5173 = 0x1435 -> network bytes 0x3514
      expect(networkPortToHost(0x3514), 5173);
      // 80 = 0x0050 -> network bytes 0x5000
      expect(networkPortToHost(0x5000), 80);
    });

    test('ipv4DwordToString converts little-endian DWORD to dotted IPv4', () {
      // 127.0.0.1 in little-endian memory order: 0x0100007F
      expect(ipv4DwordToString(0x0100007F), '127.0.0.1');
      expect(ipv4DwordToString(0x00000000), '0.0.0.0');
    });

    test('parseGitHeadContent handles branch refs, detached HEAD, and empty', () {
      expect(parseGitHeadContent('ref: refs/heads/main\n'), 'main');
      expect(parseGitHeadContent('ref: refs/heads/feat/orbit-ui'), 'feat/orbit-ui');
      expect(parseGitHeadContent('ref: refs/tags/v1.0.0'), 'v1.0.0');
      expect(
        parseGitHeadContent('0123456789abcdef0123456789abcdef01234567\n'),
        '0123456',
      );
      expect(parseGitHeadContent('   '), 'unknown');
    });

    test('readLocalGitRepoReadOnly rejects invalid traversal paths', () {
      final entry = readLocalGitRepoReadOnly(r'C:\safe\..\secret');
      expect(entry.status?.state, LocalGitRepoState.revoked);
    });

    test('readLocalGitRepoReadOnly reports revoked for missing folder', () {
      final missing = '${Directory.systemTemp.path}${Platform.pathSeparator}orbit_does_not_exist_xyz_123';
      final entry = readLocalGitRepoReadOnly(missing);
      expect(entry.status?.state, LocalGitRepoState.revoked);
    });

    test('readLocalGitRepoReadOnly reads branch from temporary .git/HEAD', () async {
      final tempDir = await Directory.systemTemp.createTemp('orbit_git_test_');
      try {
        final gitDir = Directory('${tempDir.path}${Platform.pathSeparator}.git');
        await gitDir.create();
        final headFile = File('${gitDir.path}${Platform.pathSeparator}HEAD');
        await headFile.writeAsString('ref: refs/heads/develop\n');

        final entry = readLocalGitRepoReadOnly(tempDir.path, displayName: 'OrbitTest');
        expect(entry.alias, 'OrbitTest');
        expect(entry.status?.state, LocalGitRepoState.clean);
        expect(entry.status?.branch, 'develop');
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('readLocalGitRepoReadOnly reports unavailable without .git/HEAD', () async {
      final tempDir = await Directory.systemTemp.createTemp('orbit_nogit_test_');
      try {
        final entry = readLocalGitRepoReadOnly(tempDir.path);
        expect(entry.status?.state, LocalGitRepoState.unavailable);
      } finally {
        await tempDir.delete(recursive: true);
      }
    });

    test('Win32 TCP row struct sizes match 64-bit Windows ABI', () {
      expect(mibTcpRowOwnerPidSize, 24);
      expect(mibTcp6RowOwnerPidSize, 56);
    });

    test('normalizeIpv6LocalHost handles loopback, wildcard, mapped IPv4, and external', () {
      // :: (wildcard)
      expect(normalizeIpv6LocalHost(List<int>.filled(16, 0)), '::1');

      // ::1 (loopback)
      final loopback = List<int>.filled(16, 0)..[15] = 1;
      expect(normalizeIpv6LocalHost(loopback), '::1');

      // ::ffff:127.0.0.1 (IPv4-mapped loopback)
      final mappedLoopback = List<int>.filled(16, 0)
        ..[10] = 0xFF
        ..[11] = 0xFF
        ..[12] = 127
        ..[15] = 1;
      expect(normalizeIpv6LocalHost(mappedLoopback), '127.0.0.1');

      // ::ffff:0.0.0.0 (IPv4-mapped wildcard)
      final mappedWildcard = List<int>.filled(16, 0)
        ..[10] = 0xFF
        ..[11] = 0xFF;
      expect(normalizeIpv6LocalHost(mappedWildcard), '127.0.0.1');

      // External IPv6 (2001:db8::1)
      final external = List<int>.filled(16, 0)
        ..[0] = 0x20
        ..[1] = 0x01
        ..[2] = 0x0d
        ..[3] = 0xb8
        ..[15] = 1;
      expect(normalizeIpv6LocalHost(external), isNull);

      // Wrong length
      expect(normalizeIpv6LocalHost(const [0, 0, 0, 1]), isNull);
    });

    test('isFilteredSystemOrEphemeralPort rejects OS noise and ephemeral ports', () {
      for (final noisy in [135, 137, 138, 139, 445, 5040, 5357, 7680]) {
        expect(isFilteredSystemOrEphemeralPort(noisy), isTrue, reason: 'port $noisy');
      }
      expect(isFilteredSystemOrEphemeralPort(49152), isTrue);
      expect(isFilteredSystemOrEphemeralPort(65535), isTrue);
      expect(isFilteredSystemOrEphemeralPort(0), isTrue);
      expect(isFilteredSystemOrEphemeralPort(65536), isTrue);

      for (final dev in [3000, 4200, 4321, 5000, 5173, 8000, 8080, 9100]) {
        expect(isFilteredSystemOrEphemeralPort(dev), isFalse, reason: 'port $dev');
      }
    });

    test('compareLocalPortEntries sorts common dev ports ahead of other ports', () {
      final entries = [
        const LocalPortEntry(host: '127.0.0.1', port: 7768),
        const LocalPortEntry(host: '127.0.0.1', port: 5037),
        const LocalPortEntry(host: '::1', port: 5173),
        const LocalPortEntry(host: '127.0.0.1', port: 3000),
        const LocalPortEntry(host: '127.0.0.1', port: 8000),
        const LocalPortEntry(host: '127.0.0.1', port: 4200),
      ]..sort(compareLocalPortEntries);

      expect(entries.map((e) => e.port).toList(), [3000, 4200, 5173, 8000, 5037, 7768]);
    });

    test('scanLoopbackListeningPorts detects live IPv4 and IPv6 sockets and filters noise', () async {
      if (!Platform.isWindows) return;

      ServerSocket? v4;
      ServerSocket? v6;
      try {
        // Bind in non-ephemeral dev-like ports so the scanner keeps them.
        v4 = await ServerSocket.bind(InternetAddress.loopbackIPv4, 13457);
        try {
          v6 = await ServerSocket.bind(InternetAddress.loopbackIPv6, 13458);
        } on SocketException {
          // IPv6 loopback may be disabled on some hosts.
          v6 = null;
        }

        final results = scanLoopbackListeningPorts();
        expect(
          results.any((e) => e.port == 13457 && e.host == '127.0.0.1'),
          isTrue,
          reason: 'Expected IPv4 loopback socket on 13457',
        );
        if (v6 != null) {
          expect(
            results.any((e) => e.port == 13458 && e.host == '::1'),
            isTrue,
            reason: 'Expected IPv6 loopback socket on 13458',
          );
        }

        // Verify noisy system ports and ephemeral ports are filtered out.
        for (final entry in results) {
          expect(isFilteredSystemOrEphemeralPort(entry.port), isFalse,
              reason: 'Port ${entry.port} should have been filtered');
        }
      } finally {
        await v4?.close();
        await v6?.close();
      }
    });

    test('isSafeLocalhostUrl allows only http loopback URLs with valid port', () {
      expect(isSafeLocalhostUrl('http://127.0.0.1:3000'), isTrue);
      expect(isSafeLocalhostUrl('http://localhost:5173'), isTrue);
      expect(isSafeLocalhostUrl('http://[::1]:8080'), isTrue);
      expect(isSafeLocalhostUrl('http://127.0.0.1:8000/api'), isTrue);
      expect(isSafeLocalhostUrl('  http://localhost:4200  '), isTrue);

      // Reject non-http schemes, non-loopback hosts, missing/invalid ports, userinfo
      expect(isSafeLocalhostUrl(''), isFalse);
      expect(isSafeLocalhostUrl('https://127.0.0.1:3000'), isFalse);
      expect(isSafeLocalhostUrl('http://example.com:3000'), isFalse);
      expect(isSafeLocalhostUrl('http://192.168.1.10:3000'), isFalse);
      expect(isSafeLocalhostUrl('http://127.0.0.1'), isFalse);
      expect(isSafeLocalhostUrl('http://127.0.0.1:0'), isFalse);
      expect(isSafeLocalhostUrl('http://127.0.0.1:65536'), isFalse);
      expect(isSafeLocalhostUrl('file:///C:/Windows/System32/cmd.exe'), isFalse);
      expect(isSafeLocalhostUrl('javascript:alert(1)'), isFalse);
      expect(isSafeLocalhostUrl('http://user@127.0.0.1:3000'), isFalse);
      expect(isSafeLocalhostUrl('http://127.0.0.1@evil.com:3000'), isFalse);
    });

    test('sortReposByRecency orders repos by most recent .git/HEAD or .git/index descending', () async {
      final root = await Directory.systemTemp.createTemp('orbit_recency_test_');
      try {
        final sep = Platform.pathSeparator;
        final repoOld = Directory('${root.path}${sep}repo_old');
        final repoMid = Directory('${root.path}${sep}repo_mid');
        final repoNew = Directory('${root.path}${sep}repo_new');
        final repoNone = Directory('${root.path}${sep}repo_none');

        for (final dir in [repoOld, repoMid, repoNew, repoNone]) {
          await Directory('${dir.path}$sep.git').create(recursive: true);
        }

        final tOld = DateTime(2025, 1, 1, 10, 0, 0);
        final tMid = DateTime(2025, 1, 2, 10, 0, 0);
        final tNew = DateTime(2025, 1, 3, 10, 0, 0);

        final oldHead = File('${repoOld.path}$sep.git${sep}HEAD');
        await oldHead.writeAsString('ref: refs/heads/main\n');
        await oldHead.setLastModified(tOld);

        // repoMid has an old HEAD but a newer index -> index wins.
        final midHead = File('${repoMid.path}$sep.git${sep}HEAD');
        await midHead.writeAsString('ref: refs/heads/main\n');
        await midHead.setLastModified(tOld);
        final midIndex = File('${repoMid.path}$sep.git${sep}index');
        await midIndex.writeAsString('idx');
        await midIndex.setLastModified(tMid);

        final newHead = File('${repoNew.path}$sep.git${sep}HEAD');
        await newHead.writeAsString('ref: refs/heads/feat\n');
        await newHead.setLastModified(tNew);

        expect(readGitRepoLastModified(repoNone.path), isNull);
        expect(readGitRepoLastModified(repoMid.path), tMid);

        final sorted = sortReposByRecency([
          repoNone.path,
          repoOld.path,
          repoMid.path,
          repoNew.path,
        ]);
        expect(sorted, [repoNew.path, repoMid.path, repoOld.path, repoNone.path]);
      } finally {
        await root.delete(recursive: true);
      }
    });

    test('detectRecentEditorRepos returns a valid list sorted by recency', () {
      final repos = detectRecentEditorRepos();
      DateTime? prev;
      for (final repo in repos) {
        final modified = readGitRepoLastModified(repo);
        if (prev != null && modified != null) {
          expect(
            !modified.isAfter(prev),
            isTrue,
            reason: 'Expected $repo ($modified) to be <= previous ($prev)',
          );
        }
        prev = modified ?? prev;
      }
    });
  });
}
