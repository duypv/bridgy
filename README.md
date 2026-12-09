# Bridgy

Ký hoá đơn EasyInvoice bằng USB ký số Viettel-CA trên macOS, không cần Windows hay máy ảo.

Bridgy là một ứng dụng nhỏ trên thanh menu. Nó thay cho "Easy Invoice Signing Tool" (chỉ có bản Windows): trang EasyInvoice trong Chrome gửi yêu cầu ký tới Bridgy, Bridgy hỏi bạn xác nhận rồi ký bằng USB.

> **Dự án không chính thức.** Bridgy không liên quan tới, không được xác nhận hay hỗ trợ bởi EasyInvoice, Softdreams hay Viettel-CA. Các tên này chỉ dùng để mô tả phần mềm tương thích. Chữ ký số có giá trị pháp lý: bạn tự chịu trách nhiệm khi dùng Bridgy, xem [LICENSE](LICENSE).

## Bạn cần có

- Máy Mac chạy macOS 13 (Ventura) trở lên, chip Apple (M1, M2…) hoặc chip Intel.
- USB ký số Viettel-CA V6 (loại Feitian ePass2003) và mã PIN của USB.
- Trình duyệt Chrome (hoặc trình duyệt bạn vẫn dùng để vào EasyInvoice).
- Tệp cài đặt của Viettel-CA cho macOS, dùng để lấy driver (xem bước 1).

## Cài đặt

### Bước 1. Tải driver của Viettel-CA

Bridgy không đi kèm driver của Viettel-CA (đây là phần mềm có bản quyền của Viettel-CA), bạn cần tự tải về:

1. Vào <https://viettel-ca.vn/tai-ve>.
2. Tải **"Bộ phần mềm Token Manager V6 cho MacOS"**. Bạn sẽ có tệp `viettel-ca_v6_installer.dmg` (có thể nằm trong một thư mục nén `.zip`, hãy giải nén ra).
3. **Không cần cài** tệp này. Cứ để nó trong thư mục Downloads; Bridgy sẽ tự lấy driver từ bên trong.

### Bước 2. Tải và cài Bridgy

1. Vào trang [Releases](https://github.com/duypv/bridgy/releases/latest) và tải tệp `Bridgy-<phiên bản>.dmg` mới nhất.
2. Mở tệp `.dmg` vừa tải. Kéo biểu tượng **Bridgy** thả vào thư mục **Applications**.
3. Đóng cửa sổ và tháo ổ `Bridgy` (bấm nút ⏏ cạnh tên ổ trong Finder).

Bridgy được ký bởi nhà phát triển đã đăng ký với Apple và được Apple kiểm tra (notarize), nên macOS mở bình thường. Lần mở đầu tiên, macOS có thể hỏi *"Bridgy là ứng dụng tải từ Internet. Bạn có chắc muốn mở?"*: bấm **Mở**.

### Bước 3. Mở Bridgy lần đầu và cài driver

1. Mở **Applications** → bấm đúp **Bridgy**. Bridgy không hiện cửa sổ; nó nằm dưới dạng một biểu tượng nhỏ trên **thanh menu** (góc trên bên phải màn hình, gần đồng hồ).
2. Lần đầu, Bridgy hiện hộp chọn tệp *"Chọn tệp cài đặt của Viettel-CA"*. Chọn tệp `viettel-ca_v6_installer.dmg` đã tải ở bước 1 rồi bấm **Mở**.
3. Bridgy chép driver vào thư mục riêng của nó (`~/Library/Application Support/Bridgy/`). Không cần mật khẩu máy, không cài gì vào hệ thống.
   - Nếu Bridgy báo *"Driver khác bản đã kiểm thử"*: tệp bạn tải là bản mới hơn bản Bridgy đã thử. Bấm **Vẫn dùng** nếu bạn chắc chắn tệp tải từ trang của Viettel-CA; nếu không, bấm **Bỏ**.

Nếu lỡ bấm Huỷ, mở menu của Bridgy và chọn **Cài driver Viettel-CA…** để làm lại.

### Bước 4. Cắm USB và kiểm tra

Cắm USB ký số rồi bấm vào biểu tượng Bridgy trên thanh menu. Khi mọi thứ sẵn sàng, menu hiện:

- *Đang chờ EasyInvoice ở cổng 8139*
- *USB ký số: đã cắm*

Biểu tượng trên thanh menu cho biết trạng thái:

| Biểu tượng | Ý nghĩa |
|---|---|
| ✍︎ chữ ký | Sẵn sàng ký |
| ✎ bút gạch chéo | Chưa cắm USB (hoặc chưa cài driver) |
| ⚠︎ tam giác | Có lỗi, bấm vào để xem |

### Bước 5 (nên làm). Cho Bridgy tự mở khi bật máy

Bridgy phải đang chạy thì mới ký được. Để khỏi phải nhớ mở nó mỗi ngày:

1. Mở **Cài đặt hệ thống** (System Settings) → **Cài đặt chung** (General) → **Mục đăng nhập** (Login Items).
2. Trong phần *Mở khi đăng nhập*, bấm **+**, chọn **Bridgy** trong Applications.

## Cách dùng

1. Mở Bridgy (nếu chưa mở) và cắm USB.
2. Vào EasyInvoice trên Chrome và bấm ký hoá đơn như bình thường.
   - Lần đầu, Chrome có thể hỏi trang EasyInvoice có được *truy cập các thiết bị khác trên mạng cục bộ* không: bấm **Cho phép**. Đó là kết nối từ trang web tới Bridgy trên chính máy bạn.
3. Bridgy hiện hộp xác nhận ghi rõ **trang web**, **chứng thư** và **số tài liệu** sẽ ký. Kiểm tra rồi bấm **Ký**.
   - Nút mặc định là **Huỷ**, nên lỡ bấm phím Enter cũng không ký nhầm.
   - Chỉ bấm Ký khi bạn vừa bấm ký trên EasyInvoice. Thấy hộp xác nhận mà bạn không yêu cầu thì bấm Huỷ.
4. Lần ký đầu tiên sau khi cắm USB, Bridgy hỏi **mã PIN**. Các lần sau không hỏi lại cho tới khi bạn rút USB hoặc chọn **Quên PIN**.

Nếu USB có nhiều chứng thư còn hạn, Bridgy hỏi bạn chọn chứng thư. Tích *"Đặt làm mặc định"* để lần sau khỏi hỏi.

Các mục trên menu của Bridgy:

- **Chọn chứng thư…**: chọn chứng thư để ký, đặt hoặc bỏ chứng thư mặc định.
- **Lịch sử ký…**: mọi yêu cầu Bridgy đã nhận, kể cả yêu cầu bị huỷ hoặc lỗi.
- **Quên PIN**: đăng xuất khỏi USB; lần ký sau sẽ hỏi PIN lại. Nên dùng khi rời máy. Rút USB cũng có tác dụng tương tự.
- **Trang được phép…**: các tên miền được tin cậy (mặc định là `easyinvoice.vn` và `easyinvoice.com.vn`) và các trang bạn từng cho phép hoặc từ chối.
- **Thoát Bridgy**.

## Xử lý sự cố

**Bấm ký trên EasyInvoice nhưng không có gì xảy ra, hoặc trang báo chưa cài công cụ ký**
- Kiểm tra Bridgy đang chạy (có biểu tượng trên thanh menu). Nếu không, mở lại từ Applications.
- Mở menu Bridgy, dòng đầu phải là *Đang chờ EasyInvoice ở cổng 8139*.
- Nếu Chrome từng hỏi quyền *truy cập mạng cục bộ* và bạn bấm Chặn: bấm biểu tượng bên trái thanh địa chỉ trên trang EasyInvoice → bật lại quyền đó → tải lại trang.

**Menu báo "Cổng 8139 đang được chương trình khác sử dụng"**
Có chương trình khác (thường là một công cụ ký khác) đang chiếm cổng này. Thoát chương trình đó rồi mở lại Bridgy.

**Menu báo "USB ký số: chưa cắm" dù đã cắm**
Rút USB ra, đợi vài giây rồi cắm lại (nên cắm thẳng vào máy, không qua bộ chia). Nếu vẫn không được, thoát Bridgy và mở lại.

**Bridgy hỏi "Cho phép trang này dùng USB ký số?"**
Một trang **không thuộc EasyInvoice** đang muốn dùng USB của bạn. Chỉ bấm **Cho phép** nếu bạn biết rõ trang đó (ví dụ tên miền riêng của nhà cung cấp hoá đơn của bạn); nếu không, bấm **Từ chối**.

**Nhập sai PIN**
Bridgy báo còn bao nhiêu lần thử và không tự thử lại. Nhập sai quá số lần cho phép thì USB bị khoá; khi đó phải liên hệ Viettel-CA để mở khoá.

**Bridgy báo "Tệp driver Viettel-CA đã bị thay đổi kể từ lúc cài"**
Vì an toàn, Bridgy không dùng driver đã bị sửa đổi. Chọn **Cài driver Viettel-CA…** trong menu và chọn lại tệp `.dmg` của Viettel-CA.

## Cập nhật

1. Tải bản mới ở trang [Releases](https://github.com/duypv/bridgy/releases/latest).
2. Thoát Bridgy (menu → **Thoát Bridgy**).
3. Mở tệp `.dmg` mới, kéo Bridgy vào Applications, chọn **Thay thế**.

Driver, chứng thư mặc định, lịch sử và danh sách trang được phép vẫn giữ nguyên.

## Gỡ bỏ

1. Thoát Bridgy, rồi kéo **Bridgy** trong Applications vào Thùng rác.
2. Để xoá luôn driver, lịch sử và cài đặt, mở ứng dụng **Terminal** và chạy:

```bash
rm -rf ~/Library/Application\ Support/Bridgy
defaults delete vn.hanphuc.bridgy
```

## An toàn

- Bridgy chỉ nhận kết nối từ chính máy này (`127.0.0.1:8139`), không gửi dữ liệu đi đâu.
- Chỉ các trang `https` thuộc tên miền tin cậy được gửi yêu cầu mà không hỏi. Trang khác phải được bạn cho phép.
- Mỗi yêu cầu ký đều cần bạn bấm xác nhận; nút mặc định của hộp xác nhận là "Huỷ".
- Bridgy từ chối nạp driver nếu tệp driver bị thay đổi sau khi cài.
- Bridgy không lưu PIN. Nhập sai PIN thì Bridgy dừng lại, không tự thử lại.
- Trang web chỉ gửi mã băm của tài liệu, nên Bridgy không biết nội dung hoá đơn. Lịch sử (lưu trên máy bạn, chỉ tài khoản của bạn đọc được) ghi lại các mã băm đó.
- Chỉ tải Bridgy từ trang [Releases](https://github.com/duypv/bridgy/releases) của dự án. Mỗi bản có kèm tệp `.sha256` để đối chiếu; bản thật được ký bởi *Developer ID Application: Duy Pham (QC9863LA98)*.

## Giới hạn

- Chỉ hỗ trợ USB Viettel-CA V6 và trang EasyInvoice.
- Không có các chức năng khác của công cụ Windows (lấy dữ liệu từ cổng thuế, tự cập nhật).
- Trên Mac chip Intel mới thử qua Rosetta, chưa thử trên máy Intel thật. Nếu bạn dùng máy Intel, hãy báo kết quả ở mục [Issues](https://github.com/duypv/bridgy/issues).

## Phát triển

Cần Xcode hoặc Xcode Command Line Tools.

```bash
scripts/make-app.sh             # build build/Bridgy.app (universal, ký ad-hoc, chỉ dùng trên máy build)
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

Mỗi lần phát hành (`BRIDGY_VERSION` đặt số phiên bản, `BRIDGY_BUILD` đặt số build):

```bash
BRIDGY_VERSION=0.2.0 BRIDGY_BUILD=4 BRIDGY_SIGN_IDENTITY="<SHA-1 của Developer ID Application>" scripts/make-release.sh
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
