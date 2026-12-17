cask "nitrile" do
  version "0.9.9"
  sha256 "b3eeb5cfe214fa8cd53abab8ede9bad593943d9637317a9c34ed7aad202ac9b9"

  url "https://github.com/JeysonFlores/nitrile/releases/download/v#{version}/Nitrile-macOS.zip"
  name "Nitrile"
  desc "LaTeX editor with PDF preview and an integrated terminal"
  homepage "https://github.com/JeysonFlores/nitrile"

  depends_on macos: :tahoe

  app "Nitrile.app"

  postflight do
    system_command "/usr/bin/xattr",
                   args: ["-dr", "com.apple.quarantine", "#{appdir}/Nitrile.app"]
  end

  zap trash: [
    "~/Library/Caches/dev.nitrile.editor",
    "~/Library/Preferences/dev.nitrile.editor.plist",
    "~/Library/Saved Application State/dev.nitrile.editor.savedState",
  ]

  caveats <<~EOS
    To compile documents, install a TeX distribution such as MacTeX.
    This release is not notarized by Apple. The cask removes the quarantine flag to skip Gatekeeper on first launch.
  EOS
end
