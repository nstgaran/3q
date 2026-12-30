# Giao diện và chiến đấu

`OriginalScene.swift` dùng SpriteKit, không nạp mã ARM của APK. Dữ liệu CCBI được `tools/inspect-ccbi-tree.mjs` giải mã, gồm property/sequence/keyframe, rồi đưa vào manifest theo mã băm. Reader đối chiếu định dạng với Cocos2d-x 2.2.6:

- https://github.com/cocos2d/cocos2d-x/blob/cocos2d-x-2.2.6/extensions/CCBReader/CCBReader.cpp
- https://github.com/cocos2d/cocos2d-x/blob/cocos2d-x-2.2.6/extensions/CCBReader/CCBReader.h
- https://github.com/cocos2d/cocos2d-x/blob/cocos2d-x-2.2.6/cocos2dx/sprite_nodes/CCSpriteFrameCache.cpp
- https://github.com/cocos2d/cocos2d-x/blob/cocos2d-x-2.2.6/cocos2dx/textures/CCTexturePVR.cpp

Đây là reader mới dựa theo đặc tả định dạng, không chép implementation C++. PVR v2 hỗ trợ các pixel format thực tế trong gói này: RGBA4444, RGBA8888, RGB565; chỉ lấy mipmap nền. PNG dẫn xuất có chỉ mục nguồn/SHA-256 riêng. File gốc không bị sửa. Chưa hỗ trợ PVRTC hoặc CCBI phiên bản khác.

`Battle.swift` đối chiếu serializer native 1.1.10: PVPFightInfo::writeNoEnd 0x11c050c, PvpFightHeroInfo::writeNoEnd 0x11c0156, PvpTimeline::writeNoEnd 0x11c0452. Mẫu 86 byte ở `evidence/pvp-native-example.bin` sinh bởi native-fixture.c từ các object mới, không đọc tài khoản thật. Native mode 0 được hỗ trợ; mode khác và gói thiếu/thừa byte bị từ chối. Cờ bit 0 chọn bên tấn công, bit 7 báo đối thủ gục, đối chiếu PVPFightScene::onFightingTimeline 0xc11b08.

Kết quả được server tính và lưu trước khi gửi opcode 5000015. Player chỉ xem replay; tạm dừng/đổi tốc độ không đổi thưởng và không đánh lại server. Nếu chỉ nhận danh sách 5000014 thay cho trận, client kết thúc chờ và báo lỗi, không tự tạo trận thắng. Hiện chưa tái hiện đủ buff, thú, hồi máu và hiệu ứng kỹ năng. Thanh máu đối thủ chỉ trừ đòn đánh thường; chưa thể coi là mô phỏng hoàn chỉnh cho đội hình có hiệu ứng đó.

Windows chỉ kiểm tra cú pháp, metadata, định dạng nhị phân và tài nguyên. Cần Xcode compile/test, simulator và iPhone trước khi công bố IPA. 3uTools ký gói đã biên dịch; không biên dịch Swift/SpriteKit.
