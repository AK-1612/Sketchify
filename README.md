# Sketchify

Sketchify is a native iOS app for turning photographs into illustrated sketches in four styles. It processes images on device and gives each drawing style its own rendering pipeline.

## Features

- **Four drawing styles:** Charcoal, Colored Pencil, Watercolor, and Crosshatch, each with a distinct rendering treatment.
- **Photo import:** Take a photo with the camera, choose an image from the Photos picker, or browse files with the system document picker.
- **One-tap demo:** Start directly from the bundled sample photograph to see a Watercolor sketch without importing a photo.
- **Three preview modes:** Switch between the original photo, a black-and-white sketch, and a style-specific finish. Charcoal uses a warm toned-paper finish; the color-capable styles use color.
- **Mode-aware drawing replay:** Watch the selected black-and-white or color result appear stroke by stroke. Replay ends in the selected mode.
- **Named local sketch library:** Name a drawing when saving, edit its name, revisit it later, and delete it from Library. Select multiple sketches to export or delete them together.
- **Artist signature:** Add an optional artist name to preview, save, and share a small handwritten monogram with a style-matched flourish at the lower right.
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

1. On **Home**, tap **Try the demo** for an instant Watercolor example, or choose a photo from Photos or Files.
2. Compare the original and sketch previews.
3. After loading a photo, choose one of the four drawing styles. The canvas stays blank until you choose. Enter an optional artist name to preview a handwritten monogram on the B&W or Color sketch. Then use **Original**, **B&W**, and **Color** to choose a preview. **Watch it draw** animates the selected sketch and leaves the selected mode unchanged.
4. Use the share control in the navigation bar to share the result. Tap the navigation-bar checkmark, enter a name, and choose **Done** to save the drawing and open Library.
5. Open **Library** to revisit saved sketches. Swipe a sketch to edit its name or delete it. Tap **Select** to export or delete multiple sketches.

For Simulator testing, `xcrun simctl addmedia` adds a picture to the simulated Photos library. To test **Browse Files**, the image must be available through a Files location or document provider in the Simulator.

## Rendering approach

The renderer normalizes image orientation and size, then dispatches to a style-specific on-device pipeline. Colored Pencil builds its color image from layered pigment strokes on textured paper; Watercolor softens and posterizes color into wash-like shapes; Crosshatch uses stronger colored areas under emphasized linework. Charcoal remains monochrome and uses a warm paper tone in its second preview. These are procedural interpretations rather than physical pigment simulations.

The renderers are image-processing pipelines rather than a learned drawing model. Results vary by source image, and improving the natural quality of the sketch output remains an area of development.

## Project structure

```text
Sketchify/
├── SketchifyApp.swift          # App entry point, Home, editor, Library, and view model
├── CameraCaptureView.swift     # Native camera capture bridge
├── SketchEngine.swift          # Image normalization and renderer selection
├── SketchStrokeReplayView.swift # Tone-aware stroke replay
├── SketchImageUtilities.swift  # Shared Core Image operations and texture helpers
├── ColoredPencilRenderer.swift # Colored-pencil rendering pipeline
├── CharcoalRenderer.swift      # Charcoal rendering pipeline
├── CrosshatchRenderer.swift    # Layered engraving and shadow hatching
├── WatercolorRenderer.swift    # Pigment washes, softened contours, and paper texture
├── SketchLibrary.swift         # On-device save, load, and delete operations
└── Assets.xcassets/            # App icon, accent color, and offline demo photograph

Sketches/                       # Local input/reference images; not bundled in the app
```

## Local storage and privacy

Saved sketches are stored in the app’s Documents container under `SketchLibrary/`. The library index is stored in `index.json`; sketch images are saved as JPEG files. These files are private to the app’s container and are removed if the app is deleted. The app does not currently sync saved sketches through iCloud.

Photos are accessed through Apple’s system picker. Files are opened through the system document picker. Sketchify processes the selected image locally and has no network upload flow.

## License

This project is distributed under the Apache License 2.0. See [LICENSE](LICENSE) for the full license text.
