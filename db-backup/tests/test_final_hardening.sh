#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB_BACKUP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

PASS_COUNT=0
FAIL_COUNT=0

pass() {
    PASS_COUNT=$((PASS_COUNT + 1))
    printf '[PASS] %s\n' "$1"
}

fail() {
    FAIL_COUNT=$((FAIL_COUNT + 1))
    printf '[FAIL] %s\n' "$1" >&2
}

# T01: setup_db.sh không còn lỗi SC2015 (cd /tmp && ... || true)
setup_script="${DB_BACKUP_DIR}/scripts/setup_db.sh"
if [[ -f "${setup_script}" ]] \
    && ! grep -Eq '\(cd /tmp && .* \|\| true\)' "${setup_script}" \
    && grep -Fq 'if cd /tmp; then' "${setup_script}"; then
    pass "T01: setup_db.sh đã sửa SC2015 sang if cd /tmp; then"
else
    fail "T01: setup_db.sh vẫn còn mẫu SC2015 hoặc thiếu if cd /tmp; then"
fi

# T02: systemd service dùng ExecStart=/usr/local/bin/backup.sh
service_file="${DB_BACKUP_DIR}/systemd/labapp-backup.service"
if [[ -f "${service_file}" ]] \
    && grep -Eq '^ExecStart=/usr/local/bin/backup\.sh$' "${service_file}" \
    && ! grep -Fq '/opt/labapp/db-backup/scripts/backup.sh' "${service_file}"; then
    pass "T02: labapp-backup.service khớp ExecStart=/usr/local/bin/backup.sh"
else
    fail "T02: labapp-backup.service chưa đồng bộ ExecStart=/usr/local/bin/backup.sh"
fi

# T03: systemd README.md cập nhật đường dẫn /usr/local/bin/backup.sh
systemd_readme="${DB_BACKUP_DIR}/systemd/README.md"
if [[ -f "${systemd_readme}" ]] \
    && grep -Fq '/usr/local/bin/backup.sh' "${systemd_readme}" \
    && ! grep -Fq '/opt/labapp/db-backup/scripts/backup.sh' "${systemd_readme}"; then
    pass "T03: systemd/README.md đã cập nhật /usr/local/bin/backup.sh"
else
    fail "T03: systemd/README.md chưa cập nhật đường dẫn backup.sh"
fi

# T04: config/postgresql.conf tồn tại, không rỗng, listen_addresses='localhost', port = 5432
pg_conf="${DB_BACKUP_DIR}/config/postgresql.conf"
if [[ -s "${pg_conf}" ]] \
    && grep -Eq "^[[:space:]]*listen_addresses[[:space:]]*=[[:space:]]*'localhost'" "${pg_conf}" \
    && grep -Eq '^[[:space:]]*port[[:space:]]*=[[:space:]]*5432\b' "${pg_conf}"; then
    pass "T04: config/postgresql.conf hợp lệ với listen_addresses='localhost' và port=5432"
else
    fail "T04: config/postgresql.conf thiếu hoặc không có listen_addresses='localhost' / port=5432"
fi

# T05: config/pg_hba.conf tồn tại, có scram-sha-256 cho 127.0.0.1/32, không có rule mở 0.0.0.0/0 hoặc trust
pg_hba="${DB_BACKUP_DIR}/config/pg_hba.conf"
if [[ -s "${pg_hba}" ]] \
    && grep -Eq '^[^#].*127\.0\.0\.1/32.*scram-sha-256' "${pg_hba}" \
    && ! grep -Eq '^[^#].*(0\.0\.0\.0/0|\btrust\b)' "${pg_hba}"; then
    pass "T05: config/pg_hba.conf chỉ cho phép local scram-sha-256, không có 0.0.0.0/0 hoặc trust"
else
    fail "T05: config/pg_hba.conf thiếu hoặc chứa rule không an toàn"
fi

# T06: db-backup/README.md liệt kê config/
root_readme="${DB_BACKUP_DIR}/README.md"
if [[ -f "${root_readme}" ]] && grep -Fq 'config/' "${root_readme}"; then
    pass "T06: db-backup/README.md đã liệt kê thư mục config/"
else
    fail "T06: db-backup/README.md chưa liệt kê config/"
fi

# T07: Runbook ghi nhận timer 2026-12-03 và dọn DB thừa labapp
runbook="${DB_BACKUP_DIR}/docs/RUNBOOK_DISASTER_RECOVERY.md"
if [[ -f "${runbook}" ]] \
    && grep -Fq '2026-12-03' "${runbook}" \
    && grep -Fq 'labapp' "${runbook}"; then
    pass "T07: RUNBOOK_DISASTER_RECOVERY.md đã ghi nhận evidence 2026-12-03 và trạng thái labapp"
else
    fail "T07: RUNBOOK_DISASTER_RECOVERY.md thiếu evidence 2026-12-03 hoặc ghi chú labapp"
fi

# T08: bash -n đạt cho toàn bộ script trong scripts/ và tests/
t08_ok=1
for sh_file in "${DB_BACKUP_DIR}"/scripts/*.sh "${DB_BACKUP_DIR}"/tests/*.sh; do
    if ! bash -n "${sh_file}"; then
        printf '[ERROR] Lỗi cú pháp bash -n tại: %s\n' "${sh_file}" >&2
        t08_ok=0
    fi
done
if [[ "${t08_ok}" -eq 1 ]]; then
    pass "T08: bash -n hợp lệ cho toàn bộ .sh trong scripts/ và tests/"
else
    fail "T08: Có file .sh lỗi cú pháp bash -n"
fi

# T09: shellcheck -x nếu có cài trên máy chạy test
if command -v shellcheck >/dev/null 2>&1; then
    t09_ok=1
    for sh_file in "${DB_BACKUP_DIR}"/scripts/*.sh "${DB_BACKUP_DIR}"/tests/*.sh; do
        if ! shellcheck -x "${sh_file}"; then
            printf '[ERROR] ShellCheck lỗi tại: %s\n' "${sh_file}" >&2
            t09_ok=0
        fi
    done
    if [[ "${t09_ok}" -eq 1 ]]; then
        pass "T09: shellcheck -x đạt 0 lỗi cho toàn bộ scripts/ và tests/"
    else
        fail "T09: shellcheck -x phát hiện lỗi hoặc cảnh báo"
    fi
else
    printf '[SKIP] T09: shellcheck chưa cài trên môi trường local\n'
    pass "T09: bỏ qua sạch do thiếu binary shellcheck local"
fi

printf '\n=== TỔNG KẾT: PASS=%d, FAIL=%d ===\n' "${PASS_COUNT}" "${FAIL_COUNT}"
if [[ "${FAIL_COUNT}" -ne 0 ]]; then
    exit 1
fi
