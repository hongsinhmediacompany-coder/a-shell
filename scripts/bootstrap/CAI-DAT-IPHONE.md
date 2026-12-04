# Cài đặt bootstrap a-Shell trên iPhone / iPad

Cloud/CI **không** cài được app iOS. Các bước dưới đây chạy **trên thiết bị**, trong app **a-Shell đầy đủ**.

**Bootstrap kit:** v1.2.2

## Lưu ý đường dẫn (`$HOME` ≠ luôn Documents)

`setup.sh` luôn cài helpers vào **Documents/bin** (biến `$BIN_DIR` / `$DOCS`).

Trên một số session a-Shell, `$HOME` là `…/Application/<UUID>/` — **không** phải Documents. Khi đó:

- `ls ~/bin` → *No such file* (đang tìm `Application/…/bin`)
- Helpers thật sự nằm ở `…/Documents/bin`
- **Ưu tiên** absolute path setup in ra, hoặc `Documents/bin/…` / relative từ cwd

Kit ZIP chứa các file ở **gốc ZIP** (không có thư mục con):

`setup.sh`, `healthcheck.sh`, `run-task.sh`, `echo-json-demo.py`, `secrets-smoke.py`, `install-wasm.sh`, `packages.conf`

Giải nén vào `Documents/bootstrap/scripts` **hoặc** cwd rồi chạy `sh setup.sh` tại chỗ.

---

## Cách 1 — Safari tải ZIP

1. Trên iPhone, mở Safari → tải `ashell-bootstrap-kit.zip` (từ GitHub Release / raw file / link chia sẻ).
2. Mở **Files** → tìm file ZIP vừa tải → **Uncompress**.
3. Di chuyển các file giải nén vào **On My iPhone → a-Shell → bootstrap → scripts**  
   (tạo thư mục `bootstrap/scripts` nếu chưa có).
4. Mở a-Shell:

```sh
# Từ cwd dưới Documents (hoặc đã cd vào bootstrap/scripts):
sh setup.sh
```

Sau setup, **đừng** kỳ vọng `healthcheck` / `~/bin` — xem [Sau khi cài](#sau-khi-cài).

---

## Cách 2 — Shortcuts (Phím tắt)

1. Copy / tải `ashell-bootstrap-kit.zip` vào Files (iCloud hoặc On My iPhone).
2. Tạo Shortcut:
   - **Get File** → chọn ZIP  
   - **Extract Archive** (hoặc lưu rồi giải nén trong Files)  
   - **Save File** / di chuyển kết quả vào `On My iPhone/a-Shell/bootstrap/scripts`
3. Hoặc dùng action **Execute Command** (a-Shell) sau khi file đã nằm đúng chỗ:

```sh
sh setup.sh
```

4. Kiểm tra bằng absolute / relative path — xem bên dưới.

---

## Cách 3 — USB File Sharing (Finder / iTunes)

1. Cắm iPhone vào Mac → mở **Finder** (hoặc iTunes trên Windows) → chọn thiết bị → **Files** → **a-Shell**.
2. Kéo `ashell-bootstrap-kit.zip` vào vùng File Sharing của a-Shell (Documents).
3. Trên iPhone, mở **Files → On My iPhone → a-Shell**, giải nén ZIP, sắp xếp file vào `bootstrap/scripts`.
4. Trong a-Shell: `sh setup.sh` (từ thư mục kit).

---

## Cách 4 — Email / AirDrop

1. Gửi `ashell-bootstrap-kit.zip` cho chính bạn (Mail) hoặc AirDrop từ Mac/thiết bị khác.
2. Mở file đính kèm → **Save to Files** → chọn **On My iPhone → a-Shell**.
3. Giải nén và đưa file vào `bootstrap/scripts` (hoặc cwd rồi `sh setup.sh`).
4. Chạy `sh setup.sh`.

---

## Sau khi cài

### Healthcheck (đừng dùng `~/bin` nếu `ls ~/bin` fail)

Cuối `setup.sh` in **Helpers installed under:** và one-liner tuyệt đối (`$BIN_DIR/healthcheck`). Dùng đúng path đó.

```sh
# 1) Absolute path setup vừa in (ví dụ …/Documents/bin/healthcheck)
#    sh <BIN_DIR>/healthcheck

# 2) Từ thư mục bootstrap / kit:
sh ./healthcheck.sh
sh ../bin/healthcheck

# 3) Khi cwd là app container / thấy thư mục Documents:
sh Documents/bin/healthcheck

# 4) (Tuỳ chọn) export PATH với Documents/bin cụ thể, rồi: healthcheck
#    hoặc mở cửa sổ a-Shell mới
```

Kỳ vọng dòng cuối: `READY`.

Nếu setup cảnh báo `$HOME/bin != install dir` — đó là bình thường trên session `$HOME` = Application UUID; bỏ qua `~/bin`.

### Nếu `. ~/.profile` lỗi

Một số session ash báo `.: command not found`. **Bỏ qua** — dùng absolute `$BIN_DIR` / `Documents/bin` / cửa sổ mới. Không giả định `source` có sẵn.

### Tiếp theo (Tier A)

- **Giai đoạn 6 (Shortcuts):** Execute Command → `run-task json-demo`, **Keep Open** tắt → **pass** = một dòng JSON sạch
- **Giai đoạn 7 (Secrets):** secrets dưới **Documents** (`Documents/.secrets.env`) → cửa sổ mới / export PATH tới Documents/bin → `run-task secrets-smoke`
- **Giai đoạn 8 (Windows Relay):** workstream **tách riêng** — không cần để đóng Tier A
- Chi tiết: [`README.md`](README.md)
