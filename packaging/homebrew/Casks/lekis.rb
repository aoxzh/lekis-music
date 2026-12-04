# Unpublished draft for a future homebrew/homebrew-cask submission.
# Not a supported install path. Do not publish this from a personal tap.
cask "lekis" do
  arch arm: "arm64"

  version "0.8.12"
  sha256 "c40f32a5828875bea69de8958b34286e094eea1be1bcb4eb9329f30e43b0a4f8"

  url "https://github.com/aoxzh/lekis-music/releases/download/v#{version}/lekis-#{version}-macos-#{arch}.dmg"
  name "Lekis Music"
  desc "Hi-Fi music player for local libraries, NAS shares, and media servers"
  homepage "https://github.com/aoxzh/lekis-music"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: ">= :monterey"

  app "lekis.app"

  zap trash: [
    "~/Library/Application Support/dev.lekis.lekis",
    "~/Library/Caches/dev.lekis.lekis",
    "~/Library/Preferences/dev.lekis.lekis.plist",
    "~/Library/Saved Application State/dev.lekis.lekis.savedState",
  ]

  caveats <<~EOS
    Lekis Music is currently distributed without Apple notarization.
    If macOS Gatekeeper blocks the first launch, run:
      xattr -dr com.apple.quarantine /Applications/lekis.app
    or right-click /Applications/lekis.app and choose Open.
  EOS
end
