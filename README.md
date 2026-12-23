# SelfiePrompt (formerly PromptFlow Studio)

A native SwiftUI teleprompter and script workspace for iPhone, iPad, and Mac: write scripts, prompt from them, record a take, and caption it.

## Features

- Project library with search, sorting, favorites, folders, duplication, and a recoverable trash
- Script editor with autosave, word count, speaking time, and `## ` section markers
- Teleprompter with countdown, speed, text size, margins, guide line, mirror mode, and drag to reposition
- Front camera recording with the script scrolling beside the lens
- Save finished videos to Photos or share them
- Captions from the script or speech recognition, with timeline editing, styles, and subtitle export

## Build

Open `PromptFlowStudio.xcodeproj` in Xcode 16 or newer, choose your team under Signing & Capabilities, and run. There are no third-party dependencies.

```sh
xcodebuild -project PromptFlowStudio.xcodeproj -scheme PromptFlowStudio \
  -destination 'platform=iOS Simulator,name=iPhone 17' test
```

Read `AGENTS.md` and `PLAN.md` before making changes.

## Where this came from

This repository combines three earlier versions of the app: PromptFlow Starter, PromptFlow Foundation v0.1, and PromptFlow Studio. Studio is the base. Folders, duplication, the countdown, margins, and the guide line setting came from Foundation, and scrolling to the measured end of the text came from Starter.
