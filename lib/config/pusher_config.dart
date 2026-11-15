// Pusher (socket za fakture sa telefona). Ključ je javni (nije tajna);
// produkcioni se zadaje pri buildu:
//   flutter build macos --dart-define=PUSHER_KEY=... --dart-define=PUSHER_CLUSTER=eu
// Bez toga se koristi development ključ.

class PusherConfig {
  static const String key = String.fromEnvironment(
    'PUSHER_KEY',
    defaultValue: '5272d87f37e26a25f1a6',
  );

  static const String cluster = String.fromEnvironment(
    'PUSHER_CLUSTER',
    defaultValue: 'eu',
  );
}
