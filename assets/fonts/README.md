# Bundled typography

Lora (headlines), Inter (UI), and JetBrains Mono (reference numbers) are already
bundled here and declared under `flutter.assets` in `pubspec.yaml`.
The adjacent OFL files contain each font's redistribution license.

Keep the Google Fonts filenames: the `google_fonts` package resolves them from
the asset manifest. `AppTheme.light` disables runtime fetching. The deployment
check verifies the required font files are in the built application, and the
deployment CSP does not allow Google Fonts domains. No font download step or
Google Fonts API access is needed to build or visit the site.

CanvasKit's default fallback slot is named `Roboto`. `pubspec.yaml` registers
our bundled Inter Regular in that slot so the engine does not download Roboto
before the theme starts. The theme's chosen fonts and weights are unchanged.
