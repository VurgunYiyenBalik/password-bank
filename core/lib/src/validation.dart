import 'tools/strength/strength.dart';

const minMasterPasswordLength = 12;
const maxMasterPasswordLength = 1024;

/// Strength score (0–4) a master password must reach.
const minMasterPasswordScore = 4;

/// Length alone is not enough: a vault file can be copied and attacked offline, so common,
/// repetitive or predictable passwords are refused too.
bool isAcceptableMasterPassword(String password, {List<String> personalInputs = const []}) =>
    password.length >= minMasterPasswordLength &&
    password.length <= maxMasterPasswordLength &&
    password.trim().isNotEmpty &&
    estimatePasswordStrength(password, personalInputs: personalInputs).score >=
        minMasterPasswordScore;
