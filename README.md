# 合得上！

单机收纳解谜首关 mock。把三件物品拖进药盒，滑到半合预览，再合拢。高药瓶在浅格会顶盖，展开后可以保留布局再调整。也可先点物品再点目标左上格。

- Windows 直接用浏览器打开 web/index.html，无需安装依赖。
- iPhone 使用原生 SwiftUI，支持 iOS 16 及以上。开合由滑块模拟，未接传感器。两端分别实现相同规则。
- macOS 安装 Xcode 后运行 swiftc ios/Puzzle.swift tests/main.swift -o /tmp/check-puzzle && /tmp/check-puzzle 测试规则，再运行 bash ios/build.sh。
- GitHub Actions 在 main 推送时自动构建。下载 FoldToFit-unsigned 工件并解压，得到未签名的 IPA。使用自己的签名和匹配的描述文件后才能安装。无需上传证书。

本轮不含旋转、多层、存档和联网。代码与素材的许可证尚未选定。
