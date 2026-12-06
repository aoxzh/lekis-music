# Unpublished draft for a future homebrew/homebrew-cask submission.
# Not a supported install path. Do not publish this from a personal tap.
cask "lekis" do
  arch arm: "arm64"

  version "0.9.0"
  sha256 "cf36164d28783eb3e6aafb686ff7d2d4c047dbacd3ca45e45f68c6b893b1f7f4"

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
