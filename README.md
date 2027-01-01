# Tam Quốc Bùm Chíu — project iOS 1.1.10

## Luồng tướng và trang bị

Danh sách tướng mở đúng UID bản sao sở hữu vào `FightHeroDetail` và các khối chi tiết gốc. Có luồng chọn vị trí ra trận, xác nhận dùng một đạo cụ luyện, xem trang bị đang mặc/trong túi, mặc/tháo và cường hóa với giá/tỷ lệ lấy từ bảng hiện tại. Những thao tác này gọi giao thức VPS hiện có và đọc lại world; không tự thay cấp/chỉ số hoặc cấp vật phẩm ở client. Những chỉ số chiến đấu chưa có trong gói ITEM hiển thị `—`, không giữ số mẫu của CCBI. Bảo vật có vector tinh luyện được đọc theo độ dài thực thay vì cắt cố định108 byte.

Kiểm tra mới gồm vector tinh luyện theo sau bởi vật phẩm/thư, và dữ liệu mẫu `hero-progression.bin` sinh bằng serializer server. Script chụp Simulator nạp dữ liệu mẫu này riêng vào `.app` Simulator, chặn mọi lệnh chơi game trong chế độ `--ui-smoke`; dữ liệu mẫu không được đóng vào IPA. Không coi ảnh kiểm tra là đã đăng nhập hoặc thay đổi tiến độ trên VPS. Các màn bang/cửa hàng bang, chiến dịch và điều khiển/kết quả chiến đấu vẫn cần chuyển tiếp.

Màn vào game nạp nhóm nền `LoginBack` cùng CCBI; atlas đăng nhập Việt gốc được đóng kèm ở `Resources/GameContent/localized` với cặp plist/PNG riêng và SHA-256. Phần tài khoản dùng khung/nút/ô nhập từ APK, UIKit cung cấp bàn phím và nhập mật khẩu; không dùng Form iOS. Nhãn tự co theo chữ dùng anchor Cocos thay vì lấy căn trái của đoạn văn làm vị trí của cả nhãn. Hai workflow Codemagic và GitHub build thêm Simulator, chụp `entry.png` và `account.png` trong artifact để đối chiếu. Việc có mã này chưa chứng minh ảnh chạy đúng; xem kết quả build và ảnh chụp của đúng commit.

Đã build thành công Simulator và IPA chưa ký bằng GitHub Actions cho commit `a95727a`, đồng thời chạy chụp hai cảnh sau khi SpriteKit báo dựng xong: [kết quả build và ảnh](https://github.com/nstgaran/3q/actions/runs/52784955956). Ảnh đã được xem trực tiếp để sửa kích thước nút. Nhãn server tiếp tục rút gọn thành `S2 · Bùm Chíu`, cỡ18 để chừa12 điểm trước ảnh “Chọn” (đo bằng font đóng kèm). Mười biển tên Việt được chép nguyên tệp từ hotupdate Android, giữ kích thước PNG và khóa SHA-256. Không coi kiểm tra hai màn này là đã xác minh chơi đầy đủ hoặc toàn bộ giao diện iOS tương đương APK.

## Chuyển giao diện CCBI ngày 30/12

Luồng mở app dùng `GameEnter`, vào thành dùng `MainMenu` và thanh nút `MenuButton`. Các màn danh sách tướng sở hữu, túi đồ, thư và đọc/nhận thư, nhiệm vụ, danh sách đối thủ đấu trường, chiêu mộ, điểm danh tháng và quà đăng nhập đã có controller SpriteKit nạp các cảnh CCBI tương ứng và gắn dữ liệu từ `GameStore`. Renderer đã xử lý cỡ chữ dạng `FontSizeScale`, scale dạng số đơn, font đóng kèm và `CCScale9Sprite`. `check-scene-models.py` kiểm tra bộ giải mã đang dùng với 27 cảnh trong bước build Codemagic.

Phần này đang cần build và kiểm tra tương tác trên iOS. Các màn bang/cửa hàng bang, danh sách ải và phần điều khiển/kết quả trận vẫn còn SwiftUI; luồng tướng/luyện/trang bị và hộp thoại liên quan đã có controller giao diện gốc. Các nút lọc/phân trang của prefab danh sách cũng cần nối đầy đủ trước khi coi giao diện và thao tác tương đương APK. Kiểm tra cú pháp trên Windows đã đạt; kết quả macOS và ảnh Simulator cần đối chiếu theo đúng commit.

Project Swift/SwiftUI cho iPhone/iPad chạy iOS 15 trở lên, dùng chung dữ liệu và giao thức với server Android 1.1.10 ở `103.77.215.89`. Đây là mã nguồn client mới viết; không phải mã nguồn gốc trích xuất từ APK hoặc bản IPA cũ được đổi số phiên bản.

Đã viết: danh mục 253 mã tướng, ảnh đầu/toàn thân gốc, tên Việt theo dữ liệu đã đối chiếu; đăng ký/đăng nhập qua HTTPS, xác thực TCP bằng phiên do server cấp; đọc nhân vật, vật phẩm, thư, nhiệm vụ và tiến độ ải; xếp đội hình, nhận đính kèm thư, chiêu mộ (rượu/điểm tình bạn/miễn phí/vàng), dùng đạo cụ luyện tướng, mặc/tháo/cường hóa trang bị, nhận thưởng nhiệm vụ, điểm danh tháng/rương và quà đăng nhập, lập/xin vào bang, đọc thành viên, mua/làm mới cửa hàng bang. Mọi thay đổi gửi qua giao thức server hiện có, không tự cấp tài nguyên hoặc gửi kết quả thắng trận giả. Token chỉ giữ trong RAM, không lưu mật khẩu và không chứa tài khoản quản trị/khóa worker.

Giá/loại tiền cửa hàng, chi phí cường hóa, điều kiện nhiệm vụ và tên vật phẩm lấy từ bộ bảng 1.1.10. Các thao tác tiêu vàng có xác nhận trong app. Nút xếp đội hình chỉ hiện các vị trí server hỗ trợ; không gửi vị trí 0 để xóa tướng. Server từ chối thao tác (thiếu tiền, chưa đủ cấp, nhận trùng...) sẽ hiện lỗi và giữ phiên đăng nhập. Lịch điểm danh đọc đủ từng ngày và bốn rương, không đọc nhầm danh sách ngày thành công đã nhận. Khi quay lại ứng dụng, client yêu cầu tiến độ mới nếu kết nối còn hoạt động; nếu kết nối đã mất thì cần đăng nhập lại.

Đã bổ sung mã SpriteKit đọc cây giao diện gốc: 1.461 CCBI được giải mã thành JSON, giữ nguyên bản gốc và callback. Màn hình thành dùng MainMenu, MainMenubuildingCCB và các lớp ảnh kéo ngang MainMoveNode; các mục đã hỗ trợ mở chức năng tương ứng. Đấu trường đọc đối thủ thật, gửi yêu cầu tính trận tới server và phát lại timeline native: tấn công, sát thương, đổi tướng khi gục, tốc độ ×1/×2, tạm dừng và phần thưởng từ server. Không gửi kết quả thắng từ iOS. Bộ dựng tài nguyên giải mã 517 CCZ/PVR thành PNG, giữ ảnh gốc; atlas hỗ trợ định dạng 2/3, khung xoay và offset ảnh bị trim.

**Chưa build bằng Xcode hoặc chạy trên iPhone.** Đây là mã triển khai, chưa xác minh runtime iOS. Phần thành chính và nền/HUD trận dùng tài nguyên CCBI; danh sách tính năng và kết quả hiện còn SwiftUI. Renderer chỉ phát một phần track CCBI (position/scale/rotation/opacity/visibility/frame); chưa thực thi toàn bộ easing, callback âm thanh và custom node của Cocos. Hoạt ảnh tướng đọc plist; thiếu clip sẽ dùng ảnh toàn thân gốc. Chưa đủ hiệu ứng kỹ năng/buff/thú, Spine, PvE thủ thành, bang chiến và quản lý bang. Bộ tính native trên VPS cần vào được thế giới trước khi nhận việc; chỉ trạng thái systemd active chưa chứng minh tính trận hoạt động. Bản này chưa thay thế Android để chơi đầy đủ.

## Build và ký riêng

Trên macOS có Xcode đầy đủ, mở Terminal trong thư mục này:

```sh
python3 prepare-resources.py
bash build-unsigned.sh
```

Hoặc mở `TamQuocBumChiu.xcodeproj` để build trực tiếp. Không cần CocoaPods hay gói Swift bên ngoài. Script chạy kiểm tra lõi giao thức bằng `swift test`, sau đó build thiết bị ARM64 với `CODE_SIGNING_ALLOWED=NO`, rồi đóng gói IPA chưa ký tại:

`build/TamQuocBumChiu-iOS-1.1.10-unsigned.ipa`

Đưa IPA đã biên dịch vào quy trình ký 3uTools của bạn. Cần chữ ký/provisioning hợp lệ cho thiết bị; project không kèm chứng chỉ hoặc tài khoản Apple. Chưa xác minh việc cài bằng 3uTools với project này. Script build không đăng tải App Store hay công bố client lên trang chủ.

## Build bằng Codemagic

Project đã có sẵn [`codemagic.yaml`](codemagic.yaml) với workflow `ios_unsigned`. Codemagic sẽ chạy trên macOS, dùng Xcode 16.4, kiểm tra project, chạy `swift test`, build iOS Simulator và iPhone unsigned, rồi tạo artifact IPA chưa ký.

1. Đưa **toàn bộ thư mục `ios`** này vào một repository Git riêng hoặc đặt `ios` ở gốc repository.
2. Trên Codemagic, chọn **Add application**, kết nối repository và chọn cấu hình **Codemagic YAML**.
3. Chọn workflow `ios_unsigned`, sau đó bấm **Start new build**. Workflow không khai báo `triggering.events`, nên bạn tự khởi chạy từ giao diện Codemagic.
4. Tải artifact `TamQuocBumChiu-iOS-unsigned.ipa` sau khi build thành công.
5. IPA này chưa ký; cần ký bằng Apple Developer provisioning hoặc công cụ ký của bạn trước khi cài trên iPhone. Codemagic chưa được cấp certificate/provisioning trong project này.

`prepare-resources.py` tải và xác minh APK đã khóa SHA-256, sau đó materialize đủ `assets`, `data` và `scenes` theo manifest. Lần build đầu có thể mất nhiều phút vì APK khoảng 674 MB và tổng tài nguyên khoảng 723 MB; log `[resources]` sẽ hiển thị tiến độ tải/giải nén. Codemagic lưu cache `.cache`, tài nguyên đã materialize và texture để các build sau không lặp lại bước này. Không đưa mật khẩu, database hoặc file credential lên Codemagic.

Codemagic không thể chạy trên Windows local; bước build iOS cần máy macOS do Apple cung cấp. Hiện tại tôi chưa chạy build thật trên tài khoản Codemagic của bạn, nên IPA vẫn cần được xác minh bằng một build Codemagic thực tế.

## Chưa có Mac: build bằng GitHub Actions

1. Tạo repository **private** của bạn, đưa toàn bộ nội dung project vào gốc repository, gồm `.github/workflows/ios-unsigned.yml`. Không đưa database/credential của server vào repo.
2. Trong Actions, chọn **Build iOS IPA → Run workflow**.
3. Workflow chạy trên máy macOS của GitHub, tải đúng APK Android công khai đã khóa SHA-256, trích đúng danh sách tài nguyên, chạy kiểm tra Swift, build và lưu IPA trong artifact **TamQuocBumChiu-iOS-unsigned**.
4. Tải artifact, giải nén IPA rồi ký bằng công cụ của bạn.

Chỉ workflow thủ công; chưa có workflow nào được chạy từ phiên này. Tài nguyên gốc được tải khi build nên không cần commit hơn 600 MB ảnh/âm thanh vào Git. GitHub macOS runners hỗ trợ repository private; hạn mức/tính phí tùy tài khoản: https://docs.github.com/en/actions/reference/runners/github-hosted-runners . Cách chạy thủ công: https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow .

## Nguồn và đồng bộ

- APK gốc Tencent đúng game: SHA-256 `2e26ed22639df2a7311a466d1bf65d050fa9a6cefb7cc8c6c89e4ae816289825`.
- APK phát hành Android trên VPS: SHA-256 `d7f4a1c9eef166696a564c4dcca4bdaf9b693854dc25e91b6633eb5fce47ddb9`.
- `Resources/GameContent/manifest.json`: mã băm từng tài nguyên, không lấy số phiên bản từ tên file để suy đoán.
- `data/`: 564 CSV/XML từ bộ dữ liệu server, gồm các trường Việt đối chiếu theo ID/ảnh. Số cụm ải và tướng không có nghĩa tất cả tính năng của chúng đã được client iOS triển khai.
- `assets/`: ảnh, âm thanh, CCBI, PVR, Spine cùng nguồn Android; không kèm `.so`, DEX hoặc SDK thanh toán. `scenes/` là cây CCBI đã giải mã; `textures/` được tạo khi build từ PVR đã xác minh SHA-256. Không chỉnh nội dung ảnh hoặc vẽ chữ đè lên ảnh.
- `Sources/Core`: khung TCP 8 byte, gói gửi có sequence 64-bit và CRC32, kiểm tra giới hạn, ITEM 108 byte, ROLE_BASE 278 byte, thư và CampaignInfo 7 map.
- `Tests/Fixtures`: 19 tệp từ serializer server và một trận mẫu do thư viện native 1.1.10 sinh. Bao gồm UTF-8 Việt, UID lớn hơn `2^53`, khung TCP, dữ liệu cắt, nhiệm vụ/chiêu mộ, sự kiện, bang/cửa hàng, đội hình đấu trường và timeline native. Các bài Swift sẽ chạy bằng `swift test` khi có compiler; parser Windows không thay thế chạy test.

Đã kiểm tra trên Windows: parser Swift, cấu trúc project, 10.674 mã băm tài nguyên/metadata, PNG sau giải mã (CRC/kích thước), 179 tham chiếu sprite qua 20 cảnh thành/trận liên quan. APK gốc còn một số atlas cũ thiếu ảnh hoặc tọa độ vượt ảnh; xem `../evidence/ios-native-art-verification.json`. Không coi các atlas đó đã sửa hoặc mọi scene đã tương thích. Công cụ Node đăng nhập/đọc nhân vật QA bằng trường nền tảng iOS trên VPS; đây không phải chạy ứng dụng iOS.

Khi đổi tài nguyên Android/server, từ thư mục server chạy `node tools/prepare-ios-content.mjs`, `node tools/generate-ios-fixtures.mjs`, `node tools/verify-ios-content.mjs`, rồi tạo lại `resource-lock.json`/gói nguồn bằng `node tools/package-ios-project.mjs`. Cập nhật SHA APK phát hành trong công cụ đóng gói chỉ sau khi đã kiểm tra đúng file mới. Không chép toàn bộ bảng mới vào binary IPA 2015 vì cấu trúc bảng/giao thức khác nhau.
