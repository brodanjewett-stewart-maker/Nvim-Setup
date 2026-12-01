#!/usr/bin/env bash
# cpp-lab installer: bolts C++ debugging + live assembly onto an existing LazyVim config.
#
#   ./install.sh               install
#   ./install.sh --with-cmake  also enable LazyVim's CMake extra (cmake-tools.nvim + CMake LSP)
#   ./install.sh --uninstall   remove cpp-lab and the extras it added
#
# Respects $NVIM_APPNAME and $XDG_CONFIG_HOME.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CFG="${XDG_CONFIG_HOME:-$HOME/.config}/${NVIM_APPNAME:-nvim}"
JSON="$CFG/lazyvim.json"
PLUGIN_DST="$CFG/lua/plugins/cpp-lab.lua"
MARKER="$CFG/.cpp-lab-added-extras"

EXTRAS=(lazyvim.plugins.extras.dap.core lazyvim.plugins.extras.lang.clangd)
MODE=install
for arg in "$@"; do
  case "$arg" in
    --with-cmake) EXTRAS+=(lazyvim.plugins.extras.lang.cmake) ;;
    --uninstall)  MODE=uninstall ;;
    -h|--help)    sed -n '2,9p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 1 ;;
  esac
done

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

command -v python3 >/dev/null || die "python3 is needed to edit lazyvim.json (or enable the extras by hand with :LazyExtras)."
[ -d "$CFG/lua" ] || die "No Neovim config at $CFG. Is LazyVim installed?"
[ -f "$JSON" ] || echo '{ "extras": [], "news": {}, "version": 8 }' > "$JSON"

# ---------------------------------------------------------------- uninstall
if [ "$MODE" = uninstall ]; then
  rm -f "$PLUGIN_DST" && say "Removed $PLUGIN_DST"
  if [ -f "$MARKER" ]; then
    cp "$JSON" "$JSON.bak.$(date +%s)"
    python3 -I - "$JSON" "$MARKER" <<'PY'
import json, sys
path, marker = sys.argv[1], sys.argv[2]
added = [l.strip() for l in open(marker) if l.strip()]
data = json.load(open(path))
data["extras"] = [e for e in data.get("extras", []) if e not in added]
json.dump(data, open(path, "w"), indent=2)
print("Removed extras:", ", ".join(added) or "(none)")
PY
    rm -f "$MARKER"
  fi
  say "Done. Restart Neovim and run :Lazy clean to drop unused plugins."
  exit 0
fi

# ---------------------------------------------------------------- install
say "Config: $CFG"

BACKUP="$JSON.bak.$(date +%s)"
cp "$JSON" "$BACKUP"
say "Backed up lazyvim.json -> $(basename "$BACKUP")"

python3 -I - "$JSON" "$MARKER" "${EXTRAS[@]}" <<'PY'
import json, sys
path, marker, wanted = sys.argv[1], sys.argv[2], sys.argv[3:]
data = json.load(open(path))
extras = data.setdefault("extras", [])
added = [e for e in wanted if e not in extras]
extras.extend(added)
json.dump(data, open(path, "w"), indent=2)
if added:
    with open(marker, "a") as f:
        f.writelines(e + "\n" for e in added)
for e in wanted:
    print(("  + enabled  " if e in added else "  = already  ") + e)
PY

mkdir -p "$(dirname "$PLUGIN_DST")"
if [ -f "$PLUGIN_DST" ] && ! cmp -s "$HERE/cpp-lab.lua" "$PLUGIN_DST"; then
  cp "$PLUGIN_DST" "$PLUGIN_DST.bak.$(date +%s)"
  warn "Existing cpp-lab.lua backed up."
fi
cp "$HERE/cpp-lab.lua" "$PLUGIN_DST"
say "Installed $PLUGIN_DST"

# ---------------------------------------------------------------- toolchain check
say "Checking toolchain..."
ok()   { printf '   \033[32m✓\033[0m %s\n' "$*"; }
miss() { printf '   \033[33m–\033[0m %s\n' "$*"; }

if command -v nvim >/dev/null; then
  v=$(nvim --version | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)
  if [ "$(printf '%s\n0.11.2\n' "$v" | sort -V | head -1)" = "0.11.2" ]; then ok "nvim $v"
  else miss "nvim $v (LazyVim needs >= 0.11.2)"; fi
else miss "nvim not on PATH"; fi

if command -v g++ >/dev/null; then ok "g++ ($(g++ -dumpfullversion 2>/dev/null))"
elif command -v clang++ >/dev/null; then ok "clang++"
else miss "no C++ compiler (install g++ or clang++)"; fi

if command -v gdb >/dev/null; then
  gv=$(gdb --version | head -1 | grep -oE '[0-9]+\.[0-9]+' | head -1)
  if [ "${gv%%.*}" -ge 14 ] 2>/dev/null; then ok "gdb $gv (DAP-capable, optional adapter)"
  else miss "gdb $gv: GDB adapter needs >= 14 (optional; codelldb is the default)"; fi
else miss "gdb not found (optional; codelldb is the default)"; fi

command -v c++filt >/dev/null && ok "c++filt (demangling for <leader>Cs)" || miss "c++filt missing (binutils): local asm view stays mangled"
command -v curl    >/dev/null && ok "curl (Godbolt integration)"          || miss "curl missing: Godbolt commands won't work"
command -v cmake   >/dev/null && ok "cmake"                                || miss "cmake not found (only needed for CMake projects)"
case "$(uname -s)" in
  Darwin) warn "macOS: codelldb may need you to allow it in System Settings > Privacy & Security on first run." ;;
esac

cat <<EOF

$(say "Next steps")
   1. Start nvim. lazy.nvim installs the new plugins; Mason installs clangd + codelldb.
   2. Run :checkhealth compiler-explorer  (optional)
   3. Open a .cpp file and press <space>Cd to build and debug it.
   Manual: $HERE/MANUAL.md
EOF
