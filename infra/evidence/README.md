# Bằng chứng cho báo cáo (TV1)

Đề yêu cầu mọi khẳng định bảo mật/hạ tầng phải có ảnh chụp có chú thích hoặc file cấu hình thật. Chụp và đặt vào thư mục này, đặt tên theo mục:

| File ảnh | Chụp gì |
|---|---|
| `01-vm-list.png` | `gcloud compute instances list` (2 VM, IP, machine type) |
| `02-vpc-firewall.png` | `gcloud compute firewall-rules list --filter="network:lab-net"` |
| `03-hostname-fstab.png` | `hostnamectl`, `cat /etc/fstab`, `lsblk`, `df -h` sau reboot |
| `04-ufw-status.png` | `sudo ufw status verbose` (cả 2 VM) |
| `05-ssh-effective.png` | `sudo sshd -T \| grep -Ei 'port\|permitroot\|passwordauth\|allowusers'` |
| `06-ssh-root-denied.png` | thử đăng nhập root bị từ chối |
| `07-ssh-password-denied.png` | thử đăng nhập bằng mật khẩu bị từ chối |
| `08-allowusers-demo.png` | user mới bị từ chối → thêm vào AllowUsers → đăng nhập được |
| `09-auditd-shadow.png` | `sudo ausearch -k shadow_access -i` sau khi đọc `/etc/shadow` |
| `10-users-sudo.png` | danh sách user, nhóm `labadmin`, `sudo -l` |
| `11-shellcheck-clean.png` | `shellcheck -x` trên script của TV1, không còn lỗi |

## Kết quả lấy trực tiếp ngày 01/12/2026

Hai thư mục [lab-web](2026-12-01/lab-web/) và [lab-bkp](2026-12-01/lab-bkp/) chứa cấu hình trên máy dưới thư mục etc, SHA-256 đối chiếu với máy nguồn, trạng thái UFW/SSH/mount và các sự kiện audit. Máy nhận có kết quả rsync, máy web có kết quả ShellCheck của infra. Các ảnh hạ tầng ban đầu nằm trong evidence-TV1 ở thư mục Project Final ngoài repo.

## Tra cứu file trên máy và kết quả nghiệm thu

Kiểm lại trực tiếp lúc 08:37 ngày 02/12/2026 (UTC+7). Trên cả hai VM, ssh và auditd đều active/enabled. SHA-256 của hai file triển khai dưới đây khớp bản sao theo từng VM.

| File hoặc kết quả | lab-web | lab-bkp |
|---|---|---|
| Luật đang dùng tại `/etc/audit/rules.d/lab.rules` | [lab.rules](2026-12-01/lab-web/etc/audit/rules.d/lab.rules) | [lab.rules](2026-12-01/lab-bkp/etc/audit/rules.d/lab.rules) |
| Sự kiện đọc thử passwd/shadow | [auditd.txt](2026-12-01/lab-web/auditd.txt) | [auditd.txt](2026-12-01/lab-bkp/auditd.txt) |
| File đang dùng tại `/etc/ssh/sshd_config.d/99-hardening.conf` | [99-hardening.conf](2026-12-02/lab-web/99-hardening.conf) | [99-hardening.conf](2026-12-02/lab-bkp/99-hardening.conf) |
| sshd -T, cổng lắng nghe và đăng nhập mới bằng khóa | [ssh-hieu-luc.txt](2026-12-02/lab-web/ssh-hieu-luc.txt) | [ssh-hieu-luc.txt](2026-12-02/lab-bkp/ssh-hieu-luc.txt) |
| Thử xác thực bằng mật khẩu qua loopback | [kiem-tra-ssh.txt](2026-12-02/lab-web/kiem-tra-ssh.txt) | [kiem-tra-ssh.txt](2026-12-02/lab-bkp/kiem-tra-ssh.txt) |

[Phép thử rsync sau khi đổi SSH](2026-12-02/lab-bkp/rsync.txt) ghi kết quả đối chiếu SHA-256 trên máy nhận. Trạng thái trước khi đổi SSH nằm trong hai thư mục ngày 01/12. Mỗi thư mục có 8 file cấu hình gốc (fstab, UFW, audit, SSH) và bảng config-sha256.txt. Hai file ssh-du-kien.txt ghi kết quả kiểm tra cấu hình dự kiến ngày 01/12.

Các script triển khai là [install-auditd.sh](../vm/scripts/install-auditd.sh) và [harden-ssh.sh](../vm/scripts/harden-ssh.sh). Thay đổi mã ở harden-ssh.sh cho phép khai báo backup@10.10.0.10 trên máy nhận. Bản mẫu cấu hình SSH nằm ở [99-hardening.conf](../vm/etc/ssh/sshd_config.d/99-hardening.conf).
