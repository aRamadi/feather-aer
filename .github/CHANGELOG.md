# Changes

The section for a version is shown in Risha's source and on its release.

## 3.8.0

- **Sign and install in one tap.** With "Sign and Install After Download" on, Get in a source downloads an app, signs it and opens the install. It's off until you turn it on in Settings > Signing Options.
- Risha fills in the version and name of an extension that has none when it signs an app. iOS can refuse to install an app without them.
- Metal shader caches in an app are left alone when it's signed. They were taken for programs before, which put errors in the log.

## 3.7.0

- Everything in the app is now named Risha, including its database, settings and local server. What you have is moved to the new names the first time it opens: apps, certificates, settings, the local certificate and paired Apple TVs. You don't have to install the local certificate again.
- Older backups can still be restored.
- Risha asks before going back to a version from before 3.7.0, as those can't find what's under the new names.

## 3.6.2

- Risha is now called Risha.app inside its package and in its logs. Updates and your data aren't affected.

## 3.6.1

- Shrink While Scrolling works again. In 3.6.0 the tab bar could stay large until you reached the bottom of a page. It now shrinks as you scroll down, and comes back as soon as you scroll up.

## 3.6.0

- **Update and install in one tap.** Updating an app downloads it, signs it like last time and opens the install. From this version on, Risha keeps every option you sign an app with: name, icon, tweaks from Saved Tweaks and the rest. For apps you signed before, it reuses the ID, shared app data and keychain.
- **Check before signing.** Risha warns you if an app is still encrypted, needs a newer iOS, is for iPad only or won't fit, or if the certificate has expired, is revoked or doesn't include your iPhone. You can still sign it.
- **Install errors in plain language,** with the cause and what to do. When iOS shows an error by itself, look it up in Settings > Logs.
- **Links ask first.** A link can't add a certificate or a source by itself anymore, or have your certificate sent to a website.
- With Shrink While Scrolling on, the tab bar comes back as soon as you scroll up.

## 3.5.4

- Import from URL fills in a copied link to an .ipa by itself. iOS may ask if Risha can paste.
- It also has a Paste button, which works without iOS asking.
- You can leave out https:// when you type a link.
- Risha's source has a permanent address in its repository. The one before it still works.

## 3.5.3

Fixes from a review of the whole app:

- A failed download no longer stays stuck in the list or keeps Risha running in the background, which used battery.
- A damaged .deb or app shows an error instead of closing Risha.
- A package with no app in it says so instead of doing nothing, and .IPA in capital letters works.
- Clearing temporary files also clears those with spaces in their names.
- Reset on the signing screen brings back your automatic tweaks and other usual options.
- Extensions you add as tweaks lose their old signature first.
- Exporting an app tells you if it didn't work.
- Permissions with a number in them are signed correctly.
- Leftover code and files are gone.

## 3.5.2

- The days left on your certificate look like the other buttons, and only become a solid orange or red with a warning icon in the last 30 days. That way they can't be mistaken for your theme color.

## 3.5.1

- The days left on your certificate are shown in your theme color instead of green. They still turn another color when it's about to expire.

## 3.5.0

- Tweaks can now be .framework, .bundle and .appex files too, not only .dylib and .deb.
- Add a .zip or a folder of tweaks, and it's kept as a group that's added to an app as one. You can also make your own groups.
- Have a tweak added automatically to every iPhone and iPad app, or only to the apps you pick. Tap it in Settings > Tweaks.

## 3.4.2

- Settings > Updates works again if your certificate's profile is for another ID than this copy of Risha has. It said none of your certificates could update it.
- If none of them can, it says why for each one.
- Risha has its own theme colors, from its icon: Risha, Risha Bright and Risha Sand. They take the place of Default, V2 and Berry.

## 3.4.1

- Settings > App Icon only has Risha's own icons now. If you chose one of the others, it goes back to the default one.
- The checkmark in App Icon follows the icon you choose, and you're told if it couldn't be changed.

## 3.4.0

- Settings > Storage Used > Temporary Files lists what's there, with what each one is from and its size. Delete one, clear those older than an hour, or clear all of them.

## 3.3.0

- Settings > Backup saves everything to one password-protected file: certificates, sources, settings, signing history, logs, pairings, apps and tweaks. Apps and tweaks can be left out. Restore it in any copy of Risha, also one with another bundle ID.
- Risha has its own icon, with dark and tinted versions. Settings > App Icon has an inverted one too.
- Risha's bundle ID is now com.ramadi.risha. Update from Settings > Updates and it replaces the copy you have, keeping its apps, certificates and settings.
- If you're on 3.1.0 or older, install 3.2.0 first. Older versions don't recognise the new ID as an update.
- If you sign it yourself with the new ID instead, it's installed next to the old copy, as a new app with nothing in it. Make a backup in the old copy and restore it in the new one to move over.
- Links that start with risha:// work.

## 3.2.0

- The app is now called Risha. It installs over the copy you have, and keeps your apps, certificates and settings.
- Risha has its own project page, github.com/aRamadi/risha. Sources you've already added keep working.

## 3.1.0

- Signing log: see each step live while an app is signed, with warnings and errors in color. It covers every tweak: what was in it, where it was added, and why if it couldn't be.
- Each app you sign gets its own log. Find them in Settings > Logs, next to the install logs, or with Show Log when signing several apps.
- If signing fails, you can read the log, go back to the options and try again.
- An app that couldn't be signed is no longer added to the Library as if it was. Risha now says why, such as a certificate that couldn't be opened.

## 3.0.0

- Updates, in Settings: check for a new Risha, read what changed, then download, sign and install it with one tap. You can also go back to an older version. Checking when Risha opens is off unless you turn it on.
- Info.plist editor: when signing an app, open Modify > Info.plist to add, change or remove entries, pick background modes, or edit it as text.
- Fix File Picker: a signing option for apps where nothing happens when you pick a file.
- Enable iPhone Duo Support: a signing option that fills the unfolded screen. Apps that wouldn't open with it are signed without it, and you're told.
- Signing options are grouped again, with a short explanation under the ones that need it.
- Tab bar settings, in Appearance: show or hide names, shrink while scrolling (iPhone with iOS 26 or later), and choose the tab Risha opens on.
- Storage Used, in Settings: see what takes up space, delete the biggest apps and archives, and clear what isn't needed.
- Ignore an app's updates by swiping left on it in the updates list.
- About has new credits, sources and licenses. The repository and feedback links go to Risha.

## 2.20.0

- Updates: the arrows button in your Library now lists every app with a newer version in its source. Update one or all of them. It also tells you which sources couldn't be checked.
- Sign several apps at once: tap Edit in your Library, choose the apps, then tap Sign. Each app can be signed like last time, and one that fails doesn't stop the rest.
- Downloads with the same file name no longer overwrite each other.

## 2.19.1

- Risha no longer deletes your apps and certificates when its database can't be opened. It tells you what's wrong and lets you try again. Only you can choose to start over.
- The certificate you selected stays selected when you add or delete others. After importing a renewed certificate, tap it to start using it.
- Apps that aren't for Apple TV start with an iPhone & iPad certificate, even if an Apple TV one is selected.
- If a tweak can't be added to an app, signing stops and tells you which one. If it's only an extension, the app is signed and you're told.

## 2.19.0

- Saved tweaks: add .dylib and .deb files once in Settings > Tweaks, then tap the ones to inject when signing.
- Signing an app again with a newer copy of a tweak replaces the old one.
- With a wildcard certificate, the app and each extension are signed with their own ID. This fixes changing the icon inside some apps. Other certificates sign as before.

## 2.18.0

- Last Signed With follows the certificate you've selected, and only shows how the app was signed with that one. If you change certificate, what you used from the history is undone.
- Signing History is grouped by certificate.
- Risha remembers the shared group an app uses with each certificate.

## 2.17.0

- Install Log, in Settings and on the install sheet, lists each step of an install with its time, what the Apple TV reports, and any error. You can copy it to share.
- A warning when an install makes no progress for two minutes.

## 2.16.1

- Fixed importing apps shared or opened from other apps, such as Telegram, when nothing happened after Risha opened. If it still can't, it says why.

## 2.16.0

- Separate Keychain, in signing Properties, keeps an app's saved logins apart from other apps signed with the same certificate. It stays on for updates of apps signed with it. Turning it on for an app you already have signs you out of it once.

## 2.15.0

- Signing History, in Settings, lists the bundle ID, keychain groups and shared groups each app was signed with. When you sign an app again, you can use the same ones with a tap.
- Search in the entitlements editor, including for ones your certificate allows that aren't in the list.

## 2.14.0

- Unique IDs: sign an app with an ID that starts with your certificate's, so more than one can be installed. It's in Identifier and under Fix Shared App Data.
- Choose which shared group each app uses. Risha picks one that no other app has, and remembers it for updates.

## 2.13.1

- Fix Shared App Data also changes the group in the app's Info.plist and other property lists, which some apps use to find it.
- Fix Shared App Data signs the app with only the group it uses, and not every group your certificate allows.
- Fix Shared App Data is on the main signing screen, with the app's groups and what each will become.
- Removed Force the App's Shared Groups, as those apps don't install.

## 2.13.0

- Fix Shared App Data, in signing Properties, makes an app and its extensions share data through a group your certificate allows. Try it if widgets or Top Shelf stay empty after signing.

## 2.12.2

- The signing screen lists an app's extensions, such as widgets and Top Shelf, and shows whether each gets your certificate's profile.

## 2.12.1

- Add Profile to Extensions, in signing Properties, puts your certificate's profile in widgets, Top Shelf and other extensions. Some need it to find the data they share with the app.
- The entitlements screen shows which shared groups an app uses, and whether your certificate allows them.

## 2.12.0

- Edit an app's entitlements when signing it, in Modify > Entitlements. Anything your certificate doesn't allow is marked.
- Save entitlements as presets, and use them with other apps.

## 2.11.3

- Swiping and deleting tvOS apps in Library is smoother.
- Deleting any large app is instant, with its files removed in the background.

## 2.11.2

- Installs are faster and need less space: apps go to iOS straight from their files, without being packaged first.
- If installs fail or get stuck, turn on Compatible Installs in Settings > Installation to go back to the old way.

## 2.11.1

- The local certificate and Apple TV pairings are backed up, so updates shouldn't lose them.
- Apps are sent to iOS over plain HTTP inside the device, which is faster.

## 2.11.0

- Signing is faster.
- Certificates are grouped into iPhone & iPad and Apple TV.
- tvOS apps are labelled and show their wide icons in Library and Sources.
