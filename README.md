# Đồ án Thực hành: Hệ điều hành Linux & Ứng dụng

> **Môn học:** Hệ điều hành Linux & Ứng dụng (HCMUS — Khoa CNTT, lớp CQ2024/4)  
> **Giảng viên hướng dẫn:** ThS. Lê Hà Minh · ThS. Phan Quốc Kỳ

---

## 1. Hướng đồ án & Tổng quan hệ thống

Nhóm xây dựng **một hệ thống hợp nhất duy nhất** gồm đầy đủ **3 thành phần bắt buộc (Mục 3, 4, 5)** và **TLS/HTTPS (Mục 6)** trên **2 máy ảo Ubuntu Server 22.04 LTS** phân tách vai trò máy dịch vụ (`lab-web`) và máy sao lưu (`lab-bkp`):

```text
Trình duyệt / curl (HTTPS 443, HTTP 80 -> 301)
   └─▶ Nginx Reverse Proxy (TLS tự ký, 2 virtual host)
         ├─ app.lab.local    ─▶ Flask App (127.0.0.1:8000, systemd) ─▶ PostgreSQL (127.0.0.1:5432, appdb)
         └─ status.lab.local ─▶ Trang trạng thái tĩnh (/var/www/status.lab.local)
```

- **Thành phần 1 — Hạ tầng, Web & Bảo mật (Mục 3 & Mục 6):**
  - **Hạ tầng triển khai:** **Google Cloud Platform (GCP)** (được giảng viên chấp thuận thay cho VirtualBox/VMware cục bộ). Khác biệt chính so với máy ảo cục bộ là mạng nội bộ chạy trên **VPC tùy chỉnh `lab-net`** (`10.10.0.0/24`), cấp IP public tĩnh cho từng VM và áp dụng **hai lớp tường lửa độc lập** (VPC Firewall ở tầng đám mây và UFW mặc định chặn chiều vào ở tầng hệ điều hành).
  - **Reverse Proxy & TLS tự ký:** Nginx đứng trước ứng dụng Flask (`proxy_pass http://127.0.0.1:8000`), phục vụ 2 virtual host (`app.lab.local`, `status.lab.local`), chuyển hướng toàn bộ HTTP `80 → 443` (301) với chứng chỉ tự ký OpenSSL kèm SAN. Nhóm dùng chứng chỉ tự ký thay vì Let's Encrypt vì tên miền nội bộ `.lab.local` không công khai trên Internet nên không thể vượt qua thử thách xác thực ACME.
  - **Gia cố bảo mật:** Dùng 5 tài khoản quản trị non-root thuộc nhóm `labadmin` (`sudo`), tắt đăng nhập `root` qua SSH, chỉ xác thực bằng khóa ED25519 (`PasswordAuthentication no`), giới hạn `AllowUsers`, tắt `X11Forwarding`, chạy song song 2 cổng SSH (`22` hằng ngày, `2222` dự phòng), `fail2ban` bảo vệ `22,2222` trên cả 2 VM (`maxretry=3`, `findtime=10m`, `bantime=10m`), `auditd` giám sát `/etc/passwd` và `/etc/shadow`, kiểm toán Lynis đạt **71/100**, **0 cảnh báo** (đã khắc phục `ACCT-9630`, `PKGS-7370`, `PKGS-7394` cùng cập nhật kernel/gói bảo mật).
- **Thành phần 2 — Ứng dụng & Cơ sở dữ liệu (Mục 4):**
  - Ứng dụng Flask REST API có endpoint đọc (`GET /`, `/health`, `/items`) và ghi (`POST /items`), chạy như dịch vụ `systemd` (`app.service`, `User=appuser`, `Restart=on-failure`, log đẩy về `journald`), bí mật tách riêng trong `/opt/app/.env` (`chmod 600`).
  - PostgreSQL (`appdb`) tạo role đặc quyền tối thiểu `appuser`, chỉ lắng nghe trên `127.0.0.1:5432` (`pg_hba.conf` dùng `peer` / `scram-sha-256` cục bộ).
- **Thành phần 3 — Vận hành, Sao lưu & Tự động hóa (Mục 5):**
  - **Sao lưu & khôi phục:** Tự động `pg_dump` CSDL `appdb` + nén `/srv/data` hằng ngày lúc `02:00` qua `labapp-backup.timer` (`Persistent=true`), đồng bộ `rsync` qua SSH (khóa riêng + forced-command wrapper `backup-ssh-restriction.sh`) sang `lab-bkp:/srv/backup`, tự động xóa bản sao lưu quá 7 ngày và hỗ trợ khôi phục trực tiếp qua `restore.sh`.
  - **Bộ công cụ Bash (`/opt/ops-toolkit/`):** Menu CLI tương tác (`ops-menu.sh`), triển khai có kiểm thử & tự động rollback (`deploy.sh`), giám sát ngưỡng CPU/RAM/Disk/Port/Service kèm cảnh báo Telegram/msmtp (`health-check.sh`, cron mỗi 5 phút), xoay vòng & nén log lưu giữ 14 ngày (`log-rotate.sh`, cron `02:00` hằng ngày). Toàn bộ script dùng `set -Eeuo pipefail`/`set -euo pipefail`, `trap ERR/EXIT`, hỗ trợ `-h`/`--help` và vượt qua ShellCheck sạch.

---

## 2. Sơ đồ máy ảo & Thông số hạ tầng

```text
                            Internet
                ┌───────────────┴───────────────┐
                │ 80/443 (Web)                  │ 22, 2222 (SSH)
                ▼ 22, 2222 (SSH)                ▼
     ┌───────────────────────┐      ┌───────────────────────┐
     │        lab-web        │      │        lab-bkp        │
     │ Internal: 10.10.0.10  │      │ Internal: 10.10.0.20  │
     │ Public: 34.126.146.150│      │ Public: 34.87.119.173 │
     ├───────────────────────┤      ├───────────────────────┤
     │ • VPC FW + UFW        │      │ • VPC FW + UFW        │
     │ • Nginx + fail2ban    │      │ • fail2ban + auditd   │
     │ • Flask (127.0.0.1)   │─────▶│ • user backup         │
     │ • Postgres (127.0.0.1)│rsync │   (forced-command)    │
     │ • /srv/data (10 GB)   │22/TCP│ • /srv/backup (10 GB) │
     └───────────────────────┘      └───────────────────────┘
                       VPC lab-net (10.10.0.0/24)
```

| Thông số | `lab-web` (VM1 — Máy chủ dịch vụ) | `lab-bkp` (VM2 — Máy chủ sao lưu) |
|---|---|---|
| Cấu hình | `e2-small` (2 vCPU chia sẻ, 2 GB RAM, 1 GB swap) | `e2-small` (2 vCPU chia sẻ, 2 GB RAM, 1 GB swap) |
| Hệ điều hành & Kernel | Ubuntu 22.04.5 LTS (`6.8.0-1074-gcp`, `asia-southeast1-b`) | Ubuntu 22.04.5 LTS (`6.8.0-1074-gcp`, `asia-southeast1-b`) |
| Ổ đĩa bền vững (`fstab`) | Boot 10 GB + Data 10 GB (`/srv/data`, ext4, UUID + `nofail`) | Boot 10 GB + Data 10 GB (`/srv/backup`, ext4, UUID + `nofail`) |
| Mạng & IP (VPC `lab-net`) | Nội bộ `10.10.0.10` / Public `34.126.146.150` (tĩnh) | Nội bộ `10.10.0.20` / Public `34.87.119.173` (tĩnh) |
| Tài khoản quản trị / dịch vụ | 5 user nhóm `labadmin` (`sudo`); `appuser` (`nologin`) | 5 user nhóm `labadmin` (`sudo`); `backup` (chỉ từ `10.10.0.10`, forced-command) |
| Cổng mở ngoài (VPC + UFW) | `22/tcp`, `2222/tcp` (SSH quản trị/dự phòng), `80/tcp` (redirect), `443/tcp` (HTTPS) | `22/tcp`, `2222/tcp` (SSH quản trị/dự phòng & rsync nội bộ) |
| Cổng chỉ nghe `127.0.0.1` | `8000/tcp` (Flask), `5432/tcp` (PostgreSQL) | Không mở dịch vụ ứng dụng |

---

## 3. Bảng phân công thành viên

| Thành viên | MSSV | Vai trò | Thành phần (theo đề) | Phần đảm nhận | Thư mục |
|---|---|---|---|---|---|
| **Nguyễn Minh Trọng** | `24120233` | Hạ tầng & Mạng | TP 1 — Hạ tầng, Web & Bảo mật (Mục 3) | VPC, 2 VM, ổ dữ liệu `fstab`, tài khoản `labadmin`, UFW, SSH hardening, `auditd`, Lynis | [`infra/`](infra/) |
| **Bùi Trọng An** | `24120252` | Reverse Proxy & Bảo mật Web | TP 1 — Hạ tầng, Web & Bảo mật, TLS (Mục 3, 6) | Nginx reverse proxy, 2 virtual host, TLS tự ký (OpenSSL), redirect 80→443, `fail2ban` | [`proxy/`](proxy/) |
| **Nguyễn Tiến Đạt** | `24120283` | Ứng dụng & Systemd | TP 2 — Ứng dụng & CSDL (Mục 4) | Flask REST API (`GET /`, `/health`, `/items`, `POST /items`), `app.service`, `EnvironmentFile` | [`app/`](app/) |
| **Nguyễn Quốc Bảo** | `24120265` | CSDL & Sao lưu/Khôi phục | TP 2 & TP 3 — CSDL & Sao lưu/Khôi phục (Mục 4, 5) | PostgreSQL đặc quyền tối thiểu (`appdb`), `backup.sh`, `restore.sh`, forced-command SSH, `systemd timer` | [`db-backup/`](db-backup/) |
| **Lâm Đông Hải** | `24120301` | Tự động hóa & Giám sát | TP 3 — Vận hành & Tự động hóa (Mục 5) | Menu CLI (`ops-menu.sh`), `deploy.sh` (auto-rollback), `health-check.sh` + Telegram/msmtp, `log-rotate.sh`, cron | [`tools/`](tools/) |

---

## 4. Cấu trúc kho mã nguồn

```text
linux-final-project/
├── README.md                  # Tài liệu tổng quan và hướng dẫn tái tạo hệ thống
├── .shellcheckrc              # Cấu hình shellcheck (external-sources, source-path)
├── .gitignore                 # Loại trừ bí mật (.env, key, env.sh, *.pem)
├── infra/                     # Hạ tầng GCP, script cấu hình VM và file /etc mẫu
│   ├── README.md              # Hướng dẫn triển khai & cấu hình phần hạ tầng (TV1)
│   ├── gcp/                   # 01-network.sh, 02-vms.sh, 03-static-ip.sh, snapshot.sh, 99-teardown.sh
│   ├── lib/                   # common.sh, gcp.sh
│   └── vm/                    # scripts/ (bootstrap, mount-data, add_user, ufw, ssh, auditd) & etc/
├── proxy/                     # Cấu hình Nginx reverse proxy, 2 vhost, TLS tự ký & fail2ban
│   ├── app.lab.local          # Reverse proxy 80->443 -> 127.0.0.1:8000
│   ├── status.lab.local       # Virtual host tĩnh (/var/www/status.lab.local)
│   ├── index.html             # Nội dung trang tĩnh status.lab.local
│   ├── hardening.conf         # server_tokens off, X-Content-Type-Options, X-Frame-Options
│   ├── openssl-cert.txt       # Lệnh OpenSSL sinh chứng chỉ tự ký kèm SAN
│   └── sshd.local             # Jail fail2ban bảo vệ cổng 22,2222
├── app/                       # Ứng dụng Flask và unit systemd
│   ├── app.py                 # API đọc/ghi PostgreSQL
│   ├── requirements.txt       # Danh sách thư viện Python (Flask, psycopg2-binary)
│   └── app.service            # Unit systemd (User=appuser, Restart=on-failure, EnvironmentFile)
├── db-backup/                 # PostgreSQL, sao lưu/khôi phục & disaster recovery
│   ├── config/                # postgresql.conf, pg_hba.conf (chỉ nghe localhost)
│   ├── scripts/               # setup_db.sh, backup.sh, restore.sh, backup-ssh-restriction.sh
│   ├── systemd/               # labapp-backup.service, labapp-backup.timer (02:00 hằng ngày)
│   ├── docs/                  # RUNBOOK_DISASTER_RECOVERY.md
│   └── tests/                 # test_backup.sh, test_restore.sh, test_ssh_restriction.sh, test_final_hardening.sh
└── tools/                     # Bộ công cụ vận hành Bash
    ├── ops-menu.sh            # Menu CLI tương tác điều phối 5 tác vụ
    ├── deploy.sh              # Deploy + auto-rollback, tích hợp backup/restore
    ├── health-check.sh        # Giám sát CPU/RAM/Disk/Port/Service + cảnh báo Telegram/msmtp
    ├── log-rotate.sh          # Xoay vòng, nén .gz và dọn log quá 14 ngày
    └── ops-toolkit            # Cấu hình cron (/etc/cron.d/ops-toolkit)
```

---

## 5. Hướng dẫn tái tạo hệ thống

### Bước 1 — Dựng hạ tầng GCP & Gia cố OS

1. **Trên Cloud Shell** (tài khoản có quyền GCP):
   ```bash
   cd infra/gcp
   cp env.sh.example env.sh && nano env.sh   # điền PROJECT=<project-id>
   ./01-network.sh
   ./02-vms.sh
   ./03-static-ip.sh
   ```
2. **Trên từng VM** (`lab-web` và `lab-bkp`):
   ```bash
   cd infra/vm/scripts
   sudo ./bootstrap.sh -u                       # timezone Asia/Ho_Chi_Minh, /etc/hosts, swap 1 GB, lab-history.sh
   sudo ./mount-data.sh -m /srv/data            # trên lab-web (trên lab-bkp dùng -m /srv/backup)
   sudo ./add_user.sh -u <user> -f <key.pub>    # lặp cho 5 thành viên (trong, an, dat, bao, hai) trên cả 2 VM
   sudo ./ufw-setup.sh -w                       # trên lab-web (trên lab-bkp bỏ cờ -w)

   # Trên lab-bkp: tạo trước user dịch vụ backup để harden-ssh.sh kiểm tra tồn tại tài khoản
   # sudo useradd -m -s /bin/bash backup

   sudo ./harden-ssh.sh -u "trong an dat bao hai"                   # trên lab-web
   # sudo ./harden-ssh.sh -u "trong an dat bao hai backup@10.10.0.10"  # trên lab-bkp
   sudo ./install-auditd.sh
   ```

   *(Chi tiết thêm xem tại [infra/README.md](infra/README.md).)*

### Bước 2 — Cài đặt PostgreSQL & Hệ thống Backup/Restore

1. **Trên `lab-web`**: cài đặt PostgreSQL & `rsync`, áp dụng cấu hình chỉ nghe localhost (`db-backup/config/`), khởi tạo CSDL `appdb` và role đặc quyền tối thiểu `appuser`:
   ```bash
   sudo apt-get update && sudo apt-get install -y postgresql postgresql-client rsync
   sudo cp db-backup/config/{postgresql.conf,pg_hba.conf} /etc/postgresql/14/main/
   sudo chown postgres:postgres /etc/postgresql/14/main/{postgresql.conf,pg_hba.conf}
   sudo systemctl enable --now postgresql && sudo systemctl restart postgresql

   sudo mkdir -p /var/backups/labapp /var/log/labapp /etc/labapp/.ssh
   sudo chmod 700 /var/backups/labapp /etc/labapp/.ssh
   sudo cp db-backup/scripts/{setup_db.sh,backup.sh,restore.sh} /usr/local/bin/
   sudo chmod 755 /usr/local/bin/setup_db.sh
   sudo chmod 750 /usr/local/bin/{backup.sh,restore.sh}
   sudo /usr/local/bin/setup_db.sh -d appdb -u appuser -e /etc/labapp/db.env -o root:root

   # Sinh cặp khóa SSH riêng cho tác vụ sao lưu và tin cậy host key của lab-bkp
   sudo ssh-keygen -t ed25519 -N "" -f /etc/labapp/.ssh/id_ed25519
   sudo chmod 600 /etc/labapp/.ssh/id_ed25519
   sudo sh -c 'ssh-keyscan -H 10.10.0.20 >> /root/.ssh/known_hosts'
   ```
2. **Trên `lab-bkp`**: cài `rsync`, phân quyền `/srv/backup` cho user `backup`, cài wrapper chặn shell tương tác và chỉ cho phép `rsync`/liệt kê/xóa bản sao lưu cũ:
   ```bash
   sudo apt-get update && sudo apt-get install -y rsync
   id backup >/dev/null 2>&1 || sudo useradd -m -s /bin/bash backup
   sudo chown backup:backup /srv/backup && sudo chmod 750 /srv/backup
   sudo cp db-backup/scripts/backup-ssh-restriction.sh /usr/local/bin/
   sudo chmod 755 /usr/local/bin/backup-ssh-restriction.sh

   sudo install -d -m 700 -o backup -g backup /home/backup/.ssh
   # Thêm public key (/etc/labapp/.ssh/id_ed25519.pub từ lab-web) vào /home/backup/.ssh/authorized_keys (chmod 600, backup:backup):
   # command="/usr/local/bin/backup-ssh-restriction.sh",no-port-forwarding,no-X11-forwarding,no-agent-forwarding,no-pty <pub-key>
   ```
3. **Kích hoạt lịch sao lưu tự động trên `lab-web`** (`02:00` hằng ngày, retention 7 ngày):
   ```bash
   sudo cp db-backup/systemd/labapp-backup.* /etc/systemd/system/
   sudo chmod 644 /etc/systemd/system/labapp-backup.*
   sudo systemctl daemon-reload
   sudo systemctl enable --now labapp-backup.timer
   ```

   *(Chi tiết quy trình khôi phục xem tại [db-backup/docs/RUNBOOK_DISASTER_RECOVERY.md](db-backup/docs/RUNBOOK_DISASTER_RECOVERY.md).)*

### Bước 3 — Triển khai ứng dụng Flask & Systemd

Trên `lab-web`:

```bash
sudo apt-get install -y python3-venv python3-pip
sudo useradd -r -s /usr/sbin/nologin appuser
sudo mkdir -p /opt/app /srv/app-release
sudo cp app/app.py app/requirements.txt /opt/app/
sudo python3 -m venv /opt/app/venv
sudo /opt/app/venv/bin/pip install -r /opt/app/requirements.txt

# Tạo /opt/app/.env dùng đúng DB_PASSWORD đã sinh tại /etc/labapp/db.env ở Bước 2:
# DB_HOST=127.0.0.1, DB_PORT=5432, DB_NAME=appdb, DB_USER=appuser, DB_PASSWORD=<từ /etc/labapp/db.env>, PORT=8000
sudo chown -R appuser:appuser /opt/app
sudo chmod 600 /opt/app/.env

sudo cp app/app.service /etc/systemd/system/app.service
sudo chmod 644 /etc/systemd/system/app.service
sudo systemctl daemon-reload
sudo systemctl enable --now app.service
```

### Bước 4 — Cấu hình Nginx Reverse Proxy, TLS tự ký & Fail2ban

1. **Cài gói và sinh chứng chỉ TLS tự ký (OpenSSL kèm SAN)** trên `lab-web` (theo [proxy/openssl-cert.txt](proxy/openssl-cert.txt)):
   ```bash
   sudo apt-get install -y nginx openssl fail2ban
   sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
     -keyout /etc/ssl/private/lab-selfsigned.key \
     -out /etc/ssl/certs/lab-selfsigned.crt \
     -subj "/C=VN/ST=HCMC/O=HCMUS-Lab/CN=app.lab.local" \
     -addext "subjectAltName=DNS:app.lab.local,DNS:status.lab.local"
   sudo chmod 600 /etc/ssl/private/lab-selfsigned.key
   ```
2. **Cài đặt 2 virtual host và file hardening Nginx**:
   ```bash
   sudo mkdir -p /var/www/status.lab.local
   sudo cp proxy/index.html /var/www/status.lab.local/index.html
   sudo cp proxy/hardening.conf /etc/nginx/conf.d/hardening.conf
   sudo cp proxy/app.lab.local proxy/status.lab.local /etc/nginx/sites-available/
   sudo ln -sf /etc/nginx/sites-available/app.lab.local /etc/nginx/sites-enabled/
   sudo ln -sf /etc/nginx/sites-available/status.lab.local /etc/nginx/sites-enabled/
   sudo rm -f /etc/nginx/sites-enabled/default
   sudo nginx -t && sudo systemctl enable --now nginx
   ```
3. **Bật `fail2ban` trên cả 2 VM** (bảo vệ đồng thời cổng `22` và `2222`):
   ```bash
   sudo apt-get install -y fail2ban
   sudo cp proxy/sshd.local /etc/fail2ban/jail.d/sshd.local
   # Bổ sung IP nội bộ của VM còn lại vào dòng ignoreip để tránh tự chặn kết nối nội bộ/rsync:
   # - Trên lab-web: ignoreip = 127.0.0.1/8 10.10.0.20
   # - Trên lab-bkp: ignoreip = 127.0.0.1/8 10.10.0.10
   sudo systemctl enable --now fail2ban
   ```

### Bước 5 — Cài đặt bộ công cụ vận hành Bash & Cron

Trên `lab-web`:

```bash
sudo mkdir -p /opt/ops-toolkit/logs /var/backups/ops-snapshots
sudo cp tools/{ops-menu.sh,deploy.sh,health-check.sh,log-rotate.sh} /opt/ops-toolkit/
sudo chmod 755 /opt/ops-toolkit/*.sh

# Cấu hình cảnh báo Telegram (hoặc cài thêm msmtp dùng SMTP cổng 587 vì GCP chặn outbound 25):
# Tạo /etc/ops-alert.env (chmod 600, root:root) với:
#   ALERT_CHANNEL=telegram, TG_BOT_TOKEN=<token>, TG_CHAT_ID=<chat_id>
#   (hoặc ALERT_CHANNEL=msmtp, ALERT_EMAIL_TO=<email>)
sudo cp tools/ops-toolkit /etc/cron.d/ops-toolkit
sudo chmod 644 /etc/cron.d/ops-toolkit

# Mở menu CLI tương tác vận hành (Deploy / Backup / Restore / Health-check / Log-rotate):
sudo /opt/ops-toolkit/ops-menu.sh
```

---

## 6. Kiểm chứng nhanh & ShellCheck

```bash
# 1. Kiểm tra đầu-cuối HTTP -> HTTPS (301), 2 virtual host và endpoint đọc/ghi qua Flask -> PostgreSQL
curl -I -H "Host: app.lab.local" http://127.0.0.1/
curl -sk -H "Host: app.lab.local" https://127.0.0.1/items
curl -sk -X POST -H "Host: app.lab.local" -H "Content-Type: application/json" \
  -d '{"name":"Kiem tra dau-cuoi"}' https://127.0.0.1/items
curl -sk -H "Host: status.lab.local" https://127.0.0.1/

# 2. Kiểm tra cổng lắng nghe (8000 và 5432 chỉ nghe 127.0.0.1), tường lửa, dịch vụ & bảo mật
sudo ss -tulpn
sudo ufw status verbose
systemctl is-active nginx fail2ban app.service postgresql auditd labapp-backup.timer
systemctl list-timers --all | grep labapp-backup
sudo fail2ban-client status sshd
sudo auditctl -l
sudo ausearch -if /var/log/audit/audit.log -ts recent -k shadow_access -i | tail -n 15

# 3. Kiểm tra sao lưu & giám sát tự động
sudo /usr/local/bin/backup.sh -n
sudo /opt/ops-toolkit/health-check.sh

# 4. Kiểm tra ShellCheck toàn bộ script Bash
shellcheck -x $(git ls-files '*.sh')
```
