/// Error codes raised by the core. The app translates them (`errors.<code>` strings).
enum ErrorCode {
  validation,
  notFound,
  invalidPassword,
  invalidRecoveryKey,
  weakPassword,
  weakKdf,
  decryptionFailed,
  noVault,
  vaultExists,
  vaultLocked,
  vaultFull,
  invalidVaultFile,
  outdatedVaultFile,
  unsupportedVaultVersion,
  vaultFileTooLarge,
  storage,
  invalidImport,
  invalidTotp,
  unknown,
}

class PasswordBankException implements Exception {
  PasswordBankException(this.code, [this.message, this.details]);

  final ErrorCode code;
  final String? message;

  /// Extra information for logs or validation messages (never secrets).
  final Object? details;

  @override
  String toString() => 'PasswordBankException(${code.name}${message == null ? '' : ': $message'})';
}

/// True when [error] is a [PasswordBankException], optionally with the given [code].
bool isPasswordBankError(Object? error, [ErrorCode? code]) =>
    error is PasswordBankException && (code == null || error.code == code);

ErrorCode errorCodeOf(Object? error) =>
    error is PasswordBankException ? error.code : ErrorCode.unknown;
