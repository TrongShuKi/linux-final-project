# infra/: Hạ tầng, mạng, SSH, firewall, auditd (TV1)

> Đã kiểm tra hai VM ngày 01/12/2026. Xem kết quả theo từng hạng mục trong [checklist TV1](../TV1_MASTER.md).

## Cấu trúc

```
infra/
├── lib/
│   ├── common.sh          log, die, trap ERR/EXIT, dry-run, require_root
│   └── gcp.sh             load env.sh, gcloud_exists
├── gcp/                   chạy ở Cloud Shell / máy có gcloud
│   ├── env.sh.example     copy thành env.sh rồi sửa PROJECT
│   ├── 01-network.sh      VPC, subnet, firewall VPC (22, 2222, 80, 443)
│   ├── 02-vms.sh          2 VM e2-small + ổ data
│   ├── 03-static-ip.sh    "nâng" IP hiện tại thành IP tĩnh
│   ├── snapshot.sh        snapshot 4 disk với một nhãn
│   └── 99-teardown.sh     XÓA tất cả (sau khi nộp bài)
├── vm/
│   ├── scripts/           chạy TRÊN VM bằng sudo
│   │   ├── bootstrap.sh       timezone, hosts, swap, lịch sử lệnh
│   │   ├── mount-data.sh      ổ data + fstab (UUID, nofail)
│   │   ├── add_user.sh        user + public key + nhóm labadmin
│   │   ├── ufw-setup.sh       UFW deny incoming, mở 22/2222 (+80/443)
│   │   ├── harden-ssh.sh      cài 99-hardening.conf có chống tự khóa
│   │   └── install-auditd.sh  auditd + luật passwd/shadow
│   └── etc/                   file cấu hình thật (phản chiếu đường dẫn /etc)
│       ├── ssh/sshd_config.d/99-hardening.conf
│       ├── audit/rules.d/lab.rules
│       ├── audit/optional/lab-rootcmds.rules
│       ├── sudoers.d/90-labadmin
│       └── profile.d/lab-history.sh
└── evidence/              ảnh chụp bằng chứng cho báo cáo (xem README trong đó)
```

## Thứ tự chạy

**Trong Cloud Shell** (đã `git clone` repo):

```bash
cd infra/gcp
cp env.sh.example env.sh && nano env.sh      # sửa PROJECT
./01-network.sh -n && ./01-network.sh        # -n là chạy thử
./02-vms.sh
./03-static-ip.sh
```

**Trên từng VM** (SSH vào, clone repo, `cd infra/vm/scripts`):

```bash
sudo ./bootstrap.sh -u                       # cả 2 VM
sudo ./mount-data.sh -m /srv/data            # lab-web  (VM2 dùng -m /srv/backup)
sudo ./add_user.sh -u trong -f ~/trong.pub   # lặp cho từng người, cả 2 VM
sudo ./ufw-setup.sh -w                       # lab-web (có -w); VM2 bỏ -w
sudo bash harden-ssh.sh -u "trong an dat bao hai"  # chỉ trên lab-web
# Trên lab-bkp dùng lệnh bên dưới thay cho lệnh lab-web
# sudo bash harden-ssh.sh -u "trong an dat bao hai backup@10.10.0.10"
sudo ./install-auditd.sh
```

Chụp snapshot trước `harden-ssh.sh`: `./snapshot.sh -l truoc-ssh` (chạy ở Cloud Shell).

## Lưu ý

- `AllowUsers` chỉ lọc theo tên user, không phụ thuộc IP.
- Cổng 2222 dùng chung cấu hình sshd với cổng 22. Chỉ cần mở ở VPC, UFW và thêm vào `port` của fail2ban (`port = 22,2222`, việc của TV2).
- Mọi script có `-h`, `set -Eeuo pipefail`, trap ERR/EXIT, log rõ ràng.
- Cổng 22 mở cho mọi IP vì IP team không cố định: bảo vệ bằng khóa + AllowUsers + fail2ban.

## Tổng quan và bảo mật cho báo cáo TV1

Hai VM Ubuntu 22.04.5 dùng subnet riêng `10.10.0.0/24` của Google Cloud. Nhóm chọn GCP để các thành viên cùng truy cập hai máy từ xa. Tường lửa VPC lọc lưu lượng trước khi đến máy, UFW tiếp tục lọc tại từng VM. Sơ đồ kết nối nằm trong README ở gốc repo.

| Máy | Đường truy cập | Dữ liệu bền vững |
|---|---|---|
| lab-web · 10.10.0.10 | HTTP/HTTPS trên 80/443 cho hai vhost. SSH quản trị trên 22. | /srv/data, ext4, UUID trong fstab |
| lab-bkp · 10.10.0.20 | SSH quản trị và rsync nội bộ từ lab-web. | /srv/backup, ext4, UUID trong fstab |

UFW dùng mặc định deny incoming và allow outgoing. Hai máy có rule 22/2222, riêng lab-web cho phép thêm 80/443. Ngày 02/12 đã xác minh sshd lắng nghe và cho đăng nhập qua cả 22/2222 trên hai VM. Dùng UUID để nhận đúng ổ kể cả khi tên thiết bị đổi. Tùy chọn nofail cho phép máy khởi động khi ổ phụ gặp lỗi, nên cần kiểm tra mount trước khi ghi backup.

Mỗi thành viên có khóa và tài khoản riêng trong labadmin. sudo ghi hoạt động quản trị theo tài khoản. Cấu hình NOPASSWD giúp vận hành bằng khóa; nếu khóa bị lộ, kẻ giữ khóa có thể đạt quyền root. Tài khoản backup trên máy nhận dùng khóa dịch vụ và forced command. Ngày 01/12 đã chuyển file thử từ web sang bkp qua IP nội bộ, so SHA-256 hai đầu và dọn file thử.

### Trạng thái và thiết kế SSH

Lần lấy cấu hình ngày 01/12 cho thấy cả hai máy chấp nhận public key, tắt xác thực bằng mật khẩu, còn cho phép root dùng khóa và chỉ nghe cổng 22. Ngày 02/12, sau bốn snapshot READY, đã áp dụng và kiểm thử các thiết lập dưới đây. [Minh chứng SSH và rsync](evidence/2026-12-02/).

| Thiết lập đã áp dụng | Lý do |
|---|---|
| Port 22 và 2222 | Duy trì đường quản trị hằng ngày và thêm cổng dự phòng. Hai cổng cùng phụ thuộc khóa, allowlist và luật firewall. |
| PermitRootLogin no | Quản trị viên đăng nhập tài khoản cá nhân rồi dùng sudo, giữ được danh tính người thao tác. |
| PubkeyAuthentication yes, PasswordAuthentication no | Xác thực bằng khóa của thành viên, loại bỏ đăng nhập bằng mật khẩu. |
| AllowUsers | Giới hạn cho 5 thành viên. Riêng lab-bkp thêm backup@10.10.0.10 để duy trì sao lưu từ máy web. |
| MaxAuthTries 3, LoginGraceTime 30 | Giới hạn lượt xác thực trong một kết nối và thời gian chờ xác thực. |

### auditd và minh chứng

Hai máy nạp luật theo dõi đọc, ghi và đổi thuộc tính trên /etc/passwd và /etc/shadow. Trong log thử nghiệm, uid=root là quyền thực thi qua sudo và auid=trong là tài khoản đăng nhập ban đầu. Có thể đối chiếu mẫu PATH và SYSCALL bằng các lệnh sau trên từng VM.

```bash
sudo auditctl -l
sudo dd if=/etc/shadow of=/dev/null bs=1 count=1 status=none
sudo ausearch -ts recent -k shadow_access -c dd -i
sudo ufw status verbose
sudo sshd -T | grep -E '^(port|allowusers|permitrootlogin|passwordauthentication|maxauthtries|logingracetime) '
```

Cấu hình thật của mỗi VM, checksum và kết quả chạy đã lưu trong [thư mục minh chứng ngày 01/12](evidence/2026-12-01/). File ssh-du-kien.txt là đầu ra kiểm tra trên bản sao. File trang-thai-vm.txt ghi trạng thái dịch vụ thật.

### Lynis trên lab-web

Lynis 3.0.7 ghi Hardening Index 61 trước và 61 sau đợt kiểm tra. Ba khuyến nghị đã hết khi đối chiếu hai lần chạy bằng cùng bộ kiểm tra.

| Mã | Thay đổi đã thực hiện | Kiểm lại |
|---|---|---|
| ACCT-9630 | Nạp hai luật theo dõi tệp cho auditd | auditctl hiển thị hai luật; ausearch trả sự kiện |
| PKGS-7370 | Cài debsums để kiểm tra checksum tệp do gói cung cấp | dpkg-query xác nhận phiên bản 3.0.2 |
| PKGS-7394 | Cài apt-show-versions để tra cứu phiên bản gói | dpkg-query xác nhận phiên bản 0.22.13 |

Đối chiếu điểm và ba mã trong [kết quả Lynis](evidence/2026-12-01/lab-web/lynis.txt). Báo cáo gốc nằm trên lab-web tại /var/log/lynis-tv1-before-20261201.dat và /var/log/lynis-tv1-after-20261201.dat.

### Bước chờ quyền GCP và lịch bảo trì

Trong Cloud Shell của project manger-vms, dùng bốn tên disk hiện có của nhóm. Kiểm tra danh sách disk và snapshot cùng nhãn trước khi chạy script để tránh trùng tên. Trong bản clone của repo:

```bash
gcloud compute disks list --project=manger-vms --format='table(name,zone.basename(),sizeGb)'
gcloud compute snapshots list --project=manger-vms --filter='name~truoc-ssh' --format='table(name,status,sourceDisk.basename())'
```

Dùng infra/gcp/env.sh.example làm cơ sở cho env.sh, kiểm tra PROJECT=manger-vms và ZONE=asia-southeast1-b. Chạy `bash infra/gcp/snapshot.sh -l truoc-ssh` nếu chưa có bộ snapshot này. Đối chiếu đủ bốn snapshot trạng thái READY đúng disk trước khi đổi SSH. Sau khi được lịch reboot, nghiệm thu lab-bkp trước, lab-web sau. Trên từng máy kiểm tra mount, UFW, SSH hai cổng và luật audit, rồi thử lại luồng rsync. Chỉ ghi nhận snapshot sạch sau khi các dịch vụ cần cho demo đã được nghiệm thu.
