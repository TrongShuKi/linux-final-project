# db-backup/ (TV4: Bảo)

Phân hệ quản trị PostgreSQL (`appdb` / `appuser`), sao lưu 3-2-1 rút gọn, khôi phục thảm họa (DR) và tự động hóa bằng `systemd timer` trên hạ tầng GCP (`lab-web` ↔ `lab-bkp`).

## Cấu trúc thư mục

```text
db-backup/
├── config/
│   ├── postgresql.conf                 # Cấu hình PostgreSQL active trên VM1 (listen_addresses='localhost', port=5432, ssl=on)
│   └── pg_hba.conf                     # Rule xác thực local-only (peer + scram-sha-256 cho 127.0.0.1/32 & ::1/128)
├── scripts/
│   ├── setup_db.sh                     # Khởi tạo DB & role đặc quyền tối thiểu, sinh /etc/labapp/db.env (chmod 600)
│   ├── backup.sh                       # Sao lưu pg_dump + /srv/data, kiểm tra đĩa, rsync sang lab-bkp & retention 7 ngày
│   ├── restore.sh                      # Khôi phục từ local archive hoặc tự động kéo bản mới nhất từ lab-bkp
│   └── backup-ssh-restriction.sh       # SSH forced-command wrapper trên lab-bkp (chặn shell & RCE)
├── systemd/
│   ├── labapp-backup.service           # Service unit thực thi /usr/local/bin/backup.sh
│   ├── labapp-backup.timer             # Timer chạy hàng ngày lúc 02:00 (Persistent=true)
│   └── README.md                       # Hướng dẫn cài đặt và kiểm tra systemd timer
├── docs/
│   └── RUNBOOK_DISASTER_RECOVERY.md    # Sổ tay vận hành, kịch bản DR 1 & 2, bằng chứng nghiệm thu và Q&A
└── tests/
    ├── test_backup.sh                  # Unit test cho backup.sh
    ├── test_restore.sh                 # Unit test cho restore.sh
    ├── test_ssh_restriction.sh         # Unit test cho backup-ssh-restriction.sh
    └── test_final_hardening.sh         # Kiểm chứng hardening cuối kỳ (ShellCheck, systemd, PostgreSQL config, docs)
```
