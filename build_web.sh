#!/usr/bin/env bash
# Build de la version web (Netlify / Vercel / CI).
# Lit les variables d'environnement et les injecte dans le build via
# --dart-define (équivalent de .env.dev en local), puis injecte la clé
# Google Maps dans web/index.html (requise par google_maps_flutter_web).
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

# ── Flutter SDK (Netlify/Vercel n'ont pas Flutter préinstallé) ──
if ! command -v flutter >/dev/null 2>&1; then
  FLUTTER_DIR="${FLUTTER_DIR:-$HOME/flutter}"
  if [ ! -d "$FLUTTER_DIR" ]; then
    OS="$(uname -s)"
    ARCH="$(uname -m)"
    echo "⬇️  Installation de Flutter (stable)…"
    if [ "$OS" = "Linux" ] && { [ "$ARCH" = "x86_64" ] || [ "$ARCH" = "aarch64" ]; }; then
      # Archive (rapide) plutôt que git clone pour éviter les timeout CI.
      RELEASE_JSON="$(curl -fsSL https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json)"
      ARCHIVE="$(printf '%s' "$RELEASE_JSON" \
        | grep -oE '"channel":"stable"[^}]*"archive":"[^"]+"' \
        | head -n1 \
        | sed -E 's/.*"archive":"([^"]+)".*/\1/')"
      if [ -z "$ARCHIVE" ]; then
        echo "⚠️  Impossible de résoudre l'archive Flutter, repli sur git clone."
        git clone https://github.com/flutter/flutter.git -b stable "$FLUTTER_DIR" --depth 1
      else
        echo "   → $ARCHIVE"
        curl -fsSL "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/${ARCHIVE}" -o /tmp/flutter.tar.xz
        mkdir -p "$FLUTTER_DIR"
        tar -xf /tmp/flutter.tar.xz -C "$FLUTTER_DIR" --strip-components=1
        rm -f /tmp/flutter.tar.xz
      fi
    else
      git clone https://github.com/flutter/flutter.git -b stable "$FLUTTER_DIR" --depth 1
    fi
  fi
  export PATH="$FLUTTER_DIR/bin:$PATH"
fi

flutter --version
flutter pub get

# ── Injection des secrets (mêmes clés que .env.dev) ──
DEFINES=()
add_define() {
  local name="$1"
  local value="${!name:-}"
  if [ -n "$value" ]; then
    DEFINES+=("--dart-define=$name=$value")
    echo "✅ $name injecté au build"
  fi
}

add_define SUPABASE_URL
# Le .env utilise SUPABASE_PUBLISHABLE_KEY, le code lit SUPABASE_ANON_KEY.
add_define SUPABASE_ANON_KEY
if [ -z "${SUPABASE_ANON_KEY:-}" ]; then
  add_define SUPABASE_PUBLISHABLE_KEY
fi
add_define GOOGLE_MAPS_API_KEY
add_define GEMINI_API_KEY

# ── Clé Google Maps dans index.html (web) ──
if [ -n "${GOOGLE_MAPS_API_KEY:-}" ]; then
  echo "🔑 Injection de GOOGLE_MAPS_API_KEY dans web/index.html"
  sed -i.bak -E "s|(maps/api/js\?key=)[A-Za-z0-9_-]+|\1$GOOGLE_MAPS_API_KEY|" web/index.html
  rm -f web/index.html.bak
else
  echo "⚠️  GOOGLE_MAPS_API_KEY non défini : clé codée en dur conservée."
fi

echo "🏗️  flutter build web --release ${DEFINES[*]}"
flutter build web --release "${DEFINES[@]}"
