# EhViewer HarmonyOS

English · [简体中文](README.md)

<p align="center">
  <img src="entry/src/main/resources/base/media/app_icon.png" width="120" alt="EhViewer HarmonyOS app icon" />
</p>

EhViewer HarmonyOS is a HarmonyOS port of [Ehviewer_CN_SXJ](https://github.com/xiaojieonly/Ehviewer_CN_SXJ). It provides gallery browsing, search, reading, downloads, translation, and data migration on phones, tablets, foldables, and PCs.

## Download and installation

Download the latest unsigned HAP from [GitHub Releases](https://github.com/suibianqwe/Ehviewer_OHOS/releases). It can be installed with tools such as [Auto Installer](https://github.com/likuai2010/auto-installer).

- Current version `0.7.9`
- Package [`EhViewer_OHOS_0.7.9.hap`](https://github.com/suibianqwe/Ehviewer_OHOS/releases/download/v0.7.9/EhViewer_OHOS_0.7.9.hap)
- Target API: `26.0.0`
- Compatible API: `6.0.0(20)`

Devices running API 20 or later can install the app. SNI fronting enhancements are automatically skipped below API 23.

## User guide

See the [complete English user guide](docs/USER_GUIDE_EN.md) for first launch, login, search, split view, the reader, manga translation, downloads, network settings, and migration. A [Simplified Chinese guide](docs/USER_GUIDE.md) is also available.

> If covers or reader images do not load, first open `Settings → EH → Account configuration`, wait for the page to load, and return to the app so it can refresh the current site's account configuration. Then retry the failed image.

## Highlights

- Browsing: E-Hentai/ExHentai, home, subscriptions, popular, toplists, cloud/local favorites, history, and downloads.
- Search: keywords, multiple tags, uploaders, advanced filters, saved searches, search history, similarity search, and cover search.
- Gallery details: favorites, rating, system sharing, Torrent magnet links, archives, H@H, reading/posting comments, previews, similar galleries, and tag editing/voting/subscription/account blocking, separate from local filtering.
- Reader: horizontal/continuous reading, presets, gestures, rotation, adaptive two-page mode, border cropping, preloading, an embedded overlay reader, and an independent full-screen reader.
- Image processing: adjustments, system/API 26 Core Vision AI upscaling, and SDR-to-HDR. Pre-rendering uses `adjustments → upscaling → HDR`.
- Translation: titles, details, comments, and OCR manga translation through web services, DeepSeek, OpenAI, Gemini, or a custom compatible API.
- Downloads include a cross-gallery shared worker pool, progress/speed notifications, privacy notifications, status filters, field-based and manual drag sorting, WebDAV order sync, incremental gallery updates, multi-select actions, item recovery, and ZIP import/export.
- Wide screens: resizable split panes with independent routes and focus-aware Back behavior.
- Migration: JSON/Android database import, legacy EhViewer download recovery, and selectable Wi-Fi Direct transfer of reading progress, app settings, login cookies, bookmarks, favorites, blocklists, download metadata, and images. Local `igneous` is never exported or overwritten by incoming data.
- Personalization and network: multiple languages/themes, translated tags, filters, privacy controls, HTTP/SOCKS5 proxy, DoH, hosts, SNI fronting, direct-connect detection, and diagnostics.

## 0.7.9 updates

- Pinch across two images in continuous reading to zoom the whole strip. Pages pan horizontally together.
- In paged reading, images coast after release. A turn requires part of the adjacent page to be visible at release and depends on distance or horizontal speed. Swipe left to enter at the left edge and right to enter at the right edge. The slider follows the reading direction.
- Downloads supports page navigation, a pinned page bar, and selecting either one page or all filtered results. Large lists, cover preloading, and manual sorting have been optimized.
- Downloads now saves covers and gallery details for offline access, including available tags and file sizes. Image copying and saving from the reader now run asynchronously.
- JSON backups and Wi-Fi Direct include page bookmarks, page favorites, notes, and manual download order. WebDAV page mark sync is optional under Settings → Downloads.
- ZIP export now verifies asynchronous copies and reports incomplete files. WebDAV mirroring now detects updated covers and metadata even when their file sizes are unchanged.
- Fixed flashes on preloaded pages, unintended page turns after volume key presses, incorrect original image links causing 404 errors, and a possible comments crash when switching galleries in split view.

## 0.7.8 updates

- Long-press a reader image to bookmark or favorite the page. View thumbnails, edit notes, and jump to saved pages from Marked pages or the Favorites drawer. Marks stay on this device.
- Long-press the app icon to open Search, Downloads, Favorites, or History.
- Drop an image onto a gallery list to review it before uploading for image search. Drop a ZIP file onto Downloads to restore galleries. Existing downloads are skipped.
- Memory warnings temporarily reduce reader pre-rendering and release unused image caches.
- Page turns and snap-back animations adapt to supported display refresh rates. The system manages the refresh rate while pages are still.
- Gallery lists, details, comments, and the reader now distinguish empty responses, sign-in and permission issues, rate limits, and image quota errors. Temporary IP bans show the remaining time when the site provides it.

## 0.7.7 updates

- The filter button on Home, Subscriptions, Popular, and Favorites opens a panel with separate account and local secondary filter switches. Local filters support a page-count range and individual switches for rating, page count, and each rule.
- Lists automatically fetch more results when filtering leaves too little content for the scroll viewport. The footer shows loading, failure, or the end of the list. Swipe up to retry after a failure.
- In paged reading, images follow drags in any direction. Release after dragging far enough horizontally or flicking quickly to animate a page turn. Short drags snap back, and zoomed images keep their valid pan position.
- The displayed image follows the reading progress slider as you drag it. The long-press image action panel has a consistent background along its top and bottom edges.
- Fixed reader image requests exhausting network session resources over time. Improved streamed image size limits, cancellation, and cleanup.
- Unified log exports now include network request stages. With runtime logging enabled, the report includes completion, cancellation, failure, and resource cleanup.

## 0.7.6 updates

- Unified exports for runtime logs, network diagnostics, failed response bodies, and AI/OCR debug records, including device information and relevant settings. Improved redaction and log capacity management.
- Added collection of the most recent system crash or freeze. Reopening the app allows exports to include available system attachments, thread stacks, and memory information.
- Improved long comment-list scrolling and translated-row reuse, reducing repeated layout work and visibility callbacks.
- Fixed unreleased image buffer references in upscaling and HDR processing that caused memory usage to grow.
- Download mirroring now scans directories and reads files asynchronously in chunks, reducing interference with foreground operations and improving file-change checks and retries.
- Autoplay keeps the screen awake in both embedded and independent readers. Pausing or reaching the end restores the configured keep-screen-on behavior.

## 0.7.5 updates

- Added manual download ordering with neighboring cards moving during dragging in both list and waterfall layouts. The order persists and syncs through WebDAV.
- Downloaded galleries can detect and incrementally download newer versions. Existing files are reused by image identity, so reordered pages do not require downloading the entire gallery again. Successful updates replace the old version while preserving its label, added time, and manual position.
- Gallery details show Update and a separate Delete button when a newer version exists, or Delete otherwise. Deletion supports local and cloud choices.
- Personally rated galleries use blue indicators. Lists and details refresh after rating, and rating response parsing has been fixed.
- Fixed crashes when opening gallery links in comments. Links to the current gallery return to its details. Improved comment scrolling and translation rendering, and gave the composer a Gaussian-blur background.
- Improved the reader translation button's visibility on light and dark backgrounds, with adjusted transparency and blur.

## 0.7.4 updates

- Added comment posting with an automatically growing input field and scrolling for longer drafts.
- Long-press tags to subscribe or block them on the account, separately from local filtering, while preserving existing watch/hide flags, colors, and weights.
- Added ascending/descending download sorting by ID, added time, artist, title, rating, and file size. Large-list filtering, sorting, and progress updates now use batched or background work.
- Fixed download and download-search scrolling state, toolbar visibility, and split-view issues when opening details.
- Adaptive spreads retain the current image while a delayed second page slides in from the reading direction and settles into place, reducing black flashes. Improved initial spread detection for local galleries.
- Fixed a native network-cancellation crash during rapid page turns, stuck image loading, and thumbnails being mistaken for reader pages. Visible pages take priority and requests outside the preload range stop.
- Offscreen animations pause and continuous reading schedules work for actually visible pages. Improved upscaling preparation, task reuse, and resource cleanup.
- Added asynchronous cover pre-decoding and cache reuse. Directory statistics, check-in cookie reads, and tag database processing no longer perform the same heavy work on the UI thread.
- Cover search opens immediately while the cover and results are prepared in the background.
- Fixed in-app update checks returning 403, with a fallback to GitHub release pages.
- Fixed edited remote storage profiles reopening with old values. Failed saves preserve the draft and display an error.
- Removed moiré reduction and its processing code.

## 0.7.3 updates

- Fixed missing history/download records and inconsistent ordering during multi-device sync.
- Improved search bookmark parsing to preserve spaces in tag names and accept Android quoting/terminator formats. Existing bookmarks are normalized after upgrading, and bookmark settings now offer Delete all.
- Reworked the tag action popup with side-by-side upvote/downvote buttons and immediate green/red selection feedback.
- Fixed Detail enhancer upscaling producing no effect after tiled processing fails on large images. SR and HDR badges now stay at the bottom-left of the visible image area.
- The add-favorite dialog now displays custom collection names configured on the website.
- Fixed download migration reporting failure after a successful copy. Authorized root folders are retained, leftover files receive a separate warning, and the migration button is easier to read.
- Fixed the Follow system dark mode switch not updating visually after the setting takes effect.
- Fixed ExHentai cover thumbnails returning 403 because of an incomplete request header URL.

## 0.7.2 updates

- Added remote storage (WebDAV/NAS): server profiles, connection checks, HTTPS with an ignore-certificate option, custom ports (HTTPS defaults to 5006), 3xx redirect support, Wi-Fi-only sync, and sync status/progress dialogs.
- Added multi-device sync for history, reading progress, bookmarks, favorites, labels, comment blacklist, filters, search history, reader presets, translation prompts, cookies, and settings. Sections upload incrementally by hash and tombstones keep deleted items from being restored by stale copies.
- Leaner polling: only the manifest timestamp is probed and unchanged sections are not re-uploaded. History and download manifests are sharded into 1000-entry/1 MiB files with multi-device merge and per-device markers.
- Cloud-only downloads and mirroring: keep galleries in the cloud, open their details directly, read page by page from the server, download them to the device with one tap, and mirror local downloads with resume support.
- Download deletion now offers local/cloud/pending-queue choices, with automatic retries for cloud deletions.
- Fixed the broken Select All on the downloads page, plus list jitter when paging history, scrolling downloads, or opening details in the split pane.
- Detail tags now use solid colors instead of per-tag system materials and background blur, keeping scrolling smooth with hundreds of tags.
- Lowered WebDAV concurrency and disabled connection reuse to avoid system network stack crashes under concurrent requests.

## 0.7.1 updates

- The standard gallery list now uses LazyForEach with fixed content spacing, avoiding full-list relayout while scrolling; the floating navigation bar is a standalone component that refreshes incrementally with the scroll offset.
- The reader prefetches page groups more efficiently, moves SDR-compatible PixelMap creation off the main thread, and supports tiled super-resolution for long images; fixed reader menu colors and comment vote selection.
- Adaptive moiré removal now uses omni-directional texture detection with edge protection: screentones are smoothed while line art and text stay sharp.
- The download page now shares the home page scaffold (toolbar host, immersive scrolling, search mode, overlay structure), with the floating action and toolbar bindings extracted for both pages.
- Calmer smart-grip adaptation: a candidate holding hand must stay stable before switching, consecutive switches are rate-limited, and two-hand or unknown samples keep the current side. Home and downloads share one floating-action controller.
- Fixed every `await` misuse reported by etscheck and followed its advice on deep clones, state reads inside loops, and other performance pitfalls.
- Removed redundant page-top and Index root wrappers to reduce unnecessary rendering.

## 0.7.0 updates

- New "Multi-device continuation" setting (off by default): continue the current page on another device, restoring the main route and reading progress for both the embedded and standalone readers.
- New search bookmark editing: change the name, keyword, search mode, category, filter toggle, advanced search, rating, and page range while keeping the original bookmark ID, order, and source.
- Gallery cards now show download and favorite badges.
- Reader image-adjustment sliders reset to zero on double tap: exposure, brightness, contrast, highlights, shadows, clarity, sharpening, saturation, vibrance, hue, color temperature, and grayscale.
- Settings pages remember their scroll position and restore it when returning or re-entering.
- Improved thumbnail prefetching, pre-rendering, and caching to shorten the first gallery load; page switches rebuild and deep-copy less.
- Unified Gaussian-blur materials and highlight borders for buttons, toolbars, and dialogs, improving contrast in light themes.
- The search page floating button can be dragged to switch sides; the download page now matches the home page scroll and toolbar behavior.

## Screenshots

The documentation's 26 portrait phone screenshots and 4 unfolded landscape screenshots were recaptured on 2026-10-21 with Pura X Max (API 26), running version `0.7.4`, with sensitive regions redacted.

Portrait screenshots show the phone layout; landscape screenshots use the unfolded foldable to demonstrate the tablet layout. The reader example follows `Subscriptions → Gallery details → Read`.

<table>
  <tr>
    <td><img src="docs/images/gallery-mode-detail-phone.jpg" alt="Gallery Details mode" width="220" /></td>
    <td><img src="docs/images/gallery-mode-thumbnail-phone.jpg" alt="Gallery Thumbnail mode" width="220" /></td>
    <td><img src="docs/images/gallery-mode-extended-phone.jpg" alt="Gallery Extended mode" width="220" /></td>
    <td><img src="docs/images/advanced-search-phone.jpg" alt="Advanced gallery search" width="220" /></td>
  </tr>
  <tr>
    <td align="center">Details</td>
    <td align="center">Thumbnails</td>
    <td align="center">Extended</td>
    <td align="center">Advanced search</td>
  </tr>
  <tr>
    <td><img src="docs/images/image-search-phone.jpg" alt="Image search" width="220" /></td>
    <td><img src="docs/images/gallery-detail-actions-phone.jpg" alt="Gallery detail actions" width="220" /></td>
    <td><img src="docs/images/gallery-tag-vote-phone.jpg" alt="Tag editing and voting" width="220" /></td>
    <td><img src="docs/images/home-tablet.jpg" alt="Landscape gallery list on an unfolded foldable" width="440" /></td>
  </tr>
  <tr>
    <td align="center">Image search</td>
    <td align="center">Detail actions</td>
    <td align="center">Tag voting</td>
    <td align="center">Unfolded large-screen gallery list</td>
  </tr>
</table>

<table>
  <tr>
    <td><img src="docs/images/subscriptions-phone.jpg" alt="Subscriptions on a phone" width="260" /></td>
    <td><img src="docs/images/reader-layout-phone.jpg" alt="Reader layout settings on a phone" width="260" /></td>
    <td><img src="docs/images/gallery-detail-tablet.jpg" alt="Split gallery details on an unfolded foldable" width="520" /></td>
  </tr>
  <tr>
    <td align="center">Phone subscriptions</td>
    <td align="center">Reader layout</td>
    <td align="center">Unfolded large-screen split view</td>
  </tr>
</table>

## Migrating downloads

Copy each gallery folder from the legacy Android EhViewer download directory into the HarmonyOS EhViewer download directory, then run `Settings → Downloads → Recover download items`. The app can also recognize unencrypted site archives, exported app packages, and supported gallery ZIP files in the public Download root.

See the [migration chapter](docs/USER_GUIDE_EN.md#14-migrating-downloads-from-the-original-ehviewer) for paths and screenshots.

## Feedback

Report problems through [Issues](https://github.com/suibianqwe/Ehviewer_OHOS/issues). Include the app version, device and OS version, reproduction steps, screenshots or a recording, and sanitized logs. For manga translation issues, also export OCR debug information when possible.

Never publish cookies, API keys, or other private information in logs.

## Credits and license

Thanks to the authors and contributors of [Ehviewer_CN_SXJ](https://github.com/xiaojieonly/Ehviewer_CN_SXJ), [EhViewer](https://github.com/seven332/EhViewer), and [EhTagTranslation/Database](https://github.com/EhTagTranslation/Database).

This project inherits the original application's license. See [LICENSE](LICENSE).
