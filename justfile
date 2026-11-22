# SoothWhisper: all project interaction goes through `just <domain> <target>`.
mod app 'just/app.just'

default:
    @just --list --unsorted
