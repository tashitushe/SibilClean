#!/bin/bash
# Extracted from Mole V1.78.0 lib/clean/purge_shared.sh; GPL-3.0
readonly MOLE_PURGE_TARGETS=(
    "node_modules"
    "target"            # Rust, Maven
    "build"             # Gradle, various
    "dist"              # JS builds
    "venv"              # Python
    ".venv"             # Python
    ".pytest_cache"     # Python (pytest)
    ".mypy_cache"       # Python (mypy)
    ".tox"              # Python (tox virtualenvs)
    ".nox"              # Python (nox virtualenvs)
    ".ruff_cache"       # Python (ruff)
    ".gradle"           # Gradle local
    ".terragrunt-cache" # Terragrunt downloaded modules/providers
    "__pycache__"       # Python
    ".next"             # Next.js
    ".nuxt"             # Nuxt.js
    ".output"           # Nuxt.js
    "vendor"            # PHP Composer
    "bin"               # .NET build output (guarded; see is_protected_purge_artifact)
    "obj"               # C# / Unity
    ".turbo"            # Turborepo cache
    ".parcel-cache"     # Parcel bundler
    ".dart_tool"        # Flutter/Dart build cache
    ".zig-cache"        # Zig
    "zig-out"           # Zig
    ".angular"          # Angular
    ".svelte-kit"       # SvelteKit
    ".astro"            # Astro
    "coverage"          # Code coverage reports
    "DerivedData"       # Xcode
    "Pods"              # CocoaPods
    ".cxx"              # React Native Android NDK build cache
    ".expo"             # Expo
    ".build"            # Swift Package Manager
)

readonly MOLE_PURGE_DEFAULT_SEARCH_PATHS=(
    "$HOME/www"
    "$HOME/dev"
    "$HOME/Projects"
    "$HOME/GitHub"
    "$HOME/Code"
    "$HOME/Workspace"
    "$HOME/Repos"
    "$HOME/Development"
    "$HOME/Developer"
    # File Provider roots (~/Library/CloudStorage) and iCloud Drive stay out of
    # default discovery: provider trees materialize directory inodes while
    # keeping inner files such as .git/index dataless, so automatic walks stall
    # hydrating cloud metadata and risk cross-device cleanup. Users who want a
    # cloud project scanned can still list it in ~/.config/mole/purge_paths,
    # where [cloud] guards remain active.
    # AI agent worktree containers. These sit under dot directories, which
    # discover_project_dirs cannot reach: it globs "$HOME"/*/ and
    # is_project_container rejects any basename starting with a dot. Listing
    # the exact containers keeps the checkouts inside them in scope for
    # rebuildable-artifact cleanup without widening discovery to dot
    # directories in general. The worktrees themselves are never removed.
    "$HOME/.codex/worktrees"
    "$HOME/.claude/worktrees"
    "$HOME/.t3/worktrees"
)

readonly MOLE_PURGE_MONOREPO_INDICATORS=(
    "lerna.json"
    "pnpm-workspace.yaml"
    "nx.json"
    "rush.json"
    # A repository or worktree is the project-wide ownership boundary even
    # when nested packages have their own manifests. Keep .git in the project
    # indicators too because container discovery consumes that list directly.
    ".git"
)

readonly MOLE_PURGE_PROJECT_INDICATORS=(
    "package.json"
    "Cargo.toml"
    "go.mod"
    "pyproject.toml"
    "requirements.txt"
    "pom.xml"
    "build.gradle"
    "terragrunt.hcl"
    "Gemfile"
    "composer.json"
    "pubspec.yaml"
    "Package.swift" # Swift Package Manager
    "Makefile"
    "build.zig"
    "build.zig.zon"
    ".git"
)

