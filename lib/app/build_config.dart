/// Shared token of every robot, built in with `--dart-define=TELEOP_TOKEN=...` (kept out of the
/// repository); the admin settings can override it.
const builtInToken = String.fromEnvironment('TELEOP_TOKEN');

/// Key of protocol v2 (docs/protocol-v2.md), 64 hex digits, built in with
/// `--dart-define=TELEOP_KEY=...` (kept out of the repository); the admin settings can override
/// it. Empty: the app speaks v1.
const builtInKey = String.fromEnvironment('TELEOP_KEY');
