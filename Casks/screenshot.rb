cask "screenshot" do
  arch arm: "arm64", intel: "x86_64"

  version "1.0.1"
  sha256 arm:   "2aa1014dd93dcdd42e880177f09cd4489b0e9a49cc2fd094ac8f941ea00757ae",
         intel: "2b82a06b5f82453f55ef5ca473bbc5549d16fb0074890addcd510b135b75a3ab"

  url "https://github.com/glasss13/screenShot/releases/download/v#{version}/screenShot-#{arch}.zip"
  name "screenShot"
  desc "Screen capture and annotation tool with text and QR recognition"
  homepage "https://github.com/glasss13/screenShot"

  depends_on macos: :sonoma

  app "screenShot.app"
end
