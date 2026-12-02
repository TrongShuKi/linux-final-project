#!/usr/bin/env bash
set -Eeuo pipefail

cleanup_on_exit() {
  local exit_code=$?
  if [[ $exit_code -ne 0 && $exit_code -ne 2 ]]; then
    echo "[ERROR] $(date '+%F %T') - Script ${0##*/} dừng bất thường (mã lỗi: $exit_code)" >&2
  fi
}
trap cleanup_on_exit EXIT

MODE="${1:-deploy}"
SRC_DIR="${SRC_DIR:-/srv/app-release}"
LIVE_DIR="${LIVE_DIR:-/opt/app}"
SNAP_ROOT="${SNAP_ROOT:-/var/backups/ops-snapshots}"
BKP_TARGET="${BKP_TARGET:-10.10.0.20:/srv/backups/lab-web}"
SSH_PORT="${SSH_PORT:-22}"
APP_SERVICE="${APP_SERVICE:-app.service}"
TV4_BACKUP_BIN="${TV4_BACKUP_BIN:-/usr/local/bin/backup.sh}"
TV4_RESTORE_BIN="${TV4_RESTORE_BIN:-/usr/local/bin/restore.sh}"
LOG_FILE="${LOG_FILE:-/opt/ops-toolkit/logs/deploy.log}"

mkdir -p "$(dirname "$LOG_FILE")" "$SNAP_ROOT" "$LIVE_DIR"

write_log() {
    local level="$1"
    shift
    printf '%s [%s] %s\n' "$(date '+%y-%m-%d %H:%M:%S')" "$level" "$*"| tee -a "$LOG_FILE"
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
    local snap_dir="$1"
    write_log "WARN" "Kích hoạt rollback từ snapshot: $snap_dir"
    if [[ ! -d "$snap_dir" ]]; then
        write_log "ERROR" "Không tìm thấy thư mợc snapshot: $snap_dir"
        return 1
    fi

    rsync -a --delete "${snap_dir}/" "${LIVE_DIR}/"
    if run_service_check; then
        write_log "INFO" "Rollback thành công và dịch vụ đã hoạt động lại."
        return 0
    fi

    write_log "ERROR" "Rollback hoàn tất nhưng dịch vụ vẫl chưa oổn định, cần khểm tra ngay."
    return 1
}

do_deploy() {
    local stamp snap_dir
    stamp="$(date +%Y%m%d_%H%M%S)"
    snap_dir="${SNAP_ROOT}/snap_${stamp}"

    write_log "INFO" "Bắt đầu deploy (test -> reload -> rollback) từ ${SRC_DIR} tới ${LIVE_DIR}"
    if [[ ! -d "$SRC_DIR" ]]; then
        write_log "ERROR" "Thư mợc nguồn không tồn tại: $SRC_DIR"
        return 1
    fi

    rsync -a --delete "${LIVE_DIR}/" "${snap_dir}/"
    write_log "INFO" "Đã tạo snapshot dự phòng: $snap_dir"

    rsync -a --delete "${SRC_DIR}/" "${LIVE_DIR}/"
    if ! nginx -t; then
        write_log "ERROR" "Kiểm thử cấu hǬnh Nginx (nginx -t) thất bại."
        rollback_snapshot "$snap_dir"
        return 1
    fi

    if ! systemctl reload nginx; then
        write_log "ERROR" "Reload Nginx thất bại."
        rollback_snapshot "$snap_dir"
        return 1
    fi

    if [[ -n "$APP_SERVICE" ]]; then
        if ! systemctl restart "$APP_SERVICE" || ! systemctl is-active --quiet "$APP_SERVICE"; then
            write_log "ERROR" "Dịch vụ ứng dụng (${APP_SERVICE}) lỗi sau deploy."
            rollback_snapshot "$snap_dir"
            return 1
        fi
    fi

    write_log "INFO" "Deploy thành công (test OK -> reload OK)."
}

do_backup() {
    if [[ -x "$TV4_BACKUP_BIN" ]]; then
        write_log "INFO" "Gọi script backup chuẩn của TV4: $TV4_BACKUP_BIN"
        "$TV4_BACKUP_BIN"
        return 0
    fi

    write_log "WARN" "Chưa thấy script TV4 ($TV4_BACKUP_BIN), chạy rsync dự phòng thư mục web sang ${BKP_TARGET}"
    rsync -az --delete -e "ssh -p ${SSH_PORT} -o BatchMode=yes -o ConnectTimeout=10" "${LIVE_DIR}/" "${BKP_TARGET}/"
    write_log "INFO" "Hoàn tất đồng bộ dự phòng sang ${BKP_TARGET}."
}

do_restore() {
    if [[ -x "$TV4_RESTORE_BIN" ]]; then
        write_log "INFO" "Gọi script restore chudẩn của TV4: $TV4_RESTORE_BIN"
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
        echo "Cách dùng: $0 {deploy|backup|restore}"
        exit 1
        ;;
esac
