# Homebrew cask for Clew, from this repo as its own tap:
#   brew tap zihao-qi/clew https://github.com/Zihao-Qi/Clew
#   brew trust zihao-qi/clew        (once)
#   brew install --cask clew        (later: brew upgrade --cask clew)
# After a release is published, `scripts/release-cask.sh <version>` writes its version and
# SHA-256 here, for a pull request of its own (README "Release").
cask "clew" do
  version "1.19.0"
  sha256 "9751cff3f7d4584a7604d783417bb92becc9394d5d5a78d7da2b9372af725f62"

  url "https://github.com/Zihao-Qi/Clew/releases/download/v#{version}/Clew-#{version}.zip"
  name "Clew"
  desc "Today's list in the menu bar: what's left, what's done"
  homepage "https://github.com/Zihao-Qi/Clew"

  depends_on macos: :sonoma

  app "Clew.app"

  # Quit Clew on uninstall/upgrade; Homebrew reopens it after `brew upgrade --cask` if it was running.
  uninstall quit: "io.github.zihao-qi.clew"

  # Only `brew uninstall --zap` removes your data; a plain uninstall keeps it.
  zap trash: "~/Library/Containers/io.github.zihao-qi.clew"
end
