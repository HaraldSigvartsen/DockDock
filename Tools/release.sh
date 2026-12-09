#!/bin/bash
# Publishes a DockDock release and points the Homebrew tap at it, so that
#
#     brew install --cask haraldsigvartsen/dockdock/dockdock
#
# installs it and `brew upgrade` picks up new versions.
#
#   Tools/release.sh             Release the version in Resources/Info.plist: build, zip, tag, create the GitHub
#                                release and update the tap. Needs a clean working tree on the commit to release.
#   Tools/release.sh --tap-only  Point the tap at the GitHub release of that version, which already exists.
#   Tools/release.sh --cask-only Only print the cask for that release (nothing is published).
#
# Needs the GitHub CLI (`gh`) signed in to an account that can push to both repositories. The tap repository
# (github.com/HaraldSigvartsen/homebrew-dockdock) is created on the first run. Asks before publishing anything.
set -euo pipefail
cd "$(dirname "$0")/.."

REPO="HaraldSigvartsen/DockDock"
TAP="HaraldSigvartsen/homebrew-dockdock"
MODE="${1:-release}"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)"
TAG="v$VERSION"
ZIPNAME="DockDock-$VERSION.zip"

cask() {  # cask <version> <sha256>
    cat <<EOF
cask "dockdock" do
  version "$1"
  sha256 "$2"

  url "https://github.com/$REPO/releases/download/v#{version}/DockDock-#{version}.zip"
  name "DockDock"
  desc "Dock replacement with several docks, widgets and themes"
  homepage "https://github.com/$REPO"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on arch: :arm64
  depends_on macos: :sonoma

  app "DockDock.app"

  # DockDock isn't notarized by Apple, so macOS would refuse to open the downloaded app.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/DockDock.app"]
  end

  # Quitting normally lets DockDock give the macOS Dock back.
  uninstall quit: "app.dockdock.mac"

  zap trash: [
    "~/Library/Application Support/DockDock",
    "~/Library/Caches/app.dockdock.mac",
    "~/Library/Preferences/app.dockdock.mac.plist",
  ]
end
EOF
}

confirm() {
    read -r -p "$1 [y/N] " answer
    [[ "$answer" == "y" || "$answer" == "Y" ]] || { echo "Stopped, nothing more was published."; exit 1; }
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

release_sha() {  # The SHA-256 of the zip attached to the existing GitHub release.
    gh release download "$TAG" -R "$REPO" -p "$ZIPNAME" -D "$WORK" >/dev/null
    shasum -a 256 "$WORK/$ZIPNAME" | cut -d' ' -f1
}

update_tap() {  # update_tap <sha256>
    if ! gh repo view "$TAP" >/dev/null 2>&1; then
        confirm "Create the public repository github.com/$TAP for the Homebrew tap?"
        gh repo create "$TAP" --public --description "Homebrew tap for DockDock" >/dev/null
    fi
    git clone -q "https://github.com/$TAP.git" "$WORK/tap"
    # Commit to the tap as the same author as this repository, which may only be set here and not globally.
    for key in user.name user.email; do
        value="$(git config "$key" || true)"
        if [ -n "$value" ]; then git -C "$WORK/tap" config "$key" "$value"; fi
    done
    mkdir -p "$WORK/tap/Casks"
    cask "$VERSION" "$1" > "$WORK/tap/Casks/dockdock.rb"
    cat > "$WORK/tap/README.md" <<EOF
# Homebrew tap for DockDock

\`\`\`bash
brew install --cask haraldsigvartsen/dockdock/dockdock
\`\`\`

\`brew upgrade\` installs new versions. [DockDock](https://github.com/$REPO) needs macOS 14 Sonoma or later
on Apple silicon. It isn't notarized by Apple, so the cask clears the quarantine flag after installing.
EOF
    git -C "$WORK/tap" add -A
    if git -C "$WORK/tap" diff --cached --quiet; then echo "The tap already points at $VERSION."; return; fi
    git -C "$WORK/tap" commit -q -m "dockdock $VERSION"
    git -C "$WORK/tap" push -q origin HEAD
    echo "Tap updated: brew install --cask haraldsigvartsen/dockdock/dockdock installs $VERSION."
}

case "$MODE" in
--cask-only)
    cask "$VERSION" "$(release_sha)"
    ;;
--tap-only)
    SHA="$(release_sha)"
    confirm "Point the Homebrew tap at DockDock $VERSION ($TAG, sha256 ${SHA:0:12}…)?"
    update_tap "$SHA"
    ;;
release)
    [ -z "$(git status --porcelain)" ] || { echo "Commit or stash your changes first: the release is built from HEAD."; exit 1; }
    if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then
        echo "$TAG is already released. Raise CFBundleShortVersionString in Resources/Info.plist, or use --tap-only."
        exit 1
    fi
    ./build.sh
    ditto -c -k --keepParent build/DockDock.app "build/$ZIPNAME"
    SHA="$(shasum -a 256 "build/$ZIPNAME" | cut -d' ' -f1)"
    echo "Built build/$ZIPNAME, sha256 $SHA"
    confirm "Tag $(git rev-parse --short HEAD) as $TAG, publish the GitHub release and update the tap?"
    git tag "$TAG"
    git push -q origin "$TAG"
    gh release create "$TAG" "build/$ZIPNAME" -R "$REPO" --title "DockDock $VERSION" --generate-notes
    update_tap "$SHA"
    ;;
*)
    echo "Usage: Tools/release.sh [--tap-only | --cask-only]"
    exit 2
    ;;
esac
