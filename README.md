# IP Blacklist Analyzer

Analyzes `git` commit history of a tracked blacklist file to count unique IP
addresses and their addition events within a configurable date range.

The script walks through every commit that touched the blacklist file within
the given period, parses `git diff` output to detect when IPs are added or
removed, and produces a summary.

## Requirements

- **Bash 4.0+** (for associative array support)
- **Git** (any modern version)
- Run from **inside the git repository** that tracks the blacklist file

To check your Bash version:

```sh
bash --version | head -1
```

## Usage

```sh
./count_ips.sh [OPTIONS]
```

### Options

| Option                 | Description                                    | Default          |
|------------------------|------------------------------------------------|------------------|
| `-s, --start DATE`     | Start date (YYYY-MM-DD)                        | `2026-04-01`     |
| `-e, --end DATE`       | End date (YYYY-MM-DD)                          | `2026-06-19`     |
| `-f, --file PATH`      | Blacklist file to analyze                      | `blacklist.txt`  |
| `-o, --output MODE`    | Output mode: `count` or `detail`               | `count`          |
| `-h, --help`           | Show help message                              |                  |

### Output Modes

**`count`** — prints a single integer: the total unique IP addresses that
appeared in the blacklist file at any point during the date range.

```sh
$ ./count_ips.sh
13586
```

**`detail`** — prints a table of every IP and how many separate addition
events occurred.

```sh
$ ./count_ips.sh -o detail
IP                   Additions
-------------------- ---------
1.2.3.4              5
5.6.7.8              3
...
```

An *addition event* is counted each time an IP is added after not being in the
current blacklist. If an IP is added, later removed, and then re-added later,
that counts as **two** addition events. IPs already present in the blacklist
before the start date are **not** counted as additions — they were already
blocked when the period began.

## Examples

```sh
# Count unique IPs from the default range (Apr 1 → Jun 19)
./count_ips.sh

# Count for a specific month
./count_ips.sh -s 2026-05-01 -e 2026-05-31

# Detailed per-IP table for a week
./count_ips.sh -s 2026-06-01 -e 2026-06-07 -o detail

# Analyze the manual blacklist instead
./count_ips.sh -f blacklist_manual.txt -o detail

# Analyze a custom file in a subdirectory
./count_ips.sh -s 2026-01-01 -e 2026-06-30 -f logs/banned_ips.txt

# Save results to a file (progress messages go to stderr)
./count_ips.sh -o count > unique_count.txt

# Suppress progress messages
./count_ips.sh -o detail > ips.txt 2>/dev/null
```

## How It Works

```
┌──────────────────────────────────────────────────────────────────┐
│  1. Find the first git commit touching the file in the date      │
│     range using --since/--until with ISO 8601 time precision.    │
│                                                                  │
│  2. Retrieve the file state from that commit's parent —          │
│     IPs already present here were blocked before the period.     │
│     These are tracked but NOT counted as "additions".            │
│                                                                  │
│  3. Run git log -p --reverse to get every diff of the file       │
│     within the range, oldest commit first.                       │
│                                                                  │
│  4. Parse each diff line by line:                                │
│     • +1.2.3.4  → IP was added. If not in current tracked       │
│                   state, record an addition event and add it.    │
│     • -1.2.3.4  → IP was removed. Remove from tracked state.    │
│                                                                  │
│  5. Accumulate all unique IPs and per-IP addition counts         │
│     using bash associative arrays.                               │
│                                                                  │
│  6. Output the result in the selected mode.                      │
└──────────────────────────────────────────────────────────────────┘
```

### Date Range Precision

Git's `--since` / `--until` can behave unexpectedly with bare dates like
`2026-04-01` (it may exclude commits from the early morning). The script
always converts dates to ISO 8601 format with explicit times:

```
--since=2026-04-01T00:00:00  --until=2026-06-19T23:59:59
```

This ensures every commit on the boundary dates is included.

### Edge Cases Handled

| Case                          | Behavior                                               |
|-------------------------------|--------------------------------------------------------|
| No commits in date range      | Prints error message, exits 1                          |
| File doesn't exist in parent  | Starts with empty state (all IPs count as new)         |
| Root commit (no parent)       | Starts with empty state                                |
| IPs with port suffixes        | Only the IP portion is matched (`grep -oE`)            |
| Carriage returns in diff      | Stripped before processing                             |
| Invalid output mode           | Prints error, exits 1                                  |

## Performance

For the full 79-day range (≈11 400 commits, ≈1.5 million lines of diff
output), the script completes in roughly 1–2 minutes on a modern system.

Processing time scales linearly with the number of commits in the range.
A single day of data processes in under a second.
