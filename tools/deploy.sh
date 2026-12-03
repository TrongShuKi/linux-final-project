#!/usr/bin/env bash
set -Eeuo pipefail

LAST_ERR_LINE=""
LAST_ERR_CMD=""
ACTIVE_SNAP_DIR=""

show_help() {
    cat <<'USAGE'
Cách dùng: deploy.sh [deploy|backup|restore|--help]

Tác vụ hỗ trợ:
  deploy      Tạo snapshot /opt/app, đồng bộ mã nguồn mới, kiểm thử nginx -t và reload dịch vụ (tự động rollback nếu lỗi)
  backup      Gọi script backup chuẩn của TV4 (/usr/local/bin/backup.sh) hoặc chạy rsync dự phòng sang lab-bkp
  restore     Gọi script restore chuẩn của TV4 (/usr/local/bin/restore.sh) hoặc khôi phục từ snapshot gần nhất
  -h, --help  Hiển thị hướng dẫn sử dụng này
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
    if [[ $exit_code -ne 0 && -n "${ACTIVE_SNAP_DIR:-}" && -d "${ACTIVE_SNAP_DIR:-}" ]]; then
        echo "[WARN] $(date '+%F %T') - Phát hiện lỗi bất thường, kích hoạt rollback từ ${ACTIVE_SNAP_DIR}" >&2
        rollback_snapshot "$ACTIVE_SNAP_DIR" || true
        ACTIVE_SNAP_DIR=""
    fi
    if [[ $exit_code -ne 0 && $exit_code -ne 2 ]]; then
        echo "[ERROR] $(date '+%F %T') - Script ${0##*/} dừng bất thường (mã lỗi: ${exit_code}, dòng: ${LAST_ERR_LINE:-N/A}, lệnh: ${LAST_ERR_CMD:-N/A})" >&2
    fi
}

trap 'on_err "$LINENO" "$BASH_COMMAND"' ERR
trap cleanup_on_exit EXIT

MODE="${1:-deploy}"
case "$MODE" in
    -h|--help)
        show_help
        exit 0
        ;;
esac

SRC_DIR="${SRC_DIR:-/srv/app-release}"
LIVE_DIR="${LIVE_DIR:-/opt/app}"
SNAP_ROOT="${SNAP_ROOT:-/var/backups/ops-snapshots}"
BKP_TARGET="${BKP_TARGET:-backup@10.10.0.20:/srv/backup}"
SSH_PORT="${SSH_PORT:-22}"
APP_SERVICE="${APP_SERVICE:-app.service}"
TV4_BACKUP_BIN="${TV4_BACKUP_BIN:-/usr/local/bin/backup.sh}"
TV4_RESTORE_BIN="${TV4_RESTORE_BIN:-/usr/local/bin/restore.sh}"
LOG_FILE="${LOG_FILE:-/opt/ops-toolkit/logs/deploy.log}"

mkdir -p "$(dirname "$LOG_FILE")" "$SNAP_ROOT" "$LIVE_DIR"

write_log() {
    local level="$1"
    shift
    printf '%s [%s] %s\n' "$(date '+%y-%m-%d %H:%M:%S')" "$level" "$*" | tee -a "$LOG_FILE"
}

run_service_check() {
    if ! nginx -t >/dev/null 2>&1; then
        return 1
    fi
    if ! systemctl reload nginx >/dev/null 2>&1; then
        return 1
    fi
    if ! systemctl is-active --quiet nginx; then
        return 1
    fi
    if [[ -n "$APP_SERVICE" ]]; then
        systemctl restart "$APP_SERVICE" >/dev/null 2>&1 || return 1
        systemctl is-active --quiet "$APP_SERVICE" || return 1
    fi
    return 0
}

rollback_snapshot() {
    ACTIVE_SNAP_DIR=""
    ACTIVE_SNAP_DIR=""
    local snap_dir="$1"
    write_log "WARN" "Kích hoạt rollback từ snapshot: $snap_dir"
    if [[ -z "$snap_dir" || ! -d "$snap_dir" ]]; then
        write_log "ERROR" "Không tìm thấy thư mục snapshot: ${snap_dir:-none}"
        return 1
    fi

    rsync -a --delete "${snap_dir}/" "${LIVE_DIR}/"
    if run_service_check; then
        write_log "INFO" "Rollback thành công và dịch vụ đã hoạt động lại."
        return 0
    fi

    write_log "ERROR" "Rollback hoàn tất nhưng dịch vụ vẫn chưa ổn định, cần kiểm tra ngay."
    return 1
}

do_deploy() {
    local stamp snap_dir
    stamp="$(date +%Y%m%d_%H%M%S)"
    snap_dir="${SNAP_ROOT}/snap_${stamp}"

    write_log "INFO" "Bắt đầu deploy (test -> reload -> rollback) từ ${SRC_DIR} tới ${LIVE_DIR}"
    if [[ ! -d "$SRC_DIR" ]]; then
        write_log "ERROR" "Thư mục nguồn không tồn tại: $SRC_DIR"
        return 1
    fi

    rsync -a --delete "${LIVE_DIR}/" "${snap_dir}/"
    ACTIVE_SNAP_DIR="$snap_dir"
    write_log "INFO" "Đã tạo snapshot dự phòng: $snap_dir"

    rsync -a --delete "${SRC_DIR}/" "${LIVE_DIR}/"
    if ! nginx -t; then
        write_log "ERROR" "Kiểm thử cấu hình Nginx (nginx -t) thất bại."
        rollback_snapshot "$snap_dir"
        ACTIVE_SNAP_DIR=""
        return 1
    fi

    if ! systemctl reload nginx; then
        write_log "ERROR" "Reload Nginx thất bại."
        rollback_snapshot "$snap_dir"
        ACTIVE_SNAP_DIR=""
        return 1
    fi

    if [[ -n "$APP_SERVICE" ]]; then
        if ! systemctl restart "$APP_SERVICE" || ! systemctl is-active --quiet "$APP_SERVICE"; then
            write_log "ERROR" "Dịch vụ ứng dụng (${APP_SERVICE}) lỗi sau deploy."
            rollback_snapshot "$snap_dir"
            ACTIVE_SNAP_DIR=""
            return 1
        fi
    fi

    ACTIVE_SNAP_DIR=""
    write_log "INFO" "Deploy thành công (test OK -> reload OK)."
}

do_backup() {
    if [[ -x "$TV4_BACKUP_BIN" ]]; then
        write_log "INFO" "Gọi script backup chuẩn của TV4: $TV4_BACKUP_BIN"
        "$TV4_BACKUP_BIN"
        return 0
    fi

    local ssh_opts=(-p "${SSH_PORT}" -o BatchMode=yes -o ConnectTimeout=10)
    if [[ -f /etc/labapp/.ssh/id_ed25519 ]]; then
        ssh_opts+=(-i /etc/labapp/.ssh/id_ed25519)
    fi

    write_log "WARN" "Chưa thấy script TV4 ($TV4_BACKUP_BIN), chạy rsync dự phòng thư mục web sang ${BKP_TARGET}"
    rsync -az --delete -e "ssh ${ssh_opts[*]}" "${LIVE_DIR}/" "${BKP_TARGET}/"
    write_log "INFO" "Hoàn tất đồng bộ dự phòng sang ${BKP_TARGET}."
}

do_restore() {
    if [[ -x "$TV4_RESTORE_BIN" ]]; then
        write_log "INFO" "Gọi script restore chuẩn của TV4: $TV4_RESTORE_BIN"
        "$TV4_RESTORE_BIN"
        return 0
    fi

    local latest_snap
    latest_snap="$(find "$SNAP_ROOT" -maxdepth 1 -mindepth 1 -type d -name 'snap_*' | sort | tail -n 1 || true)"
    write_log "WARN" "Chưa thấy script TV4 ($TV4_RESTORE_BIN), khôi phục từ snapshot gần nhất: ${latest_snap:-none}"
    rollback_snapshot "$latest_snap"
}

case "$MODE" in
    deploy)  do_deploy ;;
    backup)  do_backup ;;
    restore) do_restore ;;
    *)
        show_help >&2
        exit 1
        ;;
esac
