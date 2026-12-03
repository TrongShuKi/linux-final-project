#!/usr/bin/env bash
set -Eeuo pipefail

LAST_ERR_LINE=""
LAST_ERR_CMD=""

show_help() {
    cat <<'USAGE'
Cách dùng: ops-menu.sh [--help]

Menu CLI điều phối tập trung phân hệ Tự động hóa (TV5):
  1) Deploy (test -> reload -> rollback)
  2) Backup (ưu tiên script TV4, fallback rsync/ssh)
  3) Restore (ưu tiên script TV4, fallback snapshot)
  4) Health-check (CPU / RAM / Disk / Cổng / Dịch vụ)
  5) Log-rotate (xoay vòng, nén .gz & dọn log cũ)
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

TOOLKIT_DIR="/opt/ops-toolkit"
DEPLOY_SCRIPT="${TOOLKIT_DIR}/deploy.sh"
HEALTH_SCRIPT="${TOOLKIT_DIR}/health-check.sh"
LOGROTATE_SCRIPT="${TOOLKIT_DIR}/log-rotate.sh"

run_script() {
    local script_path="$1"
    shift || true
    if [[ ! -x "$script_path" ]]; then
        echo "[ERROR] Thiếu file hoặc chưa cấp quyền thực thi: $script_path"
        return 1
    fi
    "$script_path" "$@"
}

while true; do
    echo ""
    echo "================ OPS AUTOMATION MENU (TV5) ================"
    echo "1) Deploy (test -> reload -> rollback)"
    echo "2) Backup (ưu tiên script TV4, fallback rsync/ssh)"
    echo "3) Restore (ưu tiên script TV4, fallback snapshot)"
    echo "4) Health-check (CPU / RAM / Disk / Cổng / Dịch vụ)"
    echo "5) Log-rotate (xoay vòng, nén .gz & dọn log cũ)"
    echo "0) Thoát"
    echo "============================================================"
    read -r -p "Chọn chức năng [0-5]: " opt

    case "$opt" in
        1) run_script "$DEPLOY_SCRIPT" deploy || true ;;
        2) run_script "$DEPLOY_SCRIPT" backup || true ;;
        3) run_script "$DEPLOY_SCRIPT" restore || true ;;
        4) run_script "$HEALTH_SCRIPT" || true ;;
        5) run_script "$LOGROTATE_SCRIPT" || true ;;
        0)
            echo "Đã thoát menu."
            exit 0
            ;;
        *)
            echo "[WARN] Lựa chọn không hợp lệ, hãy nhập từ 0 đến 5."
            ;;
    esac
done
