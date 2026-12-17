require "shellwords"

class Glint < Formula
  desc "AI quota and agent activity for the macOS notch"
  homepage "https://github.com/Aetherixdevtr/Glint"
  url "https://github.com/Aetherixdevtr/Glint/archive/refs/tags/v0.2.0.tar.gz"
  # Replace with the SHA-256 of the published tag archive before publishing to homebrew-tap.
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"
  license "MIT"

  depends_on macos: :sonoma
  depends_on xcode: ["26.0", :build]

  # SwiftPM fetches the exact Zstandard revision pinned in Package.resolved.
  allow_network_access! :build

  def install
    stage = buildpath/"glint-stage"
    stage.mkdir
    ENV["GLINT_STAGE_CHANNEL"] = "homebrew"
    system "/bin/bash", "script/build_and_run.sh", "--stage", stage
    prefix.install stage/"Glint.app"

    launcher = bin/"glint"
    app_path = (opt_prefix/"Glint.app").to_s.shellescape
    launcher.write <<~SH
      #!/bin/sh
      exec /usr/bin/open #{app_path}
    SH
    launcher.chmod 0755
  end

  def caveats
    <<~EOS
      Start Glint with `glint`, or open #{opt_prefix}/Glint.app.
      The app is built and signed ad hoc on this Mac.

      The opt path stays the same during upgrades. Existing agent hooks and
      the Claude Code status line may still reference a previous executable
      path. Review those connections after upgrades and installation changes.
      Homebrew leaves your agent settings untouched.
    EOS
  end

  test do
    app = prefix/"Glint.app"
    assert_predicate app/"Contents/MacOS/Glint", :executable?
    info = (app/"Contents/Info.plist").to_s.shellescape
    assert_equal "homebrew", shell_output("/usr/bin/plutil -extract GlintInstallChannel raw #{info}").strip
    system "/usr/bin/codesign", "--verify", "--strict", app
  end
end
