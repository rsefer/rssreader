# Agents Instructions

This document serves as a guide to leveraging agents for working within this repository. See `README.md` for what the app does and `docs/` for installing and developing it. Below are the essential instructions and guidelines:

## Overview

**General Context**
  - Always consider that the app needs to work in the following contexts: iPhone, iPhone Duo (in all scenarios), iPad, macOS
	- Assume we should be targeting the latest operating system versions: iOS 27, iPadOS 27, macOS 27 without backward compatibility constraints.
	- Extract reusable UI-related code into components whenever possible

**Code Standards:**
  - Comments are useful and welcome, but aim for clear and concise code over heavily-commented code. Use meaningful variable and function names to enhance readability.
	- Prefer Curly Brace Syntax vs. Alternative Syntax

**Accessibility:**
	- We aim for 2.1 AA accessibility compliance with all code and interactivity.

## Approach
- Think before acting. Read existing files before writing code.
- Be concise in output but thorough in reasoning.
- Prefer editing over rewriting whole files.
- Do not re-read files you have already read.
- Test your code before declaring done.
- No sycophantic openers or closing fluff.
- Keep solutions simple and direct. No over-engineering.
- If unsure: say so. Never guess or invent file paths.
- User instructions always override this file.

## Development loop
- Use the simulator as the default destination for app changes, not the real
  iPhone or `/Applications` installation.
- The local `.env` selects the development simulator through `SIMULATOR_ID`. After app
  changes and focused checks, run `make install-simulator` so the user can try
  the updated app immediately, and confirm the launched process stays running.
- If `make dev` is already watching this checkout, let its serialized rebuild
  loop handle deployment rather than starting a competing simulator build.
- A new git worktree has no `.env` (it is git-ignored). `scripts/worktree-setup.sh` links the main checkout's
  into it, T3 runs that on worktree creation (`t3.json`), and the install scripts run it when `.env` is missing.
- Preserve simulator app data. Do not erase it or copy credentials from real
  devices. Use `make install-iphone` or `make install-mac` only when requested.

## Efficiency
- Read before writing. Understand the problem before coding.
- No redundant file reads. Read each file once.
- One focused coding pass. Avoid write-delete-rewrite cycles.
- Test once if necessary, fix if needed, verify once. No unnecessary iterations.
- Budget: 50 tool calls maximum. Work efficiently.

## What you need from me
- End every turn where you're blocked on me, or where the next step needs me, with a short
"**What I need from you**" section. Numbered, one concrete action per item: exactly what to do, where (which site, app, file or person), and what to send back. e.g. "Log into CommBank NetBank and export Jan to Jun 2026 as CSV, then drop it in 'inbox/'", not "I need the bank data'.
- If there are several, put the quickest or most blocking one first, and say what you'll get on with in the meantime.
- Never bury a request for me in the middle of a long update.

## Brand and style
- Follow the Sefer Design Co. guidelines in `node_modules/@seferdesign/brand/guidelines/` (npm), or
  https://github.com/SeferDesign/brand/tree/main/guidelines (Swift apps). Take colors, type, radius and motion from the brand
  package (`BrandTheme`, CSS variables), never a literal value, and icons from Lucide.
- Where this file and the guidelines disagree, this file wins for this app; say so in the PR so the guideline can change.
