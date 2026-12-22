class OrbitError implements Exception {
  final String code;
  final String message;
  final int? statusCode;

  const OrbitError({
    required this.code,
    required this.message,
    this.statusCode,
  });

  @override
  String toString() => 'OrbitError($code): $message';
}
