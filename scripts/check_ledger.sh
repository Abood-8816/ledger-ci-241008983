#!/usr/bin/env bash

shopt -s nullglob
failures=0

check_structure() {
  local directory
  printf 'Phase 1 - Repository structure\n'

  for directory in batches scripts tests/sample_batches; do
    if [[ ! -d $directory ]]; then
      printf '[FAIL] Missing directory: %s\n' "$directory" >&2
      failures=$((failures + 1))
    fi
  done

  if [[ ! -f tests/expected_output.txt ]]; then
    printf '[FAIL] Missing file: tests/expected_output.txt\n' >&2
    failures=$((failures + 1))
  fi
}

check_scripts() {
  local script shebang
  local -a scripts=(scripts/*.sh)
  printf 'Phase 2 - Script hygiene and syntax\n'

  if (( ${#scripts[@]} == 0 )); then
    printf '[FAIL] No Bash scripts found in scripts/\n' >&2
    failures=$((failures + 1))
  fi

  for script in "${scripts[@]}"; do
    if [[ ! -f $script || ! -r $script ]]; then
      printf '[FAIL] Cannot read script: %s\n' "$script" >&2
      failures=$((failures + 1))
      continue
    fi

    IFS= read -r shebang < "$script"
    if [[ $shebang != '#!/usr/bin/env bash' && $shebang != '#!/bin/bash' ]]; then
      printf '[FAIL] Invalid Bash shebang: %s\n' "$script" >&2
      failures=$((failures + 1))
    fi
    if [[ ! -x $script ]]; then
      printf '[FAIL] Script is not executable: %s\n' "$script" >&2
      failures=$((failures + 1))
    fi
    if ! bash -n "$script"; then
      printf '[FAIL] Bash syntax check failed: %s\n' "$script" >&2
      failures=$((failures + 1))
    fi
  done
}

check_secrets() {
  local matches scan_status
  printf 'Phase 3 - Secret scan\n'

  # Print file, line, and key without exposing the matched credential value.
  if matches=$(grep -rnE -o --exclude="check_ledger.sh" \
      'CARD_NUMBER=|CVV=|SECRET_KEY=' batches/ scripts/); then
    printf '[FAIL] Possible credential assignment:\n%s\n' "$matches" >&2
    failures=$((failures + 1))
  else
    scan_status=$?
    if (( scan_status != 1 )); then
      printf '[FAIL] Secret scan could not complete (grep exit %d)\n' "$scan_status" >&2
      failures=$((failures + 1))
    fi
  fi
}

check_batches() {
  local batch line_number row tx_id category status amount extra
  local -a batches=(batches/*.csv)
  printf 'Phase 4 - CSV schema validation\n'

  if (( ${#batches[@]} == 0 )); then
    printf '[FAIL] No CSV files found in batches/\n' >&2
    failures=$((failures + 1))
  fi

  for batch in "${batches[@]}"; do
    if [[ ! -f $batch || ! -r $batch || ! -s $batch ]]; then
      printf '[FAIL] Batch is empty or unreadable: %s\n' "$batch" >&2
      failures=$((failures + 1))
      continue
    fi

    line_number=0
    while IFS= read -r row || [[ -n $row ]]; do
      line_number=$((line_number + 1))
      row=${row%$'\r'}
      IFS=, read -r tx_id category status amount extra <<< "$row"

      # Check the original delimiters because read can discard a trailing empty field.
      if [[ $row != *,*,*,* || $row == *,*,*,*,* || -z $tx_id || -z $category || -n $extra ]]; then
        printf '[FAIL] %s:%d: expected exactly four columns with a transaction ID and category\n' \
          "$batch" "$line_number" >&2
        failures=$((failures + 1))
        continue
      fi
      if [[ ! $status =~ ^(APPROVED|DECLINED|FLAGGED)$ ]]; then
        printf '[FAIL] %s:%d: invalid status: %s\n' "$batch" "$line_number" "$status" >&2
        failures=$((failures + 1))
      fi
      if [[ ! $amount =~ ^[0-9]+$ || $amount != *[1-9]* ]]; then
        printf '[FAIL] %s:%d: amount must be a positive integer\n' "$batch" "$line_number" >&2
        failures=$((failures + 1))
      fi
    done < "$batch"
  done
}

check_functional_test() {
  local diff_status=0
  printf 'Phase 5 - Functional report comparison\n'

  diff -u <(./scripts/generate_ledger.sh tests/sample_batches) tests/expected_output.txt || diff_status=$?
  # diff only checks the output; wait checks the generator's exit status.
  if ! wait "$!" || (( diff_status != 0 )); then
    printf '[FAIL] Sample report generation or comparison failed\n' >&2
    failures=$((failures + 1))
  fi
}

check_structure
check_scripts
check_secrets
check_batches
check_functional_test

if (( failures == 0 )); then
  printf 'RESULT: ALL CHECKS PASSED!\n'
  exit 0
fi

printf 'RESULT: %d CHECK(S) FAILED!\n' "$failures" >&2
exit 1
