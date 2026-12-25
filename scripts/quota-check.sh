#!/bin/sh
# Vérification rapide du quota Antigravity sur macOS (zéro dépendance externe : agy + JXA natif)

resolve_agy() {
  if command -v agy >/dev/null 2>&1; then
    command -v agy
    return 0
  fi
  for p in "$HOME/.local/bin/agy" "/opt/homebrew/bin/agy" "/usr/local/bin/agy"; do
    if [ -x "$p" ]; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

AGY_BIN="$(resolve_agy)" || {
  printf 'agy CLI introuvable. Installez-le avec :\n  curl -fsSL https://antigravity.google/cli/install.sh | sh\n' >&2
  exit 1
}

JSON_OUT="$("$AGY_BIN" usage --json 2>/dev/null)" || {
  printf 'Impossible de récupérer le quota via agy usage --json.\n' >&2
  exit 1
}

if command -v osascript >/dev/null 2>&1; then
  AG_QUOTA_JSON="$JSON_OUT" osascript -l JavaScript -e '
    ObjC.import("stdlib");
    var raw = $.getenv("AG_QUOTA_JSON");
    var data = JSON.parse(raw);
    var groups = (data.command && data.command.data && data.command.data.groups) ? data.command.data.groups : [];
    var fiveH = null, weekly = null;
    for (var i = 0; i < groups.length; i++) {
      var buckets = groups[i].buckets || [];
      for (var j = 0; j < buckets.length; j++) {
        var b = buckets[j];
        if (!b || b.remaining_fraction === undefined || b.remaining_fraction === null) continue;
        if (b.id === "gemini-5h" || (b.window === "5h" && !fiveH)) fiveH = b;
        if (b.id === "gemini-weekly" || (b.window === "weekly" && !weekly)) weekly = b;
      }
    }
    function fmt(b, withDate) {
      if (!b) return "indisponible";
      var pct = Math.round(b.remaining_fraction * 100);
      var line = pct + "% restant";
      if (b.reset_time) {
        var d = new Date(b.reset_time);
        var hh = ("0" + d.getHours()).slice(-2);
        var mm = ("0" + d.getMinutes()).slice(-2);
        if (withDate) {
          var dd = ("0" + d.getDate()).slice(-2);
          var mo = ("0" + (d.getMonth() + 1)).slice(-2);
          line += " (reset " + dd + "/" + mo + " " + hh + ":" + mm + ")";
        } else {
          line += " (reset " + hh + ":" + mm + ")";
        }
      }
      return line;
    }
    "Quota 5h      : " + fmt(fiveH, false) + "\nQuota Semaine : " + fmt(weekly, true);
  '
else
  printf '%s\n' "$JSON_OUT"
fi
