# just app <target> — generic to concrete.
# Uses the full Xcode toolchain (XCTest, Core ML compiler) without needing `xcode-select -s`.
export DEVELOPER_DIR := env_var_or_default("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")

root := justfile_directory()

# Compile (release) and assemble build/SoothWhisper.app
build:
    cd "{{root}}" && swift build -c release --product SoothWhisper
    cd "{{root}}" && scripts/bundle.sh

# Build (if needed) and launch the app
run: build
    open "{{root}}/build/SoothWhisper.app"

# Unit tests (retry/backoff, model state machine, speaker assignment, Markdown)
test:
    cd "{{root}}" && swift test

# Headless end-to-end run: just app transcribe "<file>" [speakers: auto|2|3…] [outdir]
transcribe file speakers="auto" outdir="": build
    "{{root}}/build/SoothWhisper.app/Contents/MacOS/SoothWhisper" --transcribe "{{file}}" --speakers "{{speakers}}" {{ if outdir != "" { "--out '" + outdir + "'" } else { "" } }}

# just app clean models|build|all — delete downloaded models (forces first-run download) and/or build products
clean target:
    #!/usr/bin/env bash
    set -euo pipefail
    case "{{target}}" in
      models) rm -rf "$HOME/Library/Application Support/SoothWhisper" ;;
      build)  rm -rf "{{root}}/.build" "{{root}}/build" ;;
      all)    rm -rf "$HOME/Library/Application Support/SoothWhisper" "{{root}}/.build" "{{root}}/build" ;;
      *) echo "usage: just app clean models|build|all" >&2; exit 2 ;;
    esac
