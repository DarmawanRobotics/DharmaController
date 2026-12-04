/// Shared token of every robot, built in with `--dart-define=TELEOP_TOKEN=...` (kept out of the
/// repository); the admin settings can override it.
const builtInToken = String.fromEnvironment('TELEOP_TOKEN');
