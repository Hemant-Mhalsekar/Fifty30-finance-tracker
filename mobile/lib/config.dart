/// The API the app talks to: through Vercel, like the website, so the server sees one host and
/// the real client address for its rate limits. For a backend on this Mac, run the emulator with
/// `flutter run --dart-define=API_BASE=http://10.0.2.2:8080`.
const String apiBase = String.fromEnvironment(
  'API_BASE',
  defaultValue: 'https://fifty30-finance-tracker.vercel.app',
);
