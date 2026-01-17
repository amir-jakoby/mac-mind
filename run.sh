#!/bin/bash
swift build && cp .build/arm64-apple-macosx/debug/MacMind MacMind.app/Contents/MacOS/MacMind && open MacMind.app
