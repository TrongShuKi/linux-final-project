# TV1 · Tự kiểm tra hai máy Linux

Làm từng bài, gõ từng dòng rồi xem kết quả. **PowerShell** là cửa sổ trên máy Windows của bạn. Khi thấy `trong@lab-web` hoặc `trong@lab-bkp`, bạn đang ở trong máy Linux. Gõ `hostname` bất cứ lúc nào để xem mình đang ở máy nào. Gõ `exit` để trở về Windows.

## Đọc bài nào cho đúng phần của Trọng?

Đối chiếu với `Do_An_Thuc_Hanh_Linux.pdf`, đặc biệt là bảng kiểm trang 10–11. Số bài dưới đây là số trong hướng dẫn này.

| Phần TV1 cần chứng minh | Mục trong đề | Bài |
|---|---|---|
| Hai VM, đúng hệ điều hành, hostname, tài khoản thường có sudo | 1.1, 2.1, 3.1, 11 | 1, 8 |
| Sơ đồ mạng đúng thực tế, hai máy liên lạc qua IP nội bộ | 3.1–3.2, 7 | 6, 9 |
| UFW mặc định chặn chiều vào, lý do mở từng cổng | 2.2, 3.2, 6.2, 7 | 5, 9 |
| SSH dùng khóa, chặn root, giới hạn người đăng nhập | 2.2, 11 | 1–3 |
| auditd theo dõi cả passwd và shadow, có sự kiện đọc được | 2.2, 3.3, 11 | 4 |
| Ổ dữ liệu riêng khai báo trong fstab, còn gắn sau reboot | 11, trang 10 | 5, 10 |
| Điểm Lynis và ít nhất ba mục đã khắc phục (việc chung) | 2.2, 7 | 11 |
| Script của TV1, minh chứng, phần báo cáo, demo và vấn đáp | 1.2–1.3, 2.4, 7–9 | 12 |

Nếu đang ngồi kiểm tra từ đầu, làm **1 → 8 → 9** để nhận diện đúng hai máy, rồi làm **2 → 3 → 4 → 5 → 6**. Bài 7 là điểm bàn giao với An và Bảo. Dành bài 10 cho lịch reboot của nhóm.

## 1. Tôi có vào đúng máy bằng SSH không?

**Trên PowerShell**, gõ từng lệnh. Chữ `hostname` ở cuối yêu cầu máy bên kia in tên rồi trả bạn về PowerShell.

```powershell
ssh trong@34.126.146.150 hostname
ssh trong@34.87.119.173 hostname
```

**Đạt khi** dòng đầu trả `lab-web`, dòng sau trả `lab-bkp`. Bạn vừa thử cổng mặc định **22**. Thêm `-p 2222` để thử cổng dự phòng:

```powershell
ssh -p 2222 trong@34.126.146.150 hostname
ssh -p 2222 trong@34.87.119.173 hostname
```

Hai tên máy phải hiện lại như trên. Nếu SSH hỏi xác nhận fingerprint lần đầu, đối chiếu với bảng trong `Project Final/HUONG_DAN_SSH.md` trước khi gõ `yes`.

Để **ở lại trong máy** làm các bài sau, mở hai cửa sổ PowerShell. Cửa sổ thứ nhất gõ `ssh trong@34.126.146.150`. Cửa sổ thứ hai gõ `ssh trong@34.87.119.173`.

## 2. SSH có chặn root và giới hạn người đăng nhập chưa?

**Trên mỗi máy Linux**, xem file mình đã cài:

```bash
cat /etc/ssh/sshd_config.d/99-hardening.conf
```

Tìm ba dòng sau:

| Dòng trong file | Ý nghĩa |
|---|---|
| `PermitRootLogin no` | Chặn đăng nhập SSH trực tiếp bằng root. |
| `PasswordAuthentication no` | Tắt đăng nhập bằng mật khẩu. |
| `AllowUsers ...` | Cho phép 5 tài khoản `trong an dat bao hai`. Máy bkp có thêm `backup@10.10.0.10` để nhận bản sao từ máy web. |

Muốn biết SSH **đang dùng** giá trị nào, gõ:

```bash
sudo sshd -T | grep permitrootlogin
```

**Đạt khi** thấy `permitrootlogin no`. Dấu `|` chuyển kết quả sang `grep` để chỉ hiện dòng bạn cần tìm.

Trên mỗi VM, gõ thêm từng dòng để kiểm tra các lựa chọn còn lại:

```bash
sudo sshd -T | grep pubkeyauthentication
sudo sshd -T | grep passwordauthentication
sudo sshd -T | grep allowusers
```

**Đạt khi** hai kết quả đầu lần lượt là `yes`, `no`; danh sách người dùng khớp bảng trên. Khi vấn đáp: nhóm giữ cổng 22 để quản trị và dùng **AllowUsers** để đáp ứng phương án giới hạn truy cập ở mục 2.2. Cổng 2222 là đường dự phòng.

## 3. Nếu tôi chỉ xin đăng nhập bằng mật khẩu thì sao?

**Mở PowerShell mới trên Windows.** Thử một lần với máy web:

```powershell
ssh -o PreferredAuthentications=password trong@34.126.146.150
```

**Đạt khi** thấy `Permission denied (publickey)`. Trong bài này, bị từ chối là kết quả mong đợi: máy chỉ chấp nhận khóa SSH. Nếu máy hỏi mật khẩu đăng nhập, bấm `Ctrl+C` và ghi “chưa đạt”. Muốn kiểm tra máy bkp, thay IP bằng `34.87.119.173`.

## 4. auditd có ghi lại chính tôi vừa đọc file không?

**Trên mỗi máy Linux**, kiểm tra dịch vụ và xem danh sách file đang theo dõi:

```bash
systemctl is-active auditd
sudo auditctl -l
```

Bạn cần thấy `active` và hai đường dẫn `/etc/passwd`, `/etc/shadow`. Bây giờ tự tạo một sự kiện:

```bash
sudo cat /etc/shadow > /dev/null
```

Lệnh đọc file rồi bỏ phần hiển thị. **Màn hình trống là bình thường.** Chờ một chút rồi tìm lần đọc vừa rồi:

```bash
sudo ausearch -k shadow_access -c cat -ts recent -i
```

**Đạt khi** sự kiện ở thời điểm bạn vừa gõ có `name=/etc/shadow`, `success=yes` và `auid=trong`. Nếu thấy cả `uid=root`, đó là vì bạn đã dùng `sudo`. **Đây là ảnh nên chụp cho phần demo auditd.**

Thử tương tự với file còn lại:

```bash
sudo cat /etc/passwd > /dev/null
sudo ausearch -k passwd_access -c cat -ts recent -i
```

## 5. Firewall mở cổng nào? Ổ dữ liệu có được gắn đúng chỗ không?

**Trên cả hai máy**, gõ:

```bash
sudo ufw status verbose
```

**Đạt khi** thấy `Status: active` và mặc định `deny (incoming)`. Máy web cho phép `22, 2222, 80, 443/tcp`. Máy bkp chỉ cho phép `22, 2222/tcp`.

Kiểm tra ổ đĩa bằng **một lệnh đúng với máy đang mở**:

| Trên máy | Gõ lệnh | Dòng cần thấy |
|---|---|---|
| lab-web | `findmnt --mountpoint /srv/data` | Có `/srv/data` và `ext4` |
| lab-bkp | `findmnt --mountpoint /srv/backup` | Có `/srv/backup` và `ext4` |

Gõ thêm `cat /etc/fstab` để xem cấu hình dùng khi khởi động. Dòng của ổ vừa kiểm tra phải có `UUID=`, đúng thư mục và `nofail`.

## 6. Máy web còn gửi được file sang máy bkp không?

Làm bài này sau khi đã thấy ổ `/srv/backup` ở bài 5.

**Ở cửa sổ lab-web**, tạo một file thử có tên riêng cho lần kiểm tra này:

```bash
cd ~
tep=$(mktemp tv1-XXXXXX)
date > "$tep"
echo "$tep"
sha256sum "$tep"
```

`tep` giữ tên file, ví dụ `tv1-aB1234`. Ghi lại tên và chuỗi dài do `sha256sum` in ra. Gửi file bằng khóa của dịch vụ backup:

```bash
sudo rsync -e 'ssh -i /etc/labapp/.ssh/id_ed25519' "$tep" backup@10.10.0.20:/srv/backup/
```

Phần trước `"$tep"` chọn khóa; phần sau là nơi nhận. Nếu SSH hỏi xác nhận máy bkp lần đầu, đối chiếu fingerprint với hướng dẫn SSH của nhóm.

**Chuyển sang cửa sổ lab-bkp.** Thay tên ví dụ bên dưới bằng **đúng tên file vừa ghi lại**:

```bash
sudo sha256sum /srv/backup/tv1-aB1234
```

**Đạt khi** hai chuỗi dài giống hệt nhau. Đó là bằng chứng nội dung file đến nguyên vẹn. Để dọn file thử, trên bkp gõ `sudo rm -i /srv/backup/tv1-aB1234` với tên thật; trên web gõ `rm -i "$tep"`. Đọc đúng tên trước khi gõ `y`.

## 7. Kiểm tra cùng An và Bảo trước khi reboot

**Trên lab-web**, mỗi dòng dưới đây trả lời một câu hỏi riêng:

| Muốn biết | Gõ lệnh | Nhìn ở đâu |
|---|---|---|
| Fail2ban có bảo vệ SSH? | `sudo fail2ban-client status sshd` | Thấy `Status for the jail: sshd`. Nếu `Currently banned: 0`, danh sách IP trống là bình thường. |
| Fail2ban tự bật sau reboot? | `systemctl is-enabled fail2ban` | Cần thấy `enabled`. Nếu thấy `disabled`, ghi lại cho An. |
| Backup hẹn chạy lúc nào? | `systemctl list-timers labapp-backup.timer` | Cột `NEXT` là lượt kế tiếp. |
| Lần backup trước chạy được không? | `sudo journalctl -u labapp-backup.service -n 10` | Xem giờ và kết quả lần gần nhất. Nếu thấy `203/EXEC`, báo Bảo kiểm tra đường dẫn script. Bấm `q` nếu đang ở màn hình xem log. |

Bài 6 chứng minh **gửi được file**. Để xác nhận **backup tự động thành công**, cần thấy lượt chạy thành công ở log và có bản nén cùng thời điểm trên lab-bkp. Trên lab-bkp gõ `sudo ls -lt /srv/backup` để xem file mới nhất ở đầu danh sách.

## 8. Đây có đúng là hai máy Ubuntu, và tôi đang dùng quyền gì?

**Trên từng VM**, gõ ba lệnh:

```bash
hostnamectl
whoami
sudo whoami
```

**Đạt khi** dòng `Static hostname` lần lượt là `lab-web` và `lab-bkp`; dòng `Operating System` ghi Ubuntu 22.04 LTS (có thể có số bản vá như 22.04.5). Hai lệnh sau lần lượt in `trong` và `root`. Bạn đăng nhập bằng tài khoản cá nhân; chỉ lệnh có `sudo` mới được nâng quyền. Chụp kết quả trên cả hai máy.

**Môi trường của nhóm:** mục 1.1 của đề ghi VirtualBox hoặc VMware. Theo quyết định D1 trong [kế hoạch nhóm](../TV1_MASTER.md), giảng viên đã đồng ý cho nhóm dùng GCP. Trong báo cáo hãy ghi đúng Google Compute Engine và Ubuntu Server.

## 9. Tôi có thể chỉ hai VM trên sơ đồ và giải thích từng cổng không?

**Trên lab-web**, xem IP của chính máy rồi thử gửi hai gói tin tới máy bkp:

```bash
ip -br -4 addr
ping -c 2 10.10.0.20
```

**Trên lab-bkp**, làm chiều ngược lại:

```bash
ip -br -4 addr
ping -c 2 10.10.0.10
```

**Đạt khi** thấy IP nội bộ của web là `10.10.0.10`, của bkp là `10.10.0.20` và hai chiều đều báo `2 received`. Bài 6 xác nhận thêm rằng file đi được qua chính đường mạng này.

**Đối chiếu sơ đồ trong báo cáo.** Trên GCP, mở project `manger-vms` → **Compute Engine → VM instances** để chụp tên và IP của hai máy. Ở trang **VPC firewall rules**, xem các rule của mạng `lab-net`: web 80/443 áp dụng cho VM gắn tag `web`; SSH 22/2222 áp dụng cho cả hai máy. So với UFW ở bài 5. VPC lọc trước khi lưu lượng tới VM; UFW lọc tiếp bên trong VM.

| Cổng | Vì sao mở, trên máy nào? |
|---|---|
| 22/TCP | Quản trị cả hai máy bằng SSH; lab-bkp còn nhận rsync qua SSH từ lab-web. |
| 2222/TCP | Cổng SSH dự phòng trên cả hai máy, dùng cùng khóa và danh sách người được phép. |
| 80/TCP | Chỉ máy web nhận HTTP để chuyển trình duyệt sang HTTPS. |
| 443/TCP | Chỉ máy web phục vụ hai site qua HTTPS. |

Để giải thích toàn hệ thống, chỉ theo hai đường trên [sơ đồ của nhóm](../README.md): **trình duyệt → Nginx trên web → Flask → PostgreSQL trên cùng máy**, và **web → rsync qua mạng nội bộ → bkp**. Máy bkp làm nhiệm vụ nhận backup. Điều kiện ProxyJump ở mục 3.2 áp dụng cho kiến trúc dùng máy trung chuyển SSH (bastion).

## 10. Sau reboot, ổ dữ liệu có tự gắn lại không?

Làm vào **giờ nhóm đã thống nhất**. Thử lab-bkp trước. Trên lab-bkp, gõ:

```bash
uptime -s
findmnt --mountpoint /srv/backup
```

Chụp giờ khởi động và dòng ổ đĩa. Đến giờ reboot, gõ `sudo reboot`. Phiên SSH sẽ ngắt. Chờ máy lên, SSH lại từ PowerShell như bài 1, rồi **gõ lại hai lệnh trên**.

**Đạt khi** giờ khởi động đổi và ổ ext4 tự xuất hiện lại ở `/srv/backup` trước khi bạn thực hiện bất kỳ lệnh mount nào. Lặp lại trên lab-web, thay lệnh thứ hai bằng `findmnt --mountpoint /srv/data`. Nếu máy bkp chưa đạt, xử lý máy đó trước khi chuyển sang web. Kết thúc bằng cách kiểm tra lại SSH, UFW, auditd và rsync ở bài 1, 4, 5, 6.

Ghi kết quả thực tế cho từng máy: **giờ boot trước → giờ boot sau → thư mục đã mount**. Trong khi chờ lịch, đánh dấu “chưa thử sau reboot”.

## 11. Tôi chứng minh ba mục Lynis đã khắc phục như thế nào?

**Trên lab-web**, đọc điểm của hai lần kiểm tra nhóm đã lưu:

```bash
sudo grep hardening_index /var/log/lynis-tv1-before-20261201.dat
sudo grep hardening_index /var/log/lynis-tv1-after-20261201.dat
```

Sau đó đối chiếu thay đổi với máy thật:

| Khuyến nghị ở lần đầu | Lệnh ngắn trên lab-web | Kết quả cần thấy |
|---|---|---|
| ACCT-9630 · auditd chưa có luật | `sudo auditctl -l` | Có luật cho passwd và shadow; bài 4 cho thấy luật bắt được sự kiện. |
| PKGS-7370 · thiếu công cụ kiểm tra file thuộc gói | `dpkg -s debsums` | Có dòng `Status: install ok installed`. |
| PKGS-7394 · thiếu công cụ tra phiên bản gói | `dpkg -s apt-show-versions` | Có dòng `Status: install ok installed`. |

**Minh chứng cho báo cáo:** mở [kết quả Lynis trước/sau](evidence/2026-12-01/lab-web/lynis.txt). Cả hai lần đều **61 điểm**; cả ba mã trên xuất hiện ở lần đầu và đã hết ở lần sau. Ghi cả điểm lẫn ba thay đổi. Khi cần thực hiện một lần quét mới, dùng `sudo lynis audit system --quick` trên lab-web và ghi ngày, điểm của lần đó riêng.

## 12. Phần của tôi đã đủ để đưa vào báo cáo và trình bày chưa?

**Kiểm script của TV1.** Trong terminal Linux có ShellCheck, mở thư mục gốc repo (nơi thấy thư mục `infra`), gõ lần lượt:

```bash
shellcheck -x infra/vm/scripts/*.sh
shellcheck -x infra/gcp/*.sh
shellcheck -x infra/lib/*.sh
```

Sau mỗi lệnh, gõ `echo $?`. **Đạt khi** không có lỗi và mã trả về là `0`. [Kết quả ShellCheck đã lưu](evidence/2026-12-01/lab-web/shellcheck.txt). TV5 tổng hợp kết quả kiểm tra các script của cả nhóm.

**Kiểm phần bàn giao cho báo cáo PDF** (mục 1.3 và 7). Mở báo cáo và gói nộp cạnh nhau, đánh dấu từng dòng:

- [ ] Phần **Tổng quan hệ thống** có sơ đồ hai VM, tên, IP, chế độ mạng GCP và hai đường đi ở bài 9. Có bảng đủ 5 thành viên, ghi rõ ai phụ trách phần nào.
- [ ] Phần **Bảo mật** giải thích từng cổng, lý do dùng khóa, chặn root, giữ cổng 22 và giới hạn AllowUsers. Nêu đánh đổi: hai cổng SSH đều tiếp nhận kết nối, khóa cá nhân cần được bảo vệ.
- [ ] Có ảnh auditd kèm chú thích tên máy, thời điểm, tài khoản và file đã đọc. Có điểm Lynis và ba mục đã sửa. Ảnh hai lần mount ở bài 10 chứng minh ổ tồn tại sau reboot.
- [ ] Trong gói `MSSV1_MSSV2_….tar.gz` của nhóm có PDF, README và các script Bash. Phần TV1 có **file thật** cho SSH, UFW, auditd và fstab. Mở [mục lục minh chứng](evidence/README.md) để tìm đúng bản của từng VM. README có hướng dựng lại hệ thống.

**Tập nói phần TV1 trong buổi demo 12–15 phút của nhóm** (mục 8–9). Trước buổi diễn, kiểm tra snapshot của trạng thái VM tốt. Mở hai cửa sổ SSH sẵn. Trọng chỉ sơ đồ, chạy `sudo ufw status verbose` rồi làm bài 4 để giảng viên thấy ngay một sự kiện audit mới. An phụ trách hai vhost và minh chứng một lần Fail2ban ban IP; Bảo phụ trách khôi phục dữ liệu thật. Trạng thái jail và timer ở bài 7 chỉ là bước kiểm tra trước demo.

**Ba câu tự vấn đáp:** Vì sao lab-bkp cần cổng 22 nhưng không cần 443? Nếu chỉ mở 2222 trong UFW thì SSH đã dùng được cổng đó chưa? Vì sao cùng một sự kiện audit lại có cả `auid=trong` và `uid=root`? Dùng kết quả bài 9, 1–2 và 4 để giải thích.
