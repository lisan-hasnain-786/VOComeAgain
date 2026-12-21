# VOComeAgain

VOComeAgain keeps a history of what VoiceOver says on your Mac. Press a shortcut, read back through it line by line, word by word or character by character, and copy what you need. It works entirely from the keyboard, and your history stays on your Mac and is erased when you quit.

## Install

1. Download `VOComeAgain.dmg` from the [latest release](https://github.com/lisan-hasnain-786/VOComeAgain/releases/latest).
2. Open it and copy VOComeAgain to your Applications folder.
3. Open VOComeAgain. macOS blocks it the first time, because it is not notarized by Apple. Close that message.
4. Open System Settings, go to Privacy & Security, and find the message about VOComeAgain. Choose Open Anyway and confirm.

After that it opens normally. You may need to choose Open Anyway again when you install a new version.

## Set up

VOComeAgain needs macOS 14 or later.

1. In VoiceOver Utility, choose General and turn on "Allow VoiceOver to be controlled with AppleScript".
2. Open VOComeAgain and allow it to control VoiceOver when macOS asks. It only reads the last spoken phrase.

If either step is missing, the window says so and has a button that opens the right place.

## Use it

Press Control Command Grave Accent (the key above Tab on US keyboards) in any app, or Command Tab to VOComeAgain. The history is one text document with a line for each phrase, oldest at the top. The shortcut puts you on the newest line, at the bottom.

- Up and Down Arrow read by line.
- Left and Right Arrow read by character. Add Option to read by word.
- Command Up Arrow goes to the top and Command Down Arrow to the bottom.
- Add Shift to any of these to select. Command A selects everything.
- Command C copies the selection, or the current line if nothing is selected.
- Command F finds text. Command G goes to the next match.
- Command 1 goes to the newest line.
- Command P pauses or resumes the history.
- Command Delete clears the history.
- Escape hides the window and returns you to the app you were in.

The text can be read and copied but not changed.

Change the shortcut, or open VOComeAgain at login, in Settings (Command Comma).

## Privacy

VOComeAgain keeps the words VoiceOver speaks, as text. It never records sound or uses the microphone. The last 500 phrases are kept in memory. They are never written to disk or sent anywhere. Nothing is added while an app is protecting password entry, and while VOComeAgain is in front.

## Limits

- VoiceOver has no way to tell other apps when it speaks, so VOComeAgain checks about 16 times a second. Speech that is cut off very quickly can be missed.
- VoiceOver sometimes speaks one item in parts. Each part can be its own line.
- Single letters, such as those spoken while you type, are left out.
- The same phrase spoken twice in a row is listed once.

## Build

Open `VOComeAgain.xcodeproj` in Xcode 16 or later. The VOComeAgain scheme runs the app and its tests, Install puts it in Applications, and Make DMG writes `dist/VOComeAgain.dmg`.
