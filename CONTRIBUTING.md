# Contributing to PocketCode

Thanks for your interest in improving PocketCode! Bug reports, feature ideas and pull requests are all welcome.

## Getting started

1. Fork and clone the repository.
2. Open `PocketCode.xcodeproj` in Xcode 16 or later.
3. Select the **PocketCode** scheme and an iPhone simulator, then press **⌘R**.
4. Run the tests with **⌘U** before opening a pull request.

If you add, move or delete files, regenerate the project with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen
xcodegen generate
```

## Guidelines

- Swift 6 with strict concurrency. UI state lives in `@MainActor @Observable` models.
- Keep disk access off the main thread (`IO.run` / `IO.value`).
- No placeholder UI: every button and setting must do something real.
- Be honest about platform limits (for example, only JavaScript/TypeScript run on device).
- Add or update tests for logic changes (`PocketCodeTests/`).

## Reporting bugs

Please use the bug report template and include your iOS version, device model and steps to reproduce.
