cask "screenshot" do
  arch arm: "arm64", intel: "x86_64"

  version "1.0.0"
  sha256 arm:   "3f2ab9a2b492389436a5cbcbc8630f57449c2dd91a6ff30ac699c6f7bc268e74",
         intel: "e65906118d3e8a64b3f09f5ccafe877addf0658e4ec58020a7dddcc2a86cada7"

  url "https://github.com/glasss13/screenShot/releases/download/v#{version}/screenShot-#{arch}.zip"
  name "screenShot"
  desc "Screen capture and annotation tool with text and QR recognition"
  homepage "https://github.com/glasss13/screenShot"

  depends_on macos: :sonoma

  app "screenShot.app"
end
