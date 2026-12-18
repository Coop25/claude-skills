#!/usr/bin/env bash
# Tests for skills/pr-review/scripts/pr-context.sh using a fake gh. Run: bash tools/test-pr-context.sh
set -u
cd "$(dirname "$0")/.."
script="$PWD/skills/pr-review/scripts/pr-context.sh"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
mkdir "$t/bin"
# Fake gh: call N for the head SHA returns line N of $t/heads (the last line repeats).
cat > "$t/bin/gh" <<'GH'
#!/usr/bin/env bash
T=$(dirname "$(dirname "$0")")
next_head() { local i; i=$(($(cat "$T/calls" 2>/dev/null || echo 0)+1)); echo "$i" > "$T/calls"
  local l; l=$(sed -n "${i}p" "$T/heads"); echo "${l:-$(tail -1 "$T/heads")}"; }
case "$*" in
  "api user"*) echo me;;
  "pr view"*isDraft*) printf 'me\tfalse\tOPEN\tfalse\t%s\tmaster\n' "$(next_head)";;
  "pr view"*headRefOid*) next_head;;
  "pr view"*files*) echo "1 0 a.sh";;
  "pr view"*body*) echo body;;
  "pr diff"*) echo "+new line";;
esac
GH
chmod +x "$t/bin/gh"
fail=0
run() { # name, heads, expected exit, expected text, args...
  local name="$1" want="$3" text="$4"; printf '%b' "$2" > "$t/heads"; rm -f "$t/calls"; shift 4
  local o rc; o=$(PATH="$t/bin:$PATH" PR_CONTEXT_POLL=0 bash "$script" o/r 1 --diff "$t/out" "$@" 2>&1); rc=$?
  if [ "$rc" = "$want" ] && printf '%s' "$o" | grep -q -- "$text"; then echo "ok   $name"
  else echo "FAIL $name (exit $rc, want $want, text '$text')"; printf '%s\n' "$o" | tail -4; fail=1; fi
}
run "stable head prints the diff"            'new\n'           0 '^+new line'
run "--head waits out a stale head"          'old\nold\nnew\n' 0 'head=new' --head new
run "--head never shown: no diff, exit 4"    'old\n'           4 'head_mismatch' --head new
run "head moves during the run: exit 4"      'old\nnew\n'      4 'head_moved'
[ "$fail" = 0 ] && echo "all passed"
exit "$fail"
