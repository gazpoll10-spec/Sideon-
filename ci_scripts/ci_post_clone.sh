#!/bin/sh
# Xcode Cloud runs this after cloning, before the Sideon scheme builds.
# The flight model and tracker are a plain Swift package, so they are tested here
# even when the workflow's scheme only archives the app.
set -eu
cd "${CI_PRIMARY_REPOSITORY_PATH:-.}"
swift test
