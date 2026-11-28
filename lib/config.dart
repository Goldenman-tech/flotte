/// Valeurs injectées à la compilation (GitHub Actions, via --dart-define).
class Config {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Adresse du fichier version.json publié avec chaque APK.
  static const updateUrl = String.fromEnvironment('UPDATE_URL');

  /// Année de la compilation, affichée dans le pied de page.
  static const buildYear = String.fromEnvironment('BUILD_YEAR', defaultValue: '2026');

  static const company = 'Goldenman Technologies';

  /// Domaine interne des identifiants CHF-0001 / ADM-0001 (aucun e-mail n'y est envoyé).
  static const memberDomain = 'flotte.app';

  /// Lien de retour vers l'application (déclaré dans AndroidManifest.xml et dans Supabase).
  static const authRedirect = 'com.goldenman.flotte://login-callback/';

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}
