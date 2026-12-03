#!/usr/bin/env bash
set -Eeuo pipefail

LAST_ERR_LINE=""
LAST_ERR_CMD=""

show_help() {
    cat <<'USAGE'
Cách dùng: log-rotate.sh [--help]

Xoay vòng và dọn dẹp nhật ký hệ thống:
  - Quét các tệp *.log trong /var/log/nginx và /opt/ops-toolkit/logs đạt >= 10 MB
  - Thực hiện copy-truncate, nén gzip (.gz) và xóa các bản nén cũ hơn 14 ngày
USAGE
}

on_err() {
    local rc=$?
    LAST_ERR_LINE="${1:-unknown}"
    LAST_ERR_CMD="${2:-unknown}"
    return "$rc"
}

cleanup_on_exit() {
    local exit_code=$?
    trap - ERR EXIT
    if [[ $exit_code -ne 0 && $exit_code -ne 2 ]]; then
        echo "[ERROR] $(date '+%F %T') - Script ${0##*/} dừng bất thường (mã lỗi: ${exit_code}, dòng: ${LAST_ERR_LINE:-N/A}, lệnh: ${LAST_ERR_CMD:-N/A})" >&2
    fi
}

trap 'on_err "$LINENO" "$BASH_COMMAND"' ERR
trap cleanup_on_exit EXIT

case "${1:-}" in
    -h|--help)
        show_help
        exit 0
        ;;
    "") ;;
    *)
        show_help >&2
        exit 1
        ;;
esac

LOG_DIRS="${LOG_DIRS:-/var/log/nginx /opt/ops-toolkit/logs}"
MAX_BYTES="${MAX_BYTES:-10485760}"
KEEP_DAYS="${KEEP_DAYS:-14}"
STAMP="$(date +%Y%m%d_%H%M%S)"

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
