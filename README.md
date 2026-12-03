# Đồ án Thực hành: Hệ điều hành Linux & Ứng dụng

> **Môn học:** Hệ điều hành Linux & Ứng dụng (HCMUS — Khoa CNTT)
> **Giảng viên hướng dẫn:** ThS. Lê Hà Minh · ThS. Phan Quốc Kỳ

---

## 1. Hướng đồ án & Tổng quan hệ thống

Nhóm xây dựng hệ thống API quản lý danh mục chạy trên **2 máy ảo Ubuntu Server 22.04 LTS** theo kiến trúc phân tách máy dịch vụ và máy sao lưu:

```text
Trình duyệt / curl (HTTPS 443, HTTP 80 -> 301)
   └─▶ Nginx Reverse Proxy (TLS tự ký, 2 virtual host)
         ├─ app.lab.local    ─▶ Flask App (127.0.0.1:8000, systemd) ─▶ PostgreSQL (127.0.0.1:5432, appdb)
         └─ status.lab.local ─▶ Trang trạng thái tĩnh (/var/www/status.lab.local)
```

- **Hạ tầng triển khai:** **Google Cloud Platform (GCP)** (được giảng viên chấp thuận thay cho VirtualBox/VMware cục bộ). Khác biệt chính so với máy ảo cục bộ là mạng nội bộ chạy trên **VPC tùy chỉnh `lab-net`** (`10.10.0.0/24`), cấp IP public tĩnh cho từng VM và áp dụng **hai lớp tường lửa độc lập** (VPC Firewall ở tầng đám mây và UFW ở tầng hệ điều hành).
- **Gia cố bảo mật:** Tắt đăng nhập `root` qua SSH, chỉ xác thực bằng khóa ED25519, giới hạn `AllowUsers`, tắt `X11Forwarding`, chạy song song hai cổng SSH (`22` hằng ngày, `2222` dự phòng), `fail2ban` bảo vệ `22,2222` trên cả 2 VM, `auditd` giám sát `/etc/passwd` và `/etc/shadow`, kiểm tra định kỳ bằng Lynis (đạt **71/100**, **0 cảnh báo**).
- **Sao lưu & khôi phục:** Tự động dump CSDL `appdb` kết hợp nén thư mục `/srv/data` hằng ngày lúc `02:00` qua `systemd timer`, đồng bộ `rsync` qua SSH (giới hạn bằng forced-command wrapper) sang `lab-bkp:/srv/backup`, tự động xóa bản sao lưu quá 7 ngày.
- **Tự động hóa:** Bộ công cụ Bash (`/opt/ops-toolkit/`) gồm menu CLI tương tác, deploy tự động rollback khi lỗi, health-check theo ngưỡng kèm cảnh báo Telegram/msmtp, và xoay vòng nén log.

---

## 2. Sơ đồ máy ảo & Thông số hạ tầng

```text
                           Internet
               ┌──────────────┴──────────────┐
               │ 80/443 (Web)                │ 22, 2222 (SSH)
               ▼ 22, 2222 (SSH)              ▼
     ┌──────────────────────┐      ┌──────────────────────┐
     │       lab-web        │      │       lab-bkp        │
     │  Internal:10.10.0.10 │      │  Internal:10.10.0.20 │
     │  Public:34.126.146.150│      │  Public:34.87.119.173│
     ├──────────────────────┤      ├──────────────────────┤
     │ • VPC FW + UFW       │      │ • VPC FW + UFW       │
     │ • Nginx + fail2ban   │      │ • fail2ban + auditd  │
     │ • Flask (127.0.0.1)  │─────▶│ • user backup        │
     │ • Postgres(127.0.0.1)│rsync │   (forced-command)   │
     │ • /srv/data (10 GB)  │22/TCP│ • /srv/backup (10 GB)│
     └──────────────────────┘      └──────────────────────┘
                     VPC lab-net (10.10.0.0/24)
```


| Thông số                   | `lab-web` (VM1 — Dịch vụ)                           | `lab-bkp` (VM2 — Sao lưu)                              |
| ------------------------------ | -------------------------------------------------------- | ---------------------------------------------------------- |
| Cấu hình                   | `e2-small` (2 vCPU chia sẻ, 2 GB RAM, 1 GB swap)      | `e2-small` (2 vCPU chia sẻ, 2 GB RAM, 1 GB swap)        |
| Hệ điều hành             | Ubuntu 22.04.5 LTS (`asia-southeast1-b`)               | Ubuntu 22.04.5 LTS (`asia-southeast1-b`)                 |
| Ổ đĩa                     | Boot 10 GB + Data 10 GB (`/srv/data`, UUID + `nofail`) | Boot 10 GB + Data 10 GB (`/srv/backup`, UUID + `nofail`) |
| IP nội bộ / Public         | `10.10.0.10` / `34.126.146.150` (tĩnh)                | `10.10.0.20` / `34.87.119.173` (tĩnh)                   |
| Cổng mở ngoài (VPC + UFW) | `22/tcp`, `2222/tcp`, `80/tcp`, `443/tcp`              | `22/tcp`, `2222/tcp`                                     |
| Cổng chỉ nghe `127.0.0.1`  | `8000/tcp` (Flask), `5432/tcp` (PostgreSQL)            | Không mở dịch vụ ứng dụng                          |

---

## 3. Phân công thành viên


| Thành viên            | MSSV       | Vai trò                      | Phần đảm nhận                                                                                             | Thư mục                  |
| ------------------------- | ------------ | ------------------------------- | --------------------------------------------------------------------------------------------------------------- | ---------------------------- |
| **Nguyễn Minh Trọng** | `24120233` | Hạ tầng & Mạng             | VPC, 2 VM, ổ dữ liệu `fstab`, tài khoản `labadmin`, UFW, SSH hardening, `auditd`, Lynis                  | [`infra/`](infra/)         |
| **Bùi Trọng An**      | `24120252` | Reverse Proxy & Bảo mật Web | Nginx reverse proxy, 2 virtual host, TLS tự ký (OpenSSL), redirect 80→443, `fail2ban`                      | [`proxy/`](proxy/)         |
| **Nguyễn Tiến Đạt** | `24120283` | Ứng dụng & Systemd          | Flask REST API (`GET /`, `/health`, `/items`, `POST /items`), `app.service`, `EnvironmentFile`                | [`app/`](app/)             |
| **Nguyễn Quốc Bảo**  | `24120265` | CSDL & Sao lưu/Khôi phục   | PostgreSQL đặc quyền tối thiểu (`appdb`), `backup.sh`, `restore.sh`, forced-command SSH, `systemd timer` | [`db-backup/`](db-backup/) |
| **Lâm Đông Hải**    | `24120301` | Tự động hóa & Giám sát  | Menu CLI, `deploy.sh` (auto-rollback), `health-check.sh` + Telegram/msmtp, `log-rotate.sh`                    | [`tools/`](tools/)         |

---

## 4. Cấu trúc kho mã nguồn

```text
linux-final-project/
├── README.md                  # Tài liệu tổng quan và hướng dẫn tái tạo hệ thống
├── .shellcheckrc              # Cấu hình shellcheck (external-sources, source-path)
├── .gitignore                 # Loại trừ bí mật (.env, key, env.sh, *.pem)
├── infra/                     # Hạ tầng GCP, script cấu hình VM và file /etc mẫu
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
   sudo ./bootstrap.sh -u                       # timezone, /etc/hosts, swap 1 GB, lab-history.sh
   sudo ./mount-data.sh -m /srv/data            # trên lab-web (trên lab-bkp dùng -m /srv/backup)
   sudo ./add_user.sh -u <user> -f <key.pub>    # lặp cho 5 thành viên trên cả 2 VM
   sudo ./ufw-setup.sh -w                       # trên lab-web (trên lab-bkp bỏ cờ -w)
   sudo ./harden-ssh.sh -u "trong an dat bao hai"           # trên lab-bkp thêm backup@10.10.0.10
   sudo ./install-auditd.sh
   ```

   *(Chi tiết thêm xem tại [infra/README.md](infra/README.md).)*

### Bước 2 — Cài đặt PostgreSQL & Hệ thống Backup/Restore

1. **Trên `lab-web`**: cấu hình PostgreSQL chỉ nghe localhost (`listen_addresses = 'localhost'`, `pg_hba.conf` dùng `peer`/`scram-sha-256` cục bộ), khởi tạo CSDL `appdb` và role đặc quyền tối thiểu `appuser`:
   ```bash
   sudo cp db-backup/scripts/{setup_db.sh,backup.sh,restore.sh} /usr/local/bin/
   sudo chmod 755 /usr/local/bin/setup_db.sh
   sudo chmod 750 /usr/local/bin/{backup.sh,restore.sh}
   sudo /usr/local/bin/setup_db.sh -d appdb -u appuser -e /etc/labapp/db.env -o root:root
   ```

   Tạo cặp khóa SSH riêng cho backup tại `/etc/labapp/.ssh/id_ed25519` (`chmod 600`) để `lab-web` đồng bộ sang `lab-bkp`.
2. **Trên `lab-bkp`**: tạo user `backup`, cài wrapper chặn shell tương tác và chỉ cho phép `rsync`/liệt kê/xóa bản sao lưu cũ:
   ```bash
   sudo cp db-backup/scripts/backup-ssh-restriction.sh /usr/local/bin/
   sudo chmod 755 /usr/local/bin/backup-ssh-restriction.sh
   # Thêm public key vào /home/backup/.ssh/authorized_keys kèm prefix:
   # command="/usr/local/bin/backup-ssh-restriction.sh",no-port-forwarding,no-X11-forwarding,no-agent-forwarding,no-pty <pub-key>
   ```
3. **Kích hoạt lịch sao lưu tự động trên `lab-web`** (`02:00` hằng ngày):
   ```bash
   sudo cp db-backup/systemd/labapp-backup.* /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now labapp-backup.timer
   ```

### Bước 3 — Triển khai ứng dụng Flask & Systemd

Trên `lab-web`:

```bash
sudo useradd -r -s /usr/sbin/nologin appuser
sudo mkdir -p /opt/app /srv/app-release
sudo cp app/app.py app/requirements.txt /opt/app/
python3 -m venv /opt/app/venv
/opt/app/venv/bin/pip install -r /opt/app/requirements.txt

# Tạo /opt/app/.env (DB_HOST=127.0.0.1, DB_PORT=5432, DB_NAME=appdb, DB_USER=appuser, DB_PASSWORD=..., PORT=8000)
sudo chown appuser:appuser /opt/app/.env
sudo chmod 600 /opt/app/.env

sudo cp app/app.service /etc/systemd/system/app.service
sudo chmod 644 /etc/systemd/system/app.service
sudo systemctl daemon-reload
sudo systemctl enable --now app.service
```

### Bước 4 — Cấu hình Nginx Reverse Proxy, TLS tự ký & Fail2ban

1. **Sinh chứng chỉ TLS tự ký (OpenSSL kèm SAN)** trên `lab-web` (theo [proxy/openssl-cert.txt](proxy/openssl-cert.txt)):
   ```bash
   sudo openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
     -keyout /etc/ssl/private/lab-selfsigned.key \
     -out /etc/ssl/certs/lab-selfsigned.crt \
     -subj "/C=VN/ST=HCMC/O=HCMUS-Lab/CN=app.lab.local" \
     -addext "subjectAltName=DNS:app.lab.local,DNS:status.lab.local"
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
   sudo cp proxy/sshd.local /etc/fail2ban/jail.d/sshd.local
   sudo systemctl enable --now fail2ban
   ```

### Bước 5 — Cài đặt bộ công cụ vận hành Bash & Cron

Trên `lab-web`:

```bash
sudo mkdir -p /opt/ops-toolkit/logs /var/backups/ops-snapshots
sudo cp tools/{ops-menu.sh,deploy.sh,health-check.sh,log-rotate.sh} /opt/ops-toolkit/
sudo chmod 755 /opt/ops-toolkit/*.sh

# Cấu hình cảnh báo Telegram (hoặc msmtp qua cổng 587 vì GCP chặn outbound 25):
# Tạo /etc/ops-alert.env (chmod 600 root:root) với ALERT_CHANNEL=telegram, TG_BOT_TOKEN, TG_CHAT_ID
sudo cp tools/ops-toolkit /etc/cron.d/ops-toolkit
sudo chmod 644 /etc/cron.d/ops-toolkit
```

---

## 6. Kiểm chứng nhanh & ShellCheck

```bash
# Kiểm tra đầu-cuối HTTP -> HTTPS (301) và 2 vhost -> Flask -> PostgreSQL
curl -I -H "Host: app.lab.local" http://127.0.0.1/
curl -sk -H "Host: app.lab.local" https://127.0.0.1/items
curl -sk -H "Host: status.lab.local" https://127.0.0.1/

# Kiểm tra cổng lắng nghe (8000 và 5432 chỉ nghe 127.0.0.1), tường lửa & dịch vụ
sudo ss -tulpn
sudo ufw status verbose
systemctl is-active nginx fail2ban app.service postgresql auditd labapp-backup.timer
sudo fail2ban-client status sshd
sudo ausearch -if /var/log/audit/audit.log -ts recent -k shadow_access -i | tail -n 15
sudo /opt/ops-toolkit/health-check.sh

# Kiểm tra ShellCheck toàn bộ script Bash
shellcheck -x $(git ls-files '*.sh')
```
