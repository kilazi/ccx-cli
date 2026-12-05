#!/usr/bin/env bash
# Offline test suite: runs ccx + the shim inside a throwaway HOME against a fake `claude` that records its env.
# Covers everything except the browser login. Usage: test/run.sh
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
unset CCX_HOME CCX_PROFILES_DIR CCX_BASE CCX_BASE_JSON CCX_PROFILE CCX_REAL_CLAUDE CLAUDE_CONFIG_DIR CLAUDE_SECURESTORAGE_CONFIG_DIR
export HOME="$T/home" USER="${USER:-tester}"
mkdir -p "$HOME/.claude/hooks" "$HOME/.claude/skills/s1" "$HOME/.claude/projects/-tmp-proj/memory" "$T/realbin" "$T/work"
echo "# rules" > "$HOME/.claude/CLAUDE.md"
echo '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"python3 '"$HOME"'/.claude/hooks/h1.py"}]}]}}' > "$HOME/.claude/settings.json"
echo 'open(os.path.expanduser("~/.claude/history.jsonl"))' > "$HOME/.claude/hooks/h1.py"
echo 'p=os.environ.get("CLAUDE_CONFIG_DIR","~/.claude")+"/projects"' > "$HOME/.claude/hooks/h2.py"
echo 'x' > "$HOME/.claude/history.jsonl"; echo 'old' > "$HOME/.claude/settings.json.bak-1"
echo 'note' > "$HOME/.claude/projects/-tmp-proj/memory/MEMORY.md"
echo '{"oauthAccount":{"emailAddress":"base@x"},"userID":"u","cachedFoo":1,"theme":"dark","hasCompletedOnboarding":true,
"mcpServers":{"demo":{"command":"d"}},"projects":{"/tmp/proj":{"hasTrustDialogAccepted":true,"history":[1,2]}}}' > "$HOME/.claude.json"
# fake real claude: prints the env it got; `auth status` answers like 2.1.x does
cat > "$T/realbin/claude" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = auth ] && [ "${2:-}" = status ]; then
  d="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
  if [ -f "$d/.fake-login" ]; then printf '{\n  "loggedIn": true,\n  "email": "%s",\n  "subscriptionType": "max"\n}\n' "$(cat "$d/.fake-login")"
  else printf '{\n  "loggedIn": false\n}\n'; fi; exit 0; fi
[ "${1:-}" = --version ] && { echo "9.9.9 (Claude Code) CLAUDE_SECURESTORAGE_CONFIG_DIR"; exit 0; }
echo "CFG=${CLAUDE_CONFIG_DIR:-} SEC=${CLAUDE_SECURESTORAGE_CONFIG_DIR:-} PROF=${CCX_PROFILE:-} ARGS=$*"
EOF
chmod +x "$T/realbin/claude"
touch "$HOME/.zshrc" "$HOME/.bashrc"
bash "$ROOT/install.sh" >/dev/null
export PATH="$HOME/.ccx/bin:$T/realbin:/usr/bin:/bin:/usr/sbin"
P="$HOME/.claude-profiles"
pass=0; fail=0
mode() { if [ "$(uname)" = Darwin ]; then stat -f %Lp "$1"; else stat -c %a "$1"; fi; }
ok()  { if eval "$2"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL: $1"; fi; }

ok "install puts shim first"            '[ "$(command -v claude)" = "$HOME/.ccx/bin/claude" ]'
bash "$ROOT/install.sh" >/dev/null
ok "install idempotent (one line)"      '[ "$(grep -c "# ccx$" "$HOME/.zshrc")" = 1 ]'
ok "rc line forces shim first"          '[ "$(PATH="/x:$HOME/.ccx/bin:/y" /bin/bash -c ". $HOME/.bashrc; echo \$PATH")" = "$HOME/.ccx/bin:/x:/y" ]'

ccx add a1 --no-login >/dev/null; ccx add a2 --no-login >/dev/null
ok "profile dir created 700"            '[ -d "$P/a1" ] && [ "$(mode "$P/a1")" = 700 ]'
ok "CLAUDE.md shared"                   '[ "$(readlink "$P/a1/CLAUDE.md")" = "$HOME/.claude/CLAUDE.md" ]'
ok "hooks/skills/settings shared"       '[ -L "$P/a1/hooks" ] && [ -L "$P/a1/skills" ] && [ -L "$P/a1/settings.json" ]'
ok "history NOT shared"                 '[ ! -e "$P/a1/history.jsonl" ]'
ok "backup files not linked"            '[ ! -e "$P/a1/settings.json.bak-1" ]'
ok "projects per profile"               '[ -d "$P/a1/projects" ] && [ ! -L "$P/a1/projects" ]'
ok "memory linked to shared"            '[ "$(cat "$P/a1/projects/-tmp-proj/memory/MEMORY.md")" = note ]'
ok "json seeded with mcp"               'grep -q demo "$P/a1/.claude.json"'
ok "json drops login + caches"          '! grep -q -e base@x -e userID -e cachedFoo "$P/a1/.claude.json"'
ok "json keeps trust, not history"      'grep -q hasTrustDialogAccepted "$P/a1/.claude.json" && ! grep -q "\"history\"" "$P/a1/.claude.json"'
ok "json is 600"                        '[ "$(mode "$P/a1/.claude.json")" = 600 ]'
ok "bad name rejected"                  '! ccx add default --no-login 2>/dev/null && ! ccx add "A B" --no-login 2>/dev/null'

ok "slot = sha256(dir)[:8]"             '[ "$(ccx slot a1)" = "Claude Code-credentials-$(printf %s "$P/a1" | (shasum -a 256 2>/dev/null || sha256sum) | cut -c1-8)" ]'
ok "slots differ per profile"           '[ "$(ccx slot a1)" != "$(ccx slot a2)" ]'

cd "$T/work"
ok "no active -> default passthrough"   '[ "$(claude x)" = "CFG= SEC= PROF= ARGS=x" ]'
ccx use a1 >/dev/null
ok "use writes active"                  '[ "$(cat "$HOME/.ccx/active")" = a1 ]'
M="$HOME/.claude/projects/$(printf %s "$T/work" | sed "s/[^A-Za-z0-9]/-/g")/memory"
S="--settings {\"autoMemoryDirectory\":\"$M\"}"
ok "shim applies active + memory dir"   '[ "$(claude x)" = "CFG=$P/a1 SEC=$P/a1 PROF=a1 ARGS=$S x" ]'
ok "no inject for subcommands"          '[ "$(claude auth login)" = "CFG=$P/a1 SEC=$P/a1 PROF=a1 ARGS=auth login" ]'
ok "no inject when --settings given"    '[ "$(claude --settings f.json y)" = "CFG=$P/a1 SEC=$P/a1 PROF=a1 ARGS=--settings f.json y" ]'
ok "shared memory dir created"          '[ -d "$M" ]'
mkdir -p "$T/repo/sub" && git -C "$T/repo" init -q && git -C "$T/repo" commit -q --allow-empty -m i && git -C "$T/repo" worktree add -q "$T/wt" 2>/dev/null
RM="$HOME/.claude/projects/$(cd "$T/repo" && pwd -P | sed "s/[^A-Za-z0-9]/-/g")/memory"
ok "memory = git root from subdir"      '(cd "$T/repo/sub" && claude z) | grep -qF "\"$RM\""'
ok "memory = main repo from worktree"   '(cd "$T/wt" && claude z) | grep -qF "\"$RM\""'
ok "explicit CLAUDE_CONFIG_DIR wins"    '[ "$(CLAUDE_CONFIG_DIR=/z claude x)" = "CFG=/z SEC=/z PROF= ARGS=x" ]'
ok "CCX_PROFILE beats inherited dir"    '[ "$(CLAUDE_CONFIG_DIR=/z CCX_PROFILE=a2 claude x)" = "CFG=$P/a2 SEC=$P/a2 PROF=a2 ARGS=$S x" ]'
ok "CCX_PROFILE=default clears"         '[ "$(CLAUDE_CONFIG_DIR=/z CCX_PROFILE=default claude x)" = "CFG= SEC= PROF=default ARGS=x" ]'
ok "missing profile fails loudly"       '! CCX_PROFILE=nope claude x 2>/dev/null'
ok "run one-off"                        '[ "$(ccx run a2 -p hi)" = "CFG=$P/a2 SEC=$P/a2 PROF=a2 ARGS=$S -p hi" ]'
ok "run default"                        '[ "$(ccx run default y)" = "CFG= SEC= PROF= ARGS=y" ]'
ok "deterministic: same output twice"   '[ "$(claude a b)" = "$(claude a b)" ]'

ok "ls: not logged in"                  'ccx ls | grep -q "a1 .*(not logged in)"'
python3 -c "import json,sys;p=sys.argv[1];d=json.load(open(p));d['oauthAccount']={'emailAddress':'one@x','organizationRateLimitTier':'default_claude_max_20x'};json.dump(d,open(p,'w'))" "$P/a1/.claude.json"
ok "ls: email+plan from profile config"  'ccx ls | grep -q "^\\* a1  *one@x  *max_20x"'
echo "one@x" > "$P/a1/.fake-login"
ok "ls --live: from auth status"        'ccx ls --live | grep -q "^\\* a1  *one@x  *max"'
ok "ls: no token-ish output"            '! ccx ls --live | grep -qi -e token -e sk-ant'

# new shared asset appears later -> picked up on next launch
mkdir "$HOME/.claude/brain"; sleep 1; touch "$HOME/.claude"
claude x >/dev/null
ok "new shared dir auto-linked"         '[ -L "$P/a1/brain" ]'
# claude made a private memory dir before the link existed -> folded in
mkdir -p "$P/a2/projects/-new/memory"; echo m > "$P/a2/projects/-new/memory/n.md"
ccx _link-memory a2 -new
ok "private memory folded into shared"  '[ -L "$P/a2/projects/-new/memory" ] && [ -f "$HOME/.claude/projects/-new/memory/n.md" ]'
mkdir -p "$P/a1/projects/-only-here/memory"; echo o > "$P/a1/projects/-only-here/memory/o.md"
ccx doctor --fix >/dev/null 2>&1
ok "doctor --fix folds profile-only memory" '[ -L "$P/a1/projects/-only-here/memory" ] && [ -f "$HOME/.claude/projects/-only-here/memory/o.md" ]'
# broken link detection
ln -s "$HOME/.claude/gone" "$P/a2/gone"
out="$(ccx doctor 2>&1)"
ok "doctor flags broken symlink"        'echo "$out" | grep -q "FAIL a2 broken symlink gone"'
ok "doctor lists hard-coded hook"       'echo "$out" | grep -q "hooks/h1.py"'
ok "doctor skips env-aware hook"        '! echo "$out" | grep -q "hooks/h2.py"'
ok "doctor sees version support"        'echo "$out" | grep -q "ok   CLAUDE_SECURESTORAGE_CONFIG_DIR supported"'
rm "$P/a2/gone"
echo "one@x" > "$P/a2/.fake-login"
ok "doctor warns duplicate account"     'ccx doctor 2>&1 | grep -q "a2 uses one@x, same account"'
ok "per-profile item never linked"      '! ccx doctor 2>&1 | grep -q "is shared but must be per-account"'

ok "pick numeric = key % n"             '[ "$(ccx pick a1,a2,a3 4)" = a2 ] && [ "$(ccx pick auto 1)" = a2 ]'
ok "pick string is stable"              '[ "$(ccx pick a1,a2,a3 worker-x)" = "$(ccx pick a1,a2,a3 worker-x)" ]'
ok "env prints exports"                 'ccx env a1 | grep -q "^export CLAUDE_SECURESTORAGE_CONFIG_DIR=$P/a1$"'
# one-line install (piped, no checkout next to it): clones CCX_REPO into ~/.ccx/src; fresh HOME gets an rc file
if git -C "$ROOT" rev-parse -q --verify HEAD >/dev/null 2>&1; then
  H2="$T/home2"; mkdir -p "$H2"
  HOME="$H2" SHELL=/bin/zsh CCX_REPO="$ROOT" bash < "$ROOT/install.sh" >/dev/null 2>&1
  ok "piped install clones and links"   '[ -x "$H2/.ccx/bin/ccx" ] && [ -d "$H2/.ccx/src/.git" ] && HOME="$H2" "$H2/.ccx/bin/ccx" version | grep -q "^ccx "'
  ok "piped install writes zshrc"       'grep -q "# ccx$" "$H2/.zshrc"'
fi
echo "passed $pass, failed $fail"
[ $fail = 0 ]
