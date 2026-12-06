# Contributing

Sitka Shell is an experimental personal shell, so discuss large behavioral or
visual changes before investing in them.

For focused fixes:

1. Keep the change scoped to one problem.
2. Follow the surrounding QML and C++ style.
3. Do not commit personal configuration, logs, crash dumps, or build output.
4. Run `node --test tests/*.test.mjs` (also checked by CI), then
   `nix build .#sitka-shell`.
5. Describe user-visible changes, compatibility impact, and validation in the
   pull request.

Run `nix develop -c pre-commit run --all-files` to check source file sizes, or
opt in to checking staged changes with `nix develop -c pre-commit install`.
New first-party source files are limited to 500 physical lines. Existing files
over that limit may shrink but not grow; split them into focused components or
helpers as you work on them.

The Node suite always runs the dependency-free regressions. It also runs isolated
Qt keyboard/idle checks when Qt 6 `qmltestrunner` is on `PATH`; otherwise those
two checks report a skip. Set `QMLTESTRUNNER` to an executable path and, if needed,
`QML_IMPORT_PATH` to the Qt QML module directory to enable them. These tests use
offscreen rendering and stub actions, not the live desktop or system controls.

Commit subjects should be short and imperative. A conventional prefix such as
`fix:`, `feat:`, `docs:`, or `chore:` is preferred.

## Nix binary cache

GitHub Actions builds `.#sitka-shell` on native `x86_64-linux` and
`aarch64-linux` runners for pull requests and pushes to `main`. It works as
build-only CI until a maintainer enables Cachix.

1. Create or choose a Cachix cache. Choose a public cache if other users
   should be able to download the package without signing in.
2. In the GitHub repository's **Settings → Secrets and variables → Actions**,
   add `CACHIX_AUTH_TOKEN` as a **secret** with write access to that cache.
   Set the **variable** `CACHIX_CACHE_NAME` to its name.
3. Run **Build Nix package** manually on `main`, or push a change to `main`.
   After a successful build, the job uploads the package and its runtime
   dependencies. Pull request jobs only build.

After the first upload, a user can run `cachix use <cache-name>` and build
`github:bigFin/sitka-shell/<commit>#sitka-shell` at the published commit.
Nix will substitute matching store paths from the cache.
