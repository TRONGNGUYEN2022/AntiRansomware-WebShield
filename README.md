# Anti-Ransomware WebShield v9.0 (AI-Defense & Sandbox Edition)

Bộ công cụ phòng thủ chống Ransomware, chặn chuỗi khai thác thực thi mã từ xa (RCE) có yếu tố AI, dọn sạch Macro VBA chuẩn OpenXML và cách ly tệp lạ bằng **Windows Sandbox 1-Click** chạy trực tiếp trên PowerShell 5.1 (không cần tải tệp `.exe` từ mạng).

## Chạy nhanh 1-Click (PowerShell)

Mở **Windows PowerShell** (hoặc **Terminal**) rồi dán dòng lệnh sau:

```powershell
$env:SHIELD_URL='https://raw.githubusercontent.com/TRONGNGUYEN2022/AntiRansomware-WebShield/main/Shield_AIO.ps1'; irm $env:SHIELD_URL | iex
```

Nếu đã mở sẵn PowerShell bằng quyền **Run as Administrator**, có thể dùng lệnh rút gọn:

```powershell
irm 'https://raw.githubusercontent.com/TRONGNGUYEN2022/AntiRansomware-WebShield/main/Shield_AIO.ps1' | iex
```

## Điểm mới trên phiên bản v9.0

1. **Tab 3 — Windows Sandbox 1-Click & Chạy Hạ Quyền (Low-IL):**
   - Tự động kiểm tra trạng thái và hỗ trợ bật tính năng **Windows Sandbox** qua DISM.
   - Tự sinh cấu hình `.wsb` động: ngắt hoàn toàn mạng (`Networking=Disable`), tắt Clipboard, tắt GPU/Audio/Printer, bật `ProtectedClient`, gắn dữ liệu ở chế độ Chỉ đọc (`ReadOnly=true`) và tối ưu mức RAM 2 GB.
   - Tự sao chép tệp lẻ vào thư mục đệm `SandboxStage` để không lộ các tệp khác trong thư mục gốc.
   - Tích hợp chế độ **Chạy Hạ Quyền (Low Integrity)** dùng Win32 API (`CreateRestrictedToken` + SID `S-1-16-4096`) cho máy ít RAM.

2. **Khiên Thường Trú C# 24/7 v9.0 (`ShieldGuard247.exe` tự biên dịch qua `csc.exe`):**
   - **ETW Process Tree Guard:** Theo dõi sự kiện tạo tiến trình thời gian thực (`Win32_ProcessStartTrace`), tự động treo cả tiến trình cha lẫn con nếu Python, Node, trình duyệt hoặc Word/Excel gọi lệnh nguy hiểm (`powershell -enc`, `certutil`, `wmic`, `vssadmin`, ...).
   - **Anti-`icacls` / Anti-`takeown` Kill-Switch:** Chặn mọi lệnh gỡ phân quyền NTFS nhắm vào Kho Vault ngoài phiên xác thực hợp lệ (`auth_unlock.flag`).
   - **Cảm biến Smart Entropy + Magic Header:** Phát hiện mã hóa hàng loạt kể cả khi ransomware né File Mồi, đồng thời kiểm tra Magic Header (`PK\x03\x04`, `%PDF-`) để không báo động giả với tệp Office/PDF hợp lệ.
   - **Tự bảo vệ Process DACL:** Khóa quyền `PROCESS_TERMINATE` và `PROCESS_SUSPEND_RESUME` bằng SDDL, ngăn mã độc tắt khiên bằng `taskkill`.

3. **Gia cố hệ thống & API Localhost:**
   - Khóa quyền ghi thư mục `C:\ProgramData\AntiRansomwareShield` (chỉ `SYSTEM` và `Administrators`).
   - Kiểm tra đồng thời `Host:Port`, `Origin` và `X-Shield-Token` ngẫu nhiên 32 ký tự chống tấn công CSRF/truy cập chéo từ trình duyệt hoặc AI agent.

## Cấu trúc kho lưu trữ

- `Shield_AIO.ps1` — Bộ lõi PowerShell 1-Click + Máy chủ Web Localhost 6 Tab + Mã nguồn Khiên C# 24/7 v9.0.
- `index.html` — Trang hướng dẫn & sao chép lệnh 1-Click cho GitHub Pages.
- `README.md` — Tài liệu giới thiệu và hướng dẫn sử dụng.

## Bản quyền

Bản quyền sở hữu trí tuệ: **Nguyễn Hà Thái Trọng & Gemini**.  
Chia sẻ miễn phí cho cộng đồng giáo viên và người dùng Windows (tương thích Windows 10 LTSC, Windows 10 và Windows 11).
