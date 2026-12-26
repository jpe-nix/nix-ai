#!/usr/bin/env bash
# The Claude app fixes a session's title when the session first connects, so the herdr tab label goes in at the start.
label=""
case "${1:-}" in
"" | -*)
  case " $* " in
  *" -p "* | *" --print "* | *" -n "* | *" --name "* | *" --name="*) ;;
  *)
    if [ -n "${HERDR_TAB_ID:-}" ]; then
      label="$(herdr tab get "$HERDR_TAB_ID" 2>/dev/null | jq -r '.result.tab.label // empty' 2>/dev/null)" || label=""
    fi
    ;;
  esac
  ;;
esac
# herdr labels an unnamed tab with its number.
if [ -n "${label//[0-9]/}" ]; then
  set -- --name "$label" "$@"
fi
exec "$REAL_CLAUDE" "$@"
