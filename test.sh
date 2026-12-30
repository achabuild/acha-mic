#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p build
swiftc -swift-version 5 -D EXTERNAL_ONLY -target arm64-apple-macosx14.0 \
  Sources/{Audio,Control,InputTarget,Session}.swift Tests/Regression.swift -o build/Regression
build/Regression
