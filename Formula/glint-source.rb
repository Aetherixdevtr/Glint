class GlintSource < Formula
  desc "AI quota and agent activity for the macOS notch"
  homepage "https://github.com/Aetherixdevtr/Glint"
  url "https://github.com/Aetherixdevtr/Glint.git",
      tag: "v0.2.0",
      revision: "cf926e2b1940426716039bba0a8d143b49a4f16a"
  license "MIT"

  depends_on macos: :sonoma

  # SwiftPM fetches Zstandard at the exact revision pinned in Package.resolved.
  allow_network_access! :build

  # The v0.2.0 packaging script uses Xcode's asset catalog compiler.
  # Build a standalone .icns with macOS tools instead.
  patch :DATA

  def install
    clt = "/Library/Developer/CommandLineTools"
    ENV["DEVELOPER_DIR"] = clt if File.executable?("#{clt}/usr/bin/swift")
    # Use the matching Apple C compiler for the pinned zstd dependency.
    ENV["CC"] = Utils.safe_popen_read("/usr/bin/xcrun", "--find", "clang").strip
    ENV.prepend_path "PATH", File.dirname(ENV.fetch("CC"))
    system "/usr/bin/xcrun", "--find", "swift"
    system "/usr/bin/xcrun", "swift", "--version"
    # Homebrew already sandboxes the build. macOS rejects nested sandbox-exec.
    ENV["CLANG_MODULE_CACHE_PATH"] = (buildpath/".build/module-cache").to_s
    inreplace "script/build_and_run.sh", 'build_args=(-c "$configuration")',
              'build_args=(--disable-sandbox --build-system native -c "$configuration")'
    stage = buildpath/"stage"
    stage.mkdir
    system "/bin/bash", "script/build_and_run.sh", "--stage", stage
    prefix.install stage/"Glint.app"
    (bin/"glint").write <<~SH
      #!/bin/sh
      exec /usr/bin/open "#{opt_prefix}/Glint.app"
    SH
  end

  def caveats
    <<~EOS
      Start Glint with `glint`. Use Homebrew to update this source build.
      Review AI Hub task connections if you moved an existing installation.
    EOS
  end

  test do
    app = prefix/"Glint.app"
    assert_predicate app/"Contents/MacOS/Glint", :executable?
    assert_predicate app/"Contents/Resources/Glint.icns", :file?
    assert_equal version.to_s, shell_output("/usr/bin/plutil -extract CFBundleShortVersionString raw #{app}/Contents/Info.plist").strip
    system "/usr/bin/codesign", "--verify", "--strict", app
  end
end

__END__
--- a/script/build_and_run.sh
+++ b/script/build_and_run.sh
@@ -115,10 +115,9 @@
     pixels=$((points * 2))
     sips -z "$pixels" "$pixels" Assets/Glint.png --out "$iconset/icon_${points}x${points}@2x.png" >/dev/null
   done
-  xcrun actool --compile "$bundle/Contents/Resources" --platform macosx --target-device mac \
-    --minimum-deployment-target 14.0 --app-icon Glint --output-format human-readable-text \
-    --output-partial-info-plist "$PWD/.build/GlintIcons.plist" "$assets"
-  [[ -s "$icon" && -s "$catalog" ]]
+  mv "$iconset" "$PWD/.build/Glint.iconset"
+  /usr/bin/iconutil -c icns "$PWD/.build/Glint.iconset" -o "$icon"
+  [[ -s "$icon" ]]
   icon_changed=true
 fi
 if [[ "$mode" == --stage && -f Assets/ReleaseKey.pub ]]; then
@@ -152,7 +151,7 @@
   <key>CFBundleExecutable</key><string>Glint</string>
   <key>CFBundleIdentifier</key><string>$bundle_id</string>
   <key>CFBundleIconFile</key><string>Glint</string>
-  <key>CFBundleIconName</key><string>Glint</string>
+
   <key>CFBundleName</key><string>Glint</string>
   <key>CFBundlePackageType</key><string>APPL</string>
   <key>CFBundleShortVersionString</key><string>$version</string>
