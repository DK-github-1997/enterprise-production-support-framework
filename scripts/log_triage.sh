#!/usr/bin/env bash
#
# Read-only application / ETL log triage helper.
# Usage: bash scripts/log_triage.sh /path/to/application.log
#
# The script reports category counts only; it does not print log lines or
# modify, rotate, truncate, or delete the supplied log file.

set -u

if [[ $# -ne 1 ]]; then
  echo "Usage: bash $0 /path/to/application.log" >&2
  exit 2
fi

log_file=$1

if [[ ! -f "$log_file" || ! -r "$log_file" ]]; then
  echo "ERROR: file does not exist or is not readable: $log_file" >&2
  exit 2
fi

count_matches() {
  local pattern=$1
  local count
  count=$(grep -EicI -- "$pattern" "$log_file" 2>/dev/null || true)
  printf '%s' "${count:-0}"
}

total_lines=$(wc -l < "$log_file" | tr -d '[:space:]')

# Counts are independent: one log line may match more than one category.
oracle_count=$(count_matches 'ORA-[0-9]{5}|TNS-[0-9]{5}')
etl_count=$(count_matches 'Glue[A-Za-z]*Exception|JobRunState|TaskFailed|States\.TaskFailed|AccessDenied')
connectivity_count=$(count_matches 'timed out|timeout|connection reset|connection refused|broken pipe|socket')
resource_count=$(count_matches 'out of memory|OutOfMemory|no space left|disk full|too many open files')
permission_count=$(count_matches 'permission denied|not authorized|unauthorized|access denied')

printf 'Log triage summary\n'
printf '%s\n' '------------------'
printf 'File: %s\n' "$log_file"
printf 'Total lines: %s\n\n' "$total_lines"
printf '%-24s %s\n' 'Oracle / TNS errors:' "$oracle_count"
printf '%-24s %s\n' 'ETL / workflow errors:' "$etl_count"
printf '%-24s %s\n' 'Connectivity errors:' "$connectivity_count"
printf '%-24s %s\n' 'Resource errors:' "$resource_count"
printf '%-24s %s\n' 'Permission errors:' "$permission_count"

printf '\nSuggested first checks\n'
printf '%s\n' '-----------------------'
if (( oracle_count > 0 )); then
  echo '- Capture the exact ORA/TNS code and timestamp; check the failing SQL, bind values, and database availability.'
fi
if (( etl_count > 0 )); then
  echo '- Check the Glue job run / Step Functions execution ID, failed task, retry history, and upstream dependency.'
fi
if (( connectivity_count > 0 )); then
  echo '- Check endpoint reachability, DNS, security rules, connection-pool limits, and service health.'
fi
if (( resource_count > 0 )); then
  echo '- Check host/container memory, disk, file-descriptor usage, and recent workload or volume changes.'
fi
if (( permission_count > 0 )); then
  echo '- Verify the runtime identity, role policy, resource policy, and secret / file permissions.'
fi
if (( oracle_count + etl_count + connectivity_count + resource_count + permission_count == 0 )); then
  echo '- No common error patterns were found. Review the job status, time window, correlation ID, and application-specific messages.'
fi

cat <<'NOTE'

Operational notes:
- Category counts are pattern-based indicators, not proof of root cause.
- A single line can be counted in multiple categories.
- Review the relevant time window and correlate with scheduler / cloud monitoring events.
- Avoid sharing raw production logs; they may contain customer data, tokens, or other secrets.
NOTE
