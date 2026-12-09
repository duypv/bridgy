# Bridgy

Ký hoá đơn EasyInvoice bằng USB ký số Viettel-CA trên macOS, không cần Windows hay máy ảo.

Bridgy là một ứng dụng nhỏ trên thanh menu. Nó thay cho "Easy Invoice Signing Tool" (chỉ có bản Windows): trang EasyInvoice trong Chrome gửi yêu cầu ký tới Bridgy, Bridgy hỏi bạn xác nhận rồi ký bằng USB.

> **Dự án không chính thức.** Bridgy không liên quan tới, không được xác nhận hay hỗ trợ bởi EasyInvoice, Softdreams hay Viettel-CA. Các tên này chỉ dùng để mô tả phần mềm tương thích. Chữ ký số có giá trị pháp lý: bạn tự chịu trách nhiệm khi dùng Bridgy, xem [LICENSE](LICENSE).

## Yêu cầu

- Mac chip Apple hoặc Intel, macOS 13 trở lên (bản build là universal). Trên Intel mới thử qua Rosetta, chưa thử trên máy Intel thật.
- USB ký số Viettel-CA V6 (Feitian ePass2003).
- Tệp `viettel-ca_v6_installer.dmg`: tải từ <https://viettel-ca.vn/tai-ve>, mục "Bộ phần mềm Token Manager V6 cho MacOS". Không cần cài tệp này; Bridgy chỉ lấy driver từ trong đó.
- Xcode Command Line Tools để build.

## Cài đặt

```bash
scripts/make-app.sh
cp -R build/Bridgy.app /Applications/
open /Applications/Bridgy.app
```

Lần chạy đầu, Bridgy hỏi tệp `.dmg` của Viettel-CA và chép driver vào `~/Library/Application Support/Bridgy/`.

## Cách dùng

1. Mở Bridgy, cắm USB. Biểu tượng trên thanh menu cho biết Bridgy đang chờ và đã thấy USB.
2. Ký hoá đơn trên EasyInvoice như bình thường.
3. Bridgy hiện hộp xác nhận nêu trang web, chứng thư và số tài liệu. Bấm **Ký**, rồi nhập PIN nếu được hỏi.

Các mục trên thanh menu:

- **Chọn chứng thư…**: chọn chứng thư để ký và đặt (hoặc bỏ) chứng thư mặc định.
- **Lịch sử ký…**: mọi yêu cầu Bridgy đã nhận, kể cả yêu cầu bị huỷ hoặc lỗi.
- **Quên PIN**: đăng xuất khỏi USB; lần ký sau sẽ hỏi PIN lại. Rút USB cũng có tác dụng tương tự.
- **Trang được phép…**: quản lý tên miền tin cậy (mặc định là `easyinvoice.vn` và `easyinvoice.com.vn`; thêm, xoá, khôi phục mặc định) và các trang bạn từng cho phép hoặc từ chối.

## An toàn

- Bridgy chỉ nhận kết nối từ chính máy này (`127.0.0.1:8139`).
- Chỉ các trang `https` thuộc tên miền tin cậy được gửi yêu cầu mà không hỏi. Trang khác phải được bạn cho phép.
- Mỗi yêu cầu ký đều cần bạn bấm xác nhận; nút mặc định của hộp xác nhận là "Huỷ".
- Bridgy từ chối nạp driver nếu tệp driver bị thay đổi sau khi cài.
- Bridgy không lưu PIN. Nhập sai PIN thì Bridgy dừng lại, không tự thử lại.
- Trang web chỉ gửi mã băm của tài liệu, nên Bridgy không biết nội dung hoá đơn. Lịch sử ghi lại các mã băm đó.

## Giới hạn

- Chỉ hỗ trợ USB Viettel-CA V6 và trang EasyInvoice.
- Không có các chức năng khác của công cụ Windows (lấy dữ liệu từ cổng thuế, tự cập nhật).
- Bản build bằng `scripts/make-app.sh` chỉ ký ad-hoc (dùng trên máy build). Bản phát hành dùng `scripts/make-release.sh`.

## Gỡ bỏ

```bash
rm -rf /Applications/Bridgy.app ~/Library/Application\ Support/Bridgy
defaults delete vn.hanphuc.bridgy
```

## Phát triển

```bash
swift test                      # kiểm thử tự động (không cần USB)
swift run bridgy-cli certs "$HOME/Library/Application Support/Bridgy/viettel-ca_v6.dylib"      # liệt kê chứng thư còn hạn
swift run bridgy-cli sign-test "$HOME/Library/Application Support/Bridgy/viettel-ca_v6.dylib"  # ký thử, có hỏi PIN
```

## Phát hành

Bản phát hành được ký Developer ID (hardened runtime), notarize và staple vào tệp `.dmg`.

Cài đặt một lần: lưu thông tin notarize vào Keychain (cần app-specific password tạo ở appleid.apple.com):

```bash
xcrun notarytool store-credentials bridgy-notary --apple-id <Apple ID> --team-id <Team ID>
```

Mỗi lần phát hành (tăng `CFBundleShortVersionString`/`CFBundleVersion` trong `scripts/make-app.sh` trước):

```bash
BRIDGY_SIGN_IDENTITY="<SHA-1 của Developer ID Application>" scripts/make-release.sh
```

Kết quả: `build/Bridgy-<phiên bản>.dmg`.

### Phát hành bằng GitHub Actions

Đẩy một tag dạng `v0.2.0` thì workflow `Release` build, ký, notarize và đăng `Bridgy-0.2.0.dmg` kèm mã SHA-256 lên GitHub Releases. Workflow đọc các secret sau trong environment `release`:

| Secret | Nội dung |
|---|---|
| `DEVELOPER_ID_P12_BASE64` | Chứng chỉ Developer ID Application kèm khoá riêng (.p12), mã hoá base64 |
| `DEVELOPER_ID_P12_PASSWORD` | Mật khẩu của tệp .p12 |
| `NOTARY_KEY_P8_BASE64` | Khoá App Store Connect API (.p8), mã hoá base64 |
| `NOTARY_KEY_ID` | Key ID của khoá đó |
| `NOTARY_ISSUER_ID` | Issuer ID |

Workflow `CI` chạy test và build (ký ad-hoc) cho mỗi lần đẩy lên `main` và mỗi pull request; nó không dùng secret nào. Entitlement `disable-library-validation` (`scripts/Bridgy.entitlements`) là bắt buộc vì driver Viettel chỉ ký ad-hoc; Bridgy kiểm tra SHA-256 của driver trước khi nạp.

## Giấy phép

MIT, xem [LICENSE](LICENSE). Driver Viettel-CA là phần mềm có bản quyền của Viettel-CA, không đi kèm Bridgy.
