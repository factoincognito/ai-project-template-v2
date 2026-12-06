#!/usr/bin/env bash
# Tests for tools/layout-pack.sh and the layout-pack subcommand of
# bootstrap/stubs/bootstrap-project.sh, which holds the layout table.
# Usage: bash tools/test-layout-pack.sh
# Template-only: tools/ is not in bootstrap/manifest.txt.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
LAYOUT="$HERE/layout-pack.sh"
SCRIPT="$REPO/bootstrap/stubs/bootstrap-project.sh"
PACKS="node web python react-native csharp"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

PASSED=0
FAILED=0
FAILED_NAMES=()

# ---------- harness ----------

run_test() {
  local name="$1"
  local log="$WORK/$name.log" rc
  set +e
  (
    set -euo pipefail
    "$name"
  ) >"$log" 2>&1
  rc=$?
  set -e
  if [ "$rc" -eq 0 ]; then
    PASSED=$((PASSED + 1))
    echo "ok   $name"
  else
    FAILED=$((FAILED + 1))
    FAILED_NAMES+=("$name")
    echo "FAIL $name"
    sed 's/^/     | /' "$log"
  fi
}

die() {
  echo "assertion failed: $*" >&2
  exit 1
}

# expect_fail <expected-stderr-substring> <args...>
expect_fail() {
  local msg="$1"
  shift
  local err="$WORK/err.$RANDOM"
  if bash "$LAYOUT" "$@" 2>"$err" >/dev/null; then
    die "layout succeeded, expected failure containing: $msg"
  fi
  grep -qF -- "$msg" "$err" || {
    cat "$err" >&2
    die "stderr lacks: $msg"
  }
}

# expect_rc <want-rc> <expected-stderr-substring> <command...>
expect_rc() {
  local want="$1" msg="$2"
  shift 2
  local err="$WORK/err.$RANDOM" rc=0
  "$@" 2>"$err" >/dev/null || rc=$?
  [ "$rc" -eq "$want" ] || {
    cat "$err" >&2
    die "exit $rc, want $want: $*"
  }
  grep -qF -- "$msg" "$err" || {
    cat "$err" >&2
    die "stderr lacks: $msg"
  }
}

list_files() {
  (cd "$1" && find . -type f | sed 's|^\./||' | LC_ALL=C sort)
}

# A copy of the real packs, to break without touching the repo.
copy_packs() {
  local d
  d="$(mktemp -d "$WORK/packs.XXXXXX")"
  cp -R "$REPO/languages/." "$d/"
  echo "$d"
}

# ---------- happy path: the layout table ----------

test_node_layout_matches_the_expected_files() {
  local out="$WORK/node.$RANDOM"
  bash "$LAYOUT" node "$out" >/dev/null || die "layout failed"
  diff <(list_files "$out") <(printf '%s\n' \
    .github/workflows/ci.yml .gitignore .vscode/extensions.json .vscode/settings.json \
    biome.json package.json src/placeholder.test.ts tsconfig.json | LC_ALL=C sort) ||
    die "node layout differs from the expected files"
}

test_web_layout_matches_the_expected_files() {
  local out="$WORK/web.$RANDOM" expected
  bash "$LAYOUT" web "$out" >/dev/null || die "layout failed"
  expected="$({
    printf '%s\n' .github/workflows/ci.yml .gitignore .vscode/extensions.json \
      .vscode/settings.json biome.json package.json tsconfig.json index.html \
      vite.config.mts playwright.config.ts
    (cd "$REPO/languages/web/starter" && find src e2e -type f)
  } | LC_ALL=C sort)"
  diff <(list_files "$out") <(echo "$expected") || die "web layout differs from the expected files"
}

test_python_layout_matches_the_expected_files() {
  local out="$WORK/python.$RANDOM" expected
  bash "$LAYOUT" python "$out" >/dev/null || die "layout failed"
  expected="$({
    printf '%s\n' .github/workflows/ci.yml .gitignore .vscode/extensions.json \
      .vscode/settings.json pyproject.toml requirements.txt requirements-dev.txt \
      .pre-commit-config.yaml
    (cd "$REPO/languages/python/starter" && find src -type f)
  } | LC_ALL=C sort)"
  diff <(list_files "$out") <(echo "$expected") || die "python layout differs from the expected files"
  [ -f "$out/src/tests/test_placeholder.py" ] || die "no placeholder test in src/tests/"
}

test_react_native_layout_matches_the_expected_files() {
  local out="$WORK/rn.$RANDOM" expected
  bash "$LAYOUT" react-native "$out" >/dev/null || die "layout failed"
  expected="$({
    printf '%s\n' .github/workflows/ci.yml .gitignore .vscode/extensions.json \
      .vscode/settings.json biome.json package.json tsconfig.json app.json
    (cd "$REPO/languages/react-native/starter" && find src -type f)
  } | LC_ALL=C sort)"
  diff <(list_files "$out") <(echo "$expected") || die "react-native layout differs from the expected files"
  [ -f "$out/src/App.test.tsx" ] || die "no starter test in src/"
}

test_react_native_files_are_byte_identical_to_the_pack() {
  local out="$WORK/rn.$RANDOM" p="$REPO/languages/react-native"
  bash "$LAYOUT" react-native "$out" >/dev/null
  cmp -s "$p/ci.yml" "$out/.github/workflows/ci.yml" || die "ci.yml differs"
  cmp -s "$p/gitignore" "$out/.gitignore" || die "gitignore differs"
  cmp -s "$p/app.json" "$out/app.json" || die "app.json differs"
  cmp -s "$p/package.json" "$out/package.json" || die "package.json differs"
  cmp -s "$p/starter/src/App.tsx" "$out/src/App.tsx" || die "starter App differs"
  cmp -s "$p/starter/src/index.ts" "$out/src/index.ts" || die "starter entry differs"
  [ ! -e "$out/code-standards.md" ] || die "code-standards.md laid out"
  [ ! -e "$out/starter" ] || die "starter/ copied as is"
}

test_react_native_entry_point_is_laid_out() {
  # package.json "main" must name a file the layout creates, or the app
  # has no entry point.
  local out="$WORK/rn.$RANDOM" main
  bash "$LAYOUT" react-native "$out" >/dev/null
  main="$(sed -n 's/^ *"main": "\([^"]*\)".*/\1/p' "$out/package.json")"
  [ -n "$main" ] || die "package.json has no main"
  [ -f "$out/$main" ] || die "package.json main $main is not laid out"
}

test_npm_packs_have_no_lockfile() {
  local p f
  for p in node web react-native; do
    for f in package-lock.json yarn.lock pnpm-lock.yaml bun.lockb; do
      [ ! -e "$REPO/languages/$p/$f" ] || die "lockfile in the $p pack: $f"
    done
  done
}

test_npm_packs_pin_every_dependency_exactly() {
  local p n=0 v
  for p in node web react-native; do
    while IFS= read -r v; do
      n=$((n + 1))
      [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "$p package.json: not pinned exactly: $v"
    done < <(node -e '
      const pkg = require(process.argv[1]);
      for (const d of [pkg.dependencies, pkg.devDependencies]) for (const v of Object.values(d || {})) console.log(v);
    ' "$REPO/languages/$p/package.json")
  done
  [ "$n" -ge 15 ] || die "found only $n dependencies; the parser is broken"
}

test_python_files_are_byte_identical_to_the_pack() {
  local out="$WORK/python.$RANDOM" p="$REPO/languages/python"
  bash "$LAYOUT" python "$out" >/dev/null
  cmp -s "$p/ci.yml" "$out/.github/workflows/ci.yml" || die "ci.yml differs"
  cmp -s "$p/pre-commit-config.yaml" "$out/.pre-commit-config.yaml" || die "pre-commit config differs"
  cmp -s "$p/pyproject.toml" "$out/pyproject.toml" || die "pyproject.toml differs"
  cmp -s "$p/starter/src/tests/test_placeholder.py" "$out/src/tests/test_placeholder.py" ||
    die "placeholder test differs"
  [ ! -e "$out/code-standards.md" ] || die "code-standards.md laid out"
  [ ! -e "$out/starter" ] || die "starter/ copied as is"
}

test_python_pack_has_no_lockfile() {
  local f
  for f in requirements.lock poetry.lock uv.lock Pipfile.lock pdm.lock; do
    [ ! -e "$REPO/languages/python/$f" ] || die "lockfile in the pack: $f"
  done
}

test_python_pack_pins_every_requirement_exactly() {
  local f line n=0
  for f in requirements.txt requirements-dev.txt; do
    while IFS= read -r line; do
      n=$((n + 1))
      [[ "$line" =~ ^[A-Za-z0-9._-]+==[0-9][0-9A-Za-z.]*$ ]] || die "$f: not pinned exactly: $line"
    done < <(grep -vE '^[[:space:]]*(#|$)' "$REPO/languages/python/$f")
  done
  [ "$n" -ge 4 ] || die "found only $n requirements; the parser is broken"
}

test_python_pre_commit_ruff_matches_the_pinned_ruff() {
  # The hook and CI must run the same Ruff, or a commit that passes the
  # hook can fail CI.
  local p="$REPO/languages/python" pinned rev
  pinned="$(sed -n 's/^ruff==//p' "$p/requirements-dev.txt")"
  [ -n "$pinned" ] || die "ruff not pinned in requirements-dev.txt"
  rev="$(grep -A1 'astral-sh/ruff-pre-commit' "$p/pre-commit-config.yaml" | sed -n 's/^ *rev: v//p')"
  [ "$rev" = "$pinned" ] || die "pre-commit ruff rev v$rev != requirements-dev ruff==$pinned"
}

test_csharp_layout_matches_the_expected_files() {
  local out="$WORK/csharp.$RANDOM" expected
  bash "$LAYOUT" csharp "$out" >/dev/null || die "layout failed"
  expected="$({
    printf '%s\n' .github/workflows/ci.yml .gitignore .vscode/extensions.json \
      .vscode/settings.json .editorconfig global.json Directory.Build.props \
      Directory.Packages.props Project.slnx
    (cd "$REPO/languages/csharp/starter" && find src tests -type f)
  } | LC_ALL=C sort)"
  diff <(list_files "$out") <(echo "$expected") || die "csharp layout differs from the expected files"
  [ -f "$out/src/Example/Example.csproj" ] || die "no class library in src/Example/"
  [ -f "$out/src/Example.App/Example.App.csproj" ] || die "no console app in src/Example.App/"
  [ -f "$out/tests/Example.Tests/Example.Tests.csproj" ] || die "no test project in tests/Example.Tests/"
  [ ! -e "$out/code-standards.md" ] || die "code-standards.md laid out"
  [ ! -e "$out/starter" ] || die "starter/ copied as is"
}

test_csharp_solution_names_every_project_the_layout_lays_out() {
  # dotnet restore, format, build and test all run on Project.slnx, so a
  # project missing from it would be skipped by every check in CI.
  local out="$WORK/csharp.$RANDOM" proj n=0
  bash "$LAYOUT" csharp "$out" >/dev/null || die "layout failed"
  while IFS= read -r proj; do
    n=$((n + 1))
    grep -qF "Path=\"$proj\"" "$out/Project.slnx" || die "Project.slnx does not name $proj"
  done < <(cd "$out" && find src tests -name '*.csproj' | LC_ALL=C sort)
  [ "$n" -eq 3 ] || die "expected 3 projects (library, console app, tests), found $n"
  [ "$(grep -c '<Project ' "$out/Project.slnx")" -eq "$n" ] || die "Project.slnx names a project the layout does not lay out"
}

test_csharp_pack_has_no_lockfile() {
  local found
  found="$(cd "$REPO/languages/csharp" && find . -name packages.lock.json)"
  [ -z "$found" ] || die "lockfile in the csharp pack: $found"
  # The build files only: code-standards.md names the property on purpose.
  ! grep -rqF --include='*.props' --include='*.csproj' --include='*.slnx' --include=global.json \
    RestorePackagesWithLockFile "$REPO/languages/csharp" || die "the csharp pack turns on a NuGet lockfile"
}

test_csharp_pack_pins_every_package_exactly() {
  # Central package management: every version is in Directory.Packages.props,
  # exact, and no project file sets one of its own.
  local p="$REPO/languages/csharp" v n=0
  grep -qF '<ManagePackageVersionsCentrally>true</ManagePackageVersionsCentrally>' "$p/Directory.Packages.props" ||
    die "central package management is not on"
  while IFS= read -r v; do
    n=$((n + 1))
    [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "Directory.Packages.props: not pinned exactly: $v"
  done < <(sed -n 's/.*<PackageVersion Include="[^"]*" Version="\([^"]*\)".*/\1/p' "$p/Directory.Packages.props")
  [ "$n" -ge 2 ] || die "found only $n package versions; the parser is broken"
  [ "$n" -eq "$(grep -c '<PackageVersion ' "$p/Directory.Packages.props")" ] ||
    die "a PackageVersion in Directory.Packages.props is not in the one-line form the check reads"
  ! grep -rE '<PackageReference [^>]*(Version|VersionOverride)=' "$p" --include='*.csproj' --include='*.props' >/dev/null ||
    die "a project file sets a package version of its own"
}

test_csharp_test_project_references_every_project_under_src() {
  # coverlet measures only the assemblies a test project loads, so the test
  # project references every project under src/ with one glob: a new
  # project there counts toward the gate at once, at 0% until tested.
  local t="$REPO/languages/csharp/starter/tests/Example.Tests/Example.Tests.csproj" n
  grep -qF '<ProjectReference Include="../../src/**/*.csproj" />' "$t" ||
    die "the test project does not reference every project under src/"
  n="$(grep -c '<ProjectReference ' "$t")"
  [ "$n" -eq 1 ] || die "the test project has $n project references, want only the glob"
}

test_csharp_global_json_asks_for_a_minimum_sdk_and_rolls_forward_by_feature() {
  # PBI-1.75. setup-dotnet reads global.json: sdk.version must be a full SDK
  # version (it refuses wildcards when rollForward is set), the first SDK of
  # a feature band, and latestFeature accepts that version or any later
  # feature band or patch of the same major and minor, so a developer's
  # newer 10.0 SDK builds the project. The setup's note takes the same range
  # (test_the_range_the_dotnet_check_accepts_is_the_one_global_json_asks_for).
  local g="$REPO/languages/csharp/global.json" v r
  v="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sdk"]["version"])' "$g")"
  r="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sdk"]["rollForward"])' "$g")"
  [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]00$ ]] || die "global.json sdk.version is not the first SDK of a feature band: $v"
  [ "$r" = latestFeature ] || die "global.json rollForward is $r, want latestFeature"
  # Without it the .NET 10 SDK refuses dotnet test for xUnit v3 (VSTest mode).
  r="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("test", {}).get("runner", ""))' "$g")"
  [ "$r" = Microsoft.Testing.Platform ] || die "global.json test.runner is '$r', want Microsoft.Testing.Platform"
}

test_csharp_texts_describe_the_sdk_range_global_json_asks_for() {
  # PBI-1.75: the pack's text, the infrastructure guide and the READMEs
  # say a minimum SDK with latestFeature, not the 10.0.1xx band with
  # latestPatch that global.json asked for before.
  local f
  for f in languages/csharp/code-standards.md languages/csharp/ci.yml docs/DEV_INFRASTRUCTURE.md README.md \
    bootstrap/bootstrapper-README.md; do
    ! grep -nE '10\.0\.1xx|latestPatch' "$REPO/$f" || die "$f still says 10.0.1xx or latestPatch"
  done
  grep -qF 'latestFeature' "$REPO/languages/csharp/code-standards.md" ||
    die "code-standards.md does not name the roll-forward rule global.json uses"
  grep -qF '10.0.100' "$REPO/languages/csharp/code-standards.md" ||
    die "code-standards.md does not name the minimum SDK version"
}

test_csharp_ci_reads_the_sdk_from_global_json() {
  # The pack's CI and packs.yml install the SDK global.json names; packs.yml
  # runs from the checkout's root, where the project is in project/.
  local wf="$REPO/.github/workflows/packs.yml" job
  grep -qxF '          global-json-file: global.json' "$REPO/languages/csharp/ci.yml" ||
    die "the csharp ci.yml does not install the SDK from global.json"
  ! grep -qE 'dotnet-version:' "$REPO/languages/csharp/ci.yml" || die "the csharp ci.yml names an SDK version of its own"
  job="$(awk '$0 == "  pack-csharp:" { injob = 1; next } /^  [a-z][a-z-]*:$/ { injob = 0 } injob' "$wf")"
  [ -n "$job" ] || die "no pack-csharp job"
  grep -qxF '          global-json-file: project/global.json' <<<"$job" ||
    die "pack-csharp does not install the SDK from the project's global.json"
  ! grep -qE 'dotnet-version:' <<<"$job" || die "pack-csharp names an SDK version of its own"
}

test_files_are_byte_identical_to_the_pack() {
  local out="$WORK/web.$RANDOM"
  bash "$LAYOUT" web "$out" >/dev/null
  cmp -s "$REPO/languages/web/ci.yml" "$out/.github/workflows/ci.yml" || die "ci.yml differs"
  cmp -s "$REPO/languages/web/gitignore" "$out/.gitignore" || die "gitignore differs"
  cmp -s "$REPO/languages/web/vscode-settings.json" "$out/.vscode/settings.json" || die "settings differs"
  cmp -s "$REPO/languages/web/starter/src/example.ts" "$out/src/example.ts" || die "starter src differs"
  cmp -s "$REPO/languages/web/starter/e2e/smoke.e2e.ts" "$out/e2e/smoke.e2e.ts" || die "starter e2e differs"
}

test_optional_and_doc_files_are_not_laid_out() {
  local out="$WORK/web.$RANDOM"
  bash "$LAYOUT" web "$out" >/dev/null
  [ ! -e "$out/deploy.yml" ] && [ ! -e "$out/.github/workflows/deploy.yml" ] || die "deploy.yml laid out"
  [ ! -e "$out/wrangler.jsonc" ] || die "wrangler.jsonc laid out"
  [ ! -e "$out/code-standards.md" ] || die "code-standards.md laid out"
  [ ! -e "$out/starter" ] || die "starter/ copied as is"
}

test_empty_existing_dir_is_accepted() {
  local out="$WORK/empty.$RANDOM"
  mkdir "$out"
  bash "$LAYOUT" node "$out" >/dev/null || die "layout into empty dir failed"
  [ -f "$out/package.json" ] || die "nothing written"
}

test_packs_dir_can_be_overridden() {
  local packs out="$WORK/o.$RANDOM"
  packs="$(copy_packs)"
  echo '{"name":"from-override"}' >"$packs/node/package.json"
  PACKS_DIR="$packs" bash "$LAYOUT" node "$out" >/dev/null || die "layout failed"
  grep -qF from-override "$out/package.json" || die "PACKS_DIR not used"
}

# ---------- error paths ----------

test_wrong_arg_count_fails_with_usage() {
  expect_fail "usage:" node
  expect_fail "usage:" node "$WORK/o.$RANDOM" extra
  expect_fail "usage:"
}

test_unknown_pack_fails() {
  expect_fail "unknown pack: ruby" ruby "$WORK/o.$RANDOM"
  expect_fail "unknown pack: ../node" ../node "$WORK/o.$RANDOM"
}

test_non_empty_target_dir_fails() {
  local out="$WORK/full.$RANDOM"
  mkdir "$out"
  echo x >"$out/keep.txt"
  expect_fail "is not empty" node "$out"
  [ "$(cat "$out/keep.txt")" = x ] || die "existing file touched"
}

test_pack_file_not_in_the_table_fails() {
  # A new pack file must be placed by the script's layout table
  # or listed as not laid out; it must never be silently dropped.
  local packs out="$WORK/o.$RANDOM"
  packs="$(copy_packs)"
  echo "{}" >"$packs/web/new-tool.json"
  PACKS_DIR="$packs" expect_fail "not in the layout table: new-tool.json" web "$out"
  [ ! -e "$out" ] || [ -z "$(ls -A "$out")" ] || die "files written despite the error"
}

test_new_starter_folder_fails() {
  local packs out="$WORK/o.$RANDOM"
  packs="$(copy_packs)"
  mkdir "$packs/web/starter/public"
  echo x >"$packs/web/starter/public/x.txt"
  PACKS_DIR="$packs" expect_fail "not in the layout table: starter/public/x.txt" web "$out"
}

test_missing_pack_file_fails() {
  local packs out="$WORK/o.$RANDOM"
  packs="$(copy_packs)"
  rm "$packs/node/tsconfig.json"
  PACKS_DIR="$packs" expect_fail "missing from the pack: tsconfig.json" node "$out"
}

# ---------- the table lives in bootstrap-project.sh ----------
# tools/layout-pack.sh is a thin wrapper around the script's layout-pack
# subcommand, so the bootstrapper and packs.yml lay out a pack from one
# table.

test_layout_table_lives_only_in_the_script() {
  # Every pack entry (a file, or starter/) is named in the script and
  # nowhere in the wrapper.
  local p name n=0
  [ -f "$SCRIPT" ] || die "no $SCRIPT"
  for p in $PACKS; do
    while IFS= read -r name; do
      n=$((n + 1))
      grep -qF -- "$name" "$SCRIPT" || die "the script does not name $p/$name"
      ! grep -qF -- "$name" "$LAYOUT" || die "the wrapper names $p/$name: the table is not in one place"
    done < <(cd "$REPO/languages/$p" && find . -mindepth 1 -maxdepth 1 | sed 's|^\./||' | LC_ALL=C sort)
  done
  [ "$n" -ge 30 ] || die "found only $n pack entries; the listing is broken"
  grep -qE 'bootstrap/stubs/bootstrap-project\.sh"? layout-pack' "$LAYOUT" ||
    die "the wrapper does not call the script's layout-pack subcommand"
}

test_wrapper_passes_the_template_packs_dir() {
  # The script sits in bootstrap/stubs/ in the template, so its own
  # default (languages/ next to it) does not exist there; the wrapper
  # must point it at the template's languages/.
  grep -qF 'PACKS_DIR="${PACKS_DIR:-$HERE/../languages}"' "$LAYOUT" ||
    die "the wrapper does not default PACKS_DIR to the template's languages/"
  grep -qE '^export PACKS_DIR$|^export PACKS_DIR=|PACKS_DIR="\$PACKS_DIR" ' "$LAYOUT" ||
    die "the wrapper does not pass PACKS_DIR to the script"
}

test_wrapper_lays_out_what_the_script_does() {
  # The wrapper execs the script, so this only proves that it forwards
  # the pack, the target and PACKS_DIR. Whether the table is right is
  # tested against the pack sources in the next test.
  local p a b
  for p in $PACKS; do
    a="$WORK/script.$p.$RANDOM"
    b="$WORK/wrapper.$p.$RANDOM"
    PACKS_DIR="$REPO/languages" bash "$SCRIPT" layout-pack "$p" "$a" >/dev/null ||
      die "script layout-pack $p failed"
    bash "$LAYOUT" "$p" "$b" >/dev/null || die "wrapper $p failed"
    diff <(list_files "$a") <(list_files "$b") || die "$p: file lists differ"
    diff -r "$a" "$b" >&2 || die "$p: contents differ"
  done
}

# The expected placement, written out independently of the script:
# "<project path> <pack path>", a trailing / meaning a whole folder. It
# repeats the script's placement table on purpose. A check derived from
# the script's own table would compare the script with itself, so the
# only honest oracle for "each file lands at the right path" is a second,
# independent statement of where files go. It lives here, in the test,
# never in tools/layout-pack.sh (which test_layout_table_lives_only_in_the_script
# keeps free of pack paths).
expected_placement() {
  local common=".github/workflows/ci.yml ci.yml
.gitignore gitignore
.vscode/settings.json vscode-settings.json
.vscode/extensions.json vscode-extensions.json"
  local ts="package.json package.json
tsconfig.json tsconfig.json
biome.json biome.json"
  case "$1" in
    node) printf '%s\n' "$common" "$ts" "src/placeholder.test.ts placeholder.test.ts" ;;
    web) printf '%s\n' "$common" "$ts" "index.html index.html" "vite.config.mts vite.config.mts" \
      "playwright.config.ts playwright.config.ts" "src/ starter/src/" "e2e/ starter/e2e/" ;;
    python) printf '%s\n' "$common" "pyproject.toml pyproject.toml" "requirements.txt requirements.txt" \
      "requirements-dev.txt requirements-dev.txt" ".pre-commit-config.yaml pre-commit-config.yaml" \
      "src/ starter/src/" ;;
    react-native) printf '%s\n' "$common" "$ts" "app.json app.json" "src/ starter/src/" ;;
    csharp) printf '%s\n' "$common" ".editorconfig editorconfig" "global.json global.json" \
      "Directory.Build.props Directory.Build.props" "Directory.Packages.props Directory.Packages.props" \
      "Project.slnx Project.slnx" "src/ starter/src/" "tests/ starter/tests/" ;;
    *) die "no expected placement for $1" ;;
  esac
}

# Expands expected_placement into one "<project file> <pack file>" line
# per file, folders listed from the pack itself.
expected_files() {
  local pack="$1" to from f
  expected_placement "$pack" | while read -r to from; do
    if [ "${to%/}" != "$to" ]; then
      (cd "$REPO/languages/$pack/$from" && find . -type f | sed 's|^\./||') | while IFS= read -r f; do
        echo "$to$f $from$f"
      done
    else
      echo "$to $from"
    fi
  done | LC_ALL=C sort
}

test_every_laid_out_file_is_its_pack_source_at_the_expected_path() {
  # For every pack: the laid-out file list is exactly the expected one
  # (a wrong destination, a missing file or an extra file fails), and
  # each file is byte-identical to its source in the pack.
  local p out exp to from n=0
  for p in $PACKS; do
    out="$WORK/golden.$p.$RANDOM"
    exp="$WORK/expected.$p.$RANDOM"
    PACKS_DIR="$REPO/languages" bash "$SCRIPT" layout-pack "$p" "$out" >/dev/null ||
      die "script layout-pack $p failed"
    expected_files "$p" >"$exp"
    diff <(list_files "$out") <(cut -d' ' -f1 "$exp") >&2 ||
      die "$p: laid-out files differ from the expected placement (diff above)"
    while read -r to from; do
      n=$((n + 1))
      cmp -s "$REPO/languages/$p/$from" "$out/$to" || die "$p: $to differs from the pack's $from"
    done <"$exp"
  done
  [ "$n" -ge 40 ] || die "compared only $n files; the expected list is broken"
}

test_script_refuses_a_non_empty_target() {
  local out="$WORK/full.$RANDOM"
  mkdir "$out"
  echo x >"$out/keep.txt"
  PACKS_DIR="$REPO/languages" expect_rc 1 "target dir is not empty" \
    bash "$SCRIPT" layout-pack node "$out"
  [ "$(list_files "$out")" = keep.txt ] || die "target dir changed"
  [ "$(cat "$out/keep.txt")" = x ] || die "existing file touched"
}

test_script_usage_errors_exit_2() {
  local out="$WORK/o.$RANDOM"
  # No arguments now start the questions (bootstrap/test-bootstrap-project.sh).
  # A word that is not a subcommand is an option problem of the setup
  # (S18b): the plain-words message, naming it, not the usage text.
  expect_rc 2 "What happened: The word no-such-command is not an option" bash "$SCRIPT" no-such-command
  expect_rc 2 "usage:" bash "$SCRIPT" layout-pack
  expect_rc 2 "usage:" bash "$SCRIPT" layout-pack node
  expect_rc 2 "usage:" bash "$SCRIPT" layout-pack node "$out" extra
  [ ! -e "$out" ] || die "usage error wrote $out"
}

test_script_unknown_pack_exits_2() {
  local out="$WORK/o.$RANDOM"
  PACKS_DIR="$REPO/languages" expect_rc 2 "unknown pack: ruby" bash "$SCRIPT" layout-pack ruby "$out"
  PACKS_DIR="$REPO/languages" expect_rc 2 "unknown pack: ../node" bash "$SCRIPT" layout-pack ../node "$out"
  [ ! -e "$out" ] || die "unknown pack wrote $out"
}

test_wrapper_usage_and_unknown_pack_exit_2() {
  expect_rc 2 "usage:" bash "$LAYOUT"
  expect_rc 2 "usage:" bash "$LAYOUT" node
  expect_rc 2 "unknown pack: ruby" bash "$LAYOUT" ruby "$WORK/o.$RANDOM"
}

test_script_missing_packs_dir_fails() {
  # In the template the script's own default does not exist; without
  # PACKS_DIR it must fail clearly, not lay out from somewhere else.
  local out="$WORK/o.$RANDOM"
  PACKS_DIR="$WORK/nope" expect_rc 1 "pack folder not found" bash "$SCRIPT" layout-pack node "$out"
  [ ! -e "$out" ] || die "wrote $out"
}

# ---------- the README and the workflow agree with the script ----------

test_the_layout_table_is_only_in_the_script_not_the_readmes() {
  # S19: the bootstrap script lays the pack out, so the READMEs no longer
  # repeat its placement table, and languages/README.md points to the
  # script's table (its layout-pack command) for laying a pack out by hand.
  local readme langs="$REPO/languages/README.md"
  for readme in "$REPO/README.md" "$REPO/bootstrap/stubs/README.md"; do
    ! grep -qF '| Pack file | Goes to |' "$readme" || die "$readme still has a placement table"
  done
  ! grep -qiF 'placement tables in the' "$langs" || die "languages/README.md still points to README placement tables"
  ! grep -qF '"Finishing the setup' "$langs" || die "languages/README.md points to the README's \"Finishing the setup\" section"
  grep -qF 'bootstrap-project.sh layout-pack' "$langs" || die "languages/README.md does not give the layout-pack command"
  # Review of #174, note 1: that command works only in the bootstrapper;
  # in the template the wrapper is the command that works.
  grep -qF 'bash tools/layout-pack.sh <pack> <empty folder>' "$langs" ||
    die "languages/README.md does not give tools/layout-pack.sh for the template"
}

test_languages_readme_lists_every_pack() {
  # "Adding a pack": a new pack gets a row in the packs table.
  local p
  for p in $PACKS; do
    grep -qE "^\| \`$p/\` \|" "$REPO/languages/README.md" || die "languages/README.md has no row for $p/"
  done
}

test_the_layout_commands_languages_readme_gives_work_where_it_says() {
  # In the template: the wrapper works and the script alone does not
  # (it looks for languages/ next to itself, in bootstrap/stubs/).
  local out="$WORK/o.$RANDOM" err="$WORK/e.$RANDOM"
  bash "$LAYOUT" node "$out" >/dev/null || die "tools/layout-pack.sh failed in the template"
  ! bash "$SCRIPT" layout-pack node "$WORK/o2.$RANDOM" >/dev/null 2>"$err" || die "bootstrap-project.sh layout-pack worked in the template"
  grep -qF 'pack folder not found' "$err" || {
    cat "$err" >&2
    die "unexpected failure"
  }
  grep -qF 'works only in the bootstrapper' "$REPO/languages/README.md" || die "languages/README.md does not say where each command works"
}

test_packs_workflow_uses_the_script_for_every_pack() {
  local wf="$REPO/.github/workflows/packs.yml"
  [ -f "$wf" ] || die "no packs.yml"
  grep -qE '^  pack-node:' "$wf" || die "no pack-node job"
  grep -qE '^  pack-web:' "$wf" || die "no pack-web job"
  grep -qE '^  pack-python:' "$wf" || die "no pack-python job"
  grep -qE '^  pack-react-native:' "$wf" || die "no pack-react-native job"
  grep -qE '^  pack-csharp:' "$wf" || die "no pack-csharp job"
  grep -qE 'tools/layout-pack\.sh csharp ' "$wf" || die "pack-csharp does not use layout-pack.sh"
  grep -qE 'tools/layout-pack\.sh react-native ' "$wf" || die "pack-react-native does not use layout-pack.sh"
  grep -qE 'tools/layout-pack\.sh python ' "$wf" || die "pack-python does not use layout-pack.sh"
  grep -qE 'tools/layout-pack\.sh node ' "$wf" || die "pack-node does not use layout-pack.sh"
  grep -qE 'tools/layout-pack\.sh web ' "$wf" || die "pack-web does not use layout-pack.sh"
  grep -qF 'npx playwright install --with-deps chromium' "$wf" || die "no browser install"
  grep -qF 'npm run test:e2e' "$wf" || die "no e2e run"
  grep -qF 'bash tools/test-layout-pack.sh' "$wf" || die "script tests not run"
}

test_packs_workflow_tests_the_pack_from_the_built_bootstrapper() {
  # Chain test: every pack job builds the bootstrapper, lays the pack out
  # from the build output's languages/ folder, and makes the project from
  # that output, with languages/ deleted.
  local wf="$REPO/.github/workflows/packs.yml" p n
  for p in node web python react-native csharp; do
    grep -qE "PACKS_DIR=bootstrapper/languages bash template/tools/layout-pack\\.sh $p pack" "$wf" ||
      die "pack-$p does not lay out from the built bootstrapper"
  done
  n="$(grep -cF 'bash template/bootstrap/build.sh bootstrapper v0.0.0' "$wf")"
  [ "$n" -eq 5 ] || die "expected 5 bootstrapper builds in packs.yml, found $n"
  n="$(grep -cF 'cp -a bootstrapper project' "$wf")"
  [ "$n" -eq 5 ] || die "expected 5 project copies from the bootstrapper, found $n"
  n="$(grep -cF 'cp -a pack/. project/' "$wf")"
  [ "$n" -eq 5 ] || die "expected 5 pack overlays onto the project, found $n"
  n="$(grep -cF 'rm -rf project/languages' "$wf")"
  [ "$n" -eq 5 ] || die "expected 5 languages/ deletions, found $n"
  ! grep -qE 'layout-pack\.sh [a-z-]+ project' "$wf" || die "a pack job still lays out straight from the template"
}

test_packs_workflow_keeps_the_pack_files_the_setup_keeps() {
  # The setup's tidy-up keeps the chosen pack's files that are not laid
  # out (the script's LP_KEPT) in languages/<pack>/, and the project's CI
  # runs on them: ruff formats the Python blocks in the python pack's
  # code-standards.md (r3f). Each pack job reads that list from the built
  # script and puts those files back after deleting languages/, before
  # the setup commit.
  # The probe line is matched whole: it assigns kept from LP_KEPT, and
  # its `set -e` stops it at the first failure inside layout_into, which
  # errexit would skip in an && list (#288 review, round 1).
  local wf="$REPO/.github/workflows/packs.yml" p job probe l_probe l_check l_rm l_mkdir l_copy l_add l_commit n=0
  for p in $PACKS; do
    n=$((n + 1))
    job="$(awk -v job="  pack-$p:" '$0 == job { injob = 1; next } /^  [a-z][a-z-]*:$/ { injob = 0 } injob' "$wf")"
    probe="          kept=\"\$(set -e; set --; . bootstrapper/bootstrap-project.sh; layout_into $p bootstrapper/languages \"\$(mktemp -d)/pack\" strict >/dev/null; printf '%s\\n' \"\$LP_KEPT\")\""
    l_probe="$(grep -nxF -- "$probe" <<<"$job" | cut -d: -f1 || true)"
    l_check="$(grep -nxF '          [ -n "$kept" ]' <<<"$job" | cut -d: -f1 || true)"
    l_rm="$(grep -nxF '          rm -rf project/languages' <<<"$job" | cut -d: -f1 || true)"
    l_mkdir="$(grep -nxF "          mkdir -p project/languages/$p" <<<"$job" | cut -d: -f1 || true)"
    l_copy="$(grep -nxF "          for f in \$kept; do cp \"bootstrapper/languages/$p/\$f\" \"project/languages/$p/\$f\"; done" <<<"$job" | cut -d: -f1 || true)"
    l_add="$(grep -nxF '          git -C project add -A' <<<"$job" | cut -d: -f1 | tail -n 1 || true)"
    l_commit="$(grep -nF "commit -q -m \"Set up the $p pack\"" <<<"$job" | cut -d: -f1 || true)"
    [ -n "$l_probe" ] || die "pack-$p does not read the kept files from LP_KEPT with this line: $probe"
    [ "$l_check" = "$((l_probe + 1))" ] || die "pack-$p does not check right after reading it that the kept list is not empty"
    [ -n "$l_rm" ] && [ -n "$l_mkdir" ] && [ -n "$l_copy" ] && [ -n "$l_add" ] && [ -n "$l_commit" ] ||
      die "pack-$p does not put the kept files back in languages/$p/ and commit them"
    [ "$l_probe" -lt "$l_rm" ] && [ "$l_rm" -lt "$l_mkdir" ] && [ "$l_mkdir" -lt "$l_copy" ] &&
      [ "$l_copy" -lt "$l_add" ] && [ "$l_add" -lt "$l_commit" ] ||
      die "pack-$p: the kept files are not put back after deleting languages/ and added before the setup commit"
  done
  [ "$n" -eq 5 ] || die "checked $n pack jobs, expected 5"
}

test_packs_workflow_simulates_the_setup_change_and_a_refused_change() {
  # In every pack job the project is a git repo: the bootstrapper output is
  # committed on main and the pack is laid out on a `setup` branch. The
  # pack's own check runs verbatim on that change (with the base set to
  # main) and must pass; then a source change without a test is made and
  # the project's own check command, read from its ci.yml, must exit 1.
  local wf="$REPO/.github/workflows/packs.yml" n p want got
  n="$(grep -cF 'git -C project init -q -b main' "$wf")"
  [ "$n" -eq 5 ] || die "expected 5 project repos (git init -b main), found $n"
  n="$(grep -cF 'git -C project checkout -q -b setup' "$wf")"
  [ "$n" -eq 5 ] || die "expected 5 setup branches, found $n"
  # Each job runs exactly its own pack's check line, verbatim: not another
  # pack's, and nothing appended.
  for p in node web python react-native csharp; do
    want="run: $(sed -n 's|^ *run: \(bash \.github/scripts/require-test-change\.sh .*\)$|\1|p' "$REPO/languages/$p/ci.yml")"
    got="$(awk -v job="  pack-$p:" '$0 == job { injob = 1; next } /^  [a-z][a-z-]*:$/ { injob = 0 } injob && /run: bash \.github\/scripts\/require-test-change\.sh/ { sub(/^ */, ""); print }' "$wf")"
    [ "$got" = "$want" ] || die "pack-$p does not run its own check line verbatim (want: $want; got: $got)"
  done
  n="$(grep -B3 -F 'run: bash .github/scripts/require-test-change.sh' "$wf" | grep -cF 'TEST_FIRST_BASE: main')"
  [ "$n" -eq 5 ] || die "expected TEST_FIRST_BASE: main on the 5 verbatim checks, found $n"
  n="$(grep -cxF '          git merge -q --ff-only setup' "$wf")"
  [ "$n" -eq 5 ] || die "expected setup merged into main 5 times, found $n"
  n="$(grep -cxF '          [ "$rc" -eq 1 ]' "$wf")"
  [ "$n" -eq 5 ] || die "expected 5 refused-change assertions (exactly exit 1), found $n"
  ! grep -qE '"\$rc" -eq 2|"\$rc" -ne 0' "$wf" || die "a refused-change assertion accepts an exit code other than 1"
  n="$(grep -cF 'cmd="$(sed -n' "$wf")"
  [ "$n" -eq 5 ] || die "expected the project's check command read from its ci.yml 5 times, found $n"
  # The refusal is intended, so it must not show as an error annotation or
  # job summary on a green job: workflow commands are stopped around it.
  n="$(grep -cF 'echo "::stop-commands::$token"' "$wf")"
  [ "$n" -eq 5 ] || die "expected workflow commands stopped around the refused change 5 times, found $n"
  n="$(grep -cF 'echo "::$token::"' "$wf")"
  [ "$n" -eq 5 ] || die "expected workflow commands resumed 5 times, found $n"
  n="$(grep -cF 'env -u GITHUB_STEP_SUMMARY TEST_FIRST_BASE=main bash -c "$cmd"' "$wf")"
  [ "$n" -eq 5 ] || die "expected the refused change run without a job summary 5 times, found $n"
  # The refused-change step is the last step of each pack job, so the branch
  # it leaves behind cannot affect the pack's own steps.
  n="$(awk '
    /^  [a-z][a-z-]*:$/ { if (job ~ /^pack-(node|web|python|react-native|csharp)$/ && last ~ /Refuse a source change without a test/) ok++; job = $1; sub(":", "", job); last = "" }
    /^      - (name|uses): / { last = $0 }
    END { if (job ~ /^pack-(node|web|python|react-native|csharp)$/ && last ~ /Refuse a source change without a test/) ok++; print ok + 0 }
  ' "$wf")"
  [ "$n" -eq 5 ] || die "the refused-change step is not the last step of all 5 pack jobs (found $n)"
}

# ---------- the Rules edition check in a project's CI ----------
# Every made project checks its copy of the Rules (rules/, as the edition
# names it in rules/EDITION) with the shipped check script, in project
# mode, where an absent rules/ fails. The step is the same everywhere:
# one name, one run: line, nothing else (no if:, no continue-on-error:,
# no working-directory:), so it cannot be turned off quietly.

EDITION_STEP_NAME='      - name: Check the Rules edition'
EDITION_STEP_RUN='        run: bash .github/scripts/check-rules-edition.sh rules'

# edition_step_block: from stdin (a workflow, or one job of it), prints the
# lines of the edition step without blank and comment lines (neither
# changes the step): its name line up to the next step or job.
edition_step_block() {
  awk -v name="$EDITION_STEP_NAME" '
    $0 == name { inblock = 1; print; next }
    inblock && (/^      - / || /^  [a-z][a-z-]*:$/) { inblock = 0 }
    inblock && NF && $1 !~ /^#/ { print }
  '
}

# step_heads: from stdin, the head line of each step (name or uses), in
# order, without the indentation.
step_heads() {
  sed -nE 's/^      - ((name|uses): .*)$/\1/p'
}

# expect_edition_step <where> <text>: the text has the edition step once,
# exactly as above, and no other line runs the check script.
expect_edition_step() {
  local where="$1" text="$2" n
  n="$(grep -cxF -- "$EDITION_STEP_NAME" <<<"$text" || true)"
  [ "$n" -eq 1 ] || die "$where: expected 1 step named \"Check the Rules edition\", found $n"
  [ "$(edition_step_block <<<"$text")" = "$EDITION_STEP_NAME"$'\n'"$EDITION_STEP_RUN" ] ||
    die "$where: the edition step is not exactly these two lines: $EDITION_STEP_NAME / $EDITION_STEP_RUN (got: $(edition_step_block <<<"$text" | tr '\n' '/'))"
  n="$(grep -vE '^[[:space:]]*#' <<<"$text" | grep -cF 'check-rules-edition.sh' || true)"
  [ "$n" -eq 1 ] || die "$where: expected the check script on 1 line, found $n"
}

test_every_pack_ci_checks_the_rules_edition_after_the_test_change_check() {
  # Right after the checkout, next to the test-change step: the
  # test-change check stays the first step after the checkout
  # (languages/README.md), and the edition check is the next one.
  local p ci heads n=0
  for p in $PACKS; do
    n=$((n + 1))
    ci="$REPO/languages/$p/ci.yml"
    expect_edition_step "languages/$p/ci.yml" "$(cat "$ci")"
    heads="$(step_heads <"$ci" | sed -n 1,3p)"
    [ "$heads" = "uses: actions/checkout@v7"$'\n'"name: Require a test change with a code change"$'\n'"name: Check the Rules edition" ] ||
      die "languages/$p/ci.yml: the first steps are not the checkout, the test-change check and the edition check (got: $(tr '\n' '/' <<<"$heads"))"
  done
  [ "$n" -eq 5 ] || die "checked $n packs, expected 5"
}

test_the_stub_ci_checks_the_rules_edition_right_after_the_checkout() {
  # The CI of a copy before its pack is laid out (and of the
  # bootstrapper itself) checks the edition too.
  local stub="$REPO/bootstrap/stubs/.github/workflows/ci.yml" heads
  [ -f "$stub" ] || die "no $stub"
  expect_edition_step "the stub ci.yml" "$(cat "$stub")"
  heads="$(step_heads <"$stub" | sed -n 1,2p)"
  [ "$heads" = "uses: actions/checkout@v7"$'\n'"name: Check the Rules edition" ] ||
    die "the stub ci.yml: the edition check is not the first step after the checkout (got: $(tr '\n' '/' <<<"$heads"))"
}

test_the_ci_yml_laid_out_in_overlay_mode_checks_the_rules_edition() {
  # The setup lays the pack out over the copy (overlay): the pack's
  # ci.yml replaces the stub, so the project's CI is the pack's and must
  # still have the step.
  local p out n=0
  for p in $PACKS; do
    n=$((n + 1))
    out="$WORK/overlay.$p.$RANDOM"
    mkdir -p "$out/.github/workflows"
    cp "$REPO/bootstrap/stubs/.github/workflows/ci.yml" "$out/.github/workflows/ci.yml"
    printf 'x\n' >"$out/.gitignore"
    # shellcheck source=/dev/null # the setup script, for layout_into; nothing here needs shellcheck to follow it
    (
      set --
      . "$SCRIPT"
      layout_into "$p" "$REPO/languages" "$out" overlay
    ) >"$WORK/overlay.out" 2>&1 ||
      {
        cat "$WORK/overlay.out" >&2
        die "$p: overlay failed"
      }
    grep -qF 'require-test-change.sh' "$out/.github/workflows/ci.yml" ||
      die "$p: the overlay left the stub ci.yml in place (test is stale)"
    expect_edition_step "$p: the ci.yml laid out in overlay mode" "$(cat "$out/.github/workflows/ci.yml")"
  done
  [ "$n" -eq 5 ] || die "checked $n packs, expected 5"
}

test_packs_workflow_runs_each_packs_rules_edition_step_in_the_project() {
  # packs.yml copies each pack's CI commands into its pack-<name> job, so
  # each job runs the pack's edition step word for word, in the made
  # project (the job's default working directory), right after the
  # pack's own test-change check on the setup change.
  local wf="$REPO/.github/workflows/packs.yml" p job want got after n=0
  for p in $PACKS; do
    n=$((n + 1))
    job="$(awk -v job="  pack-$p:" '$0 == job { injob = 1; next } /^  [a-z][a-z-]*:$/ { injob = 0 } injob' "$wf")"
    [ -n "$job" ] || die "no pack-$p job"
    grep -qxF '        working-directory: project' <<<"$job" || die "pack-$p: the default working directory is not the project (test is stale)"
    expect_edition_step "pack-$p" "$job"
    want="$(edition_step_block <"$REPO/languages/$p/ci.yml")"
    got="$(edition_step_block <<<"$job")"
    [ "$got" = "$want" ] || die "pack-$p does not run the $p pack's edition step word for word (want: $(tr '\n' '/' <<<"$want"); got: $(tr '\n' '/' <<<"$got"))"
    after="$(step_heads <<<"$job" | grep -xF -A1 "name: Check the setup change with the pack's own check" | sed -n 2p)"
    [ "$after" = "name: Check the Rules edition" ] ||
      die "pack-$p: the edition step does not come right after the pack's own test-change check (next step: $after)"
  done
  [ "$n" -eq 5 ] || die "checked $n pack jobs, expected 5"
}

# ---------- no job that checks the edition can be switched off ----------
# A job-level `if:` skips the job, and a skipped job reports success, even
# as a required check; a job-level `continue-on-error:` lets the workflow
# pass when the job fails. Either one, on a job that holds the edition
# step, would turn the check off for every project made from that file
# with `build` green. A `shell:` (or a workflow-level `defaults:`, which
# can set it) would change how the step runs without touching it. The key
# is matched bare and quoted ("if": and 'if': are the same key to YAML).
# Not caught: a key inside a flow mapping.

# job_of <workflow file> <job id>: the lines of that job, after its own.
job_of() {
  awk -v job="  $2:" '$0 == job { injob = 1; next } /^  [a-z][a-z-]*:$/ { injob = 0 } injob' "$1"
}

# job_switch_problems <job id> <job text>: prints one line per way the job
# can be switched off or have the step run differently; nothing if none.
job_switch_problems() {
  local id="$1" text="$2" key q="[\"']?"
  for key in if continue-on-error; do
    if grep -qE "^    $q$key${q}[[:space:]]*:" <<<"$text"; then
      echo "$id: job-level $key: (it can switch off the edition check)"
    fi
  done
  if grep -qE "(^|[[:space:]])${q}shell${q}[[:space:]]*:" <<<"$text"; then
    echo "$id: shell: in the job (it changes how the edition check runs)"
  fi
}

# The 11 jobs that hold the edition step: "<file> <job id>".
edition_jobs() {
  local p
  echo "bootstrap/stubs/.github/workflows/ci.yml build"
  for p in $PACKS; do echo "languages/$p/ci.yml build"; done
  for p in $PACKS; do echo ".github/workflows/packs.yml pack-$p"; done
}

test_no_job_that_checks_the_rules_edition_can_be_switched_off() {
  local f id job problems n=0
  while read -r f id; do
    n=$((n + 1))
    job="$(job_of "$REPO/$f" "$id")"
    [ -n "$job" ] || die "$f: no job $id"
    expect_edition_step "$f, job $id" "$job"
    problems="$(job_switch_problems "$f, job $id" "$job")"
    [ -z "$problems" ] || die "$problems"
  done < <(edition_jobs)
  [ "$n" -eq 11 ] || die "checked $n jobs, expected 11"
  for f in bootstrap/stubs/.github/workflows/ci.yml languages/*/ci.yml .github/workflows/packs.yml; do
    ! grep -nE "^[\"']?defaults[\"']?[[:space:]]*:" "$REPO/$f" >&2 ||
      die "$f: workflow-level defaults: (it can set the shell of the edition check)"
  done
}

test_the_switch_off_check_catches_each_key_bare_and_quoted() {
  # Each key, in each of its three spellings, put on a real job (a pack's
  # build, the stub's build, a pack-<name> job), before or after the
  # steps, must be found and the job named; the jobs as they are pass.
  local f_id f id job key val form line got n=0
  for f_id in "languages/node/ci.yml build" "bootstrap/stubs/.github/workflows/ci.yml build" ".github/workflows/packs.yml pack-csharp"; do
    f="${f_id% *}"
    id="${f_id#* }"
    job="$(job_of "$REPO/$f" "$id")"
    [ -n "$job" ] || die "$f: no job $id"
    [ -z "$(job_switch_problems "$id" "$job")" ] || die "$id as it is: $(job_switch_problems "$id" "$job")"
    for key in if continue-on-error; do
      case "$key" in if) val=false ;; *) val=true ;; esac
      for form in "$key" "\"$key\"" "'$key'"; do
        line="    $form: $val"
        n=$((n + 1))
        got="$(job_switch_problems "$id" "$(sed -n 1p <<<"$job")"$'\n'"$line"$'\n'"$(sed 1d <<<"$job")")"
        grep -qF "$id: job-level $key:" <<<"$got" || die "$id: not caught before the steps: $line (got: $got)"
        got="$(job_switch_problems "$id" "$job"$'\n'"$line")"
        grep -qF "$id: job-level $key:" <<<"$got" || die "$id: not caught after the steps: $line (got: $got)"
      done
    done
    for form in 'shell' '"shell"' "'shell'"; do
      got="$(job_switch_problems "$id" "$(sed -n 1p <<<"$job")"$'\n'"    defaults:"$'\n'"      run:"$'\n'"        $form: sh"$'\n'"$(sed 1d <<<"$job")")"
      grep -qF "$id: shell: in the job" <<<"$got" || die "$id: a defaults shell ($form) is not caught (got: $got)"
    done
  done
  [ "$n" -eq 18 ] || die "tried $n insertions, expected 18"
}

test_packs_workflow_node_version_matches_pack_ci() {
  local wf="$REPO/.github/workflows/packs.yml" v
  for p in node web react-native; do
    v="$(grep -oE 'node-version: "[0-9]+"' "$REPO/languages/$p/ci.yml")" || die "$p ci.yml has no node-version"
    grep -qF "$v" "$wf" || die "packs.yml lacks $v from the $p pack"
  done
}

test_packs_workflow_python_version_matches_pack_ci() {
  local wf="$REPO/.github/workflows/packs.yml" v
  v="$(grep -oE 'python-version: "[0-9.]+"' "$REPO/languages/python/ci.yml")" ||
    die "python ci.yml has no python-version"
  grep -qF "$v" "$wf" || die "packs.yml lacks $v from the python pack"
}

test_pack_ci_steps_are_single_line() {
  # The drift test below reads `run:` lines one at a time; a multi-line
  # `run: |` block would slip past it.
  local p
  for p in node web python react-native csharp; do
    [ -f "$REPO/languages/$p/ci.yml" ] || die "no $p ci.yml"
    ! grep -nE '^ *run: *[|>]' "$REPO/languages/$p/ci.yml" || die "$p ci.yml has a multi-line run"
  done
}

test_packs_workflow_runs_every_pack_ci_step() {
  # packs.yml must run each pack's CI commands verbatim, so the two
  # cannot drift apart. `npm ci` is the one it may precede with
  # `npm install --package-lock-only`, because the template has no
  # lockfile.
  local wf="$REPO/.github/workflows/packs.yml" p cmd n=0
  for p in node web python react-native csharp; do
    while IFS= read -r cmd; do
      n=$((n + 1))
      grep -qF -- "run: $cmd" "$wf" || die "packs.yml lacks the $p pack step: $cmd"
    done < <(sed -n 's/^ *run: //p' "$REPO/languages/$p/ci.yml")
  done
  [ "$n" -ge 17 ] || die "found only $n pack CI steps; the parser is broken"
}

test_packs_workflow_creates_the_lockfile_with_the_script_command() {
  # PBI-1.14 step 7: each npm pack job creates package-lock.json with the
  # bootstrap script's command, which writes no node_modules, and does so
  # before `npm ci`. No other `npm install` runs anywhere in packs.yml.
  local wf="$REPO/.github/workflows/packs.yml" p got n
  local want='npm install --package-lock-only --no-audit --no-fund'
  for p in node web react-native; do
    got="$(awk -v job="  pack-$p:" '
      $0 == job { injob = 1; next }
      /^  [a-z][a-z-]*:$/ { injob = 0 }
      injob && /^      - name: / { name = $0; sub(/^      - name: /, "", name) }
      injob && /^        run: / { cmd = $0; sub(/^        run: /, "", cmd); print name "\t" cmd }
    ' "$wf")"
    n="$(printf '%s\n' "$got" | grep -c '^Create the lockfile	')" || true
    [ "$n" -eq 1 ] || die "pack-$p: expected 1 \"Create the lockfile\" step, found $n"
    grep -qxF "Create the lockfile	$want" <<<"$got" ||
      die "pack-$p: lockfile step does not run exactly: $want (got: $(printf '%s\n' "$got" | grep '^Create the lockfile	' | cut -f2-))"
    printf '%s\n' "$got" | awk -F'\t' -v want="$want" '
      $2 == want { seen = 1 } $2 == "npm ci" { ci = 1; if (!seen) exit 1 }
      END { if (!seen || !ci) exit 1 }
    ' || die "pack-$p: the lockfile step does not run before npm ci"
  done
  n="$(grep -cE '^ *run: npm (install|i)( |$)' "$wf")" || true
  [ "$n" -eq 3 ] || die "expected exactly 3 npm install steps (the lockfile steps), found $n"
  ! grep -E '^ *run: npm (install|i)( |$)' "$wf" | grep -vxE " *run: $want" >/dev/null ||
    die "packs.yml runs an npm install other than: $want"
}

test_packs_workflow_uses_the_pack_ci_action_versions() {
  local wf="$REPO/.github/workflows/packs.yml" u
  while IFS= read -r u; do
    grep -qF -- "$u" "$wf" || die "packs.yml lacks $u from the pack ci.yml"
  done < <(grep -hoE 'uses: [^ ]+' "$REPO/languages/node/ci.yml" "$REPO/languages/web/ci.yml" \
    "$REPO/languages/python/ci.yml" "$REPO/languages/react-native/ci.yml" \
    "$REPO/languages/csharp/ci.yml" | sort -u)
}

test_template_only_files_are_not_in_the_manifest() {
  ! grep -qE '^(tools|\.github/workflows/packs\.yml)' "$REPO/bootstrap/manifest.txt" ||
    die "template-only file listed in the manifest"
}

test_shipped_gitignores_ignore_node_modules_as_a_directory_and_as_a_symlink() {
  # A pattern with a trailing slash matches only a directory, so a
  # node_modules symlink (one shared install linked into a worktree) showed
  # as untracked. The repo's own .gitignore and the three packs that ship
  # one must ignore both.
  local f n=0 d
  for f in "$REPO/.gitignore" "$REPO/languages/node/gitignore" "$REPO/languages/web/gitignore" \
    "$REPO/languages/react-native/gitignore"; do
    n=$((n + 1))
    d="$WORK/gi.$n.$RANDOM"
    mkdir -p "$d/shared" "$d/real/node_modules"
    printf 'x\n' >"$d/shared/x.js"
    printf 'x\n' >"$d/real/node_modules/x.js"
    git -C "$d" init -q
    cp "$f" "$d/.gitignore"
    cp "$f" "$d/real/.gitignore"
    ln -s ../shared "$d/node_modules" 2>/dev/null || ln -s shared "$d/node_modules"
    [ -z "$(git -C "$d" status --porcelain --untracked-files=all -- node_modules)" ] ||
      die "$f: a node_modules symlink shows as untracked"
    [ -z "$(git -C "$d/real" status --porcelain --untracked-files=all -- node_modules)" ] ||
      die "$f: a node_modules directory shows as untracked"
  done
  [ "$n" -eq 4 ] || die "checked $n gitignore files, expected 4"
}

# ---------- run ----------

TESTS=$(declare -F | awk '{print $3}' | grep '^test_')
for t in $TESTS; do
  run_test "$t"
done

echo
echo "$PASSED passed, $FAILED failed"
if [ "$FAILED" -ne 0 ]; then
  printf '  %s\n' "${FAILED_NAMES[@]}"
  exit 1
fi
