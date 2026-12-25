#!/bin/sh
# <xbar.title>AG - Skills Quota</xbar.title>
# <xbar.version>v1.0</xbar.version>
# <xbar.desc>Affiche les quotas Antigravity (5h et Semaine) dans la barre des menus macOS.</xbar.desc>
# <xbar.dependencies>agy CLI</xbar.dependencies>
# Plugin compatible SwiftBar / xbar (rafraîchissement toutes les 5 minutes).

# Masquer proprement quand Antigravity n'est pas lancé
if ! pgrep -x "Antigravity" >/dev/null 2>&1 && ! pgrep -x "agy" >/dev/null 2>&1; then
  exit 0
fi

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
  printf 'AG: -- | color=#9CA3AF\n---\nagy CLI introuvable\n'
  exit 0
}

JSON_OUT="$("$AGY_BIN" usage --json 2>/dev/null)" || {
  printf 'AG: -- | color=#9CA3AF\n---\nErreur lors de la lecture du quota\n'
  exit 0
}

AG_QUOTA_JSON="$JSON_OUT" osascript -l JavaScript -e '
  ObjC.import("stdlib");
  var data = JSON.parse($.getenv("AG_QUOTA_JSON"));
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
  function colorFor(p) {
    if (p < 0) return "#9CA3AF";
    if (p >= 34) return "#6BA4E8";
    if (p >= 11) return "#DED08B";
    return "#D66B6B";
  }
  function resetLabel(b, withDate) {
    if (!b || !b.reset_time) return "";
    var d = new Date(b.reset_time);
    var hh = ("0" + d.getHours()).slice(-2);
    var mm = ("0" + d.getMinutes()).slice(-2);
    if (withDate) {
      var dd = ("0" + d.getDate()).slice(-2);
      var mo = ("0" + (d.getMonth() + 1)).slice(-2);
      return " (reset " + dd + "/" + mo + " " + hh + ":" + mm + ")";
    }
    return " (reset " + hh + ":" + mm + ")";
  }
  var p5 = fiveH ? Math.round(fiveH.remaining_fraction * 100) : -1;
  var pw = weekly ? Math.round(weekly.remaining_fraction * 100) : -1;
  var minP = (p5 >= 0 && pw >= 0) ? Math.min(p5, pw) : Math.max(p5, pw);
  var t5 = p5 >= 0 ? (p5 + "%") : "--";
  var tw = pw >= 0 ? (pw + "%") : "--";
  var out = [];
  out.push(t5 + " · " + tw + " | color=" + colorFor(minP) + " sfimage=diamond");
  out.push("---");
  out.push("Quota 5h : " + t5 + resetLabel(fiveH, false) + " | color=" + colorFor(p5));
  out.push("Quota Semaine : " + tw + resetLabel(weekly, true) + " | color=" + colorFor(pw));
  out.push("---");
  out.push("Rafraîchir maintenant | refresh=true");
  out.join("\n");
'
