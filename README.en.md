# ClipToGIF

[简体中文](README.md) · **English**

Turn a few seconds of a screen recording or video into a looping GIF on your Mac. Scrub to the frames you want, preview the selection, then export it. Video playback and encoding happen locally.

## Interface languages

The editor supports nine languages: English, Simplified Chinese (简体中文), Traditional Chinese (繁體中文), Japanese (日本語), Korean (한국어), Spanish (Español), French (Français), German (Deutsch), and Arabic (العربية, right to left).

ClipToGIF uses the first supported language in your macOS preferences and falls back to English. In **System Settings → General → Language & Region**, reorder your preferred languages or set a language specifically for ClipToGIF under **Applications**. Reopen the app if macOS prompts you to do so.

## Run from source

Requires macOS 13 or later and Xcode.

1. Download or clone the repository and open `ClipToGIF.xcodeproj` in Xcode.
2. Select the **ClipToGIF** scheme and **My Mac**, then press **⌘R**.
3. The editor opens in your preferred supported language.

## Export your first GIF

1. Press **⌘O** or click **Import Video…**. Choose a video your Mac can play, such as an MP4 or MOV. The initial selection covers the first three seconds or the entire video if it is shorter.
2. Scrub to the first frame you want and click **Set Start**. Scrub to the end of the clip and click **Set End**.
3. Click **Preview Selection** to check the cut. The end must be later than the start.
4. Choose a size and frame rate, click **Export GIF…**, and pick a destination. You can cancel during export. When it finishes, click the filename to reveal the GIF in Finder.

| Export setting | Available values | Default |
| --- | --- | --- |
| Longest edge (preserves aspect ratio) | 320, 480, 720, 1080 px | 480 px |
| Frame rate | 5, 10, 12, 15, 20, 25 fps | 12 fps |

For example, selecting 0.75 to 2.75 seconds at 12 fps produces a two-second GIF with 24 frames.

## How encoding works

ClipToGIF uses SwiftUI for the editor and AVKit for playback. It looks for FFmpeg at the standard Homebrew paths `/opt/homebrew/bin/ffmpeg` and `/usr/local/bin/ffmpeg`. When available, FFmpeg generates a palette for the entire animation. Otherwise, the app extracts frames with AVFoundation and writes the GIF with ImageIO.
