#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME=$(basename "$0")

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME [OPTIONS]

Analyze git commit history to count unique IP addresses and their addition
events in a tracked blacklist file within a specified date range.

Options:
  -s, --start DATE    Start date (YYYY-MM-DD, default: 2026-04-01)
  -e, --end DATE      End date (YYYY-MM-DD, default: 2026-06-19)
  -f, --file PATH     Blacklist file to analyze (default: blacklist.txt)
  -o, --output MODE   Output mode:
                        count  - total unique IPs only (default)
                        detail - IP addresses with addition counts
  -r, --results PATH  Results output file (default: results.txt)
  -h, --help          Show this help message

Examples:
  $SCRIPT_NAME
  $SCRIPT_NAME -s 2026-04-01 -e 2026-06-19
  $SCRIPT_NAME -s 2026-05-01 -e 2026-05-31 -o detail
  $SCRIPT_NAME -f blacklist_manual.txt -o detail
  $SCRIPT_NAME -r my_results.txt -o detail
EOF
    exit 0
}

START_DATE="2026-04-01"
END_DATE="2026-06-19"
BLACKLIST_FILE="blacklist.txt"
OUTPUT_MODE="count"
RESULTS_FILE="results.txt"

while [[ $# -gt 0 ]]; do
    case "$1" in
        -s|--start) START_DATE="$2"; shift 2 ;;
        -e|--end) END_DATE="$2"; shift 2 ;;
        -f|--file) BLACKLIST_FILE="$2"; shift 2 ;;
        -o|--output) OUTPUT_MODE="$2"; shift 2 ;;
        -r|--results) RESULTS_FILE="$2"; shift 2 ;;
        -h|--help) usage ;;
        *) echo "Unknown option: $1" >&2; usage ;;
    esac
done

if [[ "$OUTPUT_MODE" != "count" && "$OUTPUT_MODE" != "detail" ]]; then
    echo "Error: output mode must be 'count' or 'detail'" >&2
    exit 1
fi

echo "Analyzing $BLACKLIST_FILE from $START_DATE to $END_DATE..." >&2

# Find first commit in the date range.
# Use ISO 8601 format with explicit time to ensure git includes all commits
# from the start of the start date to the end of the end date.
SINCE="${START_DATE}T00:00:00"
UNTIL="${END_DATE}T23:59:59"

FIRST_COMMIT=$(git log --reverse --format="%H" \
    --since="$SINCE" --until="$UNTIL" \
    -- "$BLACKLIST_FILE" | head -1) || true

if [[ -z "$FIRST_COMMIT" ]]; then
    echo "No commits found between $START_DATE and $END_DATE." >&2
    exit 1
fi

# ---- Phase 1: Initialize blacklist state from parent commit ----
# These IPs were already present before the period and don't count
# as "additions" in the context of this analysis.

declare -A CURRENT_IPS
while IFS= read -r ip; do
    [[ -z "$ip" ]] && continue
    CURRENT_IPS["$ip"]=1
done < <(git show "${FIRST_COMMIT}^:$BLACKLIST_FILE" 2>/dev/null | \
    grep -oE '([0-9]{1,3}\.){3}[0-9]{1,3}' || true)

echo "  IPs already in blacklist before period: ${#CURRENT_IPS[@]}" >&2

# ---- Phase 2: Process all diffs ----
declare -A ALL_IPS
declare -A ADD_COUNT

while IFS= read -r line; do
    line="${line//$'\r'/}"

    if [[ "$line" =~ ^\+([0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}) ]]; then
        ip="${BASH_REMATCH[1]}"
        ALL_IPS["$ip"]=1
        if [[ -z "${CURRENT_IPS[$ip]+x}" ]]; then
            CURRENT_IPS["$ip"]=1
            ADD_COUNT["$ip"]=$(( ${ADD_COUNT[$ip]:-0} + 1 ))
        fi
    elif [[ "$line" =~ ^\-([0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}) ]]; then
        ip="${BASH_REMATCH[1]}"
        unset CURRENT_IPS["$ip"]
    fi
done < <(git log -p --reverse \
    --since="$SINCE" --until="$UNTIL" \
    -- "$BLACKLIST_FILE")

UNIQUE_COUNT=${#ALL_IPS[@]}

# ---- Phase 3: Write results file ----
if [[ "$OUTPUT_MODE" == "count" ]]; then
    echo "$UNIQUE_COUNT" > "$RESULTS_FILE"
else
    if [[ ${#ADD_COUNT[@]} -eq 0 ]]; then
        echo "No IP addition events found in this period." > "$RESULTS_FILE"
        exit 0
    fi

    {
        printf "%-20s %s\n" "IP" "Additions"
        printf "%-20s %s\n" "--------------------" "---------"
        for ip in "${!ADD_COUNT[@]}"; do
            printf "%-20s %d\n" "$ip" "${ADD_COUNT[$ip]}"
        done | sort -t'.' -k1,1n -k2,2n -k3,3n -k4,4n
    } > "$RESULTS_FILE"
fi

echo "  Results written to $RESULTS_FILE" >&2
