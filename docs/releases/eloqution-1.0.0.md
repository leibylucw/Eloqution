# Eloqution 1.0.0

The NVDA add-on and the iOS and Mac app now share one version, one build number (1), the same speech settings and the same defaults.

## New name

- The NVDA and Linda add-on and the iOS and Mac app were ReLoq C and are now **Eloqution**. Eloqution is based on ReLoq C 2.7.0 by Karl Eick and contributors.
- It has its own identity and can be installed beside ReLoq C. Neither replaces the other.
- Choose your voice and settings again. The app can import a settings file exported from ReLoq C. Pronunciation dictionaries must be added again.
- SAPI5, Speech Dispatcher and Android keep the ReLoq C name for now.

## Speech rate

- A rate percentage sounds the same in NVDA, VoiceOver, SAPI5 and Speech Dispatcher when each uses the universal speech rate. The engine defines the scale. Rate boost remains a separate setting; set it the same way everywhere.
- NVDA always uses the universal rate. In the iOS and Mac app it is now on by default. In SAPI5 and Speech Dispatcher it is an option.

## Capitals inside words

- **Split camel-case words** is now on by default in the NVDA add-on and the app, so “iMessage” is read as two words in both.
- The add-on keeps a letter followed by a number, such as “A4”, whole.

## NVDA add-on

- **Volume gain** raises the output by 3, 6, 9 or 12 dB. A limiter prevents clipping.
- **Voice model** switches the current voice between male and female.
- **Use a fixed ECI speed**, under **Eloqution → Exact speech rate**, sets an exact speed from 0 to 250.
- The add-on panel shows the build number. Update checks use this repository's releases.

## iOS and Mac app

- New installations use the universal rate, a sample rate of 11.025 kHz and 150 words per minute as the starting value for that scale, as in NVDA.
- **Give dictionaries priority over camel case** and **Reset pause durations to defaults** are available.
- Settings have the same names as in NVDA, and the app shows its version and build.
- Volume gain now runs in the shared engine.
- The Mac app is for Apple silicon only. Intel Macs are no longer supported.

## Differences that remain

- The app lists Taiwanese Mandarin separately. NVDA uses Mandarin for it.
- Settings export and saving an IPA with settings exist only in the app. Update checks for the add-on itself exist only in NVDA.
- Android doesn't have the universal speech rate yet.
