// SwipeClean의 확정 아이콘 원본을 복사한다. 프로젝트 루트에서 실행한다.
// swift tool/generate_icon.swift <출력 PNG> [원본 PNG]
import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 2 || arguments.count == 3 else {
    fputs("사용법: swift tool/generate_icon.swift <출력 PNG> [원본 PNG]\n", stderr)
    exit(2)
}
let source = arguments.count == 3 ? arguments[2] :
    "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png"
let data = try Data(contentsOf: URL(fileURLWithPath: source))
guard data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
      let bitmap = NSBitmapImageRep(data: data),
      bitmap.pixelsWide == 1024, bitmap.pixelsHigh == 1024,
      !bitmap.hasAlpha else {
    fputs("원본은 알파 채널이 없는 1024×1024 PNG여야 합니다.\n", stderr)
    exit(1)
}
try data.write(to: URL(fileURLWithPath: arguments[1]), options: .atomic)
