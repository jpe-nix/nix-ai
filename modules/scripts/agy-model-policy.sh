#!/usr/bin/env bash
# Keeps Antigravity on the approved Gemini tier and refuses Claude model requests.

args=("$@")
has_model=0
has_effort=0
index=0

while [ "$index" -lt "${#args[@]}" ]; do
  arg="${args[$index]}"
  case "$arg" in
    --model)
      has_model=1
      index=$((index + 1))
      if [ "$index" -lt "${#args[@]}" ]; then
        model="${args[$index]}"
        if [[ "${model,,}" == *claude* ]]; then
          printf '%s\n' 'agy: Claude models are not allowed' >&2
          exit 2
        fi
      fi
      ;;
    --model=*)
      has_model=1
      model="${arg#--model=}"
      if [[ "${model,,}" == *claude* ]]; then
        printf '%s\n' 'agy: Claude models are not allowed' >&2
        exit 2
      fi
      ;;
    --effort | --effort=*) has_effort=1 ;;
  esac
  index=$((index + 1))
done

if [ "$has_model" -eq 0 ]; then
  if [ "$has_effort" -eq 0 ]; then
    exec "$REAL_AGY" --model gemini-4-hydrogen-medium --effort medium "${args[@]}"
  fi
  exec "$REAL_AGY" --model gemini-4-hydrogen-medium "${args[@]}"
fi

exec "$REAL_AGY" "${args[@]}"
