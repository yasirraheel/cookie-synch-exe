Chrome Profile Picker v17 - 22 Dec 2026

How to run:
1. Extract the zip.
2. Double click "Chrome Profile Picker.bat".
3. The list shows every profile with full email, profile name, account name, subscription, status, note and folder.
4. Double click a profile to open it, or select it and press Enter, or click "Open Profile".
5. Search by email, name, subscription or note.
6. Click Refresh after creating a new profile.
7. Every input has English spell check. Wrong spelling gets a red underline, right click the word for suggestions.
8. Every action shows a notification at the bottom right: saved, opened, copied, refreshed, theme changed.
9. Note and Backup Codes boxes grow with the text so the full text stays visible.
10. Clicking a profile only shows its details. Click "Edit" to change them, then "Save". "Cancel" discards changes.
11. Click "Dark Mode" for dark theme. Your choice is remembered.

How to edit:
1. Select a profile in the list. Its details appear in the edit panel on the right.
2. Change the Profile Name, type the Subscription (Standard, Pro, or anything), mark the Status (Sold, Available, Reserved, Personal, etc.). Any status or subscription you type yourself is saved and appears in the dropdown next time, write a Note / Review, and store the Password, Authenticator / 2FA Secret and Backup Codes.
3. Click "Save". Subscription, status and note are saved in profile-data.json in this folder. Password, 2FA secret and backup codes are encrypted with Windows DPAPI for this Windows user before saving, never plain text. They only open on this Windows account, so keep your own backup elsewhere too.
4. The name also changes inside Chrome. Best to close Chrome before renaming, otherwise Chrome may write the old name back.
5. Profiles with no email signed in still show their saved name. If the Chrome name is a default, the account name is shown, and you can type your own name and save it.

Notes:
- The app only reads Chrome profile names and emails. It does not read passwords or cookies.
- Keep profile-data.json and picker-options.json next to the bat file, otherwise saved details will not show.
- Nothing to install. It runs on the PowerShell built into Windows.
- For a desktop shortcut, right click the bat file, Send to, Desktop (create shortcut).
