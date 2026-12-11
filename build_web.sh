#!/usr/bin/env bash
# Build de production Flutter Web pour Vercel / Netlify / CI.
#
# Variables d'environnement attendues sur Vercel (Project Settings -> Environment Variables) :
#   - SUPABASE_URL
#   - SUPABASE_PUBLISHABLE_KEY  (ou SUPABASE_ANON_KEY en alias)
#   - MAPTILER_API_KEY
#   - JEV_ENABLED               (optionnel, "true" ou "false")
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

# ── 1. Installer Flutter SDK si absent (Vercel n'a pas Flutter préinstallé) ──
if ! command -v flutter >/dev/null 2>&1; then
  FLUTTER_DIR="${FLUTTER_DIR:-$HOME/flutter}"
  if [ ! -x "$FLUTTER_DIR/bin/flutter" ]; then
    echo "⬇️  Installation de Flutter (canal stable)..."
    mkdir -p "$FLUTTER_DIR"
    ARCHIVE_URL=""
    if command -v node >/dev/null 2>&1; then
      ARCHIVE_URL="$(curl -fsSL https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json \
        | node -e '
            const data = JSON.parse(require("fs").readFileSync(0, "utf8"));
            const base = data.base_url || "https://storage.googleapis.com/flutter_infra_release/releases";
            const hash = data.current_release && data.current_release.stable;
            const rel = (data.releases || []).find(r => r.hash === hash)
              || (data.releases || []).find(r => r.channel === "stable");
            if (rel && rel.archive) process.stdout.write(base + "/" + rel.archive);
          ' || true)"
    fi

    if [ -n "$ARCHIVE_URL" ]; then
      echo "   → Archive officielle : $ARCHIVE_URL"
      curl -fsSL "$ARCHIVE_URL" -o /tmp/flutter.tar.xz
      tar -xf /tmp/flutter.tar.xz -C "$FLUTTER_DIR" --strip-components=1
      rm -f /tmp/flutter.tar.xz
    else
      echo "   → Repli sur git clone (stable, --depth 1)"
      rm -rf "$FLUTTER_DIR"
      git clone https://github.com/flutter/flutter.git -b stable "$FLUTTER_DIR" --depth 1
    fi
  fi

  # Vercel exécute parfois le build sous un autre UID que les fichiers extraits.
  git config --global --add safe.directory "$FLUTTER_DIR" || true
  export PATH="$FLUTTER_DIR/bin:$PATH"
fi

flutter --version
flutter config --enable-web --no-analytics
flutter pub get

# ── 2. Préparer les --dart-define (sans jamais afficher les valeurs dans les logs) ──
DEFINES=()
DEFINED_NAMES=()

add_define() {
  local name="$1"
  local value="${2:-}"
  if [ -n "$value" ]; then
    DEFINES+=("--dart-define=$name=$value")
    DEFINED_NAMES+=("$name")
    echo "✅ $name configuré"
  fi
}

add_define "SUPABASE_URL" "${SUPABASE_URL:-}"

PUB_KEY="${SUPABASE_PUBLISHABLE_KEY:-${SUPABASE_ANON_KEY:-}}"
add_define "SUPABASE_PUBLISHABLE_KEY" "$PUB_KEY"

add_define "MAPTILER_API_KEY" "${MAPTILER_API_KEY:-}"

if [ -n "${JEV_ENABLED:-}" ]; then
  add_define "JEV_ENABLED" "$JEV_ENABLED"
fi

if [ -z "${MAPTILER_API_KEY:-}" ]; then
  echo "⚠️  MAPTILER_API_KEY manquant : la carte MapLibre risque de rester vide."
fi
if [ -z "${SUPABASE_URL:-}" ] || [ -z "$PUB_KEY" ]; then
  echo "⚠️  SUPABASE_URL ou SUPABASE_PUBLISHABLE_KEY manquant : l'app démarrera en mode hors ligne (GTFS/mock)."
fi

# ── 3. Build Web production ──
echo "🏗️  flutter build web --release (${#DEFINED_NAMES[@]} variables injectées : ${DEFINED_NAMES[*]:-aucune})"
flutter build web --release "${DEFINES[@]}"
echo "✅ Build Web terminé dans build/web"
