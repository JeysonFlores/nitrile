cask "nitrile" do
  version "0.9.3"
  sha256 "d25e6f44eb5c365a3d2200d9952ef8c1427e72afb7ba0c5a47529db929797a2d"

  url "https://github.com/JeysonFlores/nitrile/releases/download/v#{version}/Nitrile-macOS.zip"
  name "Nitrile"
  desc "LaTeX editor with PDF preview and an integrated terminal"
  homepage "https://github.com/JeysonFlores/nitrile"

  depends_on macos: :tahoe

  app "Nitrile.app"

  zap trash: [
    "~/Library/Caches/dev.nitrile.editor",
    "~/Library/Preferences/dev.nitrile.editor.plist",
    "~/Library/Saved Application State/dev.nitrile.editor.savedState",
  ]

  caveats <<~EOS
    To compile documents, install a TeX distribution such as MacTeX.
    This release is not notarized by Apple. macOS may block it on first launch.
  EOS
end
