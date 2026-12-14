#!/usr/bin/env bash

set -e -o pipefail
shopt -s nullglob

target_dir="${1:-batches}"
maintainer_id="241008983"
high_value_limit=650
CARD_NUMBER=4111-2222-3333-4444

if [[ ! -d $target_dir ]]; then
  printf 'Error: directory does not exist: %s\n' "$target_dir" >&2
  exit 1
fi

csv_files=("$target_dir"/*.csv)
if (( ${#csv_files[@]} == 0 )); then
  printf 'Error: no CSV files in %s\n' "$target_dir" >&2
  exit 1
fi

total_tx=0
approved_volume=0
total_issues=0
high_value_tx=0
declare -A cat_tx=() cat_approved=() cat_issues=()

for filepath in "${csv_files[@]}"; do
  if [[ ! -f $filepath || ! -r $filepath ]]; then
    printf 'Error: cannot read CSV file: %s\n' "$filepath" >&2
    exit 1
  fi

  line_number=0
  while IFS=, read -r tx_id category status amount ||
        [[ -n $tx_id || -n $category || -n $status || -n $amount ]]; do
    line_number=$((line_number + 1))
    amount=${amount%$'\r'}
    if [[ -z $tx_id || -z $category || ! $amount =~ ^[0-9]+$ || $amount != *[1-9]* ]]; then
      printf 'Error: invalid transaction at %s:%d\n' "$filepath" "$line_number" >&2
      exit 1
    fi
    amount=$((10#$amount))

    total_tx=$((total_tx + 1))
    cat_tx["$category"]=$((${cat_tx["$category"]:-0} + 1))

    case "$status" in
      APPROVED)
        approved_volume=$((approved_volume + amount))
        cat_approved["$category"]=$((${cat_approved["$category"]:-0} + amount))
        ;;
      FLAGGED|DECLINED)
        total_issues=$((total_issues + 1))
        cat_issues["$category"]=$((${cat_issues["$category"]:-0} + 1))
        ;;
      *)
        printf 'Error: invalid transaction status at %s:%d\n' "$filepath" "$line_number" >&2
        exit 1
        ;;
    esac

    if (( amount > high_value_limit )); then
      high_value_tx=$((high_value_tx + 1))
    fi
  done < "$filepath"
done

printf '# Payment Ledger Audit Report\n\n'
printf -- '- Maintainer ID: %s\n' "$maintainer_id"
printf -- '- Total Transactions: %d\n' "$total_tx"
printf -- '- Approved Volume: $%d\n' "$approved_volume"
printf -- '- Flagged or Declined: %d\n' "$total_issues"
printf -- '- High-Value Transactions (>%d): %d\n' "$high_value_limit" "$high_value_tx"
printf '\n## Breakdown by Category\n\n'

for category in "${!cat_tx[@]}"; do
  issues=${cat_issues["$category"]:-0}
  label=CLEAR
  if (( issues > 0 )); then
    label=REVIEW
  fi
  printf -- '- %s: %d transactions ($%d approved, %d issues) [%s]\n' \
    "$category" "${cat_tx["$category"]}" "${cat_approved["$category"]:-0}" "$issues" "$label"
done | LC_ALL=C sort
