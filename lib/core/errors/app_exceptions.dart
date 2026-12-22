/// Typed exceptions for Office360 processing and storage operations.
class OfficeException implements Exception {
  final String message;
  final String? code;
  final Object? cause;

  const OfficeException(this.message, {this.code, this.cause});

  @override
  String toString() => code != null ? '[$code] $message' : message;
}

class InvalidFileException extends OfficeException {
  const InvalidFileException(super.message, {super.cause})
      : super(code: 'INVALID_FILE');
}

class EncryptedFileException extends OfficeException {
  const EncryptedFileException(super.message, {super.cause})
      : super(code: 'ENCRYPTED_FILE');
}

class UnsafeArchiveException extends OfficeException {
  const UnsafeArchiveException(super.message, {super.cause})
      : super(code: 'UNSAFE_ARCHIVE');
}

class TargetSizeUnreachableException extends OfficeException {
  const TargetSizeUnreachableException(super.message, {super.cause})
      : super(code: 'TARGET_UNREACHABLE');
}
