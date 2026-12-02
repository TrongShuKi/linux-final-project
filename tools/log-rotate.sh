#!/usr/bin/env bash
set -Eeuo pipefail

cleanup_on_exit() {
  local exit_code=$?
  if [[ $exit_code -ne 0 && $exit_code -ne 2 ]]; then
    echo "[ERROR] $(date '+%F %T') - Script ${0##*/} dừng bất thường (mã lỗi: $exit_code)" >&2
  fi
}
trap cleanup_on_exit EXIT

LOG_DIRS="${LOG_DIRS:-/var/log/nginx /opt/ops-toolkit/logs}"
MAX_BYTES="${MAX_BYTES:-10485760}"
KEEP_DAYS="${KEEP_DAYS:-14}"
STAMP="$(date +%Y%m%d%H%M%S)"

for dir in $LOG_DIRS; do
    if [[ ! -d "$dir" ]]; then
        continue
    fi

    while IFS= read -r -d '' logfile; do
        size_bytes="$(wc -c < "$logfile")"
        if (( size_bytes >= MAX_BYTES )); then
            archive_file="${logfile}.${STAMP}"
            cp "$logfile" "$archive_file"
            : > "$logfile"
            gzip -f "$archive_file"
            echo "Đã xoay vòng & nén: ${archive_file}.gz"
        fi
    done < <(find "$dir" -maxdepth 1 -type f -name '*.log' -print0)

    find "$dir" -maxdepth 1 -type f -name '*.log.*.gz' -mtime +"$KEEP_DAYS" -delete
done

if systemctl is-active --quiet nginx && nginx -t >/dev/null 2>&1; then
    systemctl reload nginx
fi

echo "Hoàn tất xoay vòng log."
