#!/usr/bin/env bash
# Allows the configured Gemini and Sonnet models and refuses other model or effort requests.

: "${AGY_DEFAULT_MODEL:?missing Antigravity model registry value}"
: "${AGY_SONNET_MODEL:?missing Antigravity Sonnet model registry value}"
: "${AGY_DEFAULT_EFFORT:?missing Antigravity effort registry value}"

args=("$@")
model="$AGY_DEFAULT_MODEL"
has_model=0
has_effort=0
index=0

while [ "$index" -lt "${#args[@]}" ]; do
  arg="${args[$index]}"
  case "$arg" in
    --)
      break
      ;;
    --model)
      has_model=1
      index=$((index + 1))
      if [ "$index" -lt "${#args[@]}" ]; then
        model="${args[$index]}"
        if [[ "${model,,}" == *claude* ]] && [ "$model" != "$AGY_SONNET_MODEL" ]; then
          printf '%s\n' 'agy: Claude models are not allowed' >&2
          exit 2
        elif [ "$model" != "$AGY_DEFAULT_MODEL" ] && [ "$model" != "$AGY_SONNET_MODEL" ]; then
          printf 'agy: only model %s is allowed\n' "$AGY_DEFAULT_MODEL" >&2
          exit 2
        fi
      fi
      ;;
    --model=*)
      has_model=1
      model="${arg#--model=}"
      if [[ "${model,,}" == *claude* ]] && [ "$model" != "$AGY_SONNET_MODEL" ]; then
        printf '%s\n' 'agy: Claude models are not allowed' >&2
        exit 2
      elif [ "$model" != "$AGY_DEFAULT_MODEL" ] && [ "$model" != "$AGY_SONNET_MODEL" ]; then
        printf 'agy: only model %s is allowed\n' "$AGY_DEFAULT_MODEL" >&2
        exit 2
      fi
      ;;
    --effort)
      has_effort=1
      index=$((index + 1))
      if [ "$index" -lt "${#args[@]}" ] && [ "${args[$index]}" != "$AGY_DEFAULT_EFFORT" ]; then
        printf 'agy: only effort %s is allowed\n' "$AGY_DEFAULT_EFFORT" >&2
        exit 2
      fi
      ;;
    --effort=*)
      has_effort=1
      effort="${arg#--effort=}"
      if [ "$effort" != "$AGY_DEFAULT_EFFORT" ]; then
        printf 'agy: only effort %s is allowed\n' "$AGY_DEFAULT_EFFORT" >&2
        exit 2
      fi
      ;;
    -*) ;;
    *) break ;;
  esac
  index=$((index + 1))
done

if [ "$has_model" -eq 0 ] && [ "$has_effort" -eq 0 ]; then
  exec "$REAL_AGY" --model "$AGY_DEFAULT_MODEL" --effort "$AGY_DEFAULT_EFFORT" "${args[@]}"
elif [ "$has_model" -eq 0 ]; then
  exec "$REAL_AGY" --model "$AGY_DEFAULT_MODEL" "${args[@]}"
elif [ "$has_effort" -eq 0 ]; then
  if [ "$model" != "$AGY_SONNET_MODEL" ]; then
    exec "$REAL_AGY" --effort "$AGY_DEFAULT_EFFORT" "${args[@]}"
  fi
fi

exec "$REAL_AGY" "${args[@]}"
