import UIKit

/// Developer key row shown above the software keyboard. Shows autocomplete suggestions first,
/// followed by the user's configurable keys and a dismiss button.
final class KeyboardToolbar: UIInputView {
    var onKey: ((String) -> Void)?
    var onSuggestion: ((String) -> Void)?
    var onDismiss: (() -> Void)?

    private let scrollView = UIScrollView()
    private let stack = UIStackView()
    private let suggestionStack = UIStackView()
    private let keyStack = UIStackView()
    private let separator = UIView()
    private let dismissButton = UIButton(type: .system)
    private var haptics = true
    private var accent: UIColor = .systemBlue
    private var dark = true
    private var keys: [String] = []
    private let feedback = UIImpactFeedbackGenerator(style: .light)

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 46), inputViewStyle: .keyboard)
        autoresizingMask = [.flexibleWidth]

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        stack.axis = .horizontal
        stack.spacing = 6
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        for s in [suggestionStack, keyStack] {
            s.axis = .horizontal
            s.spacing = 6
            s.alignment = .center
        }
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        separator.heightAnchor.constraint(equalToConstant: 24).isActive = true
        separator.backgroundColor = UIColor.separator
        stack.addArrangedSubview(suggestionStack)
        stack.addArrangedSubview(separator)
        stack.addArrangedSubview(keyStack)
        separator.isHidden = true

        dismissButton.setImage(UIImage(systemName: "keyboard.chevron.compact.down"), for: .normal)
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.accessibilityLabel = "Hide Keyboard"
        dismissButton.addAction(UIAction { [weak self] _ in self?.onDismiss?() }, for: .touchUpInside)
        addSubview(dismissButton)

        NSLayoutConstraint.activate([
            dismissButton.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -8),
            dismissButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            dismissButton.widthAnchor.constraint(equalToConstant: 40),
            scrollView.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: dismissButton.leadingAnchor, constant: -4),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -8),
            stack.centerYAnchor.constraint(equalTo: scrollView.frameLayoutGuide.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: 34),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(keys: [String], haptics: Bool, dark: Bool, accent: UIColor) {
        self.haptics = haptics
        self.accent = accent
        self.dark = dark
        dismissButton.tintColor = accent
        guard keys != self.keys else { return }
        self.keys = keys
        keyStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for key in keys {
            keyStack.addArrangedSubview(makeButton(title: key, isSuggestion: false))
        }
    }

    func setSuggestions(_ words: [String]) {
        suggestionStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for word in words { suggestionStack.addArrangedSubview(makeButton(title: word, isSuggestion: true)) }
        separator.isHidden = words.isEmpty
        suggestionStack.isHidden = words.isEmpty
        if !words.isEmpty { scrollView.setContentOffset(.zero, animated: false) }
    }

    private func makeButton(title: String, isSuggestion: Bool) -> UIButton {
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .medium
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: isSuggestion ? 10 : 0, bottom: 6, trailing: isSuggestion ? 10 : 0)
        config.baseBackgroundColor = isSuggestion ? accent.withAlphaComponent(0.22) : (dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 1, alpha: 0.9))
        config.baseForegroundColor = isSuggestion ? accent : .label
        var attributes = AttributeContainer()
        attributes.font = isSuggestion ? UIFont.monospacedSystemFont(ofSize: 14, weight: .medium) : UIFont.monospacedSystemFont(ofSize: 17, weight: .regular)
        config.attributedTitle = AttributedString(title, attributes: attributes)
        let button = UIButton(configuration: config)
        button.accessibilityLabel = Self.accessibilityName(for: title)
        if !isSuggestion {
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
        }
        button.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.haptics { self.feedback.impactOccurred() }
            if isSuggestion { self.onSuggestion?(title) } else { self.onKey?(title) }
        }, for: .touchUpInside)
        if !isSuggestion, ["←", "→", "↑", "↓", "⌫"].contains(title) {
            // Arrow keys repeat while held.
            let press = UILongPressGestureRecognizer(target: self, action: #selector(handleRepeat(_:)))
            press.minimumPressDuration = 0.35
            button.addGestureRecognizer(press)
        }
        return button
    }

    private var repeatTimer: Timer?

    @objc private func handleRepeat(_ gesture: UILongPressGestureRecognizer) {
        guard let button = gesture.view as? UIButton, let key = button.configuration?.attributedTitle.map({ String($0.characters) }) else { return }
        switch gesture.state {
        case .began:
            repeatTimer?.invalidate()
            repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.onKey?(key) }
            }
        case .ended, .cancelled, .failed:
            repeatTimer?.invalidate()
            repeatTimer = nil
        default:
            break
        }
    }

    static func accessibilityName(for key: String) -> String {
        switch key {
        case "⇥": "Tab"
        case "←": "Move Left"
        case "→": "Move Right"
        case "↑": "Move Up"
        case "↓": "Move Down"
        case "⌫": "Delete"
        case "{": "Open Brace"
        case "}": "Close Brace"
        case "(": "Open Parenthesis"
        case ")": "Close Parenthesis"
        case "[": "Open Bracket"
        case "]": "Close Bracket"
        case "<": "Less Than"
        case ">": "Greater Than"
        default: key
        }
    }
}
