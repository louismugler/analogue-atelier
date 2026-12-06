# Analogue Atelier

Analogue Atelier is a photo-finishing editor and Lightroom Classic plug-in for Apple Silicon Macs. It adds adjustable film grain, bloom, halation, light leaks, lens effects and procedural film borders to photos you have already developed.

Lightroom Classic hands a full-resolution, 16-bit ProPhoto RGB TIFF to the local Swift editor. You can compare the source and the finished look, apply one look across a batch, and return a new TIFF to the catalog. A recipe saved alongside each result lets you reopen the settings later. Processing takes place on your Mac.

This source snapshot is based on the Analogue Atelier **0.17.0.5** preview.

## Build on macOS

Use an Apple Silicon Mac with macOS 13 or later and the Xcode command line tools. Automatic subject selection uses Apple's Vision framework and requires macOS 14 or later.

```sh
/bin/bash build.command
```

The build produces `build/Analogue Atelier.lrplugin`, with the locally signed editor inside. To try the editor on a generated sample, open `build/Analogue Atelier.lrplugin/Analogue Atelier.app`.

For the Lightroom workflow, use **File → Plug-in Manager → Add** to select the built plug-in folder. Select a photo and choose **File → Plug-in Extras → Edit with Analogue Atelier**. Keep the entire plug-in folder together. Lightroom Classic is required for catalog import and export.

## Run the existing tests

After building, run an image-rendering check with synthetic fixtures and a Lua 5.1 test of the Lightroom handoff.

```sh
"build/Analogue Atelier.lrplugin/Analogue Atelier.app/Contents/MacOS/Dunkelkammer" \
  --finish-amount-tests build/finish-tests
lua5.1 source/WorkflowBridgeTests.lua "build/Analogue Atelier.lrplugin"
```

The Lua harness simulates Lightroom's catalog and export interfaces. Use a disposable catalog for live round-trip testing. If you report an issue, include the macOS and Lightroom Classic versions, the expected result and steps that can be reproduced with a sample image.

## License

The source is available under the [MIT License](LICENSE). Analogue Atelier is an independent project. Lightroom Classic is an Adobe product.
