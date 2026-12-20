#!/bin/zsh
# Build the experiment app in the VM as ~/MenuManProbe.app (not started here).
set -e
app=~/MenuManProbe.app
rm -rf $app /tmp/MenuManProbe.app /tmp/mm-app.log /tmp/mm-cmd
mkdir -p $app/Contents/MacOS
cat > $app/Contents/Info.plist <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.13zebras.MenuManProbe</string>
<key>CFBundleName</key><string>MenuManProbe</string>
<key>CFBundleExecutable</key><string>MenuManProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
EOF
swiftc -O /tmp/Probe.swift -o $app/Contents/MacOS/MenuManProbe
codesign --force --sign - $app
echo built
