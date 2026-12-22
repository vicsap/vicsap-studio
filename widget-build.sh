tool=/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain
echo '["AppIntent","WidgetConfigurationIntent","AppEnum","AppEntity","AppShortcutsProvider","_IntentValueRepresentable"]' > "$tmp/protocols.json"
echo "$PWD/Widget.swift" > "$tmp/files"
echo "$tmp/Widget.swiftconstvalues" > "$tmp/values"
swiftc -module-name MacWidget -parse-as-library -application-extension -O -Xfrontend -const-gather-protocols-file -Xfrontend "$tmp/protocols.json" -Xfrontend -emit-const-values-path -Xfrontend "$tmp/Widget.swiftconstvalues" Widget.swift -o "$ext/Contents/MacOS/MacWidget"
mkdir -p "$ext/Contents/Resources"
"$tool/usr/bin/appintentsmetadataprocessor" --output "$ext/Contents/Resources" --toolchain-dir "$tool" --module-name MacWidget --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(plutil -extract ProductBuildVersion raw /Applications/Xcode.app/Contents/version.plist)" --platform-family macOS --deployment-target 27.2 --target-triple arm64-apple-macosx27.2 --source-file-list "$tmp/files" --swift-const-vals-list "$tmp/values"
