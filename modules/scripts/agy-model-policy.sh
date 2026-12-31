#!/usr/bin/env bash
# Allows the configured Gemini model and the latest Claude Sonnet, and refuses other model or effort requests.

: "${AGY_DEFAULT_MODEL:?missing Antigravity model registry value}"
: "${AGY_DEFAULT_EFFORT:?missing Antigravity effort registry value}"

# Sets `model` to the ID to run, or refuses the request. agy has no alias for its newest Sonnet.
resolve_model() {
  model="$1"
  if [ "$model" = claude-sonnet-latest ]; then
    if ! models="$("$TIMEOUT_BIN" 30 "$REAL_AGY" models)"; then
      printf '%s\n' 'agy: the model list is not available' >&2
      exit 2
    fi
    model="$(cut -f1 <<<"$models" | grep -xE 'claude-sonnet-[0-9-]+-high' | sort -V | tail -n 1)" || true
    if [ -z "$model" ]; then
      printf '%s\n' 'agy: no Claude Sonnet model is available' >&2
      exit 2
    fi
  elif [[ "${model,,}" == *claude* ]]; then
    printf '%s\n' 'agy: Claude models are not allowed' >&2
    exit 2
  elif [ "$model" != "$AGY_DEFAULT_MODEL" ]; then
    printf 'agy: only model %s is allowed\n' "$AGY_DEFAULT_MODEL" >&2
    exit 2
  fi
}

args=("$@")
model="$AGY_DEFAULT_MODEL"
has_model=0
has_effort=0
index=0

while [ "$index" -lt "${#args[@]}" ]; do
  arg="${args[$index]}"
  case "$arg" in
    --)
      # Right after an option without "=", "--" can be the value of that option.
      [[ "$index" -gt 0 && "${args[index - 1]}" == -* && "${args[index - 1]}" != *=* ]] || break
      ;;
    --model | -model)
      has_model=1
      index=$((index + 1))
      if [ "$index" -lt "${#args[@]}" ]; then
        resolve_model "${args[$index]}"
        args[index]="$model"
      fi
      ;;
    --model=* | -model=*)
      has_model=1
      resolve_model "${arg#*=}"
      args[index]="--model=$model"
      ;;
    --effort | -effort)
      has_effort=1
      index=$((index + 1))
      if [ "$index" -lt "${#args[@]}" ] && [ "${args[$index]}" != "$AGY_DEFAULT_EFFORT" ]; then
        printf 'agy: only effort %s is allowed\n' "$AGY_DEFAULT_EFFORT" >&2
        exit 2
      fi
      ;;
    --effort=* | -effort=*)
      has_effort=1
      effort="${arg#*=}"
      if [ "$effort" != "$AGY_DEFAULT_EFFORT" ]; then
        printf 'agy: only effort %s is allowed\n' "$AGY_DEFAULT_EFFORT" >&2
        exit 2
      fi
      ;;
  esac
  index=$((index + 1))
done

if [ "$has_model" -eq 0 ] && [ "$has_effort" -eq 0 ]; then
  exec "$REAL_AGY" --model "$AGY_DEFAULT_MODEL" --effort "$AGY_DEFAULT_EFFORT" "${args[@]}"
elif [ "$has_model" -eq 0 ]; then
  exec "$REAL_AGY" --model "$AGY_DEFAULT_MODEL" "${args[@]}"
elif [ "$has_effort" -eq 0 ]; then
  if [ "$model" = "$AGY_DEFAULT_MODEL" ]; then
    exec "$REAL_AGY" --effort "$AGY_DEFAULT_EFFORT" "${args[@]}"
  fi
fi

exec "$REAL_AGY" "${args[@]}"
