# Sketchify

Sketchify is a native iOS app for turning photographs into graphite and charcoal sketches. It processes images on device and gives each drawing style its own rendering pipeline.

## Features

- **Two drawing styles:** Graphite uses finer contour details and restrained hatching; Charcoal uses stronger tonal contrast, softer edges, and cross-hatching.
- **Photo import:** Choose an image from the Photos picker or browse files with the system document picker.
- **Before-and-after preview:** Compare the source photo with the generated sketch in the editor.
- **Local sketch library:** Save completed sketches on device, revisit them, and delete them from Library.
- **Sharing:** Share a finished sketch using the iOS share sheet.
- **Offline rendering:** Core Image processes the selected photo on device; the app does not upload it.

## Requirements

- iOS 17.0 or later
- Xcode version compatible with the project file in this repository (last verified with Xcode 27.2)
- iPhone or iPad Simulator, or a development device

The app uses Swift, SwiftUI, UIKit, Core Image, PhotosUI, and Uniform Type Identifiers. It has no third-party package dependencies.

## Build and run

1. Clone or download this repository.
2. Open `Sketchify.xcodeproj` in Xcode.
3. Select the `Sketchify` scheme and an iOS 17 or later simulator or development device.
4. Build and run.

To build for a generic simulator from Terminal:

```sh
xcodebuild \
  -project Sketchify.xcodeproj \
  -scheme Sketchify \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO \
  build
```

## Using the app

1. On **Home**, choose a photo from Photos or use **Browse Files**.
2. Compare the original and sketch previews.
3. Select **Graphite** or **Charcoal** to render the image in that style.
4. Use the share control in the navigation bar to share the result, or choose **Save to Library** to keep it in the app.
5. Open **Library** to revisit saved sketches. Swipe a sketch and confirm deletion to remove it.

For Simulator testing, `xcrun simctl addmedia` adds a picture to the simulated Photos library. To test **Browse Files**, the image must be available through a Files location or document provider in the Simulator.

## Rendering approach

The renderer normalizes image orientation and size, then dispatches to a style-specific Core Image pipeline. Both styles combine tonal shading with contour work and procedural texture, but use different settings and treatments:

- **Graphite** emphasizes lighter tonal shading, finer contours, single-direction hatching, subtle grain, and a small amount of sharpening.
- **Charcoal** emphasizes denser shadows, stronger and softer contours, cross-hatching, coarser grain, and softened transitions.

The renderers are image-processing pipelines rather than a learned drawing model. Results vary by source image, and improving the natural quality of the sketch output remains an area of development.

## Project structure

```text
Sketchify/
├── SketchifyApp.swift          # App entry point, Home, editor, Library, and view model
├── SketchEngine.swift          # Image normalization and renderer selection
├── SketchImageUtilities.swift  # Shared Core Image operations and texture helpers
├── GraphiteRenderer.swift      # Graphite rendering pipeline
├── CharcoalRenderer.swift      # Charcoal rendering pipeline
├── SketchLibrary.swift         # On-device save, load, and delete operations
└── Assets.xcassets/            # App icon and accent color

Sketches/                       # Local input/reference images; not bundled in the app
```

## Local storage and privacy

Saved sketches are stored in the app’s Documents container under `SketchLibrary/`. The library index is stored in `index.json`; sketch images are saved as JPEG files. These files are private to the app’s container and are removed if the app is deleted. The app does not currently sync saved sketches through iCloud.

Photos are accessed through Apple’s system picker. Files are opened through the system document picker. Sketchify processes the selected image locally and has no network upload flow.

## License

This project is distributed under the Apache License 2.0. See [LICENSE](LICENSE) for the full license text.
