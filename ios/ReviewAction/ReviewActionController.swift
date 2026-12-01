import UIKit

final class ReviewActionController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let label = UILabel()
        label.numberOfLines = 0
        label.font = UIFont.preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.text = SwipeSystem.localized(
            "Shared items cannot always be matched to the original photo. Open SwipeClean and select the intended photos again. Nothing is copied or deleted.",
            "공유 항목의 원본을 항상 정확하게 찾을 수는 없어요. SwipeClean에서 사진을 다시 선택해 주세요. 복사하거나 삭제하지 않습니다.",
            "共有項目の元写真を常に特定できるとは限りません。SwipeCleanで写真を選び直してください。コピーも削除も行いません。")
        let done = UIButton(type: .system)
        done.setTitle(SwipeSystem.localized("Done", "완료", "完了"), for: .normal)
        done.addTarget(self, action: #selector(finish), for: .touchUpInside)
        let cancel = UIButton(type: .system)
        cancel.setTitle(SwipeSystem.localized("Cancel", "취소", "キャンセル"), for: .normal)
        cancel.addTarget(self, action: #selector(closeWithoutRequest), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [label, done, cancel])
        stack.axis = .vertical
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor)
        ])
    }

    @objc private func finish() {
        if let url = SwipeSystem.shareMarker { try? Data().write(to: url, options: .atomic) }
        closeWithoutRequest()
    }

    @objc private func closeWithoutRequest() {
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
