# Hebi Tools / HebiCAD — Project Handoff

Hebi Tools is a set of simple, beginner-friendly but powerful tools for
game developers. HebiCAD, built in Godot, is a PicoCAD-2-esque 3D model
editor within this project. Work follows a coordinator/worker pattern:
the coordinator (a Claude session) never codes directly — it dispatches
single-purpose worker sessions for each task and relays their reports.

## Current state
A research task is in flight (or recently completed) investigating how
PicoCAD 2's texture system works, to inform a refinement of HebiCAD's
own texture system — while keeping HebiCAD's existing UI unchanged.

## Why this file exists
This file exists so a locally-run Claude Code session can orient itself
quickly if the cloud coordinator session is unavailable (e.g. it hit its
usage cap). Check in with the user for current priorities before making
changes.
