# Transit CI - Commandes de développement

# Variables
PROJECT := transitci
DART := dart
FLUTTER := flutter
DEVICE ?=

# Affiche l'aide
default:
    @just --list

# Lance l'app en debug sur le device par défaut
run *args:
    @echo "🚀 Lancement sur {{DEVICE}}..."
    flutter run {{args}} {{if DEVICE != ''}}-d {{DEVICE}}

# Analyse statique
analyze:
    flutter analyze

# Tests
test:
    flutter test

# Format du code
format:
    dart format .

# Nettoyage
clean:
    flutter clean
    @echo "✅ Nettoyé"

# Doctor Flutter
doctor:
    flutter doctor -v

# Upgrade Flutter
upgrade:
    flutter upgrade

# Build APK debug
build-apk:
    flutter build apk --debug

# Build APK release
build-apk-release:
    flutter build apk --release

# Build App Bundle release
build-appbundle:
    flutter build appbundle --release

# Génère les icônes
icons:
    flutter pub run flutter_launcher_icons

# Vérifie les permissions Android
permissions:
    @echo "Permissions Android actuelles :"
    Select-String -Path "android/app/src/main/AndroidManifest.xml" -Pattern "uses-permission"

# Affiche la config Supabase
config-supabase:
    @echo "📊 Config Supabase :"
    @echo "URL: {{SUPABASE_URL}}"
    @echo "Anon Key: {{if SUPABASE_ANON_KEY != ''}}définie{{else}}MANQUANTE{{end}}"

# Affiche la config Maps
config-maps:
    @echo "🗺️ Config Google Maps :"
    @echo "API Key: {{if GOOGLE_MAPS_API_KEY != ''}}définie{{else}}MANQUANTE{{end}}"
