import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import '../../features/dev_utilities/dev_utilities_widgets.dart';

// Read-only Win32 IP Helper (iphlpapi.dll) loopback TCP port enumeration.
// Zero shell execution, zero external host probing, never kills processes.
const int _afInet = 2;
const int _afInet6 = 23;
const int _tcpTableOwnerPidListener = 3;
const int _errorInsufficientBuffer = 122;

/// First dynamic/ephemeral TCP port (IANA / Windows default range: 49152-65535).
const int _ephemeralPortStart = 49152;

/// Noisy Windows OS/system services that are not user dev servers.
const Set<int> noisySystemPorts = {
  135, // Windows RPC Endpoint Mapper
  137, // NetBIOS Name Service
  138, // NetBIOS Datagram Service
  139, // NetBIOS Session Service
  445, // SMB
  5040, // Windows CDPSvc / Delivery Optimization
  5357, // WSDAPI
  7680, // Windows Delivery Optimization (DoSvc)
};

final class _MibTcpRowOwnerPid extends Struct {
  @Uint32()
  external int dwState;

  @Uint32()
  external int dwLocalAddr;

  @Uint32()
  external int dwLocalPort;

  @Uint32()
  external int dwRemoteAddr;

  @Uint32()
  external int dwRemotePort;

  @Uint32()
  external int dwOwningPid;
}

final class _MibTcp6RowOwnerPid extends Struct {
  @Array(16)
  external Array<Uint8> ucLocalAddr;

  @Uint32()
  external int dwLocalScopeId;

  @Uint32()
  external int dwLocalPort;

  @Array(16)
  external Array<Uint8> ucRemoteAddr;

  @Uint32()
  external int dwRemoteScopeId;

  @Uint32()
  external int dwRemotePort;

  @Uint32()
  external int dwState;

  @Uint32()
  external int dwOwningPid;
}

/// Struct size checks exposed for unit testing Windows ABI layout.
int get mibTcpRowOwnerPidSize => sizeOf<_MibTcpRowOwnerPid>();
int get mibTcp6RowOwnerPidSize => sizeOf<_MibTcp6RowOwnerPid>();

typedef _GetExtendedTcpTableNative = Uint32 Function(
  Pointer<Void> pTcpTable,
  Pointer<Uint32> pdwSize,
  Int32 bOrder,
  Uint32 ulAf,
  Uint32 tableClass,
  Uint32 reserved,
);
typedef _GetExtendedTcpTableDart = int Function(
  Pointer<Void> pTcpTable,
  Pointer<Uint32> pdwSize,
  int bOrder,
  int ulAf,
  int tableClass,
  int reserved,
);

/// Converts network-byte-order port DWORD to host TCP port integer.
int networkPortToHost(int rawPort) =>
    ((rawPort & 0xFF) << 8) | ((rawPort >> 8) & 0xFF);

/// Converts IPv4 DWORD (little-endian host representation of network bytes) to dotted string.
String ipv4DwordToString(int addr) {
  final b1 = addr & 0xFF;
  final b2 = (addr >> 8) & 0xFF;
  final b3 = (addr >> 16) & 0xFF;
  final b4 = (addr >> 24) & 0xFF;
  return '$b1.$b2.$b3.$b4';
}

/// Normalizes a 16-byte IPv6 address (network byte order) to `'::1'` if it is
/// loopback (`::1`) or wildcard (`::`), or `'127.0.0.1'` if it is an IPv4-mapped
/// loopback/wildcard address (`::ffff:127.0.0.1` / `::ffff:0.0.0.0`).
/// Returns `null` for any external/non-loopback address.
String? normalizeIpv6LocalHost(List<int> bytes) {
  if (bytes.length != 16) return null;

  var allZeroPrefix10 = true;
  for (var i = 0; i < 10; i++) {
    if (bytes[i] != 0) {
      allZeroPrefix10 = false;
      break;
    }
  }
  if (!allZeroPrefix10) return null;

  // Check `::` (wildcard) or `::1` (loopback).
  if (bytes[10] == 0 &&
      bytes[11] == 0 &&
      bytes[12] == 0 &&
      bytes[13] == 0 &&
      bytes[14] == 0 &&
      (bytes[15] == 0 || bytes[15] == 1)) {
    return '::1';
  }

  // Check IPv4-mapped IPv6: `::ffff:127.0.0.1` or `::ffff:0.0.0.0`.
  if (bytes[10] == 0xFF && bytes[11] == 0xFF) {
    final isLoopbackV4 = bytes[12] == 127 &&
        bytes[13] == 0 &&
        bytes[14] == 0 &&
        bytes[15] == 1;
    final isWildcardV4 = bytes[12] == 0 &&
        bytes[13] == 0 &&
        bytes[14] == 0 &&
        bytes[15] == 0;
    if (isLoopbackV4 || isWildcardV4) {
      return '127.0.0.1';
    }
  }

  return null;
}

/// Returns true for noisy Windows OS/system ports or ephemeral dynamic ports.
bool isFilteredSystemOrEphemeralPort(int port) {
  if (port <= 0 || port > 65535) return true;
  if (port >= _ephemeralPortStart) return true;
  return noisySystemPorts.contains(port);
}

/// Returns true if [port] belongs to a common local development server range.
bool isCommonDevPort(int port) {
  if (port == 5037) return false; // ADB daemon, not a web/app dev server.
  return (port >= 3000 && port <= 3999) ||
      (port >= 4000 && port <= 4999) ||
      (port >= 5000 && port <= 5999) ||
      (port >= 8000 && port <= 8999) ||
      (port >= 9000 && port <= 9999);
}

/// Compares two [LocalPortEntry] instances so common dev ports appear first,
/// each group sorted ascending by port number.
int compareLocalPortEntries(LocalPortEntry a, LocalPortEntry b) {
  final aDev = isCommonDevPort(a.port) ? 0 : 1;
  final bDev = isCommonDevPort(b.port) ? 0 : 1;
  if (aDev != bDev) return aDev.compareTo(bDev);
  return a.port.compareTo(b.port);
}

/// Scans Windows IPv4 and IPv6 listening TCP sockets strictly restricted to
/// loopback (`127.0.0.1`, `::1`) and local wildcard bindings (`0.0.0.0`, `::`)
/// used by modern dev servers (Node/Next.js/Vite/Express/Python/etc.).
/// Wildcard listeners are normalized honestly to `127.0.0.1` or `::1`,
/// deduplicated by port (preferring `127.0.0.1` for dual-stack bindings),
/// filtered to remove Windows OS/system/ephemeral noise, and sorted with
/// common dev ports first.
List<LocalPortEntry> scanLoopbackListeningPorts() {
  if (!Platform.isWindows) return const [];
  final found = <int, LocalPortEntry>{};

  try {
    final iph = DynamicLibrary.open('iphlpapi.dll');
    final getTable = iph.lookupFunction<_GetExtendedTcpTableNative,
        _GetExtendedTcpTableDart>('GetExtendedTcpTable');

    _scanIpv4Listeners(getTable, found);
    _scanIpv6Listeners(getTable, found);
  } catch (_) {
    return const [];
  }

  final entries = found.values.toList()..sort(compareLocalPortEntries);
  return entries;
}

void _scanIpv4Listeners(
  _GetExtendedTcpTableDart getTable,
  Map<int, LocalPortEntry> found,
) {
  final sizePtr = calloc<Uint32>();
  try {
    sizePtr.value = 0;
    var status = getTable(
      nullptr,
      sizePtr,
      1,
      _afInet,
      _tcpTableOwnerPidListener,
      0,
    );
    if (status != _errorInsufficientBuffer || sizePtr.value == 0) return;

    final bufSize = sizePtr.value + 1024;
    final buf = calloc<Uint8>(bufSize);
    try {
      sizePtr.value = bufSize;
      status = getTable(
        buf.cast<Void>(),
        sizePtr,
        1,
        _afInet,
        _tcpTableOwnerPidListener,
        0,
      );
      if (status != 0) return;

      final numEntries = buf.cast<Uint32>().value;
      final rowsBase = buf.address + 4;
      final rowSize = sizeOf<_MibTcpRowOwnerPid>();

      for (var i = 0; i < numEntries; i++) {
        final row =
            Pointer<_MibTcpRowOwnerPid>.fromAddress(rowsBase + i * rowSize).ref;
        final ip = ipv4DwordToString(row.dwLocalAddr);
        // Only surface loopback and wildcard local dev listeners; never external IPs.
        if (ip != '127.0.0.1' && ip != '0.0.0.0') continue;
        final port = networkPortToHost(row.dwLocalPort);
        if (isFilteredSystemOrEphemeralPort(port)) continue;
        found.putIfAbsent(
          port,
          () => LocalPortEntry(
            host: '127.0.0.1',
            port: port,
            processName: _guessDevLabel(port, row.dwOwningPid),
            label: _guessDevLabel(port, row.dwOwningPid),
          ),
        );
      }
    } finally {
      calloc.free(buf);
    }
  } catch (_) {
    // Keep scanning IPv6 even if IPv4 table read fails.
  } finally {
    calloc.free(sizePtr);
  }
}

void _scanIpv6Listeners(
  _GetExtendedTcpTableDart getTable,
  Map<int, LocalPortEntry> found,
) {
  final sizePtr = calloc<Uint32>();
  try {
    sizePtr.value = 0;
    var status = getTable(
      nullptr,
      sizePtr,
      1,
      _afInet6,
      _tcpTableOwnerPidListener,
      0,
    );
    if (status != _errorInsufficientBuffer || sizePtr.value == 0) return;

    final bufSize = sizePtr.value + 1024;
    final buf = calloc<Uint8>(bufSize);
    try {
      sizePtr.value = bufSize;
      status = getTable(
        buf.cast<Void>(),
        sizePtr,
        1,
        _afInet6,
        _tcpTableOwnerPidListener,
        0,
      );
      if (status != 0) return;

      final numEntries = buf.cast<Uint32>().value;
      final rowsBase = buf.address + 4;
      final rowSize = sizeOf<_MibTcp6RowOwnerPid>();
      final addrBytes = List<int>.filled(16, 0);

      for (var i = 0; i < numEntries; i++) {
        final row =
            Pointer<_MibTcp6RowOwnerPid>.fromAddress(rowsBase + i * rowSize)
                .ref;
        for (var b = 0; b < 16; b++) {
          addrBytes[b] = row.ucLocalAddr[b];
        }
        final host = normalizeIpv6LocalHost(addrBytes);
        if (host == null) continue;
        final port = networkPortToHost(row.dwLocalPort);
        if (isFilteredSystemOrEphemeralPort(port)) continue;
        found.putIfAbsent(
          port,
          () => LocalPortEntry(
            host: host,
            port: port,
            processName: _guessDevLabel(port, row.dwOwningPid),
            label: _guessDevLabel(port, row.dwOwningPid),
          ),
        );
      }
    } finally {
      calloc.free(buf);
    }
  } catch (_) {
    // Keep any IPv4 results if IPv6 table read fails.
  } finally {
    calloc.free(sizePtr);
  }
}

String _guessDevLabel(int port, int pid) {
  return switch (port) {
    3000 => 'Dev Server (3000) · PID $pid',
    3001 => 'Dev Server (3001) · PID $pid',
    4000 => 'API Server (4000) · PID $pid',
    4200 => 'Angular Dev (4200) · PID $pid',
    4321 => 'Astro Dev (4321) · PID $pid',
    5000 => 'Local Server (5000) · PID $pid',
    5173 => 'Vite Dev (5173) · PID $pid',
    5174 => 'Vite Dev (5174) · PID $pid',
    8000 => 'Local Server (8000) · PID $pid',
    8080 => 'HTTP Server (8080) · PID $pid',
    _ => 'PID $pid',
  };
}

/// Parses a `.git/HEAD` file strictly read-only into a branch name or short SHA.
String parseGitHeadContent(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return 'unknown';
  const refPrefix = 'ref: refs/heads/';
  if (trimmed.startsWith(refPrefix)) {
    final branch = trimmed.substring(refPrefix.length).trim();
    return branch.isEmpty ? 'unknown' : branch;
  }
  if (trimmed.startsWith('ref: ')) {
    final ref = trimmed.substring(5).trim();
    return ref.split('/').last;
  }
  // Detached HEAD commit hash
  return trimmed.length >= 7 ? trimmed.substring(0, 7) : trimmed;
}

/// Reads opted-in local Git repo branch safely without executing shell commands
/// and without ever reading `.env`, credentials, or source files.
GitRepoEntry readLocalGitRepoReadOnly(String repoPath, {String? displayName}) {
  final trimmed = repoPath.trim();
  final name = (displayName != null && displayName.trim().isNotEmpty)
      ? displayName.trim()
      : p.basename(trimmed);

  if (!isValidOptInGitPath(trimmed)) {
    final alias = name.isEmpty ? 'Invalid path' : name;
    return GitRepoEntry(
      alias: alias,
      path: trimmed,
      status: LocalGitRepoStatus(
        alias: alias,
        path: trimmed,
        state: LocalGitRepoState.revoked,
        message: 'Path rejected by safety validator.',
      ),
    );
  }

  try {
    final dir = Directory(trimmed);
    if (!dir.existsSync()) {
      return GitRepoEntry(
        alias: name,
        path: trimmed,
        status: LocalGitRepoStatus(
          alias: name,
          path: trimmed,
          state: LocalGitRepoState.revoked,
          message: 'Folder not found or removed.',
        ),
      );
    }

    final headFile = File(p.join(trimmed, '.git', 'HEAD'));
    if (!headFile.existsSync()) {
      return GitRepoEntry(
        alias: name,
        path: trimmed,
        status: LocalGitRepoStatus(
          alias: name,
          path: trimmed,
          state: LocalGitRepoState.unavailable,
          message: 'No .git/HEAD found in folder.',
        ),
      );
    }

    final branch = parseGitHeadContent(headFile.readAsStringSync());
    return GitRepoEntry(
      alias: name,
      path: trimmed,
      status: LocalGitRepoStatus(
        alias: name,
        path: trimmed,
        state: LocalGitRepoState.clean,
        branch: branch,
      ),
    );
  } on FileSystemException {
    return GitRepoEntry(
      alias: name,
      path: trimmed,
      status: LocalGitRepoStatus(
        alias: name,
        path: trimmed,
        state: LocalGitRepoState.permissionDenied,
        message: 'Permission denied reading .git/HEAD.',
      ),
    );
  } catch (_) {
    return GitRepoEntry(
      alias: name,
      path: trimmed,
      status: LocalGitRepoStatus(
        alias: name,
        path: trimmed,
        state: LocalGitRepoState.unavailable,
        message: 'Unable to read Git metadata.',
      ),
    );
  }
}

/// Returns the most recent modification timestamp between `.git/HEAD` and
/// `.git/index` for [repoPath], strictly read-only. Returns `null` if neither
/// metadata file exists or can be stat'd.
DateTime? readGitRepoLastModified(String repoPath) {
  DateTime? latest;
  for (final rel in const ['HEAD', 'index']) {
    final file = File(p.join(repoPath, '.git', rel));
    try {
      if (!file.existsSync()) continue;
      final modified = file.statSync().modified;
      if (latest == null || modified.isAfter(latest)) {
        latest = modified;
      }
    } on FileSystemException {
      // Skip unreadable metadata file without throwing.
    }
  }
  return latest;
}

/// Sorts [repoPaths] by most recent `.git/HEAD` / `.git/index` modification
/// timestamp descending. Paths without readable timestamps sort last, and
/// ties break deterministically by path ascending.
List<String> sortReposByRecency(Iterable<String> repoPaths) {
  final indexed = <({String path, DateTime? modified})>[
    for (final path in repoPaths)
      (path: path, modified: readGitRepoLastModified(path)),
  ];
  indexed.sort((a, b) {
    final am = a.modified;
    final bm = b.modified;
    if (am != null && bm != null) {
      final cmp = bm.compareTo(am);
      if (cmp != 0) return cmp;
    } else if (am != null) {
      return -1;
    } else if (bm != null) {
      return 1;
    }
    return a.path.compareTo(b.path);
  });
  return indexed.map((e) => e.path).toList();
}

/// Discovers recently opened workspace folders from VS Code or Antigravity
/// `storage.json` ONLY when the user explicitly clicks "Detect Workspace".
/// Results are sorted by most recent `.git/HEAD` / `.git/index` modification
/// timestamp descending. Never reads source files, secrets, or tokens.
List<String> detectRecentEditorRepos() {
  final appData = Platform.environment['APPDATA'];
  if (appData == null || appData.isEmpty) return const [];

  final candidates = [
    p.join(appData, 'Antigravity', 'User', 'globalStorage', 'storage.json'),
    p.join(appData, 'Code', 'User', 'globalStorage', 'storage.json'),
  ];

  final found = <String>{};
  for (final filePath in candidates) {
    final file = File(filePath);
    if (!file.existsSync()) continue;
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) continue;
      final profileAssoc = decoded['profileAssociations'];
      final workspaces = profileAssoc is Map<String, dynamic>
          ? profileAssoc['workspaces']
          : null;
      if (workspaces is Map<String, dynamic>) {
        for (final key in workspaces.keys) {
          if (!key.startsWith('file:///')) continue;
          final uri = Uri.tryParse(key);
          if (uri == null) continue;
          final localPath = uri.toFilePath(windows: true);
          if (isValidOptInGitPath(localPath) &&
              Directory(p.join(localPath, '.git')).existsSync()) {
            found.add(localPath);
          }
        }
      }
    } catch (_) {
      // Ignore unreadable or differently formatted editor metadata.
    }
  }
  return sortReposByRecency(found);
}
