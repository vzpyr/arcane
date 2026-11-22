# arcane_pam

PAM authentication for Dart, backed by the system `libpam`.

Requires `libpam.so.0` (or `libpam.so`) from the system PAM installation.

This is a separate package on purpose. PAM is not D-Bus; it is a native library with conversation callbacks, credentials, account checks, and session lifecycle. Keeping it out of `arcane_services` means shells that never authenticate anyone do not inherit an FFI/native dependency.

## What it does

- `pam_start` / `pam_end`
- `pam_authenticate`
- `pam_acct_mgmt`
- `pam_setcred`
- `pam_open_session` / `pam_close_session`
- Conversation callbacks for `PAM_PROMPT_ECHO_OFF`, `PAM_PROMPT_ECHO_ON`, `PAM_ERROR_MSG`, and `PAM_TEXT_INFO`
- One-shot authentication on a worker isolate
- Long-lived PAM sessions on a dedicated isolate

## Example

```dart
import 'package:arcane_pam/arcane_pam.dart';

final pam = PamService(serviceName: 'login');

final result = await pam.authenticate(
  username: 'user',
  password: password,
);

if (result.isSuccess) {
  print('authenticated');
} else {
  print('${result.status}: ${result.message}');
}
```

For a greeter or display manager, open a real PAM session:

```dart
final session = await pam.openSession(
  username: 'user',
  password: password,
);

try {
  print('session open: ${session.result.isSuccess}');
} finally {
  final closed = await session.close();
  print('session closed: ${closed.isSuccess}');
}
```

## Conversation behavior

The conversation callback is synchronous because PAM is synchronous. The password is supplied up front. Additional prompts, such as OTPs, can be supplied through `responses`:

```dart
await pam.authenticate(
  username: 'user',
  password: password,
  responses: [otp],
);
```

For a lock screen, the usual flow is to collect the password first and call `authenticate`. For multi-step prompts, collect the responses before calling PAM, or use a separate privileged/helper flow.

## Security notes

- Passwords are not logged.
- One-shot authentication runs on a worker isolate so PAM cannot block the UI isolate.
- Session handles stay inside their dedicated isolate and never cross the isolate boundary.
- The package does not bypass PAM configuration. It uses the named PAM service (`login` by default), so the system's PAM stack decides which modules and checks apply.
- It does not provide a privileged helper or setuid binary. Run it with whatever privileges the PAM service requires.
