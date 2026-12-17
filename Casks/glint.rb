cask "glint" do
  raise "Generate the release Cask with script/render_cask.sh." # GLINT_TEMPLATE_ONLY
  version "@GLINT_VERSION@"
  sha256 "@GLINT_SHA256@"

  url "https://github.com/Aetherixdevtr/Glint/releases/download/v#{version}/Glint-#{version}.zip"
  name "Glint"
  desc "AI quota and agent activity for the macOS notch"
  homepage "https://github.com/Aetherixdevtr/Glint"

  auto_updates true
  depends_on macos: :sonoma

  app "Glint.app"
end
