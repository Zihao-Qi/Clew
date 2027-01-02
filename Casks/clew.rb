# Homebrew cask for Clew, from this repo as its own tap:
#   brew tap zihao-qi/clew https://github.com/Zihao-Qi/Clew
#   brew trust zihao-qi/clew        (once)
#   brew install --cask clew        (later: brew upgrade --cask clew)
# After a release is published, `scripts/release-cask.sh <version>` writes its version and
# SHA-256 here, for a pull request of its own (README "Release").
cask "clew" do
  version "1.20.1"
  sha256 "efc135085af1e01795da3b90e1db4a57e47b32431b1755e017644a4ebd3d9dc0"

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
