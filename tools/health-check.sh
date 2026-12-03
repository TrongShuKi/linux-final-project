#!/usr/bin/env bash
set -Eeuo pipefail

LAST_ERR_LINE=""
LAST_ERR_CMD=""

show_help() {
    cat <<'USAGE'
Cách dùng: health-check.sh [--help]

Kiểm tra tình trạng hệ thống trên lab-web:
  - Tài nguyên: CPU load (1m), RAM usage (%), Disk usage trên / và /srv/data (%)
  - Cổng mạng TCP: 22, 2222, 80, 443, 5432, 8000
  - Dịch vụ systemd: nginx, fail2ban, postgresql, auditd, app.service
  - Mã thoát: 0 (bình thường), 2 (phát hiện cảnh báo & gửi Telegram/msmtp), 1 (lỗi thực thi)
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

CPU_WARN_LOAD="${CPU_WARN_LOAD:-2.00}"
MEM_WARN_PCT="${MEM_WARN_PCT:-85}"
DISK_WARN_PCT="${DISK_WARN_PCT:-80}"
DATA_MOUNT="${DATA_MOUNT:-/srv/data}"
SSH_PORT="${SSH_PORT:-22}"
PORTS_CHECK="${PORTS_CHECK:-${SSH_PORT} 2222 80 443 5432 8000}"
SERVICES_CHECK="${SERVICES_CHECK:-nginx fail2ban postgresql auditd}"
APP_SERVICE="${APP_SERVICE:-app.service}"
ALERT_LOG="${ALERT_LOG:-/opt/ops-toolkit/logs/alerts.log}"

mkdir -p "$(dirname "$ALERT_LOG")"

alert_count=0

emit_alert() {
    local msg="$1"
    alert_count=$((alert_count + 1))
    printf '[ALERT] %s - %s\n' "$(date '+%y-%m-%d %H:%M:%S')" "$msg" | tee -a "$ALERT_LOG"
}

echo "=== HEALTH CHECK ($(hostname)) - $(date '+%y-%m-%d %H:%M:%S') ==="

read -r load_1m load_5m load_15m _ < /proc/loadavg
echo "CPU Load (1m/5m/15m): ${load_1m}, ${load_5m}, ${load_15m} (Ngưỡng 1m cảnh báo: ${CPU_WARN_LOAD})"
if awk -v l1="$load_1m" -v thr="$CPU_WARN_LOAD" 'BEGIN { exit !(l1 >= thr) }'; then
    emit_alert "CPU load 1m đạt ${load_1m} (>= ${CPU_WARN_LOAD})"
fi

mem_pct="$(awk '/MemTotal:/ {t=$2} /MemAvailable:/ {a=$2} END { if (t>0) printf "%.0f", ((t-a)/t)*100; else print 0 }' /proc/meminfo)"
echo "RAM Usage: ${mem_pct}% (Ngưỡng cảnh báo: ${MEM_WARN_PCT}%)"
if (( mem_pct >= MEM_WARN_PCT )); then
    emit_alert "RAM usage đạt ${mem_pct}% (>= ${MEM_WARN_PCT}%)"
fi

disk_pct="$(df -P / | awk 'NR==2 { gsub(/%/,"",$5); print $5 }')"
echo "Disk Usage (/): ${disk_pct}% (Ngưỡng cảnh báo: ${DISK_WARN_PCT}%)"
if (( disk_pct >= DISK_WARN_PCT )); then
    emit_alert "Disk (/) đạt ${disk_pct}% (>= ${DISK_WARN_PCT}%)"
fi

if mountpoint -q "$DATA_MOUNT"; then
    data_pct="$(df -P "$DATA_MOUNT" | awk 'NR==2 { gsub(/%/,"",$5); print $5 }')"
    echo "Disk Usage (${DATA_MOUNT}): ${data_pct}% (Ngưỡng cảnh báo: ${DISK_WARN_PCT}%)"
    if (( data_pct >= DISK_WARN_PCT )); then
        emit_alert "Disk (${DATA_MOUNT}) đạt ${data_pct}% (>= ${DISK_WARN_PCT}%)"
    fi
else
    echo "Disk Usage (${DATA_MOUNT}): NOT MOUNTED"
    emit_alert "Phân vùng dữ liệu ${DATA_MOUNT} chưa được gắn (mount)"
fi

for port in $PORTS_CHECK; do
    if ss -tln "( sport = :${port} )" | grep -q ":${port}"; then
        echo "Port ${port}: LISTENING"
    else
        echo "Port ${port}: NOT LISTENING"
        emit_alert "Cổng TCP ${port} không lắng nghe"
    fi
done

all_services="$SERVICES_CHECK"
if [[ -n "$APP_SERVICE" ]]; then
    all_services="${all_services} ${APP_SERVICE}"
fi

for svc in $all_services; do
    if systemctl is-active --quiet "$svc"; then
        echo "Service ${svc}: active"
    else
        echo "Service ${svc}: inactive"
        emit_alert "Dịch vụ ${svc} không ở trạng thái active"
    fi
done

if (( alert_count > 0 )); then
    echo "Kết quả: CÓ ${alert_count} CẢNH BÁO (chi tiết tại ${ALERT_LOG})"
    if [[ -f /etc/ops-alert.env ]]; then
        # shellcheck source=/dev/null
        source /etc/ops-alert.env
    fi

    if [[ "${ALERT_CHANNEL:-}" == "telegram" && -n "${TG_BOT_TOKEN:-}" && -n "${TG_CHAT_ID:-}" ]]; then
        LATEST_ALERTS="$(tail -n 5 "$ALERT_LOG")"
        curl -fsS -m 10 -X POST "https://api.telegram.org/bot${TG_BOT_TOKEN}/sendMessage" \
            -d chat_id="${TG_CHAT_ID}" \
            --data-urlencode "text=[ALERT - lab-web] $(date '+%F %T')
${LATEST_ALERTS}" >/dev/null || echo "[WARN] Gửi Telegram thất bại" >&2
    elif [[ "${ALERT_CHANNEL:-}" == "msmtp" ]] && command -v msmtp >/dev/null 2>&1 && [[ -n "${ALERT_EMAIL_TO:-}" ]]; then
        LATEST_ALERTS="$(tail -n 5 "$ALERT_LOG")"
        printf "Subject: [ALERT - lab-web] Cảnh báo hệ thống %s\n\nChi tiết sự cố:\n%s\n" \
            "$(date '+%F %T')" "${LATEST_ALERTS}" | msmtp "${ALERT_EMAIL_TO}" || echo "[WARN] Gửi mail thất bại" >&2
    fi
    exit 2
fi

echo "Kết quả: OK (không có cảnh báo)"
exit 0
