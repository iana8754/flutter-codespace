/// Ключ MapKit Mobile SDK. Передаётся при сборке:
/// --dart-define=MAPKIT_API_KEY=...  (в GitHub Actions берётся из секрета).
const String kMapkitKey =
    String.fromEnvironment('MAPKIT_API_KEY', defaultValue: '');

/// Supabase: Project Settings -> API (Project URL и anon public key).
const String kSupabaseUrl =
    String.fromEnvironment('SUPABASE_URL', defaultValue: '');
const String kSupabaseKey =
    String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');
