#!/usr/bin/env bash
# Install ccx: links bin/ccx and the `claude` shim into ~/.ccx/bin and puts that dir first on PATH (zsh + bash).
#   from a checkout:  ./install.sh
#   one line:         curl -fsSL https://raw.githubusercontent.com/kilazi/ccx-cli/main/install.sh | bash
# When run without a checkout next to it, it clones $CCX_REPO into ~/.ccx/src (or updates it).
# Idempotent: running it again changes nothing. macOS and Linux.
set -eu
CCX_HOME="${CCX_HOME:-$HOME/.ccx}"
CCX_REPO="${CCX_REPO:-https://github.com/kilazi/ccx-cli}"
SRC=""
case "${BASH_SOURCE[0]:-}" in
  ""|bash|-bash|/dev/*|/proc/*) ;;
  *) d="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" && [ -x "$d/bin/ccx" ] && SRC="$d" ;;
esac
if [ -z "$SRC" ]; then
  command -v git >/dev/null 2>&1 || { echo "ccx install: git is required" >&2; exit 1; }
  SRC="$CCX_HOME/src"
  if [ -d "$SRC/.git" ]; then git -C "$SRC" pull -q --ff-only || echo "ccx install: could not update $SRC, using it as is" >&2
  else rm -rf "$SRC"; mkdir -p "$CCX_HOME"; git clone -q --depth 1 "$CCX_REPO" "$SRC"; fi
fi
mkdir -p "$CCX_HOME/bin" "${CCX_PROFILES_DIR:-$HOME/.claude-profiles}"
chmod 700 "${CCX_PROFILES_DIR:-$HOME/.claude-profiles}"
for f in ccx claude; do chmod +x "$SRC/bin/$f"; ln -sfn "$SRC/bin/$f" "$CCX_HOME/bin/$f"; done

LINE='export PATH="$HOME/.ccx/bin:${PATH//$HOME\/.ccx\/bin:/}"  # ccx'
# Later rc lines often prepend their own dirs, so the ccx line goes last in each file (dropped and re-appended).
wrote=0
for rc in "$HOME/.zshenv" "$HOME/.zprofile" "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile"; do
  [ -f "$rc" ] || continue
  if grep -q '# ccx$' "$rc"; then
    { grep -v '# ccx$' "$rc" || true; } > "$rc.ccx-tmp"; cat "$rc.ccx-tmp" > "$rc"; rm -f "$rc.ccx-tmp"
  fi
  printf '%s\n' "$LINE" >> "$rc"; wrote=1
done
if [ $wrote = 0 ]; then   # no rc file yet: make one for the login shell
  case "${SHELL:-}" in */zsh) rc="$HOME/.zshrc";; *) rc="$HOME/.bashrc";; esac
  printf '%s\n' "$LINE" >> "$rc"
fi
echo "ccx installed: $CCX_HOME/bin -> $SRC/bin"
echo "open a new shell (or: export PATH=\"$CCX_HOME/bin:\$PATH\"), then: ccx add work"
