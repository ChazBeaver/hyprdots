#!/usr/bin/env bash
# Reconcile Omarchy themes to the exact sources in config/themes.lock.tsv.
# Depends on lib/log.sh and THEMES_LOCK. Source this file; do not execute it.

validate_theme_repository_url() {
  local repository="$1"

  [[ "$repository" =~ ^https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\.git$ ||
     "$repository" =~ ^git@github\.com:[A-Za-z0-9._-]+/[A-Za-z0-9._-]+\.git$ ]]
}

validate_theme_subdirectory() {
  local subdirectory="$1"

  [[ "$subdirectory" == "." ]] ||
    [[ "$subdirectory" =~ ^[A-Za-z0-9._/-]+$ &&
       "$subdirectory" != /* && "$subdirectory" != *..* &&
       "$subdirectory" != *//* ]]
}

locked_themes_each() {
  local callback="$1"
  local slug source_id repository commit subdirectory extra

  while IFS=$'\t' read -r slug source_id repository commit subdirectory extra; do
    [[ -n "$slug" && "$slug" != \#* ]] || continue
    if [[ ! "$slug" =~ ^[a-z0-9][a-z0-9-]*$ || "$slug" == *--* ||
          ! "$source_id" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ || "$source_id" == *..* ||
          -z "$repository" || ! "$commit" =~ ^[0-9a-f]{40}$ ||
          -z "$subdirectory" || -n "$extra" ]] ||
       ! validate_theme_repository_url "$repository" ||
       ! validate_theme_subdirectory "$subdirectory"; then
      log_err "Invalid locked theme entry: $slug $source_id $repository $commit $subdirectory $extra"
      return 1
    fi
    "$callback" "$slug" "$source_id" "$repository" "$commit" "$subdirectory" || return 1
  done < "$THEMES_LOCK"
}

verify_theme_contents() {
  local slug="$1" directory="$2"

  # Omarchy derives colors.toml from alacritty.toml for themes that predate it.
  [[ -f "$directory/colors.toml" || -f "$directory/alacritty.toml" ]] || {
    log_err "Locked theme is missing colors.toml (or legacy alacritty.toml): $slug"
    return 1
  }
  [[ -d "$directory/backgrounds" ]] || {
    log_err "Locked theme is missing backgrounds/: $slug"
    return 1
  }
  find "$directory/backgrounds" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \
       -o -iname '*.gif' -o -iname '*.bmp' \
       -o -iname '*.mp4' -o -iname '*.m4v' -o -iname '*.mov' -o -iname '*.webm' \
       -o -iname '*.mkv' -o -iname '*.avi' \) -print -quit | grep -q . || {
    # The same still-image and video types Omarchy's background picker accepts.
    log_err "Locked theme has no supported backgrounds (image or video): $slug"
    return 1
  }
}

ensure_theme_source_commit() {
  local source_id="$1" directory="$2" commit="$3"

  if git -C "$directory" cat-file -e "$commit^{commit}" 2>/dev/null; then
    return 0
  fi
  if [[ "${HYPRDOTS_OFFLINE:-0}" == "1" ]]; then
    log_err "Pinned commit for theme source $source_id is unavailable offline: $commit"
    return 1
  fi
  git -C "$directory" fetch --quiet origin "$commit" ||
    git -C "$directory" fetch --quiet origin || return 1
  git -C "$directory" cat-file -e "$commit^{commit}" 2>/dev/null || {
    log_err "Pinned commit for theme source $source_id was not found upstream: $commit"
    return 1
  }
}

reconcile_existing_theme_source() {
  local source_id="$1" repository="$2" commit="$3" directory="$4"
  local actual_repository current_commit

  [[ -d "$directory/.git" ]] || {
    log_err "Refusing non-git theme source path: $directory"
    return 1
  }
  actual_repository="$(git -C "$directory" config --get remote.origin.url 2>/dev/null || true)"
  [[ "$actual_repository" == "$repository" ]] || {
    log_err "Refusing theme source with unexpected origin: $source_id ($actual_repository)"
    return 1
  }
  [[ -z "$(git -C "$directory" status --porcelain)" ]] || {
    log_err "Refusing to overwrite local changes in theme source: $source_id"
    return 1
  }

  ensure_theme_source_commit "$source_id" "$directory" "$commit" || return 1
  current_commit="$(git -C "$directory" rev-parse HEAD)" || return 1
  if [[ "$current_commit" != "$commit" ]]; then
    git -C "$directory" checkout --quiet --detach "$commit" || return 1
    log_replace "Restored theme source: $source_id@$commit"
  else
    log_ok "Theme source is current: $source_id@$commit"
  fi
}

install_theme_source() {
  local source_id="$1" repository="$2" commit="$3" target="$4"
  local stage

  if [[ "${HYPRDOTS_OFFLINE:-0}" == "1" ]]; then
    log_err "Theme source is missing and cannot be cloned offline: $source_id"
    return 1
  fi
  validate_theme_repository_url "$repository" || {
    log_err "Unsafe locked theme repository URL: $repository"
    return 1
  }

  mkdir -p "$(dirname "$target")" || return 1
  stage="$(mktemp -d "$(dirname "$target")/.hyprdots-theme.XXXXXX")" || return 1
  if ! git clone --quiet --no-checkout -- "$repository" "$stage"; then
    rm -rf -- "$stage"
    log_err "Failed to clone locked theme source: $source_id"
    return 1
  fi
  if ! ensure_theme_source_commit "$source_id" "$stage" "$commit" ||
     ! git -C "$stage" checkout --quiet --detach "$commit"; then
    rm -rf -- "$stage"
    return 1
  fi
  mv -- "$stage" "$target" || return 1
  log_link "$source_id@$commit -> $target"
}

# A whole-repository theme (subdirectory ".") is checked out directly at
# ~/.config/omarchy/themes/<slug>. Omarchy only strips executable files from a
# theme whose directory is a real git clone, never from a symlink, so pinning
# through a link would silently lift that protection. Multi-theme sources live
# under ~/.local/share/hyprdots/theme-sources and are linked per theme.
theme_source_checkout_dir() {
  local source_id="$1" whole_repository="$2"

  if [[ "$whole_repository" == 1 ]]; then
    printf '%s\n' "$HOME/.config/omarchy/themes/$source_id"
  else
    printf '%s\n' "$HOME/.local/share/hyprdots/theme-sources/$source_id"
  fi
}

# Earlier layouts linked whole-repository themes from theme-sources; move such
# a checkout into place so Omarchy sees a real clone again.
materialize_linked_theme_source() {
  local target="$1" linked

  linked="$(readlink -f "$target" 2>/dev/null || true)"
  [[ -n "$linked" && -d "$linked/.git" &&
     "$linked" == "$HOME/.local/share/hyprdots/theme-sources/"* ]] || {
    log_err "Refusing foreign link at pinned theme path: $target -> $(readlink "$target")"
    return 1
  }
  unlink "$target" || return 1
  mv -- "$linked" "$target" || return 1
  log_replace "Materialized theme clone in place: $target"
}

reconcile_theme_source() {
  local source_id="$1" repository="$2" commit="$3" whole_repository="$4"
  local target backup_root

  target="$(theme_source_checkout_dir "$source_id" "$whole_repository")"
  if [[ -L "$target" ]]; then
    if [[ "$whole_repository" == 1 ]]; then
      materialize_linked_theme_source "$target" || return 1
    else
      log_err "Refusing symlink at managed theme source path: $target"
      return 1
    fi
  fi
  if [[ -e "$target" && ! -d "$target/.git" && "$whole_repository" == 1 ]]; then
    backup_root="${THEME_BACKUP_ROOT:-$HOME/.local/state/hyprdots/backups/$(date +%Y%m%d-%H%M%S)/themes}"
    THEME_BACKUP_ROOT="$backup_root"
    mkdir -p "$backup_root" || return 1
    mv -- "$target" "$backup_root/$source_id" || return 1
    log_backup "$target -> $backup_root/$source_id"
  fi
  if [[ -e "$target" ]]; then
    reconcile_existing_theme_source "$source_id" "$repository" "$commit" "$target"
  else
    install_theme_source "$source_id" "$repository" "$commit" "$target"
  fi
}

reconcile_locked_theme_link() {
  local slug="$1" source_id="$2" repository="$3" commit="$4" subdirectory="$5"
  local source_dir theme_dir target actual backup_root backup

  if [[ "$subdirectory" == "." ]]; then
    target="$HOME/.config/omarchy/themes/$slug"
    verify_theme_contents "$slug" "$target" || return 1
    log_ok "Pinned theme clone is in place: $slug"
    return 0
  fi

  source_dir="$HOME/.local/share/hyprdots/theme-sources/$source_id"
  theme_dir="$(realpath -m "$source_dir/$subdirectory")"
  [[ "$theme_dir" == "$source_dir/"* ]] || {
    log_err "Locked theme escapes its source checkout: $slug ($subdirectory)"
    return 1
  }
  verify_theme_contents "$slug" "$theme_dir" || return 1

  target="$HOME/.config/omarchy/themes/$slug"
  if [[ -L "$target" ]]; then
    actual="$(readlink -f "$target" 2>/dev/null || true)"
    if [[ "$actual" == "$theme_dir" ]]; then
      log_ok "Managed theme link is current: $slug"
      return 0
    fi
    # A dangling link, or one into another managed source checkout, is left over
    # from an earlier pin of this slug (for example a community theme adopted
    # into the vault). Save the link itself and relink; its target is untouched.
    if [[ -e "$target" && "$actual" != "$HOME/.local/share/hyprdots/theme-sources/"* ]]; then
      log_err "Refusing foreign theme link: $target -> $(readlink "$target")"
      log_info "Move it aside if it is no longer wanted, then sync again"
      return 1
    fi
  fi
  if [[ -L "$target" || -e "$target" ]]; then
    backup_root="${THEME_BACKUP_ROOT:-$HOME/.local/state/hyprdots/backups/$(date +%Y%m%d-%H%M%S)/themes}"
    THEME_BACKUP_ROOT="$backup_root"
    mkdir -p "$backup_root" || return 1
    # Runs within the same second share a backup root; never nest or overwrite.
    backup="$backup_root/$slug"
    [[ ! -e "$backup" && ! -L "$backup" ]] || backup="$(mktemp -u "$backup.XXXXXX")"
    mv -T -- "$target" "$backup" || return 1
    log_backup "$target -> $backup"
  fi

  ln -s "$theme_dir" "$target" || return 1
  log_link "$theme_dir -> $target"
}

reconcile_locked_themes() {
  local slug source_id repository commit subdirectory THEME_BACKUP_ROOT=""
  local -A source_repositories=() source_commits=() source_whole=() seen_slugs=()

  [[ -f "$THEMES_LOCK" ]] || {
    log_err "Missing locked theme manifest: $THEMES_LOCK"
    return 1
  }
  mkdir -p "$HOME/.local/share/hyprdots/theme-sources" "$HOME/.config/omarchy/themes" || return 1

  collect_theme_source() {
    local item_slug="$1" item_source="$2" item_repository="$3" item_commit="$4" item_subdirectory="$5"
    local whole=0
    if [[ -n "${seen_slugs[$item_slug]+_}" ]]; then
      log_err "Duplicate locked theme slug: $item_slug"
      return 1
    fi
    seen_slugs[$item_slug]=1
    if [[ "$item_subdirectory" == "." ]]; then
      whole=1
      [[ "$item_slug" == "$item_source" ]] || {
        log_err "A whole-repository theme must use its slug as source id: $item_slug ($item_source)"
        return 1
      }
    fi
    if [[ -n "${source_repositories[$item_source]+_}" &&
          ( "${source_repositories[$item_source]}" != "$item_repository" ||
            "${source_commits[$item_source]}" != "$item_commit" ||
            "${source_whole[$item_source]}" != "$whole" ) ]]; then
      log_err "Theme source has conflicting repository, commit, or layout: $item_source"
      return 1
    fi
    source_repositories[$item_source]="$item_repository"
    source_commits[$item_source]="$item_commit"
    source_whole[$item_source]="$whole"
  }
  locked_themes_each collect_theme_source || return 1

  for source_id in "${!source_repositories[@]}"; do
    reconcile_theme_source "$source_id" "${source_repositories[$source_id]}" \
      "${source_commits[$source_id]}" "${source_whole[$source_id]}" || return 1
  done

  # One conflicting theme path must not keep the remaining pins from installing.
  local link_failures=0
  reconcile_each_locked_theme_link() {
    reconcile_locked_theme_link "$@" || link_failures=$((link_failures + 1))
  }
  locked_themes_each reconcile_each_locked_theme_link || return 1
  (( link_failures == 0 )) || {
    log_err "$link_failures locked theme path(s) could not be reconciled"
    return 1
  }
}

# Both entry points restore committed pins, then converge the active copy and
# selector caches. Explicit error propagation also works in CLI conditional calls.
sync_locked_themes() {
  reconcile_locked_themes || return 1
  python3 -B "$REPO_DIR/scripts/theme-activation.py" sync \
    --user-home "$HOME" --lock "$THEMES_LOCK"
}

# --- Lock editing and the themes.sh workflow -------------------------------

theme_slug_valid() {
  [[ "$1" =~ ^[a-z0-9][a-z0-9-]*$ && "$1" != *--* ]]
}

# Omarchy clones the URL as typed; the lock wants a canonical GitHub URL with .git.
normalize_theme_repository_url() {
  local url="${1%/}"
  [[ "$url" == *.git ]] || url="$url.git"
  printf '%s\n' "$url"
}

theme_lock_entry() {
  awk -F'\t' -v slug="$1" '$1 == slug { print; exit }' "$THEMES_LOCK"
}

theme_lock_has_slug() {
  [[ -n "$(theme_lock_entry "$1")" ]]
}

theme_lock_source_entries() {
  awk -F'\t' -v id="$1" '$1 !~ /^#/ && $2 == id' "$THEMES_LOCK"
}

theme_lock_rewrite() {
  local tmp
  tmp="$(mktemp "$THEMES_LOCK.XXXXXX")" || return 1
  if ! cat > "$tmp" || ! mv -- "$tmp" "$THEMES_LOCK"; then
    rm -f -- "$tmp"
    return 1
  fi
}

theme_lock_remove_slug() {
  awk -F'\t' -v slug="$1" '$1 != slug' "$THEMES_LOCK" | theme_lock_rewrite
}

theme_lock_set_source_commit() {
  awk -F'\t' -v OFS='\t' -v id="$1" -v commit="$2" \
    '$1 !~ /^#/ && $2 == id { $4 = commit } { print }' "$THEMES_LOCK" | theme_lock_rewrite
}

theme_lock_append() {
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$THEMES_LOCK"
}

theme_sources_dir() {
  printf '%s\n' "$HOME/.local/share/hyprdots/theme-sources"
}

theme_install_dir() {
  printf '%s\n' "$HOME/.config/omarchy/themes/$1"
}

# Pin a theme that `omarchy theme install` cloned. The existing clone becomes
# the managed source checkout, so nothing is downloaded twice.
# Pin a theme that `omarchy theme install` cloned. The clone stays exactly where
# Omarchy put it, as a real directory, so Omarchy keeps treating it as a
# repository theme and stripping anything executable from it.
theme_pin() {
  local slug="$1"
  local path repository commit

  theme_slug_valid "$slug" || { log_err "Invalid theme slug: $slug"; return 1; }
  path="$(theme_install_dir "$slug")"

  if theme_lock_has_slug "$slug"; then
    log_ok "Already pinned: $slug"
    return 0
  fi
  if [[ -L "$path" ]]; then
    log_err "Refusing foreign theme link: $path -> $(readlink "$path")"
    return 1
  fi
  if [[ ! -d "$path/.git" ]]; then
    if [[ -f "$path/colors.toml" ]]; then
      log_err "$slug is hand-made, not a clone; persist it with: ./themes.sh draft $slug"
    else
      log_err "No installed git theme at $path"
    fi
    return 1
  fi
  repository="$(git -C "$path" config --get remote.origin.url 2>/dev/null || true)"
  repository="$(normalize_theme_repository_url "$repository")"
  validate_theme_repository_url "$repository" || {
    log_err "Theme origin is not a GitHub repository the lock accepts: $slug ($repository)"
    return 1
  }
  [[ -z "$(git -C "$path" status --porcelain)" ]] || {
    log_err "Refusing to pin a theme clone with local changes: $slug"
    return 1
  }
  verify_theme_contents "$slug" "$path"
  commit="$(git -C "$path" rev-parse HEAD)"

  git -C "$path" remote set-url origin "$repository"
  theme_lock_append "$slug" "$slug" "$repository" "$commit" "."
  log_link "Pinned $slug@${commit:0:12} ($repository)"
}

# Remove a theme from the lock. A single-theme checkout moves back into
# ~/.config/omarchy/themes so the theme stays installed, just unmanaged.
# Remove a theme from the lock. A whole-repository clone is left in place as an
# ordinary installed theme; a theme from a shared source is copied out of it.
theme_unpin() {
  local slug="$1"
  local entry source_id subdirectory path source_dir theme_dir

  entry="$(theme_lock_entry "$slug")"
  [[ -n "$entry" ]] || { log_err "Not pinned: $slug"; return 1; }
  IFS=$'\t' read -r _ source_id _ _ subdirectory <<< "$entry"
  path="$(theme_install_dir "$slug")"
  theme_lock_remove_slug "$slug"

  if [[ "$subdirectory" == "." ]]; then
    log_clean "Unpinned $slug; the clone at $path stays installed"
    return 0
  fi

  source_dir="$(theme_sources_dir)/$source_id"
  theme_dir="$(realpath -m "$source_dir/$subdirectory")"
  [[ -L "$path" ]] && unlink "$path"
  if [[ -d "$theme_dir" ]]; then
    cp -r -- "$theme_dir" "$path"
    log_replace "Released $slug as an unmanaged copy from source $source_id"
  else
    log_clean "Unpinned $slug"
  fi
  if [[ -z "$(theme_lock_source_entries "$source_id")" && -d "$source_dir" ]]; then
    rm -rf -- "$source_dir"
    log_clean "Removed unreferenced theme source: $source_id"
  fi
}

# Unlike ordinary unpin, this must not copy a shared-source theme back into
# place or delete its source checkout. The user removed only the installation.
theme_unpin_removed() {
  local slug="$1" path
  theme_slug_valid "$slug" || { log_err "Invalid theme slug: $slug"; return 1; }
  [[ -r "$THEMES_LOCK" ]] || { log_err "Cannot read theme pins: $THEMES_LOCK"; return 1; }
  path="$(theme_install_dir "$slug")"
  if [[ -e "$path" || -L "$path" ]]; then
    log_err "Theme still exists: $path; use ./themes.sh remove $slug to uninstall it"
    return 1
  fi
  theme_lock_has_slug "$slug" || { log_ok "Already unpinned: $slug"; return 0; }
  theme_lock_remove_slug "$slug" || {
    log_err "Theme is removed but its pin could not be saved. Retry: ./themes.sh unpin --removed $slug"
    return 1
  }
  log_clean "Unpinned removed theme: $slug; commit config/themes.lock.tsv to keep this change"
}

theme_remove() {
  local slug="${1:-}" path choices
  local -a extra_themes=()

  if [[ -z "$slug" ]]; then
    # Match Omarchy's extra-theme picker: real directories, not vault/stock
    # symlinks. Capture the selection so only that theme's pin can change.
    choices="$(find "$HOME/.config/omarchy/themes" -mindepth 1 -maxdepth 1 \
      -type d ! -xtype l -printf '%f\n' | sort)" || return 1
    [[ -n "$choices" ]] || { log_err "No extra themes installed."; return 1; }
    mapfile -t extra_themes <<< "$choices"
    slug="$(omarchy menu select "Remove extra theme" "${extra_themes[@]}" -- --width 520 --maxheight 520)" || return 1
    [[ -n "$slug" ]] || return 1
    # Reject a stale or unexpected picker response before invoking removal.
    printf '%s\n' "${extra_themes[@]}" | grep -Fxq -- "$slug" || {
      log_err "Theme was not offered by the removal picker: $slug"
      return 1
    }
  fi

  # Preserve Omarchy's support for unmanaged names containing spaces, while
  # rejecting paths and hidden entries just as its removal command does.
  [[ -n "$slug" && "$slug" != .* && "$slug" != */* && "$slug" != -* && "$slug" != *$'\n'* ]] || {
    log_err "Invalid theme name: $slug"
    return 1
  }
  path="$(theme_install_dir "$slug")"
  [[ -d "$path" ]] || { log_err "Theme is not installed: $slug"; return 1; }
  [[ -r "$THEMES_LOCK" ]] || { log_err "Cannot read theme pins: $THEMES_LOCK"; return 1; }
  if theme_lock_has_slug "$slug"; then
    theme_slug_valid "$slug" || { log_err "Invalid pinned theme slug: $slug"; return 1; }
    [[ -w "$THEMES_LOCK" && -w "$(dirname -- "$THEMES_LOCK")" ]] || {
      log_err "Cannot update theme pins: $THEMES_LOCK"
      return 1
    }
  fi

  omarchy theme remove "$slug" || return 1
  # Some native versions report success even if rm failed. Verify the effect.
  if [[ -e "$path" || -L "$path" ]]; then
    log_err "Omarchy did not remove $slug; its pin is unchanged"
    return 1
  fi
  if theme_lock_has_slug "$slug"; then
    theme_unpin_removed "$slug" || return 1
  fi
}

theme_source_default_branch() {
  git -C "$1" ls-remote --symref origin HEAD 2>/dev/null |
    awk '$1 == "ref:" { sub("refs/heads/", "", $2); print $2; exit }'
}

theme_source_latest_commit() {
  local source_id="$1" source_dir="$2" branch

  git -C "$source_dir" fetch --quiet origin || {
    log_err "Could not fetch theme source: $source_id" >&2
    return 1
  }
  branch="$(theme_source_default_branch "$source_dir")"
  [[ -n "$branch" ]] || { log_err "Could not determine default branch: $source_id" >&2; return 1; }
  git -C "$source_dir" rev-parse --verify "refs/remotes/origin/$branch^{commit}"
}

# Move every lock entry for a source to the tip of its upstream default branch.
theme_update_source() {
  local source_id="$1"
  local entry subdirectory source_dir current new

  entry="$(theme_lock_source_entries "$source_id" | head -1)"
  [[ -n "$entry" ]] || { log_err "Unknown theme source: $source_id"; return 1; }
  IFS=$'\t' read -r _ _ _ current subdirectory <<< "$entry"
  source_dir="$(theme_source_checkout_dir "$source_id" "$([[ "$subdirectory" == "." ]] && echo 1 || echo 0)")"
  [[ ! -L "$source_dir" && -d "$source_dir/.git" ]] || {
    log_err "Theme source is not installed; run ./sync.sh first: $source_id"
    return 1
  }
  new="$(theme_source_latest_commit "$source_id" "$source_dir")" || return 1
  if [[ "$new" == "$current" ]]; then
    log_ok "Up to date: $source_id@${current:0:12}"
    return 0
  fi
  theme_lock_set_source_commit "$source_id" "$new"
  log_replace "Updated $source_id: ${current:0:12} -> ${new:0:12}"
  log_info "Review before committing: git -C $source_dir diff --stat $current $new"
}

# Adopt an already-published directory rename in a shared personal source.
# Updating the slug, subdirectory, and sibling pins together avoids a lock
# that asks the new source commit for the removed theme directory.
theme_rename() {
  local old="$1" new="$2" commit="${3:-}"
  local entry source_id repository current subdirectory source_dir old_path new_path
  local item_slug item_directory files

  theme_slug_valid "$old" && theme_slug_valid "$new" || {
    log_err "Expected valid old and new theme slugs"
    return 1
  }
  [[ -z "$commit" || "$commit" =~ ^[0-9a-f]{40}$ ]] || {
    log_err "When supplied, the commit must be a full commit hash"
    return 1
  }
  locked_themes_each : || return 1
  entry="$(theme_lock_entry "$old")"
  [[ -n "$entry" ]] || { log_err "Not pinned: $old"; return 1; }
  theme_lock_has_slug "$new" && { log_err "Already pinned: $new"; return 1; }
  IFS=$'\t' read -r _ source_id repository current subdirectory <<< "$entry"
  [[ "$subdirectory" == "themes/$old" ]] || {
    log_err "Rename requires a shared source with a themes/$old directory"
    return 1
  }
  source_dir="$(theme_sources_dir)/$source_id"
  old_path="$(theme_install_dir "$old")"
  new_path="$(theme_install_dir "$new")"
  [[ -L "$old_path" && "$(readlink "$old_path")" == "$source_dir/$subdirectory" ]] || {
    log_err "Refusing unexpected theme path: $old_path"
    return 1
  }
  [[ ! -e "$new_path" && ! -L "$new_path" ]] || {
    log_err "Theme destination already exists: $new_path"
    return 1
  }
  [[ ! -L "$source_dir" && -d "$source_dir/.git" &&
     "$(git -C "$source_dir" config --get remote.origin.url)" == "$repository" &&
     -z "$(git -C "$source_dir" status --porcelain)" ]] || {
    log_err "Rename requires a clean installed source with the expected origin: $source_id"
    return 1
  }
  if [[ -z "$commit" ]]; then
    commit="$(theme_source_latest_commit "$source_id" "$source_dir")" || return 1
    log_info "Using latest published revision: $source_id@${commit:0:12}"
  fi
  ensure_theme_source_commit "$source_id" "$source_dir" "$commit" || return 1

  # Check every sibling at the requested commit before changing the lock.
  while IFS=$'\t' read -r item_slug _ _ _ item_directory; do
    [[ "$item_slug" != "$old" ]] || item_directory="themes/$new"
    if ! git -C "$source_dir" cat-file -e "$commit:$item_directory/colors.toml" 2>/dev/null &&
       ! git -C "$source_dir" cat-file -e "$commit:$item_directory/alacritty.toml" 2>/dev/null; then
      log_err "Commit has no palette for $item_directory"
      return 1
    fi
    files="$(git -C "$source_dir" ls-tree --name-only "$commit" -- "$item_directory/backgrounds/")" || return 1
    if ! printf '%s\n' "$files" | grep -Eiq '\.(jpg|jpeg|png|webp|gif|bmp|mp4|m4v|mov|webm|mkv|avi)$'; then
      log_err "Commit has no supported backgrounds for $item_directory"
      return 1
    fi
  done < <(theme_lock_source_entries "$source_id")

  awk -F'\t' -v OFS='\t' -v old="$old" -v new="$new" -v id="$source_id" -v commit="$commit" '
    $1 !~ /^#/ && $2 == id { $4 = commit }
    $1 == old { $1 = new; $5 = "themes/" new }
    { print }
  ' "$THEMES_LOCK" | theme_lock_rewrite || return 1
  reconcile_locked_themes || return 1
  unlink "$old_path" || return 1
  log_replace "Renamed $old to $new at $source_id@${commit:0:12}"
  log_info "Review before committing: git -C $source_dir diff --stat $current $commit"
}

theme_drafts_source_id() {
  printf '%s\n' "${HYPRDOTS_THEME_DRAFTS_SOURCE:-personal-drafts}"
}

theme_drafts_clone_dir() {
  printf '%s\n' "${HYPRDOTS_THEME_DRAFTS_DIR:-$(dirname "$REPO_DIR")/omarchy-theme-vault}"
}

# Explicitly transfer a reviewed community theme to a published vault copy.
# Reconciliation backs up its original Git checkout before installing the link.
theme_adopt() {
  local slug="$1" commit="${2:-}"
  local entry old_source old_repository old_commit subdirectory path
  local source_id repository current source_dir item_slug item_directory files

  theme_slug_valid "$slug" || { log_err "Invalid theme slug: $slug"; return 1; }
  [[ -z "$commit" || "$commit" =~ ^[0-9a-f]{40}$ ]] || {
    log_err "When supplied, the commit must be a full commit hash"
    return 1
  }
  locked_themes_each : || return 1
  entry="$(theme_lock_entry "$slug")"
  [[ -n "$entry" ]] || { log_err "Not pinned: $slug"; return 1; }
  IFS=$'\t' read -r _ old_source old_repository old_commit subdirectory <<< "$entry"
  [[ "$subdirectory" == "." ]] || {
    log_err "Adopt requires a pinned community checkout: $slug"
    return 1
  }
  path="$(theme_install_dir "$slug")"
  [[ ! -L "$path" && -d "$path/.git" &&
     "$(git -C "$path" config --get remote.origin.url)" == "$old_repository" &&
     "$(git -C "$path" rev-parse HEAD)" == "$old_commit" &&
     -z "$(git -C "$path" status --porcelain)" ]] || {
    log_err "Adopt requires the clean, pinned community checkout: $slug"
    return 1
  }
  source_id="$(theme_drafts_source_id)"
  entry="$(theme_lock_source_entries "$source_id" | head -1)"
  [[ -n "$entry" ]] || { log_err "No '$source_id' vault source is pinned"; return 1; }
  IFS=$'\t' read -r _ _ repository current subdirectory <<< "$entry"
  [[ "$subdirectory" != "." ]] || { log_err "Vault source must use shared theme directories"; return 1; }
  source_dir="$(theme_sources_dir)/$source_id"
  [[ ! -L "$source_dir" && -d "$source_dir/.git" &&
     "$(git -C "$source_dir" config --get remote.origin.url)" == "$repository" &&
     "$(git -C "$source_dir" rev-parse HEAD)" == "$current" &&
     -z "$(git -C "$source_dir" status --porcelain)" ]] || {
    log_err "Adopt requires a clean installed vault source at its pin: $source_id"
    return 1
  }
  if [[ -z "$commit" ]]; then
    commit="$(theme_source_latest_commit "$source_id" "$source_dir")" || return 1
  fi
  ensure_theme_source_commit "$source_id" "$source_dir" "$commit" || return 1
  # Validate the adopted theme and every sibling before changing any pin.
  while IFS=$'\t' read -r item_slug _ _ _ item_directory; do
    if ! git -C "$source_dir" cat-file -e "$commit:$item_directory/colors.toml" 2>/dev/null &&
       ! git -C "$source_dir" cat-file -e "$commit:$item_directory/alacritty.toml" 2>/dev/null; then
      log_err "Commit has no palette for $item_directory"
      return 1
    fi
    files="$(git -C "$source_dir" ls-tree --name-only "$commit" -- "$item_directory/backgrounds/")" || return 1
    if ! printf '%s\n' "$files" | grep -Eiq '\.(jpg|jpeg|png|webp|gif|bmp|mp4|m4v|mov|webm|mkv|avi)$'; then
      log_err "Commit has no supported backgrounds for $item_directory"
      return 1
    fi
  done < <(theme_lock_source_entries "$source_id"; printf '%s\t%s\t%s\t%s\tthemes/%s\n' "$slug" "$source_id" "$repository" "$commit" "$slug")

  awk -F'\t' -v OFS='\t' -v slug="$slug" -v id="$source_id" -v repository="$repository" -v commit="$commit" '
    $1 == slug { $2 = id; $3 = repository; $4 = commit; $5 = "themes/" slug }
    $1 !~ /^#/ && $2 == id { $4 = commit }
    { print }
  ' "$THEMES_LOCK" | theme_lock_rewrite || return 1
  reconcile_locked_themes || return 1
  log_replace "Adopted $slug from $old_source into $source_id@${commit:0:12}"
  log_info "Original checkout is preserved in the Hyprdots theme backups"
  log_info "Review vault source changes: git -C $source_dir diff --stat $current $commit"
}

theme_title_from_slug() {
  local word out=""
  for word in ${1//-/ }; do
    out+="${word^} "
  done
  printf '%s\n' "${out% }"
}

# Ensure a clean, current working clone of the drafts repository and print it.
theme_drafts_checkout() {
  local repository="$1" clone_dir actual

  clone_dir="$(theme_drafts_clone_dir)"
  if [[ ! -d "$clone_dir/.git" ]]; then
    git clone --quiet -- "$repository" "$clone_dir" || {
      log_err "Could not clone drafts repository: $repository"
      return 1
    }
    log_link "$repository -> $clone_dir" >&2
  fi
  actual="$(git -C "$clone_dir" config --get remote.origin.url 2>/dev/null || true)"
  [[ "$actual" == "$repository" ]] || {
    log_err "Drafts clone has unexpected origin: $clone_dir ($actual)"
    return 1
  }
  [[ -z "$(git -C "$clone_dir" status --porcelain)" ]] || {
    log_err "Drafts clone has uncommitted changes: $clone_dir"
    return 1
  }
  git -C "$clone_dir" pull --quiet --ff-only || {
    log_err "Could not fast-forward drafts clone: $clone_dir"
    return 1
  }
  printf '%s\n' "$clone_dir"
}

theme_draft_scaffold_docs() {
  local slug="$1" source="$2" dest="$3"
  local title blurb file

  title="$(theme_title_from_slug "$slug")"
  blurb="$(sed -n '1{/^#/{s/^#[[:space:]]*//;p}}' "$source/colors.toml")"
  [[ -n "$blurb" ]] || blurb="Personal Omarchy theme."
  # Docs the theme already carries are kept; only missing ones are scaffolded.
  [[ -f "$dest/README.md" ]] || {
    printf '# %s\n\n%s\n\n' "$title" "$blurb"
    printf 'The palette in `colors.toml` is the source of truth. Omarchy generates matching\n'
    printf 'Quickshell, terminal, Neovim, and application themes when it is selected.\n'
  } > "$dest/README.md"
  [[ -f "$dest/WALLPAPERS.md" ]] || {
    printf '# Wallpaper provenance\n\n'
    printf 'These wallpaper files are versioned with the theme under the\n'
    printf '[vault persistence policy](../../README.md#wallpaper-persistence).\n'
    printf 'Source and license details are recorded below; unknown details stay explicit.\n\n'
    printf '| File | Original local source | Recorded rights status |\n| --- | --- | --- |\n'
    for file in "$dest/backgrounds"/*; do
      [[ -f "$file" ]] || continue
      printf '| `%s` | `~/.config/omarchy/themes/%s/backgrounds/%s` (hand-installed; origin not recorded) | Rights unverified |\n' \
        "$(basename "$file")" "$slug" "$(basename "$file")"
    done
  } > "$dest/WALLPAPERS.md"
}

# Move a hand-made theme into the drafts repository, publish it, and pin it.
theme_draft() {
  local slug="$1"
  local path source_id repository clone_dir dest commit file

  theme_slug_valid "$slug" || { log_err "Invalid theme slug: $slug"; return 1; }
  path="$(theme_install_dir "$slug")"
  source_id="$(theme_drafts_source_id)"

  theme_lock_has_slug "$slug" && { log_err "Already pinned: $slug"; return 1; }
  [[ -d "$path" && ! -L "$path" ]] || { log_err "No hand-made theme directory at $path"; return 1; }
  [[ ! -d "$path/.git" ]] || {
    log_err "$slug is a git clone; pin it with: ./themes.sh pin $slug"
    return 1
  }
  verify_theme_contents "$slug" "$path"

  repository="$(theme_lock_source_entries "$source_id" | head -1 | cut -f3)"
  [[ -n "$repository" ]] || {
    log_err "No '$source_id' entry in the lock names the drafts repository"
    return 1
  }
  clone_dir="$(theme_drafts_checkout "$repository")" || return 1
  dest="$clone_dir/themes/$slug"
  [[ ! -e "$dest" ]] || { log_err "Drafts repository already has themes/$slug"; return 1; }

  mkdir -p "$dest/backgrounds"
  cp -- "$path/colors.toml" "$dest/colors.toml"
  [[ ! -f "$path/icons.theme" ]] || cp -- "$path/icons.theme" "$dest/icons.theme"
  for file in "$path/backgrounds"/*; do
    [[ -f "$file" ]] && cp -- "$file" "$dest/backgrounds/"
  done
  chmod 644 "$dest/backgrounds"/*
  # The picker needs preview.png when every wallpaper is a video, and the docs
  # carry wallpaper provenance, so keep whichever of them the theme has.
  for file in preview.png README.md WALLPAPERS.md UPSTREAM.md; do
    [[ ! -f "$path/$file" ]] || cp -- "$path/$file" "$dest/$file"
  done
  theme_draft_scaffold_docs "$slug" "$path" "$dest"
  if [[ -f "$clone_dir/README.md" ]] && grep -q '^- `themes/' "$clone_dir/README.md"; then
    awk -v line="- \`themes/$slug\` — $(theme_title_from_slug "$slug")." '
      /^- `themes\// { last = NR } { lines[NR] = $0 }
      END { for (i = 1; i <= NR; i++) { print lines[i]; if (i == last) print line } }
    ' "$clone_dir/README.md" | theme_lock_rewrite_to "$clone_dir/README.md"
  fi

  git -C "$clone_dir" add -A -- "themes/$slug" README.md
  git -C "$clone_dir" commit --quiet -m "feat: add $slug theme" || {
    log_err "Could not commit $slug in $clone_dir"
    return 1
  }
  git -C "$clone_dir" push --quiet origin HEAD || {
    log_err "Could not push drafts repository; the commit is local in $clone_dir"
    return 1
  }
  commit="$(git -C "$clone_dir" rev-parse HEAD)"

  theme_lock_set_source_commit "$source_id" "$commit"
  theme_lock_append "$slug" "$source_id" "$repository" "$commit" "themes/$slug"
  log_link "Drafted $slug into $source_id@${commit:0:12}"
}

theme_lock_rewrite_to() {
  local target="$1" tmp
  tmp="$(mktemp "$target.XXXXXX")"
  cat > "$tmp"
  mv -- "$tmp" "$target"
}

# One line per theme directory and lock entry, describing who owns it.
theme_status() {
  local themes_dir entry slug name kind detail source_id commit subdirectory
  local -A pinned=()

  themes_dir="$HOME/.config/omarchy/themes"
  printf '%-34s %-22s %s\n' "THEME" "STATE" "DETAIL"
  while IFS=$'\t' read -r slug source_id _ commit subdirectory; do
    [[ -n "$slug" && "$slug" != \#* ]] || continue
    pinned[$slug]="$source_id@${commit:0:12} ($subdirectory)"
  done < "$THEMES_LOCK"

  for entry in "$themes_dir"/*; do
    [[ -e "$entry" || -L "$entry" ]] || continue
    name="$(basename "$entry")"
    if [[ -L "$entry" ]]; then
      if [[ ! -e "$entry" ]]; then
        kind="broken link"; detail="$(readlink "$entry")"
      elif [[ -n "${pinned[$name]+_}" ]]; then
        kind="pinned"; detail="${pinned[$name]}"
      else
        kind="foreign link"; detail="$(readlink "$entry")"
      fi
    elif [[ -d "$entry/.git" && -n "${pinned[$name]+_}" ]]; then
      kind="pinned"; detail="${pinned[$name]}"
    elif [[ -d "$entry/.git" ]]; then
      kind="installed, unpinned"; detail="./themes.sh pin $name"
    elif [[ -f "$entry/colors.toml" || -f "$entry/alacritty.toml" ]]; then
      kind="hand-made, unpinned"; detail="./themes.sh draft $name"
    else
      kind="empty"; detail="no colors.toml; safe to delete"
    fi
    printf '%-34s %-22s %s\n' "$name" "$kind" "$detail"
    unset 'pinned[$name]'
  done
  for name in "${!pinned[@]}"; do
    printf '%-34s %-22s %s\n' "$name" "pinned, not linked" "./sync.sh"
  done | sort
  printf '%-34s %-22s %s\n' "(stock)" "packaged" "$(command ls /usr/share/omarchy/themes 2>/dev/null | wc -l) themes in /usr/share/omarchy/themes"
}
