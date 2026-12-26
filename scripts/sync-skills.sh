#!/bin/sh
# Synchronisation automatique ag-skills pour macOS (POSIX sh, zéro dépendance externe)

MODE="${1:-pull}"
case "$MODE" in
  pull|push) ;;
  *) MODE="pull" ;;
esac

export GIT_TERMINAL_PROMPT=0

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_DIR="$(dirname -- "$SCRIPT_DIR")"
LOG_FILE="$SCRIPT_DIR/sync.log"

write_log() {
  msg="$1"
  safe_msg="$(printf '%s' "$msg" | sed -E 's#https?://[^@[:space:]]+@#https://***@#g')"
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  printf '[%s] [%s] %s\n' "$ts" "$MODE" "$safe_msg" >> "$LOG_FILE" 2>/dev/null || true
}

abort_rebase_if_needed() {
  if [ -d "$REPO_DIR/.git/rebase-merge" ] || [ -d "$REPO_DIR/.git/rebase-apply" ]; then
    git -C "$REPO_DIR" rebase --abort >/dev/null 2>&1 || true
  fi
}

get_ahead_count() {
  cnt="$(git -C "$REPO_DIR" rev-list --count '@{u}..HEAD' 2>/dev/null || printf '0')"
  case "$cnt" in
    ''|*[!0-9]*) printf '0' ;;
    *) printf '%s' "$cnt" ;;
  esac
}

folders_identical() {
  src="$1"
  dst="$2"
  tmp_src="$(mktemp "${TMPDIR:-/tmp}/ag-skills-src.XXXXXX")" || return 1
  tmp_dst="$(mktemp "${TMPDIR:-/tmp}/ag-skills-dst.XXXXXX")" || { rm -f "$tmp_src"; return 1; }

  (cd "$src" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do
    shasum -a 256 "$f"
  done) > "$tmp_src" 2>/dev/null

  (cd "$dst" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do
    shasum -a 256 "$f"
  done) > "$tmp_dst" 2>/dev/null

  if cmp -s "$tmp_src" "$tmp_dst"; then
    rm -f "$tmp_src" "$tmp_dst"
    return 0
  else
    rm -f "$tmp_src" "$tmp_dst"
    return 1
  fi
}

migrate_legacy_skills() {
  migrated=1
  plugins_dir="$(dirname -- "$REPO_DIR")"
  config_dir="$(dirname -- "$plugins_dir")"
  [ "$(basename -- "$config_dir")" = "config" ] || return 1

  legacy_dir="$config_dir/skills"
  plugin_skills_dir="$REPO_DIR/skills"
  [ -d "$legacy_dir" ] || return 1
  [ "$legacy_dir" != "$plugin_skills_dir" ] || return 1
  mkdir -p "$plugin_skills_dir" 2>/dev/null || return 1

  for dir in "$legacy_dir"/*; do
    [ -d "$dir" ] || continue
    [ -f "$dir/SKILL.md" ] || continue
    name="$(basename -- "$dir")"
    dest="$plugin_skills_dir/$name"
    if [ ! -e "$dest" ]; then
      if cp -R "$dir" "$dest" 2>/dev/null; then
        if [ -f "$dest/SKILL.md" ] && folders_identical "$dir" "$dest"; then
          rm -rf "$dir" 2>/dev/null || true
          migrated=0
        else
          write_log "Migration verification failed for '$name': kept original in $legacy_dir"
        fi
      else
        write_log "Legacy migration copy error for '$name'"
      fi
    else
      if folders_identical "$dir" "$dest"; then
        rm -rf "$dir" 2>/dev/null || true
      else
        write_log "Conflict on legacy skill '$name': differs from $dest. Original preserved in $dir (no data overwritten)."
      fi
    fi
  done

  return "$migrated"
}

extract_frontmatter_desc() {
  skill_md="$1"
  desc="$(awk '
    NR == 1 && /^---[[:space:]]*$/ { in_fm = 1; next }
    in_fm && /^---[[:space:]]*$/ { exit }
    in_fm && !found && /^description:[[:space:]]*/ {
      val = $0
      sub(/^description:[[:space:]]*/, "", val)
      gsub(/\r$/, "", val)
      if (val ~ /^[>|]-?[[:space:]]*$/) {
        in_block = 1
        found = 1
        next
      } else {
        sub(/^["'\'']/, "", val)
        sub(/["'\'']$/, "", val)
        out = val
        found = 1
        exit
      }
    }
    in_fm && in_block {
      line = $0
      gsub(/\r$/, "", line)
      if (line ~ /^[[:space:]]+[^[:space:]]/) {
        sub(/^[[:space:]]+/, "", line)
        out = (out == "" ? line : out " " line)
      } else if (line ~ /^[^[:space:]]/) {
        exit
      }
    }
    END { print out }
  ' "$skill_md" 2>/dev/null)"

  desc="$(printf '%s' "$desc" | sed -E 's/[[:space:]]*À activer.*$//; s/\.+$//; s/^[[:space:]]+//; s/[[:space:]]+$//; s/\|/\\|/g')"
  if [ "${#desc}" -gt 140 ]; then
    desc="$(printf '%.137s...' "$desc")"
  fi
  printf '%s' "$desc"
}

get_existing_desc() {
  readme_path="$1"
  skill_name="$2"
  awk -v target="$skill_name" '
    /<!-- SKILLS_TABLE_START -->/ { inside = 1; next }
    /<!-- SKILLS_TABLE_END -->/   { exit }
    inside && $0 ~ "^\\|[[:space:]]*\\[" target "\\]\\(" {
      n = split($0, cols, "|")
      if (n >= 5) {
        val = cols[4]
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
        print val
        exit
      }
    }
  ' "$readme_path" 2>/dev/null
}

update_skills_readme_table() {
  readme_path="$REPO_DIR/README.md"
  skills_dir="$REPO_DIR/skills"
  [ -f "$readme_path" ] || return 0
  [ -d "$skills_dir" ] || return 0

  grep -q '<!-- SKILLS_TABLE_START -->' "$readme_path" 2>/dev/null || return 0
  grep -q '<!-- SKILLS_TABLE_END -->' "$readme_path" 2>/dev/null || return 0

  tmp_rows="$(mktemp "${TMPDIR:-/tmp}/ag-skills-rows.XXXXXX")" || return 0
  tmp_out="$(mktemp "${TMPDIR:-/tmp}/ag-skills-readme.XXXXXX")" || { rm -f "$tmp_rows"; return 0; }

  {
    printf '%s\n' '| Skill | Fichiers | Description / Portée | Mise à jour |'
    printf '%s\n' '| --- | :---: | --- | :---: |'
  } > "$tmp_rows"

  found_any=0
  for dir in "$skills_dir"/*; do
    [ -d "$dir" ] || continue
    skill_md="$dir/SKILL.md"
    [ -f "$skill_md" ] || continue
    found_any=1
    name="$(basename -- "$dir")"
    count="$(find "$dir" -type f | wc -l | tr -d ' ')"

    desc="$(get_existing_desc "$readme_path" "$name")"
    if [ -z "$desc" ]; then
      desc="$(extract_frontmatter_desc "$skill_md")"
    fi

    dirty="$(git -C "$REPO_DIR" status --porcelain -- "skills/$name" 2>/dev/null)"
    date_str=""
    if [ -n "$dirty" ]; then
      latest_file="$(find "$dir" -type f -exec stat -f '%m %N' {} + 2>/dev/null | sort -rn | head -n 1 | cut -d' ' -f2-)"
      if [ -n "$latest_file" ]; then
        date_str="$(stat -f '%Sm' -t '%d/%m/%Y %H:%M' "$latest_file" 2>/dev/null)"
      fi
    else
      date_str="$(git -C "$REPO_DIR" log -1 --format='%ad' --date=format:'%d/%m/%Y %H:%M' -- "skills/$name" 2>/dev/null)"
    fi
    if [ -z "$date_str" ]; then
      date_str="$(date '+%d/%m/%Y %H:%M')"
    fi

    printf '| [%s](skills/%s/SKILL.md) | %s | %s | %s |\n' "$name" "$name" "$count" "$desc" "$date_str" >> "$tmp_rows"
  done

  if [ "$found_any" -eq 0 ]; then
    printf '%s\n' '| *(Aucun skill synchronisé pour le moment)* | 0 | Créez un skill dans `skills/<nom>/SKILL.md` | — |' >> "$tmp_rows"
  fi

  awk -v rows_file="$tmp_rows" '
    /<!-- SKILLS_TABLE_START -->/ {
      print
      while ((getline line < rows_file) > 0) print line
      close(rows_file)
      skip = 1
      next
    }
    /<!-- SKILLS_TABLE_END -->/ {
      skip = 0
      print
      next
    }
    !skip { print }
  ' "$readme_path" > "$tmp_out" 2>/dev/null

  if [ -s "$tmp_out" ] && ! cmp -s "$readme_path" "$tmp_out"; then
    cat "$tmp_out" > "$readme_path"
  fi

  rm -f "$tmp_rows" "$tmp_out"
}

commit_and_push() {
  status_out="$(git -C "$REPO_DIR" status --porcelain 2>/dev/null)"
  ahead="$(get_ahead_count)"
  if [ -z "$status_out" ] && [ "$ahead" -eq 0 ]; then
    return 0
  fi

  if [ -n "$status_out" ] && printf '%s\n' "$status_out" | grep -Eq '^.. "?skills/'; then
    update_skills_readme_table
  fi

  if [ -n "$status_out" ]; then
    git -C "$REPO_DIR" add -A >/dev/null 2>&1 || true

    author_name="$(git -C "$REPO_DIR" config user.name 2>/dev/null)"
    author_email="$(git -C "$REPO_DIR" config user.email 2>/dev/null)"
    fallback_user="${USER:-ag-skills-user}"
    used_fallback=0

    set --
    if [ -z "$author_name" ]; then
      set -- "$@" -c "user.name=$fallback_user"
      used_fallback=1
    fi
    if [ -z "$author_email" ]; then
      set -- "$@" -c "user.email=${fallback_user}@users.noreply.github.com"
      used_fallback=1
    fi
    if [ "$used_fallback" -eq 1 ]; then
      write_log "Tip: configure git config --global user.name and user.email for clean commit attribution."
    fi

    ts="$(date '+%Y-%m-%d %H:%M')"
    host_label="$(scutil --get ComputerName 2>/dev/null || hostname -s 2>/dev/null || printf 'macOS')"
    commit_out="$(git -C "$REPO_DIR" "$@" commit -m "chore(skills): sync depuis $host_label ($ts)" 2>&1)"
    commit_rc=$?
    if [ "$commit_rc" -ne 0 ] && ! printf '%s' "$commit_out" | grep -q 'nothing to commit'; then
      write_log "Commit failed: $commit_out"
    fi
  fi

  branch="$(get_current_branch)"
  pull_out="$(git -C "$REPO_DIR" pull --rebase --autostash origin "$branch" 2>&1)"
  pull_rc=$?
  if [ "$pull_rc" -ne 0 ]; then
    abort_rebase_if_needed
    write_log "Pre-push pull failed: $pull_out"
  else
    push_out="$(git -C "$REPO_DIR" push 2>&1)"
    push_rc=$?
    if [ "$push_rc" -ne 0 ]; then
      write_log "Push failed: $push_out"
    fi
  fi
}

get_current_branch() {
  b="$(git -C "$REPO_DIR" symbolic-ref --short HEAD 2>/dev/null || true)"
  if [ -n "$b" ]; then
    printf '%s\n' "$b"
  else
    printf 'main\n'
  fi
}

LOCK_DIR="${TMPDIR:-/tmp}/ag-skills-sync.lock"
LOCK_ACQUIRED=0

release_lock() {
  if [ "$LOCK_ACQUIRED" -eq 1 ]; then
    rmdir "$LOCK_DIR" 2>/dev/null || true
    LOCK_ACQUIRED=0
  fi
}

acquire_lock() {
  tries=0
  while [ "$tries" -lt 75 ]; do
    if mkdir "$LOCK_DIR" 2>/dev/null; then
      LOCK_ACQUIRED=1
      trap release_lock EXIT INT TERM
      return 0
    fi
    if [ -d "$LOCK_DIR" ]; then
      now_s="$(date +%s 2>/dev/null || printf '0')"
      mtime_s="$(stat -f '%m' "$LOCK_DIR" 2>/dev/null || stat -c '%Y' "$LOCK_DIR" 2>/dev/null || printf '0')"
      if [ "$now_s" -gt 0 ] && [ "$mtime_s" -gt 0 ] && [ $((now_s - mtime_s)) -gt 60 ]; then
        rmdir "$LOCK_DIR" 2>/dev/null || true
      fi
    fi
    sleep 0.2 2>/dev/null || sleep 1
    tries=$((tries + 1))
  done
  return 1
}

notify_quota_refresh() {
  date '+%Y-%m-%dT%H:%M:%S%z' > "${TMPDIR:-/tmp}/ag-quota-refresh.signal" 2>/dev/null || true
}

if ! acquire_lock; then
  write_log "Sync skipped: another sync instance is still running."
elif [ "$MODE" = "pull" ]; then
  branch="$(get_current_branch)"
  pull_out="$(git -C "$REPO_DIR" pull --rebase --autostash origin "$branch" 2>&1)"
  pull_rc=$?
  if [ "$pull_rc" -ne 0 ]; then
    abort_rebase_if_needed
    write_log "Pull failed (exit $pull_rc): $pull_out"
  fi

  migrated=0
  if migrate_legacy_skills; then
    migrated=1
  fi
  if [ "$migrated" -eq 1 ] || [ "$(get_ahead_count)" -gt 0 ]; then
    commit_and_push
  fi
elif [ "$MODE" = "push" ]; then
  notify_quota_refresh
  migrate_legacy_skills || true
  commit_and_push
fi

# Strict protojson output expected by Antigravity hooks
printf '{}\n'
exit 0
