#!/usr/bin/env bash
# PreToolUse(Bash) guard: `grep --include=<unquoted glob>` aborts under zsh (glob nomatch).
# Fails OPEN: any parse/dep error exits 0 (never blocks the user's command).

input=$(cat)

# Fast path: skip the parse entirely unless the raw payload could be relevant.
case "$input" in
  *include=*) : ;;
  *) exit 0 ;;
esac

cmd=$(printf '%s' "$input" | python3 -c 'import sys, json; print(json.load(sys.stdin).get("tool_input", {}).get("command", ""))' 2>/dev/null) || exit 0
[ -z "$cmd" ] && exit 0

# Heredoc bodies are data, not commands.
cmd=$(printf '%s' "$cmd" | perl -0777 -pe '
  s/(<<(?!<)-?[ \t]*(["\x27]?)(\w+)\2[^\n]*\n)(?:[^\n]*\n)*?[ \t]*\3[ \t]*(?=\n|$)/$1/g;
' 2>/dev/null) || exit 0

# A `grep`/`rg` invocation with an UNquoted --include=*glob*
if printf '%s' "$cmd" | grep -Eq -- "(grep|rg)[^|;&]*--include=[^'\"[:space:]]*[*]"; then
  cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"zsh aborts `grep --include=*.py` (glob nomatch: 'no matches found'). Single-quote the glob: --include='*.py'."}}
JSON
  exit 0
fi

exit 0
