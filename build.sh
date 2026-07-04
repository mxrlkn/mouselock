#!/bin/sh
set -e

# get version tag or commit id, fallback to commit hash if no tags exist
VERSION=$(git describe HEAD 2>/dev/null || git rev-parse --short HEAD)

# set app version
agvtool new-version ${VERSION:1}

# build
xcodebuild -quiet -configuration Release -target Mouselock

# clean dist
rm -rf dist && mkdir dist

# make dmg from app
hdiutil create -fs HFS+ -srcfolder build/Release/Mouselock.app -volname Mouselock dist/Mouselock.dmg

# clean build
rm -r build