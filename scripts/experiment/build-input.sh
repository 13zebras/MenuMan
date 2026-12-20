#!/bin/zsh
# Build the input-menu experiment app in the VM as /tmp/MenuManInput.app.
set -e
app=/tmp/MenuManInput.app
rm -rf $app
mkdir -p $app/Contents/MacOS
cat > $app/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.13zebras.MenuManInput</string>
<key>CFBundleName</key><string>MenuManInput</string>
<key>CFBundleExecutable</key><string>MenuManInput</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
EOF
swiftc -O /tmp/Input.swift -o $app/Contents/MacOS/MenuManInput
codesign --force --sign - $app
echo built
