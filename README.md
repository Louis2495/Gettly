# Gettly

Gettly is a native iPhone workspace for a Kanban board, notes, recordings, and spoken productivity commands. It stores data in the app's Application Support directory using an atomic JSON file and separate CAF audio files. It does not require an account, server, or third-party package.

## Build and run

1. On a Mac with Xcode 26 or later, open `Gettly.xcodeproj` and choose the **Gettly** scheme. The deployment target is iOS 17. Builds made with the iOS 26 SDK expose AlarmKit when running on iOS 26 or later.
2. Choose an iPhone simulator and run with **⌘R**. To run on an iPhone, select your development team under **Signing & Capabilities**. If needed, change the app's bundle identifier to one available to your team.
3. Run the portable parser, board, persistence, and reminder-plan tests from the checkout with `swift test` using Swift 6.0 or later.

For a simulator build from the terminal:

```sh
xcodebuild -project Gettly.xcodeproj -scheme Gettly \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## Voice capture

The board and writing page share one capture flow. The Gettly **Start Voice Capture** App Intent and the `gettly://voice/start` URL route open the same capture screen. The screen waits for the app to be active, requests Microphone and Speech Recognition access when needed, and starts automatically. It stops recording when the app goes to the background. The first system permission prompts and any device unlock require interaction. Speech processing uses the device when supported for the locale, with Apple Speech service availability governing other sessions. The command parser handles English commands.

Use **Settings → Voice Shortcuts** in Gettly for setup. In Shortcuts, make a shortcut with Gettly's **Start Voice Capture** action. Run it in Shortcuts, say “Siri, start voice capture in Gettly,” assign it to either gesture under **Settings → Accessibility → Touch → Back Tap**, or select it under **Settings → Action Button → Shortcut** on an iPhone with an Action Button.

The Accessibility Shortcut for triple-clicking the Side Button exposes Apple's supported accessibility options. Gettly does not register for that gesture or as a default Side Button conversational app. The foreground App Shortcut is the supported route implemented for Siri, Action Button, and Back Tap. Default conversational-app integration requires separate platform eligibility and was not verified in this environment.

## Reminders and alarms

Gettly requests notification permission when a local reminder is first scheduled. Daily and weekly reminders repeat at the next matching calendar time. Completing, archiving, or deleting a task cancels its associated alert. A reminder after an alarm command is labeled **Reminder notification** when AlarmKit is unavailable. On iOS 26 or later, a **Gettly system alarm** requests separate permission through AlarmKit and belongs to Gettly. It does not create an entry in Apple's Clock app.

## Validation checklist

The Swift tests cover the supplied English command scenarios, ambiguous times, multi-action review, board moves, date-only deadlines, atomic storage, and reminder trigger calculations. Run these app checks on Apple platforms:

| Where | What to verify |
| --- | --- |
| Simulator | Add, edit, recolor, duplicate, archive, restore, and delete a task. Move a card between columns, reorder within a column, and use the **Move to** menu. Add, rename, reorder, and delete a column with tasks. Verify moved tasks remain present. |
| Simulator | Set due dates with and without times. Verify Today, Tomorrow, This week, and Overdue. Complete and undo a task. Open Settings and verify light and dark appearance and large Dynamic Type. |
| Simulator | Create, edit, search, and delete notes. Force quit and relaunch, then verify tasks, column order, notes, and settings. |
| Simulator and iPhone | Allow notifications, schedule a reminder for several minutes ahead, and verify delivery in foreground and background. Reschedule before delivery and confirm only the new time fires. Repeat with completion, archive, and deletion to verify cancellation. Deny permission and confirm the app surfaces the error. |
| iPhone | Start capture from Board and Writing. Test fresh permissions, denial, enabling access in Settings, pause/resume, stop/cancel, partial transcription, recording playback, transcript edit and save, and returning to the previous tab. Background Gettly while listening and check that recording stops. |
| iPhone | Run the shortcut from Shortcuts, Siri, double and triple Back Tap, and the Action Button where fitted. Test cold launch, warm launch, and a locked launch that requires unlocking. Verify the listening screen opens directly and starts without tapping the microphone after permissions are granted. |
| iPhone with iOS 26+ | Confirm an AlarmKit alarm, verify it rings, edit and cancel it, and test denied alarm permission. Use an earlier iOS version to check the correctly labeled notification fallback. |
| iPhone | Speak the commands in `Tests/GettlyCoreTests.swift`. Verify that ambiguous dates and task matches can be edited before confirming, that confirmed changes appear in the board, and that opting in to immediate execution only affects clear single task or reminder commands. |

Linux does not have Xcode, an iOS simulator, or a physical iPhone attached. iOS build, signing, and device checks require Apple hardware.
