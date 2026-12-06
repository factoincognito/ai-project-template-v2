#!/usr/bin/env bash
# Tests for bootstrap/build.sh and bootstrap/publish.sh.
# Usage: bash bootstrap/test.sh
# Each test builds into its own temp dir. Fixture repos are small fake
# source trees with a copy of build.sh in their bootstrap/ folder, so the
# failure cases do not depend on this repo's real content.
# BOOTSTRAP_TEST_KEEP_COPIES=1 (set by the coverage run only, PBI-1.41
# c1): at the end, keep those copies of build.sh where they ran and delete
# the rest of the work folder, so that bashcov can still read them once
# this has ended. Unset or any other value: the work folder is deleted.
# SC2030 and SC2031 (a variable changed in a subshell is lost after it) are
# off for this file: each test sets the variables and stubs it needs inside
# ( ... ), so that none of them leaks into the next test.
# shellcheck disable=SC2030,SC2031
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
BUILD="$HERE/build.sh"
PUBLISH="$HERE/publish.sh"
WORK="$(mktemp -d)"
# clean_work <dir>: what the exit trap leaves of the work folder: nothing,
# or with BOOTSTRAP_TEST_KEEP_COPIES=1 only the copies of build.sh.
clean_work() {
  if [ "${BOOTSTRAP_TEST_KEEP_COPIES:-}" = 1 ]; then
    find "$1" ! -type d ! -name build.sh -exec rm -f {} +
    find "$1" -type d -empty -delete
  else
    rm -rf "$1"
  fi
}
trap 'clean_work "$WORK"' EXIT

SHA="0123456789abcdef0123456789abcdef01234567"
PASSED=0
FAILED=0
FAILED_NAMES=()

# ---------- harness ----------

run_test() {
  local name="$1"
  local log="$WORK/$name.log" rc
  # Not inside an `if`: errexit is ignored in condition context.
  # Each test gets its own empty WORK, so the $RANDOM in its temp names
  # cannot collide with another test's.
  set +e
  (
    set -euo pipefail
    WORK="$WORK/$name.d"
    mkdir "$WORK"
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

test_harness_gives_each_test_an_empty_work_dir() {
  # Tests name their temp dirs "$WORK/<name>.$RANDOM". In one shared
  # WORK, two tests that draw the same number collide (seen once as
  # "out-dir ... real.4209 is not empty").
  [ -d "$WORK" ] || die "no WORK dir"
  # shellcheck disable=SC2012 # only whether the folder is empty is read
  [ -z "$(ls -A "$WORK")" ] || die "WORK is not empty: $(ls -A "$WORK" | head -n 3 | tr '\n' ' ')"
}

# expect_build_fail <fixture> <expected-stderr-substring> <out> <version> <commit>
expect_build_fail() {
  local fx="$1" msg="$2"
  shift 2
  local err="$WORK/err.$RANDOM"
  if bash "$fx/bootstrap/build.sh" "$@" 2>"$err" >/dev/null; then
    die "build succeeded, expected failure containing: $msg"
  fi
  grep -qF -- "$msg" "$err" || {
    cat "$err" >&2
    die "stderr lacks: $msg"
  }
}

build_ok() {
  local fx="$1"
  shift
  bash "$fx/bootstrap/build.sh" "$@" >/dev/null || die "build failed: $*"
}

# Sorted list of all files (and symlinks) under a dir, relative paths.
list_files() {
  (cd "$1" && find . \( -type f -o -type l \) | sed 's|^\./||' | LC_ALL=C sort)
}

# A small fake source repo with build.sh in bootstrap/.
make_fixture() {
  local d
  d="$(mktemp -d "$WORK/fx.XXXXXX")"
  mkdir -p "$d/bootstrap/stubs/docs" "$d/docs" "$d/lang/a" "$d/.github/workflows"
  cp "$BUILD" "$d/bootstrap/build.sh"
  cat >"$d/bootstrap/manifest.txt" <<'EOF'
# comment line, ignored

CLAUDE.md
.gitignore
lang/
.github/workflows/ci.yml
EOF
  echo "entry point" >"$d/CLAUDE.md"
  echo "*.tmp" >"$d/.gitignore"
  echo "x" >"$d/lang/a/x.txt"
  echo "b" >"$d/lang/b.txt"
  echo "hidden" >"$d/lang/.hidden"
  echo "name: CI" >"$d/.github/workflows/ci.yml"
  echo "name: template-only" >"$d/.github/workflows/other.yml"
  echo "release notes" >"$d/docs/RELEASE_NOTES.md"
  echo "not listed" >"$d/unlisted.md"
  printf '# Changelog\n\n## Created from template {{TEMPLATE_VERSION}} ({{TEMPLATE_COMMIT}})\n' \
    >"$d/bootstrap/stubs/CHANGELOG.md"
  printf '# Backlog\n\n## Open questions\n' >"$d/bootstrap/stubs/docs/BACKLOG.md"
  printf '%s\n' '#!/usr/bin/env bash' "SCRIPT_VERSION='{{TEMPLATE_VERSION}}'" \
    "SCRIPT_COMMIT='{{TEMPLATE_COMMIT}}'" 'echo "$SCRIPT_VERSION $SCRIPT_COMMIT"' \
    >"$d/bootstrap/stubs/bootstrap-project.sh"
  chmod 755 "$d/bootstrap/stubs/bootstrap-project.sh"
  printf '%s\n' '# The bootstrapper' '' 'Intro.' '' '{{TEMPLATE_README_SETUP}}' '' '## After' \
    >"$d/bootstrap/bootstrapper-README.md"
  printf '%s\n' '# Template' '' 'Before.' '<!-- bootstrapper-readme: start -->' 'Step 0.' '' 'Step 1.' \
    '<!-- bootstrapper-readme: end -->' 'After.' >"$d/README.md"
  echo "$d"
}

# ---------- build.sh: happy path ----------

test_fixture_output_is_exactly_manifest_plus_stubs() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  diff <(list_files "$out") <(printf '%s\n' \
    .github/README.md .github/workflows/ci.yml .gitignore CHANGELOG.md CLAUDE.md \
    bootstrap-project.sh docs/BACKLOG.md lang/.hidden lang/a/x.txt lang/b.txt | LC_ALL=C sort) ||
    die "output file list differs from manifest plus stubs"
}

test_copied_files_are_byte_identical() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  for f in CLAUDE.md .gitignore lang/a/x.txt lang/.hidden .github/workflows/ci.yml; do
    cmp -s "$fx/$f" "$out/$f" || die "$f differs from source"
  done
  cmp -s "$fx/bootstrap/stubs/docs/BACKLOG.md" "$out/docs/BACKLOG.md" ||
    die "stub docs/BACKLOG.md differs"
}

test_placeholders_replaced_with_version_and_commit() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  grep -qF "## Created from template v1.2.3 ($SHA)" "$out/CHANGELOG.md" ||
    {
      cat "$out/CHANGELOG.md" >&2
      die "CHANGELOG not stamped"
    }
  ! grep -rqF '{{TEMPLATE_' "$out" || die "placeholder left"
}

test_changelog_stamp_is_byte_for_byte_as_before() {
  # Stamping the script too must not change what the CHANGELOG gets.
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  cmp -s "$out/CHANGELOG.md" <(printf '# Changelog\n\n## Created from template v1.2.3 (%s)\n' "$SHA") ||
    {
      cat "$out/CHANGELOG.md" >&2
      die "CHANGELOG stamp changed"
    }
  [ ! -e "$out/CHANGELOG.md.tmp" ] || die "temp file left in output"
}

test_project_script_stub_is_stamped_with_version_and_commit() {
  local fx out f
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  f="$out/bootstrap-project.sh"
  grep -qxF "SCRIPT_VERSION='v1.2.3'" "$f" || {
    cat "$f" >&2
    die "script version not stamped"
  }
  grep -qxF "SCRIPT_COMMIT='$SHA'" "$f" || {
    cat "$f" >&2
    die "script commit not stamped"
  }
  ! grep -qF '{{TEMPLATE_' "$f" || die "placeholder left in the script"
  [ "$(bash "$f")" = "v1.2.3 $SHA" ] || die "stamped script does not report its stamp"
}

test_stamped_project_script_stays_executable() {
  # Stamping rewrites the file; it must keep the stub's executable bit
  # (a sed-to-temp-then-mv stamp would drop it).
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  [ -x "$out/bootstrap-project.sh" ] || {
    ls -l "$out" >&2
    die "stamping dropped the executable bit"
  }
}

test_project_script_stub_without_placeholders_rejected() {
  local fx
  fx="$(make_fixture)"
  printf '%s\n' '#!/usr/bin/env bash' "SCRIPT_VERSION='{{TEMPLATE_VERSION}}'" \
    >"$fx/bootstrap/stubs/bootstrap-project.sh"
  expect_build_fail "$fx" "bootstrap-project.sh stub lacks {{TEMPLATE_COMMIT}}" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' '#!/usr/bin/env bash' "SCRIPT_COMMIT='{{TEMPLATE_COMMIT}}'" \
    >"$fx/bootstrap/stubs/bootstrap-project.sh"
  expect_build_fail "$fx" "bootstrap-project.sh stub lacks {{TEMPLATE_VERSION}}" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  rm "$fx/bootstrap/stubs/bootstrap-project.sh"
  expect_build_fail "$fx" "bootstrap-project.sh stub not found" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_stamped_stub_that_is_a_symlink_rejected() {
  # Stamping writes in place; through a symlink it would write into
  # whatever the link points at, possibly the source tree. The link is
  # absolute: a relative one would be broken once copied into the
  # build's temp folder, and nothing could be written through it.
  local fx target out err rc
  fx="$(make_fixture)"
  out="$WORK/o.$RANDOM"
  err="$WORK/err.$RANDOM"
  target="$WORK/outside-changelog.$RANDOM.md"
  mv "$fx/bootstrap/stubs/CHANGELOG.md" "$target"
  ln -s "$target" "$fx/bootstrap/stubs/CHANGELOG.md"
  set +e
  bash "$fx/bootstrap/build.sh" "$out" v1.2.3 "$SHA" >/dev/null 2>"$err"
  rc=$?
  set -e
  grep -qF '{{TEMPLATE_VERSION}}' "$target" || {
    cat "$target" >&2
    die "the link target outside the build was modified"
  }
  [ ! -L "$out/CHANGELOG.md" ] || die "CHANGELOG.md shipped as a symlink"
  [ "$rc" -ne 0 ] || die "build succeeded, expected the symlinked stub to be refused"
  grep -qF "CHANGELOG.md stub must be a regular file, not a symlink" "$err" || {
    cat "$err" >&2
    die "stderr lacks the symlink refusal"
  }
}

test_build_fails_if_stamping_drops_the_executable_bit() {
  # Pins the output check in build.sh: the fixture's own copy of
  # build.sh is patched so that the stamp step strips the mode, and the
  # build must then refuse. No hook in build.sh; the patch must apply,
  # or this test fails instead of passing on an unchanged copy.
  local fx b
  fx="$(make_fixture)"
  b="$fx/bootstrap/build.sh"
  grep -qxF '  cat "$STAMP_TMP" >"$STAGE/$s"' "$b" || die "stamp line not found in build.sh; update this test"
  sed -e 's|^  cat "\$STAMP_TMP" >"\$STAGE/\$s"$|&; chmod a-x "$STAGE/$s"|' "$b" >"$b.new"
  cat "$b.new" >"$b"
  rm "$b.new"
  grep -qF 'chmod a-x "$STAGE/$s"' "$b" || die "the patch did not apply"
  expect_build_fail "$fx" "stamping dropped the executable bit of bootstrap-project.sh" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_absent_out_dir_is_created() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/new.$RANDOM/nested"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  [ -f "$out/CLAUDE.md" ] || die "out-dir not created"
}

test_empty_existing_out_dir_is_accepted() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/empty.$RANDOM"
  mkdir "$out"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  [ -f "$out/CLAUDE.md" ] || die "nothing written"
}

test_uppercase_hex_commit_is_accepted() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  build_ok "$fx" "$out" v10.0.12 "0123456789ABCDEF0123456789ABCDEF01234567"
}

test_open_questions_heading_is_not_a_false_positive() {
  # "Open questions" (no number) and "PBI-x" (no digit) must pass.
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  printf 'open questions\nPBI-x\nPR #3\ntrig\n' >>"$fx/CLAUDE.md"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
}

test_real_repo_build_matches_manifest_plus_stubs() {
  # Build this repo for real and compare against git-tracked files.
  local out expected
  out="$WORK/real.$RANDOM"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  expected="$WORK/expected.$RANDOM"
  {
    grep -vE '^[[:space:]]*(#|$)' "$REPO/bootstrap/manifest.txt" | grep -vE '^[[:space:]]*exclude ' | while read -r p; do
      p="${p%/}"
      if git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
        git -C "$REPO" ls-files -- "$p"
      else
        (cd "$REPO" && find "$p" -type f)
      fi
    done
    (cd "$REPO/bootstrap/stubs" && find . -type f | sed 's|^\./||')
    echo .github/README.md
  } | LC_ALL=C sort -u | while IFS= read -r f; do
    keep=1
    while IFS= read -r x; do
      x="${x%/}"
      if [ "$f" = "$x" ] || [ "${f#"$x"/}" != "$f" ]; then keep=""; fi
    done < <(sed -n 's/^[[:space:]]*exclude[[:space:]]*//p' "$REPO/bootstrap/manifest.txt")
    [ -z "$keep" ] || echo "$f"
  done >"$expected"
  diff <(list_files "$out") "$expected" || die "real output differs from manifest plus stubs"
  grep -qF "v2.1.0" "$out/CHANGELOG.md" || die "real CHANGELOG lacks version"
  grep -qF "$SHA" "$out/CHANGELOG.md" || die "real CHANGELOG lacks commit"
  [ ! -e "$out/docs/RELEASE_NOTES.md" ] || die "RELEASE_NOTES shipped"
  [ ! -e "$out/bootstrap" ] || die "bootstrap/ shipped"
  [ ! -e "$out/.github/workflows/bootstrapper.yml" ] || die "bootstrapper.yml shipped"
  [ ! -e "$out/.github/workflows/packs.yml" ] || die "packs.yml shipped"
  [ ! -e "$out/tools" ] || die "tools/ shipped"
}

test_real_build_ships_the_generic_docs() {
  # Generic docs every project needs ship; the template's own do not.
  local out="$WORK/real.$RANDOM"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -f "$out/docs/DEV_INFRASTRUCTURE.md" ] || die "DEV_INFRASTRUCTURE.md not shipped"
  [ -f "$out/languages/python/code-standards.md" ] || die "python pack not shipped"
  cmp -s "$REPO/docs/DEV_INFRASTRUCTURE.md" "$out/docs/DEV_INFRASTRUCTURE.md" ||
    die "DEV_INFRASTRUCTURE.md shipped altered"
}

test_real_build_ships_the_backlog_stub_with_its_format() {
  # The backlog stub's header is the format specification (Process P-9
  # § 2 (3)): the entry line, exactly the five markers (§ 2 (2)), and the
  # section the product owner reads (§ 3 (1)), grouped Now, When you have
  # time and Later.
  local out="$WORK/real.$RANDOM" b want="$WORK/want.$RANDOM" got="$WORK/got.$RANDOM" t
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  b="$out/docs/BACKLOG.md"
  cmp -s "$REPO/bootstrap/stubs/docs/BACKLOG.md" "$b" || die "docs/BACKLOG.md shipped altered"
  printf '%s\n' BLOCKED DONE LATER NEXT NOW >"$want"
  sed -n 's/^| \[\([A-Z]*\)\] |.*/\1/p' "$b" | LC_ALL=C sort >"$got"
  diff "$want" "$got" >&2 || die "the backlog stub's markers are not exactly NOW, NEXT, LATER, DONE and BLOCKED (diff above)"
  tr '\n' ' ' <"$b" | tr -s ' ' >"$b.flat"
  for t in '`- **[MARKER] ID**`' 'in parentheses' '` — `' 'fenced code block' 'is never an entry'; do
    grep -qF -- "$t" "$b.flat" || die "the backlog stub's format does not say: $t"
  done
  [ "$(grep -cxF '## Waiting for the product owner' "$b")" -eq 1 ] || die "the backlog stub has no single section Waiting for the product owner"
  sed -n '/^## Waiting for the product owner$/,/^## [^W]/p' "$b" | grep '^### ' >"$got" || true
  printf '%s\n' '### Now' '### When you have time' '### Later' >"$want"
  diff "$want" "$got" >&2 || die "Waiting for the product owner is not grouped Now, When you have time, Later (diff above)"
  # The header comes before the first item: the section is above the phases.
  [ "$(grep -n '^## Waiting for the product owner$' "$b" | cut -d: -f1)" -lt "$(grep -n '^## Phase 1' "$b" | cut -d: -f1)" ] ||
    die "Waiting for the product owner is not above the phases"
  # No entry in the stub uses a marker outside the five.
  ! grep -nE '^ *- \*\*\[' "$b" | grep -vE '^[0-9]+: *- \*\*\[(NOW|NEXT|LATER|DONE|BLOCKED)\]' >&2 || die "an entry with another marker (above)"
}

test_real_build_readme_names_the_product_owner() {
  # The Rules (§ 4 (1)) take the product owner to be the person the
  # project's README.md names; the setup fills [PO NAME] in. The intro,
  # above the first section, says so.
  local out="$WORK/real.$RANDOM"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  sed '/^## /,$d' "$out/README.md" | tr '\n' ' ' | tr -s ' ' >"$WORK/intro"
  grep -qF 'The product owner, [PO NAME], decides' "$WORK/intro" || {
    cat "$WORK/intro" >&2
    die "the README's intro does not name the product owner"
  }
}

test_real_build_points_to_the_template_only_in_the_record_of_origin() {
  # PBI-1.29: what ships needs nothing from the template. The project's
  # CHANGELOG.md and the script's --version and spec link name where it
  # came from; nothing else names the template's repository.
  local out="$WORK/real.$RANDOM" hits
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  # Every line that names it, less the record of origin: the CHANGELOG
  # stamp, and the script's spec link and two --version texts.
  hits="$(cd "$out" && grep -rnF 'ai-project-template-v2' . | sed 's|^\./||' |
    grep -vE '^CHANGELOG\.md:[0-9]+:  factoincognito/ai-project-template-v2@[0-9a-f]{40}\.$' |
    grep -vE '^bootstrap-project\.sh:[0-9]+:# https://github\.com/factoincognito/ai-project-template-v2/blob/main/docs/BACKLOG-DONE\.md$' |
    grep -vF 'built from factoincognito/ai-project-template-v2@$SCRIPT_COMMIT"' |
    grep -vF 'the copy in factoincognito/ai-project-template-v2 that releases are built from"' || true)"
  [ -z "$hits" ] || {
    printf '%s\n' "$hits" >&2
    die "these shipped lines point to the template"
  }
  ! grep -niE 'this template|from the template|template repo' "$out/docs/DEV_INFRASTRUCTURE.md" >&2 ||
    die "the shipped DEV_INFRASTRUCTURE.md speaks of the template"
}

test_real_build_ships_the_status_stub() {
  # Every project gets STATUS.md at its root, in the fixed format the
  # product owner's status overview reads, with its update rule in an
  # HTML comment at the top and every field still to be written.
  local out="$WORK/real.$RANDOM" want="$WORK/want.$RANDOM" body="$WORK/body.$RANDOM"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -f "$out/STATUS.md" ] || die "STATUS.md not shipped"
  cmp -s "$REPO/bootstrap/stubs/STATUS.md" "$out/STATUS.md" || die "STATUS.md shipped altered"
  [ "$(sed -n 1p "$out/STATUS.md")" = '<!--' ] || die "STATUS.md does not start with the comment that holds its update rule"
  sed -n '1,/^-->$/p' "$out/STATUS.md" >"$body"
  for t in 'in the same PR' 'Last update' 'Forward-looking only' 'History lives in Git'; do
    grep -qF -- "$t" "$body" || die "the update rule in STATUS.md does not say: $t"
  done
  # The comment is the file's format specification (Process P-9 § 6 (6)):
  # the fixed title, line and headings, and the blocker prefix.
  tr '\n' ' ' <"$body" | tr -s ' ' >"$body.flat"
  for t in 'format of this file' '"# Status"' '"Last update: YYYY-MM-DD"' \
    'Phase, Current focus, Next step and Blockers' 'starts with "Product Owner:", written exactly so' \
    'a reference to a backlog entry, a PR, a commit, a file or a repository is written as a Markdown link'; do
    grep -qF -- "$t" "$body.flat" || die "the format specification in STATUS.md does not say: $t"
  done
  sed '1,/^-->$/d' "$out/STATUS.md" >"$body"
  cat >"$want" <<'TEXT'

# Status

Last update: YYYY-MM-DD

## Phase
One line: where the project is in its life (idea, design, build, running).

## Current focus
What the project is working on now.

## Next step
The next concrete step and who takes it.

## Blockers
What stops progress, and who can unblock it. "None" when nothing does.
A blocker that waits on the product owner starts with "Product Owner:".
TEXT
  diff "$want" "$body" >&2 || die "STATUS.md after its comment is not the fixed format (diff above)"
}

test_real_build_ships_the_rules_edition_and_its_entry_point_instead_of_the_old_rule_files() {
  # A project's rule set is the Rules edition in rules/, which passes the
  # check a project's CI runs on it; CLAUDE.md is the slim entry point
  # and RULES.md the local rules, both stubs; the template's own rule
  # files stay in the template and do not ship (two rule sets would
  # differ).
  local out="$WORK/real.$RANDOM" f p
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -f "$out/rules/EDITION" ] || die "rules/EDITION not shipped"
  [ -f "$out/rules/RULES.md" ] || die "rules/RULES.md not shipped"
  # The check as a project's CI runs it, from the project's root. The
  # template's copy of the script: that it ships unchanged is tested on
  # its own.
  (cd "$out" && bash "$REPO/.github/scripts/check-rules-edition.sh" rules) >&2 ||
    die "the shipped rules/ fails check-rules-edition.sh rules"
  for f in CLAUDE.md RULES.md; do
    [ -f "$REPO/bootstrap/stubs/$f" ] || die "no stub bootstrap/stubs/$f"
    cmp -s "$REPO/bootstrap/stubs/$f" "$out/$f" || die "$f in the output is not the stub"
  done
  ! grep -qxF CLAUDE.md "$REPO/bootstrap/manifest.txt" || die "bootstrap/manifest.txt still ships the template's own CLAUDE.md"
  # The template itself is signed off to the product office's Rules: its
  # own RULES.md opens with the sign-off, word for word, and the four old
  # rule files are gone from it too. The ADR stays in the template as
  # history and does not ship.
  [ "$(sed -n 1p "$REPO/RULES.md" 2>/dev/null)" = 'L § 1 (C) This project is bound by the Rules and Processes of factoincognito, product-office.' ] ||
    die "the template's own RULES.md does not open with its sign-off L § 1 (C)"
  for f in memory/roles.md memory/standards.md docs/CROG_ONBOARDING.md docs/ROUTINES.md; do
    [ ! -e "$REPO/$f" ] || die "the template still has $f, whose rules are now in the Rules it is bound by and its RULES.md"
    [ ! -e "$out/$f" ] || die "$f shipped"
  done
  f=docs/decisions/0001-rebuild-workflow.md
  [ -f "$REPO/$f" ] || die "the template no longer has $f (test is stale)"
  [ ! -e "$out/$f" ] || die "$f shipped"
  # The entry point: the title the setup fills in, then what to read, in
  # the order of the session start line; no rule text.
  [ "$(sed -n 1p "$out/CLAUDE.md")" = '# [PROJECT NAME] — Agent Entry Point' ] ||
    die "CLAUDE.md does not start with the title the setup fills in"
  for p in '`rules/RULES.md`, in full' '`rules/processes/P-1-session-startup.md`' '`RULES.md`' '`rules/RULES.md` § 4'; do
    grep -qF -- "$p" "$out/CLAUDE.md" || die "CLAUDE.md does not say: $p"
  done
  [ "$(grep -c . "$out/CLAUDE.md")" -le 15 ] || die "CLAUDE.md is no longer a slim entry point ($(grep -c . "$out/CLAUDE.md") lines)"
  # The local rules: the sign-off paragraph first, word for word, with
  # the generic Adopted line (no PR number to fill in), then L § 2 and
  # L § 3.
  [ "$(sed -n 1p "$out/RULES.md")" = 'L § 1 (C) This project is bound by the Rules in `rules/`, in the edition `rules/EDITION` names.' ] ||
    die "RULES.md does not open with the sign-off paragraph L § 1 (C)"
  [ "$(sed -n 2p "$out/RULES.md")" = 'Adopted: the product owner, by the setup that created this project' ] ||
    die "L § 1 (C) does not end with the generic Adopted line"
  grep -qE '^L § 2 ' "$out/RULES.md" || die "RULES.md has no L § 2"
  grep -qE '^L § 3 ' "$out/RULES.md" || die "RULES.md has no L § 3"
  for p in '`§ n`' '`P-n § m`' '`memory/context.md`' '`docs/SPEC.md`'; do
    grep -qF -- "$p" "$out/RULES.md" || die "RULES.md does not say: $p"
  done
  # Every file or folder the two stubs name is in the output, so neither
  # points to a file that does not ship.
  for f in CLAUDE.md RULES.md; do
    grep -oE '`[A-Za-z0-9_./-]+(/|\.md|\.sh|\.ya?ml|EDITION)`' "$out/$f" | tr -d '`' | LC_ALL=C sort -u >"$WORK/named"
    [ -s "$WORK/named" ] || die "$f names no file (the parser is broken)"
    while IFS= read -r p; do
      [ -e "$out/${p%/}" ] || die "$f names $p, which does not ship"
    done <"$WORK/named"
  done
}

test_real_build_ships_the_template_licence() {
  # The template's own files are PolyForm Noncommercial 1.0.0. The text
  # must ship unaltered, with a Required Notice line, in licenses/ and
  # never as a root LICENSE (which projects would inherit as their own).
  local out="$WORK/real.$RANDOM" lic="licenses/PolyForm-Noncommercial-1.0.0.md" sum
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -f "$out/$lic" ] || die "$lic not shipped"
  sum="$(sha256sum "$out/$lic" | cut -d' ' -f1)"
  [ "$sum" = "c0ea4a896d2c8c394b29f9427589996db826cd501c512279ff0ed3ef48fabbe5" ] ||
    die "$lic differs from the official PolyForm Noncommercial 1.0.0 text"
  grep -qE '^Required Notice: Copyright .+' "$out/licenses/NOTICE" ||
    die "licenses/NOTICE lacks a Required Notice line"
  [ ! -e "$out/LICENSE" ] || die "root LICENSE shipped"
  [ ! -e "$out/LICENSE.md" ] || die "root LICENSE.md shipped"
}

test_real_stubs_have_no_forbidden_strings() {
  ! grep -rnE 'trig_|PBI-[0-9]|open question [0-9]' "$REPO/bootstrap/stubs" || die "forbidden regex in stubs"
  ! grep -rnF '(PR #' "$REPO/bootstrap/stubs" || die "(PR # in stubs"
}

test_shipped_ci_does_not_reference_bootstrap() {
  # What ships is the stub (the template's own ci.yml does not ship).
  local stub="$REPO/bootstrap/stubs/.github/workflows/ci.yml"
  [ -f "$stub" ] || die "no stub ci.yml at bootstrap/stubs/.github/workflows/ci.yml"
  ! grep -n 'bootstrap/' "$stub" || die "stub ci.yml references bootstrap/"
  ! grep -n 'tools/' "$stub" || die "stub ci.yml references tools/"
  ! grep -n 'require-test-change' "$stub" || die "stub ci.yml runs the check (a project with no pack has no src/ to define)"
}

test_real_build_ships_the_stub_ci_unchanged() {
  local out="$WORK/real.$RANDOM" f=".github/workflows/ci.yml"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  cmp -s "$REPO/bootstrap/stubs/$f" "$out/$f" || die "shipped ci.yml differs from the stub"
  ! grep -q 'require-test-change' "$out/$f" || die "shipped ci.yml runs the template's check"
  grep -qE '^  build:' "$out/$f" || die "shipped ci.yml has no job named build"
}

test_template_ci_is_not_in_the_manifest() {
  ! grep -vE '^[[:space:]]*(#|$)' "$REPO/bootstrap/manifest.txt" | grep -xF '.github/workflows/ci.yml' >/dev/null ||
    die "the template's own ci.yml is listed in the manifest, so it would ship"
}

test_template_review_and_changelog_workflows_are_not_in_the_manifest() {
  # review.yml and changelog.yml run in this repo only; nothing lists them, so
  # a project bootstrapped from the template never gets them.
  # Lines are trimmed as build.sh trims them, so a padded entry still counts.
  local f
  for f in .github/workflows/review.yml .github/workflows/changelog.yml; do
    ! grep -vE '^[[:space:]]*(#|$)' "$REPO/bootstrap/manifest.txt" |
      sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -xF "$f" >/dev/null ||
      die "$f is listed in the manifest, so it would ship"
  done
}

test_template_has_no_review_or_changelog_workflow() {
  # Adam, 2026-12-06 11:58, "Drop both, apyr": the template repository has no
  # review-ready marker workflow and no changelog reminder workflow. Neither
  # file may exist, and no workflow may post either marker comment.
  local f
  for f in .github/workflows/review.yml .github/workflows/changelog.yml; do
    [ ! -e "$REPO/$f" ] || die "$f exists; the template repository dropped it"
  done
  ! grep -lE 'clead-review-ready|clead-changelog-step' "$REPO"/.github/workflows/*.yml >&2 ||
    die "a workflow posts the review-ready or the changelog-step marker"
}

# ---------- changelog.yml: the reminder after a merge (this repo only) ----------
# After a merge, changelog.yml posts a reminder about CHANGELOG.md. A PR that
# already changed CHANGELOG.md (such as a project's setup PR) gets no
# reminder. The tests run the step's own run: script with a stub gh on
# PATH that logs its calls and answers `gh api` with a list of files.

CWF="$REPO/.github/workflows/changelog.yml"
CHANGELOG_REMINDER="<!-- clead-changelog-step --> PR merged. CHANGELOG.md: Process P-4 § 5 (1)."

# changelog_step_script <out>: write the step's run: | script to <out>.
changelog_step_script() {
  [ "$(grep -cE '^ *run:' "$CWF")" = 1 ] || die "changelog.yml must have exactly one run: step"
  wf_run_block <"$CWF" >"$1"
  [ -s "$1" ] || die "changelog.yml has no run: | script"
}

# run_changelog_step <dir> [file ...]: run the step for PR 7 of o/r with
# a stub gh whose `gh api` prints the given file names, one per line (or
# fails when GH_API_FAIL is set). Leaves the gh calls in <dir>/gh.log,
# the output in <dir>/out and the exit code in <dir>/rc.
run_changelog_step() {
  local d="$1" rc=0
  shift
  mkdir -p "$d/bin"
  : >"$d/gh.log"
  if [ "$#" -gt 0 ]; then printf '%s\n' "$@" >"$d/files"; else : >"$d/files"; fi
  cat >"$d/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$STUB_GH_LOG"
case "$1" in
  api) if [ -n "${GH_API_FAIL:-}" ]; then echo "HTTP 502: Bad Gateway" >&2; exit 1; fi; cat "$STUB_GH_FILES" ;;
  pr) exit 0 ;;
  *) echo "stub gh: unexpected call: $*" >&2; exit 64 ;;
esac
STUB
  chmod 755 "$d/bin/gh"
  changelog_step_script "$d/step.sh"
  PATH="$d/bin:$PATH" STUB_GH_LOG="$d/gh.log" STUB_GH_FILES="$d/files" \
    PR_NUMBER=7 REPO=o/r GH_TOKEN=t bash "$d/step.sh" >"$d/out" 2>&1 || rc=$?
  echo "$rc" >"$d/rc"
}

# The two calls the step may make, as the stub logs them.
CHANGELOG_API_CALL="api repos/o/r/pulls/7/files?per_page=100 --paginate --jq .[].filename"
CHANGELOG_COMMENT_CALL="pr comment 7 --body $CHANGELOG_REMINDER --repo o/r"

test_changelog_reminder_is_posted_when_the_merged_pr_did_not_change_the_changelog() {
  local d="$WORK/step"
  run_changelog_step "$d" src/app.ts README.md docs/CHANGELOG.md
  [ "$(cat "$d/rc")" = 0 ] || {
    cat "$d/out" >&2
    die "the step failed"
  }
  printf '%s\n' "$CHANGELOG_API_CALL" "$CHANGELOG_COMMENT_CALL" >"$d/want"
  diff "$d/want" "$d/gh.log" >&2 || die "the step did not read the PR's files and then post the reminder"
}

test_changelog_reminder_is_skipped_when_the_merged_pr_changed_the_changelog() {
  # CHANGELOG.md anywhere in the list (the API pages are joined), and
  # as the only file.
  local d files
  for files in "README.md CHANGELOG.md src/app.ts" "CHANGELOG.md"; do
    d="$WORK/step.$RANDOM"
    # shellcheck disable=SC2086 # split the list into file names
    run_changelog_step "$d" $files
    [ "$(cat "$d/rc")" = 0 ] || {
      cat "$d/out" >&2
      die "the step failed for: $files"
    }
    printf '%s\n' "$CHANGELOG_API_CALL" >"$d/want"
    diff "$d/want" "$d/gh.log" >&2 || die "the step posted a comment although the PR changed CHANGELOG.md: $files"
    grep -qF "already changes CHANGELOG.md" "$d/out" || {
      cat "$d/out" >&2
      die "no log line says why the reminder was skipped"
    }
  done
}

test_changelog_reminder_is_skipped_when_the_changelog_comes_first_in_a_long_list() {
  # GitHub lists files in path order, so a root CHANGELOG.md comes early.
  # A check that stops reading at the match (grep -q at the end of a
  # pipe) can make the writer die of SIGPIPE; under pipefail that reads
  # as "not found" and the reminder is posted. About 200 KB of names
  # after the match make that happen every time.
  local d="$WORK/step"
  # shellcheck disable=SC2046 # one argument per generated name
  run_changelog_step "$d" CHANGELOG.md $(seq -f 'src/components/feature-%04g/index.test.ts' 1 5000)
  [ "$(cat "$d/rc")" = 0 ] || {
    tail -n 5 "$d/out" >&2
    die "the step failed"
  }
  printf '%s\n' "$CHANGELOG_API_CALL" >"$d/want"
  diff "$d/want" "$d/gh.log" >&2 || die "the step posted a comment although CHANGELOG.md is first in the list"
}

test_changelog_reminder_step_fails_and_posts_nothing_when_the_file_list_cannot_be_read() {
  local d="$WORK/step"
  GH_API_FAIL=1 run_changelog_step "$d" src/app.ts
  [ "$(cat "$d/rc")" != 0 ] || die "the step passed although gh api failed"
  printf '%s\n' "$CHANGELOG_API_CALL" >"$d/want"
  diff "$d/want" "$d/gh.log" >&2 || die "the step posted a comment although it could not read the PR's files"
}

test_changelog_workflow_runs_on_merged_prs_with_the_token_it_needs() {
  grep -qE '^    types: \[closed\]$' "$CWF" || die "changelog.yml no longer runs on closed PRs"
  grep -qxF '    if: github.event.pull_request.merged == true' "$CWF" || die "the job is not limited to merged PRs"
  # Least privilege: reading the PR's files needs pull requests read,
  # which pull-requests: write includes. Nothing else.
  [ "$(awk '/^    permissions:/ { p = 1; next } p && /^      / { print; next } { p = 0 }' "$CWF")" = '      pull-requests: write' ] ||
    die "the job's permissions are not exactly pull-requests: write"
  grep -qxF '          GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}' "$CWF" || die "the step does not get the job's token"
  grep -qxF '          PR_NUMBER: ${{ github.event.pull_request.number }}' "$CWF" || die "the step does not get the PR number"
  grep -qxF '          REPO: ${{ github.repository }}' "$CWF" || die "the step does not get the repo"
  local s="$WORK/step.sh"
  changelog_step_script "$s"
  ! grep -nF '${{' "$s" >&2 || die "the run: script uses an expression; pass it in env instead"
}

# ---------- build.sh: argument errors ----------

test_wrong_arg_count_fails_with_usage() {
  local fx
  fx="$(make_fixture)"
  expect_build_fail "$fx" "usage:" "$WORK/o.$RANDOM" v1.2.3
  expect_build_fail "$fx" "usage:" "$WORK/o.$RANDOM" v1.2.3 "$SHA" extra
}

test_bad_version_rejected() {
  local fx v
  fx="$(make_fixture)"
  for v in 1.2.3 v1.2 v1.2.3-rc1 V1.2.3 "v1.2.3 " "" v1.2.x; do
    expect_build_fail "$fx" "is not vMAJOR.MINOR.PATCH" "$WORK/o.$RANDOM" "$v" "$SHA"
  done
}

test_bad_commit_rejected() {
  local fx c
  fx="$(make_fixture)"
  for c in "${SHA:0:39}" "${SHA}0" "g${SHA:1}" "" "${SHA:0:7}"; do
    expect_build_fail "$fx" "is not a 40-character hex SHA" "$WORK/o.$RANDOM" v1.2.3 "$c"
  done
}

test_non_empty_out_dir_rejected_and_untouched() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/full.$RANDOM"
  mkdir "$out"
  echo keep >"$out/.existing"
  expect_build_fail "$fx" "is not empty" "$out" v1.2.3 "$SHA"
  [ "$(list_files "$out")" = ".existing" ] || die "out-dir was modified"
}

test_out_dir_that_is_a_file_rejected() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/file.$RANDOM"
  echo x >"$out"
  expect_build_fail "$fx" "is not a directory" "$out" v1.2.3 "$SHA"
}

# ---------- build.sh: manifest and stub errors ----------

test_missing_manifest_path_rejected() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/o.$RANDOM"
  echo "docs/NOPE.md" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "manifest path does not exist: docs/NOPE.md" "$out" v1.2.3 "$SHA"
  [ ! -e "$out" ] || die "failed build left output behind"
}

test_missing_manifest_file_rejected() {
  local fx
  fx="$(make_fixture)"
  rm "$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "manifest not found" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_manifest_path_escaping_repo_rejected() {
  local fx p
  fx="$(make_fixture)"
  for p in /etc/passwd ../outside lang/../CLAUDE.md; do
    fx="$(make_fixture)"
    echo "$p" >>"$fx/bootstrap/manifest.txt"
    expect_build_fail "$fx" "must be relative" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  done
}

test_manifest_glob_is_not_expanded() {
  local fx
  fx="$(make_fixture)"
  echo "lang/*.txt" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "manifest path does not exist: lang/*.txt" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_stub_same_path_as_manifest_entry_rejected() {
  local fx
  fx="$(make_fixture)"
  echo "stub" >"$fx/bootstrap/stubs/CLAUDE.md"
  expect_build_fail "$fx" "stub overlaps manifest path (ambiguous source): CLAUDE.md" \
    "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_stub_inside_manifest_directory_rejected() {
  local fx
  fx="$(make_fixture)"
  mkdir -p "$fx/bootstrap/stubs/lang/a"
  echo "stub" >"$fx/bootstrap/stubs/lang/a/new.txt"
  expect_build_fail "$fx" "stub overlaps manifest path (ambiguous source): lang/a/new.txt" \
    "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

# ---------- build.sh: the bootstrapper's own README ----------
# Spec: docs/BACKLOG.md, PBI-1.29, item 2. The bootstrapper's README is
# bootstrap/bootstrapper-README.md with its {{TEMPLATE_README_SETUP}}
# line replaced by the lines between the two markers in the template's
# README.md, written to .github/README.md (GitHub shows it before the
# root README.md, which stays the README a new project starts with).

test_build_writes_the_bootstrapper_readme_from_its_source_and_the_marked_part() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  diff <(printf '%s\n' '# The bootstrapper' '' 'Intro.' '' 'Step 0.' '' 'Step 1.' '' '## After') \
    "$out/.github/README.md" >&2 || die ".github/README.md is not the source with the marked part in place (diff above)"
  [ ! -e "$out/README.md" ] || die "the template's README.md shipped"
}

test_bootstrapper_readme_source_missing_rejected() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/o.$RANDOM"
  rm "$fx/bootstrap/bootstrapper-README.md"
  expect_build_fail "$fx" "bootstrapper README source not found: bootstrap/bootstrapper-README.md" "$out" v1.2.3 "$SHA"
  [ ! -e "$out" ] || die "failed build left output behind"
}

test_bootstrapper_readme_placeholder_must_be_one_line_of_its_own() {
  local fx
  fx="$(make_fixture)"
  printf '%s\n' '# B' 'no placeholder here' >"$fx/bootstrap/bootstrapper-README.md"
  expect_build_fail "$fx" "bootstrap/bootstrapper-README.md must have the line {{TEMPLATE_README_SETUP}} exactly once" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' '# B' '{{TEMPLATE_README_SETUP}}' '{{TEMPLATE_README_SETUP}}' >"$fx/bootstrap/bootstrapper-README.md"
  expect_build_fail "$fx" "bootstrap/bootstrapper-README.md must have the line {{TEMPLATE_README_SETUP}} exactly once" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' '# B' 'see {{TEMPLATE_README_SETUP}} here' >"$fx/bootstrap/bootstrapper-README.md"
  expect_build_fail "$fx" "bootstrap/bootstrapper-README.md must have the line {{TEMPLATE_README_SETUP}} exactly once" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' '# B' '{{TEMPLATE_README_SETUP}}' 'see {{TEMPLATE_README_SETUP}} above' >"$fx/bootstrap/bootstrapper-README.md"
  expect_build_fail "$fx" "bootstrap/bootstrapper-README.md must have the line {{TEMPLATE_README_SETUP}} exactly once" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_template_readme_markers_must_be_there_once_and_in_order() {
  local fx s='<!-- bootstrapper-readme: start -->' e='<!-- bootstrapper-readme: end -->'
  fx="$(make_fixture)"
  printf '%s\n' '# T' 'Step 0.' "$e" >"$fx/README.md"
  expect_build_fail "$fx" "README.md must have the line $s exactly once" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' '# T' "$s" 'Step 0.' >"$fx/README.md"
  expect_build_fail "$fx" "README.md must have the line $e exactly once" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' "$s" 'a' "$e" "$s" 'b' "$e" >"$fx/README.md"
  expect_build_fail "$fx" "README.md must have the line $s exactly once" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' "$e" 'Step 0.' "$s" >"$fx/README.md"
  expect_build_fail "$fx" "README.md: the line $s must come before $e" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' "$s" '' '   ' "$e" >"$fx/README.md"
  expect_build_fail "$fx" "README.md: nothing between $s and $e" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  # Adjacent markers: sed's N+1,N range would print the end marker.
  printf '%s\n' '# T' "$s" "$e" >"$fx/README.md"
  expect_build_fail "$fx" "README.md: nothing between $s and $e" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  # A marker only inside a line is not the marker line.
  printf '%s\n' "x $s" 'a' "$e" >"$fx/README.md"
  expect_build_fail "$fx" "README.md must have the line $s exactly once, on a line of its own" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  # A marker line plus a mention of it elsewhere is ambiguous.
  printf '%s\n' "$s" 'a' "$e" "see $e above" >"$fx/README.md"
  expect_build_fail "$fx" "README.md must have the line $e exactly once, on a line of its own" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  rm "$fx/README.md"
  expect_build_fail "$fx" "template README not found: README.md" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_a_stub_at_the_bootstrapper_readme_path_rejected() {
  local fx
  fx="$(make_fixture)"
  mkdir -p "$fx/bootstrap/stubs/.github"
  echo "stub" >"$fx/bootstrap/stubs/.github/README.md"
  expect_build_fail "$fx" "the build writes .github/README.md, but a manifest path or a stub already gives it" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_a_manifest_path_at_the_bootstrapper_readme_path_rejected() {
  local fx
  fx="$(make_fixture)"
  echo "readme" >"$fx/.github/README.md"
  echo ".github/README.md" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "the build writes .github/README.md, but a manifest path or a stub already gives it" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_the_marked_part_goes_through_the_output_checks() {
  local fx
  fx="$(make_fixture)"
  printf '%s\n' '<!-- bootstrapper-readme: start -->' 'see PBI-4' '<!-- bootstrapper-readme: end -->' >"$fx/README.md"
  expect_build_fail "$fx" "in output file: .github/README.md" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  printf '%s\n' '<!-- bootstrapper-readme: start -->' 'built {{TEMPLATE_X}}' '<!-- bootstrapper-readme: end -->' >"$fx/README.md"
  expect_build_fail "$fx" "placeholder left in output: .github/README.md" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_a_long_marked_part_builds_every_time() {
  # The empty-part check once ended its pipe with grep -q: on a long part
  # the writer got SIGPIPE and, under pipefail, the build failed at random.
  local fx out i
  fx="$(make_fixture)"
  {
    echo '<!-- bootstrapper-readme: start -->'
    awk 'BEGIN { for (i = 1; i <= 5000; i++) print "Line " i " of the marked part, long enough to fill the pipe." }'
    echo '<!-- bootstrapper-readme: end -->'
  } >"$fx/README.md"
  for i in 1 2 3; do
    out="$WORK/out.$i"
    build_ok "$fx" "$out" v1.2.3 "$SHA"
    [ "$(grep -c '^Line ' "$out/.github/README.md")" -eq 5000 ] || die "run $i: the marked part did not arrive whole"
  done
}

test_carriage_returns_in_the_readme_sources_are_dropped() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  printf '%s\r\n' '# The bootstrapper' '{{TEMPLATE_README_SETUP}}' 'End.' >"$fx/bootstrap/bootstrapper-README.md"
  printf '%s\r\n' '<!-- bootstrapper-readme: start -->' 'Step 0.' '<!-- bootstrapper-readme: end -->' >"$fx/README.md"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  diff <(printf '%s\n' '# The bootstrapper' 'Step 0.' 'End.') "$out/.github/README.md" >&2 ||
    die "the CRLF sources did not give an LF .github/README.md (diff above)"
}

# ---------- build.sh: paths left out of a listed folder ----------

test_manifest_exclude_leaves_a_file_out_of_a_listed_folder() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  echo "exclude lang/b.txt" >>"$fx/bootstrap/manifest.txt"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  [ ! -e "$out/lang/b.txt" ] || die "the excluded file shipped"
  [ -f "$out/lang/a/x.txt" ] || die "the rest of the folder did not ship"
}

test_manifest_exclude_with_a_trailing_slash_leaves_the_folder_out() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  echo "  exclude lang/a/" >>"$fx/bootstrap/manifest.txt"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  [ ! -e "$out/lang/a" ] || die "the excluded folder shipped"
  [ -f "$out/lang/b.txt" ] || die "the rest of the folder did not ship"
}

test_manifest_exclude_through_a_symlink_rejected_and_nothing_outside_is_removed() {
  local fx keep
  fx="$(make_fixture)"
  keep="$WORK/outside.$RANDOM"
  mkdir -p "$keep"
  echo precious >"$keep/precious.txt"
  ln -s "$keep" "$fx/lang/link"
  echo "exclude lang/link/precious.txt" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "manifest exclude path goes through a symlink: lang/link/precious.txt" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  [ -f "$keep/precious.txt" ] || die "the build removed a file outside its stage"
}

test_manifest_exclude_of_a_missing_path_rejected() {
  local fx
  fx="$(make_fixture)"
  echo "exclude lang/nope.txt" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "manifest exclude path does not exist: lang/nope.txt" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_manifest_exclude_outside_a_listed_folder_rejected() {
  local fx
  fx="$(make_fixture)"
  echo "exclude unlisted.md" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "manifest exclude path is not inside a listed folder: unlisted.md" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  fx="$(make_fixture)"
  echo "exclude CLAUDE.md" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "manifest exclude path is not inside a listed folder: CLAUDE.md" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_real_build_ships_the_bootstrapper_readme() {
  # The real source and the real marked part: steps 0 and 1 and the one
  # command are in it, the markers and the placeholder are not.
  local out="$WORK/real.$RANDOM" r
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  r="$out/.github/README.md"
  [ -f "$r" ] || die ".github/README.md not shipped"
  grep -qF '**Step 0: install gh and sign in.**' "$r" || die "step 0 is not in the bootstrapper's README"
  grep -qF '**Step 1: run the setup.**' "$r" || die "step 1 is not in the bootstrapper's README"
  grep -qxF 'gh api repos/factoincognito/ai-project-bootstrap/contents/bootstrap-project.sh -H "Accept: application/vnd.github.raw+json" > bootstrap-project.sh && bash bootstrap-project.sh' "$r" ||
    die "the command that starts a new setup is not on a line of its own"
  ! grep -qF 'bootstrapper-readme:' "$r" || die "a marker line shipped"
  ! grep -qF '{{TEMPLATE_' "$r" || die "a placeholder shipped"
  ! grep -qF 'ai-project-template-v2' "$r" || die "the bootstrapper's README points to the template"
  cmp -s "$REPO/bootstrap/stubs/README.md" "$out/README.md" || die "the README a new project starts with is not the stub"
}

test_real_build_leaves_out_the_languages_readme() {
  local out="$WORK/real.$RANDOM"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ ! -e "$out/languages/README.md" ] || die "languages/README.md shipped"
  [ -f "$out/languages/web/code-standards.md" ] || die "the packs did not ship"
}

# ---------- build.sh: output checks ----------

test_release_notes_in_output_rejected() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/o.$RANDOM"
  echo "docs/RELEASE_NOTES.md" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "forbidden path in output: docs/RELEASE_NOTES.md" "$out" v1.2.3 "$SHA"
  [ ! -e "$out" ] || die "failed build left output behind"
}

test_bootstrap_dir_in_output_rejected() {
  local fx
  fx="$(make_fixture)"
  echo "bootstrap" >>"$fx/bootstrap/manifest.txt"
  expect_build_fail "$fx" "forbidden path in output: bootstrap/" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_bootstrap_stub_in_output_rejected() {
  local fx
  fx="$(make_fixture)"
  mkdir -p "$fx/bootstrap/stubs/bootstrap"
  echo x >"$fx/bootstrap/stubs/bootstrap/x.sh"
  expect_build_fail "$fx" "forbidden path in output: bootstrap/" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_leftover_placeholder_rejected() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/o.$RANDOM"
  echo "built on {{TEMPLATE_DATE}}" >>"$fx/lang/b.txt"
  expect_build_fail "$fx" "placeholder left in output: lang/b.txt" "$out" v1.2.3 "$SHA"
  [ ! -e "$out" ] || die "failed build left output behind"
}

test_changelog_stub_without_placeholders_rejected() {
  # The stamp is the only link back to the template; losing it silently
  # would be worse than failing.
  local fx
  fx="$(make_fixture)"
  printf '# Changelog\n\n## Created from template {{TEMPLATE_VERSION}}\n' \
    >"$fx/bootstrap/stubs/CHANGELOG.md"
  expect_build_fail "$fx" "CHANGELOG.md stub lacks {{TEMPLATE_COMMIT}}" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
  rm "$fx/bootstrap/stubs/CHANGELOG.md"
  expect_build_fail "$fx" "CHANGELOG.md stub not found" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_placeholder_outside_changelog_not_replaced() {
  # Only the CHANGELOG and script stubs are stamped; the same placeholder
  # anywhere else is left in and therefore fails the build.
  local fx
  fx="$(make_fixture)"
  echo "{{TEMPLATE_VERSION}}" >>"$fx/CLAUDE.md"
  expect_build_fail "$fx" "placeholder left in output: CLAUDE.md" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

check_forbidden_in_manifest_file() {
  local s="$1" fx out
  fx="$(make_fixture)"
  out="$WORK/o.$RANDOM"
  printf 'line with %s inside\n' "$s" >>"$fx/lang/a/x.txt"
  expect_build_fail "$fx" "in output file: lang/a/x.txt" "$out" v1.2.3 "$SHA"
  [ ! -e "$out" ] || die "failed build left output behind"
}

test_forbidden_trig_rejected() { check_forbidden_in_manifest_file 'trig_abc123'; }
test_forbidden_pr_ref_rejected() { check_forbidden_in_manifest_file 'see (PR #58)'; }
test_forbidden_pbi_id_rejected() { check_forbidden_in_manifest_file 'PBI-1.10'; }
test_forbidden_open_question_rejected() { check_forbidden_in_manifest_file 'open question 3'; }

test_forbidden_string_in_stub_rejected() {
  local fx
  fx="$(make_fixture)"
  echo "see PBI-4" >>"$fx/bootstrap/stubs/docs/BACKLOG.md"
  expect_build_fail "$fx" "in output file: docs/BACKLOG.md" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

test_forbidden_string_in_dotfile_rejected() {
  local fx
  fx="$(make_fixture)"
  echo "trig_x" >>"$fx/lang/.hidden"
  expect_build_fail "$fx" "in output file: lang/.hidden" "$WORK/o.$RANDOM" v1.2.3 "$SHA"
}

# ---------- publish.sh (against local bare repos) ----------
# Bare repos are created with HEAD on main, like a new empty GitHub repo.

make_bootstrap_output() {
  local fx out
  # mktemp, not $RANDOM: callers use $(...), where bash 3.2 can repeat it.
  fx="$(make_fixture)"
  out="$(mktemp -d "$WORK/pubout.XXXXXX")"
  build_ok "$fx" "$out" "$1" "$SHA"
  echo "$out"
}

test_make_bootstrap_output_gives_a_new_dir_on_each_call() {
  # bash 3.2 does not reseed $RANDOM in a command substitution inside a
  # subshell that already used it, so two $(...) calls in one test got
  # the same "$WORK/pubout.$RANDOM" and the second build found it full.
  local a b
  : "$RANDOM" # seed this subshell first, as a test that used $RANDOM would
  a="$(make_bootstrap_output v1.0.0)"
  b="$(make_bootstrap_output v1.1.0)"
  [ -n "$a" ] && [ -n "$b" ] || die "a build failed"
  [ "$a" != "$b" ] || die "both calls returned $a"
  grep -qF v1.1.0 "$b/CHANGELOG.md" || die "second output is not v1.1.0"
}

test_publish_to_empty_repo_creates_first_commit_and_tag() {
  local remote out clone
  remote="$WORK/remote.$RANDOM.git"
  git init -q --bare -b main "$remote"
  out="$(make_bootstrap_output v1.0.0)"
  bash "$PUBLISH" "$out" v1.0.0 "$SHA" "$remote" >/dev/null || die "publish failed"
  clone="$WORK/clone.$RANDOM"
  git clone -q "$remote" "$clone"
  [ "$(git -C "$clone" rev-list --count HEAD)" = 1 ] || die "expected exactly one commit"
  [ "$(git -C "$clone" log -1 --format=%s)" = \
    "Bootstrapper v1.0.0 from factoincognito/ai-project-template-v2@$SHA" ] || die "bad commit message"
  [ "$(git -C "$clone" rev-parse "v1.0.0^{commit}")" = "$(git -C "$clone" rev-parse HEAD)" ] ||
    die "tag does not point at the release commit"
  diff <(git -C "$clone" ls-files | LC_ALL=C sort) <(list_files "$out") || die "tree differs"
}

test_publish_second_release_mirrors_output_and_keeps_history() {
  local remote out1 out2 clone
  remote="$WORK/remote.$RANDOM.git"
  git init -q --bare -b main "$remote"
  out1="$(make_bootstrap_output v1.0.0)"
  echo "obsolete" >"$out1/obsolete.md"
  bash "$PUBLISH" "$out1" v1.0.0 "$SHA" "$remote" >/dev/null || die "publish 1 failed"
  out2="$(make_bootstrap_output v1.1.0)"
  bash "$PUBLISH" "$out2" v1.1.0 "$SHA" "$remote" >/dev/null || die "publish 2 failed"
  clone="$WORK/clone.$RANDOM"
  git clone -q "$remote" "$clone"
  [ "$(git -C "$clone" rev-list --count HEAD)" = 2 ] || die "history not kept"
  [ ! -e "$clone/obsolete.md" ] || die "file not in output was not deleted"
  diff <(git -C "$clone" ls-files | LC_ALL=C sort) <(list_files "$out2") || die "tree differs"
  git -C "$clone" rev-parse -q --verify refs/tags/v1.0.0 >/dev/null || die "v1.0.0 tag gone"
  git -C "$clone" rev-parse -q --verify refs/tags/v1.1.0 >/dev/null || die "v1.1.0 tag missing"
}

test_publish_uses_existing_default_branch() {
  local remote seed out
  remote="$WORK/remote.$RANDOM.git"
  git init -q --bare -b main "$remote"
  git -C "$remote" symbolic-ref HEAD refs/heads/trunk
  seed="$WORK/seed.$RANDOM"
  git init -q -b trunk "$seed"
  echo seed >"$seed/seed.txt"
  git -C "$seed" add .
  git -C "$seed" -c user.name=test -c user.email=test@example.invalid commit -qm seed
  git -C "$seed" push -q "$remote" trunk
  out="$(make_bootstrap_output v1.0.0)"
  bash "$PUBLISH" "$out" v1.0.0 "$SHA" "$remote" >/dev/null || die "publish failed"
  [ "$(git -C "$remote" rev-list --count trunk)" = 2 ] || die "did not commit on trunk"
  ! git -C "$remote" rev-parse -q --verify refs/heads/main >/dev/null || die "created a main branch"
}

test_publish_fails_if_tag_exists_and_changes_nothing() {
  local remote out before
  remote="$WORK/remote.$RANDOM.git"
  git init -q --bare -b main "$remote"
  out="$(make_bootstrap_output v1.0.0)"
  bash "$PUBLISH" "$out" v1.0.0 "$SHA" "$remote" >/dev/null || die "publish 1 failed"
  before="$(git -C "$remote" for-each-ref)"
  echo changed >"$out/CLAUDE.md"
  if bash "$PUBLISH" "$out" v1.0.0 "$SHA" "$remote" 2>"$WORK/perr" >/dev/null; then
    die "publish succeeded although tag exists"
  fi
  grep -qF "tag v1.0.0 already exists" "$WORK/perr" || {
    cat "$WORK/perr" >&2
    die "bad message"
  }
  [ "$(git -C "$remote" for-each-ref)" = "$before" ] || die "remote refs changed"
}

test_publish_rejects_bad_arguments() {
  local remote out
  remote="$WORK/remote.$RANDOM.git"
  git init -q --bare -b main "$remote"
  out="$(make_bootstrap_output v1.0.0)"
  ! bash "$PUBLISH" "$out" 1.0.0 "$SHA" "$remote" 2>/dev/null || die "bad version accepted"
  ! bash "$PUBLISH" "$out" v1.0.0 abc "$remote" 2>/dev/null || die "bad commit accepted"
  ! bash "$PUBLISH" "$WORK/nope" v1.0.0 "$SHA" "$remote" 2>/dev/null || die "missing out-dir accepted"
  ! bash "$PUBLISH" "$out" v1.0.0 "$SHA" 2>/dev/null || die "missing remote accepted"
  [ -z "$(git -C "$remote" for-each-ref)" ] || die "remote changed"
}

# ---------- require-on-main.sh ----------
# A tagged commit may only be published if it is on main.

REQUIRE="$HERE/require-on-main.sh"

# A repo with main (two commits) and an unmerged side branch.
make_history_repo() {
  local d
  d="$(mktemp -d "$WORK/hist.XXXXXX")"
  git init -q -b main "$d"
  gc() { git -C "$d" -c user.name=test -c user.email=test@example.invalid -c commit.gpgsign=false "$@"; }
  echo 1 >"$d/f"
  gc add f
  gc commit -qm one
  echo 2 >"$d/f"
  gc commit -qam two
  gc checkout -q -b side
  echo 3 >"$d/f"
  gc commit -qam unmerged
  gc checkout -q main
  echo "$d"
}

test_on_main_commit_on_main_accepted() {
  local d
  d="$(make_history_repo)"
  bash "$REQUIRE" "$d" "$(git -C "$d" rev-parse main)" main >/dev/null || die "tip of main rejected"
  bash "$REQUIRE" "$d" "$(git -C "$d" rev-parse main~1)" main >/dev/null || die "older main commit rejected"
}

test_on_main_unmerged_commit_rejected() {
  local d
  d="$(make_history_repo)"
  if bash "$REQUIRE" "$d" "$(git -C "$d" rev-parse side)" main 2>"$WORK/rerr" >/dev/null; then
    die "unmerged commit accepted"
  fi
  grep -qF "is not on main" "$WORK/rerr" || {
    cat "$WORK/rerr" >&2
    die "bad message"
  }
}

test_on_main_unknown_commit_rejected() {
  local d
  d="$(make_history_repo)"
  if bash "$REQUIRE" "$d" "$SHA" main 2>"$WORK/rerr" >/dev/null; then
    die "unknown commit accepted"
  fi
  grep -qF "not found" "$WORK/rerr" || {
    cat "$WORK/rerr" >&2
    die "bad message"
  }
}

test_on_main_missing_ref_rejected() {
  local d
  d="$(make_history_repo)"
  if bash "$REQUIRE" "$d" "$(git -C "$d" rev-parse main)" origin/main 2>"$WORK/rerr" >/dev/null; then
    die "missing ref accepted"
  fi
  grep -qF "ref origin/main not found" "$WORK/rerr" || {
    cat "$WORK/rerr" >&2
    die "bad message"
  }
}

test_on_main_bad_arguments_rejected() {
  local d
  d="$(make_history_repo)"
  ! bash "$REQUIRE" "$d" abc main 2>/dev/null || die "bad commit accepted"
  ! bash "$REQUIRE" "$d" "$(git -C "$d" rev-parse main)" 2>/dev/null || die "missing arg accepted"
  ! bash "$REQUIRE" "$WORK/nope" "$SHA" main 2>/dev/null || die "missing repo accepted"
}

test_workflow_publish_requires_commit_on_main() {
  # The publish job must run the check against origin/main with full
  # history, before building or publishing.
  local wf="$REPO/.github/workflows/bootstrapper.yml"
  grep -qF 'fetch-depth: 0' "$wf" || die "publish checkout lacks fetch-depth: 0"
  grep -qE 'bootstrap/require-on-main\.sh .*origin/main' "$wf" || die "publish does not run require-on-main.sh against origin/main"
  awk '/require-on-main\.sh/ { c = NR } /bootstrap\/publish\.sh/ { p = NR } END { exit !(c && p && c < p) }' "$wf" ||
    die "on-main check does not come before publish.sh"
}

test_workflow_test_job_named_bootstrapper_test() {
  grep -qE '^  bootstrapper-test:' "$REPO/.github/workflows/bootstrapper.yml" || die "no bootstrapper-test job"
  grep -qE 'needs: \[bootstrapper-test, packs\]' "$REPO/.github/workflows/bootstrapper.yml" || die "publish does not need bootstrapper-test and packs"
}

test_workflow_publish_needs_the_pack_chain_test() {
  # The chain test (packs.yml) is a reusable workflow called on a tag,
  # and publish needs it, so a bootstrapper whose packs fail in a project
  # made from it is never published.
  local wf="$REPO/.github/workflows/bootstrapper.yml"
  grep -qE '^  packs:' "$wf" || die "no packs job in bootstrapper.yml"
  grep -qF 'uses: ./.github/workflows/packs.yml' "$wf" || die "packs job does not call packs.yml"
  grep -qE '^  workflow_call:' "$REPO/.github/workflows/packs.yml" || die "packs.yml is not callable"
}

# ---------- bootstrapper.yml: one required check over an OS matrix ----------
# Branch protection requires a check named bootstrapper-test. A matrix
# renames its checks ("job (ubuntu-latest)", ...), so the tests run in
# other jobs and bootstrapper-test is a single aggregate job that needs
# them, always runs, and fails unless every one of them succeeded: a job
# skipped because a need failed reports as success, which would turn
# the required check green on failing tests.

BWF="$REPO/.github/workflows/bootstrapper.yml"

# wf_job <id>: the lines of one job under jobs:, from "  <id>:" up to the
# next job or top-level key. Empty if there is no such job.
wf_job() {
  awk -v id="$1" '
    /^[^ #]/ { injobs = ($0 ~ /^jobs:/); inj = 0; next }
    injobs && /^  [A-Za-z0-9_-]+:/ { inj = ($0 ~ ("^  " id ":[[:space:]]*$")) }
    inj { print }' "$BWF"
}

# wf_job_ids: every job id under jobs:, one per line.
wf_job_ids() {
  awk '/^[^ #]/ { injobs = ($0 ~ /^jobs:/); next }
       injobs && /^  [A-Za-z0-9_-]+:[[:space:]]*$/ { sub(/^  /, ""); sub(/:.*/, ""); print }' "$BWF"
}

# wf_needs <id>: the job's needs, one per line. Only the inline form
# "needs: [a, b]" is read; any other form fails the test.
wf_needs() {
  local line
  line="$(wf_job "$1" | grep -E '^    needs:' || true)"
  [ -n "$line" ] || return 0
  grep -qE '^    needs: \[[A-Za-z0-9_, -]+\][[:space:]]*$' <<<"$line" ||
    die "needs of $1 is not in the form needs: [a, b]: $line"
  printf '%s\n' "$line" | sed -E 's/^    needs: \[//; s/\][[:space:]]*$//' | tr ',' '\n' | sed -E 's/^ +//; s/ +$//'
}

# wf_jobs_running <script>: ids of the jobs with a step line that runs
# the script with bash or /bin/bash and no arguments.
wf_jobs_running() {
  local id re
  # A suite run under coverage (bootstrap/coverage.sh run <folder> <name>
  # <suite>, PBI-1.41 c2) runs it too.
  re="^ *(run: )?(/bin/)?bash (bootstrap/coverage[.]sh run \"[\$]RUNNER_TEMP/coverage-results\" [^ ]+ )?$(printf '%s' "$1" | sed 's/[./]/\\&/g') *$"
  for id in $(wf_job_ids); do
    if wf_job "$id" | grep -E "$re" >/dev/null; then echo "$id"; fi
  done
}

# wf_step <id> <regex>: the lines of the steps of a job that have a line
# matching the regex. Steps start at "      - ".
wf_step() {
  wf_job "$1" | awk -v re="$2" '
    /^      - / { if (hit) printf "%s", buf; buf = ""; hit = 0; instep = 1 }
    /^    [A-Za-z]/ { if (hit) printf "%s", buf; buf = ""; hit = 0; instep = 0 }
    instep { buf = buf $0 "\n"; if ($0 ~ re) hit = 1 }
    END { if (hit) printf "%s", buf }'
}

# wf_run_block: reads one step on stdin and prints its "run: |" script,
# dedented.
wf_run_block() {
  awk 'inrun && /[^[:space:]]/ { match($0, /^ */); if (RLENGTH <= ind) inrun = 0 }
       inrun { print substr($0, ind + 3); next }
       /^ *run: \|[[:space:]]*$/ { match($0, /^ */); ind = RLENGTH; inrun = 1 }'
}

# assert_gated <script>: the script runs in exactly one job, that job is
# not bootstrapper-test itself, and bootstrapper-test needs it.
assert_gated() {
  local jobs n
  jobs="$(wf_jobs_running "$1")"
  n="$(printf '%s' "$jobs" | grep -c . || true)"
  [ "$n" -eq 1 ] || die "$1 runs in $n jobs, expected 1: $jobs"
  [ "$jobs" != bootstrapper-test ] || die "$1 runs in bootstrapper-test itself, not in a job it needs"
  wf_needs bootstrapper-test | grep -xF "$jobs" >/dev/null || die "bootstrapper-test does not need $jobs, which runs $1"
}

# The job that runs the bootstrap script's tests (the OS matrix).
matrix_job() {
  local jobs
  jobs="$(wf_jobs_running bootstrap/test-bootstrap-project.sh)"
  [ -n "$jobs" ] || die "no job runs bootstrap/test-bootstrap-project.sh"
  [ "$(printf '%s\n' "$jobs" | sort -u | wc -l | tr -d ' ')" = 1 ] || die "several jobs run it: $jobs"
  printf '%s\n' "$jobs" | head -n 1
}

# wf_legs: the legs of the test matrix, one "<leg> <os> <shard> <of>" line
# per entry of its include: list, which has the form
#   - { leg: <leg>, os: <os>, shard: <i>, of: <n> }
# (PBI-1.25: each leg has the shard count its total time needs; PBI-1.26:
# a leg is not always an OS, the bash 3.2 leg runs on ubuntu-latest).
wf_legs() {
  wf_job "$(matrix_job)" | sed -nE 's/^          - \{ leg: ([a-z0-9-]+), os: ([a-z0-9-]+), shard: ([0-9]+), of: ([0-9]+) \}[[:space:]]*$/\1 \2 \3 \4/p'
}

# wf_on: the workflow's on: block, without comments and blank lines.
wf_on() {
  awk '/^on:/ { p = 1; next } /^[^ #]/ { p = 0 } p' "$BWF" | grep -vE '^[[:space:]]*(#|$)' || true
}

test_workflow_bootstrapper_runs_on_pull_requests_to_main_and_v_tags_only() {
  # One run per pull request push: no branch push trigger, which ran the
  # whole OS matrix a second time for every push to a PR branch. Main
  # only changes through pull requests, which run it on the merge ref.
  # A pushed v* tag still runs the tests, the pack chain and publish.
  local want got
  want='  push:
    tags: ["v*"]
  pull_request:
    branches: [main]'
  got="$(wf_on)"
  [ "$got" = "$want" ] || {
    printf 'on: block is:\n%s\n' "$got" >&2
    die "triggers are not pull_request to main and v* tags only"
  }
}

test_workflow_bootstrapper_cancels_superseded_pr_runs_but_never_a_tag_run() {
  # A newer push to the same pull request cancels the older run; a tag
  # run (tests, pack chain, publish) is never cancelled in progress.
  local top pub
  top="$(awk '/^concurrency:/ { p = 1; print; next } /^[^ #]/ { p = 0 } p' "$BWF")"
  [ -n "$top" ] || die "no workflow-level concurrency"
  grep -qxF '  group: bootstrapper-${{ github.workflow }}-${{ github.event.pull_request.number || github.ref }}' <<<"$top" ||
    {
      printf '%s\n' "$top" >&2
      die "concurrency group is not per pull request (or per ref for a tag)"
    }
  grep -qxF "  cancel-in-progress: \${{ github.event_name == 'pull_request' }}" <<<"$top" ||
    {
      printf '%s\n' "$top" >&2
      die "cancel-in-progress is not limited to pull_request runs"
    }
  [ "$(printf '%s\n' "$top" | grep -cvE '^[[:space:]]*(#|$)')" = 3 ] ||
    {
      printf '%s\n' "$top" >&2
      die "unexpected keys in the workflow-level concurrency"
    }
  # The publish job keeps its own group, which never cancels a publish.
  pub="$(wf_job publish | awk '/^    concurrency:/ { p = 1; next } /^    [A-Za-z]/ { p = 0 } p')"
  [ "$pub" = '      group: bootstrapper-publish
      cancel-in-progress: false' ] || {
    printf '%s\n' "$pub" >&2
    die "publish job concurrency changed"
  }
}

# assert_no_continue_on_error: no continue-on-error key, bare or quoted
# ("continue-on-error": or 'continue-on-error':, which YAML reads as the
# same key), in bootstrapper-test or a job it needs, in the workflow at
# BWF; dies naming the job.
assert_no_continue_on_error() {
  local id ids n=0
  ids="bootstrapper-test $(wf_needs bootstrapper-test | tr '\n' ' ')"
  for id in $ids; do
    [ -n "$(wf_job "$id")" ] || die "no job $id"
    n=$((n + 1))
    ! wf_job "$id" | grep -nE '(^|[[:space:]])["'"'"']?continue-on-error["'"'"']?[[:space:]]*:' >&2 ||
      die "continue-on-error in $id"
  done
  CHECKED_IDS="$ids"
  CHECKED_N="$n"
}

test_workflow_no_continue_on_error_in_the_required_check_or_its_needs() {
  # continue-on-error on a test job or step turns a failing leg into a
  # success result, and the required check green with it.
  local id ids n
  assert_no_continue_on_error
  ids="$CHECKED_IDS"
  n="$CHECKED_N"
  [ "$n" -ge 3 ] || die "expected bootstrapper-test and at least two needs, got: $ids"
  for id in scripts-test bootstrap-project-test; do
    grep -qF " $id " <<<" $ids " || die "$id is not checked (not needed by bootstrapper-test)"
  done
}

test_workflow_continue_on_error_check_catches_the_bare_and_quoted_key() {
  # YAML reads "continue-on-error": true and 'continue-on-error': true as
  # the same key as the bare one, so each of the three, on a step of a job
  # bootstrapper-test needs, must fail the check; the real workflow, copied
  # unchanged, must pass it. Not caught: the key inside a flow mapping,
  # such as "- {continue-on-error: true}" (preceded by "{", not a space).
  local fx key err
  fx="$WORK/bootstrapper.yml"
  cp "$BWF" "$fx"
  (
    BWF="$fx"
    assert_no_continue_on_error
  ) || die "the unchanged copy of the workflow fails the check"
  for key in 'continue-on-error' '"continue-on-error"' "'continue-on-error'"; do
    awk -v k="$key" '{ print }
      /^  scripts-test:[[:space:]]*$/ { injob = 1; next }
      /^  [A-Za-z0-9_-]+:/ { injob = 0 }
      injob && !done && /^      - uses: actions\/checkout/ { print "        " k ": true"; done = 1 }' "$BWF" >"$fx"
    grep -qF "        $key: true" "$fx" || die "fixture: the key $key was not inserted"
    err="$WORK/err.$RANDOM"
    if (
      BWF="$fx"
      assert_no_continue_on_error
    ) 2>"$err"; then
      die "the check passed a step with $key: true in scripts-test"
    fi
    grep -qF "continue-on-error in scripts-test" "$err" || {
      cat "$err" >&2
      die "the check failed for another reason with $key"
    }
  done
}

test_workflow_matrix_cannot_drop_an_os() {
  # An exclude: entry would remove a leg and the aggregate would never
  # see it. The legs are an include: list, so every OS needs an entry.
  local j job o
  j="$(matrix_job)"
  job="$(wf_job "$j")"
  ! printf '%s\n' "$job" | grep -nE '^[[:space:]]+exclude[[:space:]]*:' >&2 || die "$j has a matrix exclude"
  for o in ubuntu-latest ubuntu-bash32 windows-latest; do
    [ -n "$(wf_legs | awk -v o="$o" '$1 == o { print }')" ] || die "$o has no leg in the matrix"
  done
}

test_workflow_bootstrapper_test_is_one_job_that_always_runs() {
  local job
  job="$(wf_job bootstrapper-test)"
  [ -n "$job" ] || die "no bootstrapper-test job"
  # A matrix or a job name would rename the required check.
  ! grep -qE '^    (strategy|name):' <<<"$job" || die "bootstrapper-test has a matrix or a name; the check would be renamed"
  ! grep -qF 'matrix' <<<"$job" || die "bootstrapper-test uses a matrix"
  grep -qxE '    runs-on: ubuntu-latest' <<<"$job" || die "bootstrapper-test does not run on ubuntu-latest"
  # Without always(), a failed or cancelled need skips it, and a skipped
  # required check counts as passed.
  grep -qxE '    if: always\(\)' <<<"$job" || die "bootstrapper-test lacks if: always()"
  [ -n "$(wf_needs bootstrapper-test)" ] || die "bootstrapper-test needs nothing"
}

# ---------- the test jobs run only when a change can affect them ----------
# (PBI-1.22, part 1.) bootstrap/not-read-by-tests.txt lists the files no
# test reads; bootstrap/changed-inputs.sh needed <base> <head> says
# whether a change touches anything else, and remove deletes the listed
# files before the tests run in CI.

CHANGED_INPUTS="$HERE/changed-inputs.sh"
NOT_READ="$HERE/not-read-by-tests.txt"

# inputs_repo <dir>: a git repo with a few files, one commit (base).
inputs_repo() {
  mkdir -p "$1/docs" "$1/bootstrap"
  git -C "$1" init -q -b main
  printf 'x\n' >"$1/README.md"
  printf 'x\n' >"$1/docs/BACKLOG.md"
  printf 'x\n' >"$1/docs/SPEC.md"
  printf 'x\n' >"$1/bootstrap/build.sh"
  printf 'x\n' >"$1/STATUS.md"
  printf '%s\n' '# comment' '' docs/BACKLOG.md STATUS.md >"$1/list"
  git -C "$1" add -A
  git -C "$1" -c user.name=T -c user.email=t@example.com commit -q -m base
}

# needed_in <dir> <change...>: makes the changes (shell commands run in
# <dir>), commits them, and prints the tool's answer for base..HEAD.
needed_in() {
  local d="$1"
  shift
  # shellcheck disable=SC2294 # each argument is a shell command; eval joins them with spaces
  (cd "$d" && eval "$@" && git add -A && git -c user.name=T -c user.email=t@example.com commit -q --allow-empty -m change) ||
    die "the change '$*' could not be made"
  (cd "$d" && LIST="$d/list" bash "$CHANGED_INPUTS" needed HEAD~1 HEAD 2>/dev/null)
}

test_changed_inputs_says_the_tests_are_needed_unless_only_unread_files_changed() {
  local d
  [ -f "$CHANGED_INPUTS" ] || die "no bootstrap/changed-inputs.sh"
  d="$WORK/r1"
  inputs_repo "$d"
  [ "$(needed_in "$d" 'printf y >>docs/BACKLOG.md')" = false ] || die "a change to a listed file alone needs the tests"
  [ "$(needed_in "$d" 'printf y >>docs/BACKLOG.md; printf y >>STATUS.md')" = false ] || die "two listed files need the tests"
  [ "$(needed_in "$d" 'printf y >>docs/BACKLOG.md; printf y >>README.md')" = true ] || die "a listed and an unlisted file do not need the tests"
  [ "$(needed_in "$d" 'printf y >>docs/SPEC.md')" = true ] || die "an unlisted doc does not need the tests"
  [ "$(needed_in "$d" 'printf y >new-file.md')" = true ] || die "a new file does not need the tests"
  # Deleting a listed file needs the tests: the list must keep naming
  # tracked files only, so that pull request also edits the list.
  [ "$(needed_in "$d" 'git rm -q STATUS.md')" = true ] || die "deleting a listed file does not need the tests"
  [ "$(needed_in "$d" 'printf x >STATUS.md')" = true ] || die "adding a listed file does not need the tests"
  [ "$(needed_in "$d" 'git rm -q bootstrap/build.sh')" = true ] || die "deleting an unlisted file does not need the tests"
  [ "$(needed_in "$d" 'git mv docs/BACKLOG.md docs/OTHER.md')" = true ] || die "renaming a listed file to an unlisted name does not need the tests"
  [ "$(needed_in "$d" 'true')" = true ] || die "an empty change does not need the tests"
  # The changed files are named on stderr, each with its side.
  d="$WORK/r1b"
  inputs_repo "$d"
  (cd "$d" && printf y >>README.md && git add -A && git -c user.name=T -c user.email=t@example.com commit -q -m c &&
    LIST="$d/list" bash "$CHANGED_INPUTS" needed HEAD~1 HEAD) >"$WORK/out" 2>"$WORK/err"
  grep -qF 'read by the tests:     README.md' "$WORK/err" || {
    cat "$WORK/err" >&2
    die "the changed file is not named"
  }
  (cd "$d" && printf y >>docs/BACKLOG.md && git add -A && git -c user.name=T -c user.email=t@example.com commit -q -m c &&
    LIST="$d/list" bash "$CHANGED_INPUTS" needed HEAD~1 HEAD) >"$WORK/out" 2>"$WORK/err"
  grep -qF 'not read by the tests: docs/BACKLOG.md' "$WORK/err" || {
    cat "$WORK/err" >&2
    die "the listed file is not named"
  }
}

test_changed_inputs_refuses_what_it_cannot_judge() {
  # A commit it cannot read, a list it cannot read or a list entry that
  # is not a plain repo path: exit 2, so the workflow's step fails and
  # the gate does not pass on it.
  local d bad rc
  d="$WORK/r2"
  inputs_repo "$d"
  set +e
  (cd "$d" && LIST="$d/list" bash "$CHANGED_INPUTS" needed nosuchref HEAD) >/dev/null 2>&1
  rc=$?
  set -e
  [ "$rc" -eq 2 ] || die "an unknown commit: exit $rc, want 2"
  set +e
  (cd "$d" && LIST="$d/missing" bash "$CHANGED_INPUTS" needed HEAD HEAD) >/dev/null 2>&1
  rc=$?
  set -e
  [ "$rc" -eq 2 ] || die "a missing list: exit $rc, want 2"
  for bad in '/etc/passwd' '../outside' 'docs/../README.md' 'docs/' 'docs/*.md' 'with space'; do
    printf '%s\n' "$bad" >"$d/badlist"
    set +e
    (cd "$d" && LIST="$d/badlist" bash "$CHANGED_INPUTS" needed HEAD HEAD) >/dev/null 2>"$WORK/err"
    rc=$?
    set -e
    [ "$rc" -eq 2 ] || die "list entry '$bad': exit $rc, want 2"
    grep -qF 'not a plain repo path' "$WORK/err" || {
      cat "$WORK/err" >&2
      die "list entry '$bad': not refused for its path"
    }
  done
  set +e
  (cd "$d" && LIST="$d/list" bash "$CHANGED_INPUTS") >/dev/null 2>&1
  rc=$?
  set -e
  [ "$rc" -eq 2 ] || die "no subcommand: exit $rc, want 2"
}

test_changed_inputs_remove_deletes_only_the_listed_files() {
  local d rc
  d="$WORK/r3"
  inputs_repo "$d"
  (cd "$d" && LIST="$d/list" bash "$CHANGED_INPUTS" remove) >"$WORK/out" 2>&1 || {
    cat "$WORK/out" >&2
    die "remove failed"
  }
  [ ! -e "$d/docs/BACKLOG.md" ] && [ ! -e "$d/STATUS.md" ] || die "a listed file is still there"
  [ -f "$d/README.md" ] && [ -f "$d/docs/SPEC.md" ] && [ -f "$d/bootstrap/build.sh" ] || die "an unlisted file was deleted"
  # A list saved with CR LF line ends works the same (Git Bash).
  printf 'x\n' >"$d/STATUS.md"
  printf '%s\r\n' '# c' STATUS.md >"$d/crlf"
  (cd "$d" && LIST="$d/crlf" bash "$CHANGED_INPUTS" remove) >/dev/null 2>&1 || die "remove with a CR LF list failed"
  [ ! -e "$d/STATUS.md" ] || die "a CR LF list did not delete its file"
  # Again, with the files gone: still fine.
  (cd "$d" && LIST="$d/list" bash "$CHANGED_INPUTS" remove) >/dev/null 2>&1 || die "remove failed when the files were already gone"
  # A listed folder is refused before anything is deleted.
  printf '%s\n' README.md docs >"$d/dirlist"
  set +e
  (cd "$d" && LIST="$d/dirlist" bash "$CHANGED_INPUTS" remove) >/dev/null 2>&1
  rc=$?
  set -e
  [ "$rc" -eq 2 ] || die "a listed folder: exit $rc, want 2"
  [ -f "$d/README.md" ] || die "a file was deleted before the folder was refused"
}

test_not_read_list_holds_only_tracked_files_and_every_test_job_deletes_them() {
  # The real list: plain paths of files this repo tracks (a stale or
  # mistyped entry would let a pull request skip the tests for a file
  # that does not exist under that name), never a file the build or a
  # suite is named as reading here, and every job that runs tests
  # deletes the listed files first, so a test that starts reading one
  # fails in CI.
  local f j job
  [ -f "$NOT_READ" ] || die "no bootstrap/not-read-by-tests.txt"
  (cd "$REPO" && LIST="$NOT_READ" bash "$CHANGED_INPUTS" needed HEAD HEAD) >/dev/null 2>"$WORK/err" ||
    {
      cat "$WORK/err" >&2
      die "the list does not pass the tool's own checks"
    }
  grep -vE '^(#|$)' "$NOT_READ" >"$WORK/listed"
  [ -s "$WORK/listed" ] || die "the list is empty"
  while IFS= read -r f; do
    git -C "$REPO" ls-files --error-unmatch -- "$f" >/dev/null 2>&1 || die "listed but not tracked: $f"
    case "$f" in
      bootstrap/* | tools/* | languages/* | .github/* | README.md | CLAUDE.md | docs/SPEC.md | docs/DEV_INFRASTRUCTURE.md)
        die "listed, but the tests or the build read it: $f"
        ;;
    esac
    ! grep -qxF -- "$f" "$HERE/manifest.txt" || die "listed, but the build ships it: $f"
  done <"$WORK/listed"
  # tools/test-layout-pack.sh runs in packs.yml, which this PR does not
  # change: it runs on every pull request, so it is not skipped, and a
  # listed file it read would only show there. It reads none (measured).
  for j in $(wf_jobs_running bootstrap/test.sh) $(wf_jobs_running tools/test-require-test-change.sh) \
    $(wf_jobs_running bootstrap/test-e2e-check.sh) $(wf_jobs_running tools/test-check-status.sh) \
    $(wf_jobs_running tools/test-check-rules-edition.sh) "$(matrix_job)"; do
    job="$(wf_job "$j")"
    grep -qxF '        run: bash bootstrap/changed-inputs.sh remove' <<<"$job" ||
      die "job $j runs tests without deleting the files no test reads first"
    # Before the first step that runs a suite, plainly or under coverage.
    awk '/run: bash bootstrap\/changed-inputs.sh remove/ { r = NR } /(\/bin\/)?bash (bootstrap|tools)\/test|bash bootstrap\/coverage[.]sh run / && !f { f = NR } END { exit !(r && f && r < f) }' <<<"$job" ||
      die "job $j deletes the files after a suite has run"
  done
}

test_workflow_test_jobs_run_only_when_the_changes_job_says_so() {
  # The changes job decides from the base branch's copy of the script and
  # the list; both test jobs need it and run only on "true"; the gate
  # needs it too.
  local j job ch
  ch="$(wf_job changes)"
  [ -n "$ch" ] || die "no changes job"
  grep -qF 'git show HEAD^1:bootstrap/changed-inputs.sh' <<<"$ch" || die "the changes job does not use the base branch's script"
  grep -qF 'git show HEAD^1:bootstrap/not-read-by-tests.txt' <<<"$ch" || die "the changes job does not use the base branch's list"
  grep -qF 'needed HEAD^1 HEAD' <<<"$ch" || die "the changes job does not compare the base with the merge commit"
  grep -qxF '          fetch-depth: 2' <<<"$ch" || die "the changes job does not fetch the base parent"
  grep -qxF '      needed: ${{ steps.judge.outputs.needed }}' <<<"$ch" || die "the changes job does not output needed"
  for j in scripts-test "$(matrix_job)"; do
    job="$(wf_job "$j")"
    [ "$(wf_needs "$j")" = changes ] || die "$j does not need changes (only)"
    grep -qxF "    if: needs.changes.outputs.needed == 'true'" <<<"$job" || die "$j does not run only when the tests are needed"
  done
  wf_needs bootstrapper-test | grep -xF changes >/dev/null || die "bootstrapper-test does not need changes"
}

test_workflow_changes_job_answers_true_unless_only_unread_files_changed() {
  # Runs the changes job's script in a repo whose HEAD is a merge commit
  # of a base and a branch, as GitHub checks out a pull request.
  local step script d out
  step="$(wf_step changes '^ *run: [|]')"
  script="$WORK/judge.sh"
  printf '%s\n' "$step" | wf_run_block >"$script"
  [ -s "$script" ] || die "no run script in the changes job"
  merge_case() { # <name> <event> <change in the branch> [broken] -> prints needed
    d="$WORK/m.$1"
    mkdir -p "$d/bootstrap" "$d/docs"
    git -C "$d" init -q -b main
    cp "$CHANGED_INPUTS" "$d/bootstrap/changed-inputs.sh"
    cp "$NOT_READ" "$d/bootstrap/not-read-by-tests.txt"
    [ -z "${4:-}" ] || printf '%s\n' '#!/usr/bin/env bash' 'exit 3' >"$d/bootstrap/changed-inputs.sh"
    printf 'x\n' >"$d/README.md"
    printf 'x\n' >"$d/docs/BACKLOG.md"
    printf 'x\n' >"$d/docs/BACKLOG-DONE.md"
    git -C "$d" add -A
    git -C "$d" -c user.name=T -c user.email=t@example.com commit -q -m base
    git -C "$d" checkout -q -b pr
    (cd "$d" && eval "$3" && git add -A && git -c user.name=T -c user.email=t@example.com commit -q -m pr)
    git -C "$d" checkout -q main
    git -C "$d" -c user.name=T -c user.email=t@example.com merge -q --no-ff -m merge pr
    : >"$WORK/out.$1"
    (cd "$d" && EVENT="$2" GITHUB_OUTPUT="$WORK/out.$1" RUNNER_TEMP="$WORK" bash "$script") >/dev/null 2>&1 ||
      die "$1: the changes job failed"
    sed -n 's/^needed=//p' "$WORK/out.$1"
  }
  [ "$(merge_case docs pull_request 'printf y >>docs/BACKLOG.md')" = false ] || die "a pull request changing only docs/BACKLOG.md needs the tests"
  [ "$(merge_case backlogdone pull_request 'printf y >>docs/BACKLOG-DONE.md')" = false ] || die "a pull request changing only docs/BACKLOG-DONE.md needs the tests (PBI-1.60)"
  [ "$(merge_case readme pull_request 'printf y >>README.md')" = true ] || die "a pull request changing README.md does not need the tests"
  [ "$(merge_case list pull_request 'printf "README.md\n" >>bootstrap/not-read-by-tests.txt; printf y >>README.md')" = true ] ||
    die "a pull request that lists README.md itself skipped its own tests (the base's list must decide)"
  # A pull request cannot switch off its own tests through the list or
  # the script: the base branch's copies decide.
  [ "$(merge_case list2 pull_request 'printf "README.md\nbootstrap/not-read-by-tests.txt\n" >>bootstrap/not-read-by-tests.txt; printf y >>README.md')" = true ] ||
    die "a pull request listing README.md and the list itself skipped its own tests"
  [ "$(merge_case script pull_request 'printf "%s\n" "#!/usr/bin/env bash" "echo false" >bootstrap/changed-inputs.sh; printf y >>docs/BACKLOG.md')" = true ] ||
    die "a pull request that replaced the script skipped its own tests"
  [ "$(merge_case script2 pull_request 'printf "%s\n" "#!/usr/bin/env bash" "echo false" >bootstrap/changed-inputs.sh; printf "bootstrap/changed-inputs.sh\n" >>bootstrap/not-read-by-tests.txt; printf y >>docs/BACKLOG.md')" = true ] ||
    die "a pull request that replaced and listed the script skipped its own tests"
  # A judge that fails runs the tests (and does not block the pull request).
  [ "$(merge_case broken pull_request 'printf y >>docs/BACKLOG.md' broken)" = true ] || die "a failing judge did not run the tests"
  [ "$(merge_case tag push 'printf y >>docs/BACKLOG.md')" = true ] || die "a tag run does not run the tests"
  # A base branch without the script (the first pull request): the tests run.
  d="$WORK/m.nobase"
  mkdir -p "$d/docs"
  git -C "$d" init -q -b main
  printf 'x\n' >"$d/docs/BACKLOG.md"
  git -C "$d" add -A
  git -C "$d" -c user.name=T -c user.email=t@example.com commit -q -m base
  git -C "$d" checkout -q -b pr
  printf y >>"$d/docs/BACKLOG.md"
  git -C "$d" -c user.name=T -c user.email=t@example.com commit -q -am pr
  git -C "$d" checkout -q main
  git -C "$d" -c user.name=T -c user.email=t@example.com merge -q --no-ff -m merge pr
  : >"$WORK/out.nobase"
  (cd "$d" && EVENT=pull_request GITHUB_OUTPUT="$WORK/out.nobase" RUNNER_TEMP="$WORK" bash "$script") >/dev/null 2>&1 || die "nobase: failed"
  [ "$(sed -n 's/^needed=//p' "$WORK/out.nobase")" = true ] || die "with no script on the base, the tests were skipped"
}

test_workflow_bootstrapper_test_passes_a_skip_only_when_the_changes_job_said_so() {
  # The gate's step with the results GitHub would pass when the test jobs
  # were skipped: it passes only for changes=success, needed=false and
  # both test jobs skipped; every other mix is judged in full and fails
  # (no shard reported).
  local step script d r
  step="$(wf_step bootstrapper-test '^ *run: [|]')"
  script="$WORK/gate.skip.sh"
  printf '%s\n' "$step" | wf_run_block >"$script"
  d="$WORK/gate.skip"
  gate_fixture "$d"
  rm -f "$d/shard-list/"*
  (cd "$d" && RESULTS="success skipped skipped" CHANGES_RESULT=success TESTS_NEEDED=false TEST_RESULTS="skipped skipped" bash "$script") \
    >"$WORK/out" 2>&1 || {
    cat "$WORK/out" >&2
    die "a pull request with only unread files did not pass"
  }
  for r in "success|true|skipped skipped" "failure|false|skipped skipped" "success||skipped skipped" \
    "success|false|success skipped" "success|false|skipped success" "success|false|failure skipped" \
    "skipped|false|skipped skipped" "cancelled|false|skipped skipped" "success|False|skipped skipped"; do
    IFS='|' read -r c n t <<<"$r"
    ! (cd "$d" && RESULTS="$c $t" CHANGES_RESULT="$c" TESTS_NEEDED="$n" TEST_RESULTS="$t" bash "$script") >/dev/null 2>&1 ||
      die "the gate passed: changes=$c needed='$n' tests='$t'"
  done
}

# ---------- bootstrapper-test: the shards of the OS legs ----------
# Each OS leg of the bootstrap script's tests runs as several shards
# (BOOTSTRAP_TEST_SHARD=i/n): shard i runs the tests at index i-1, i-1+n,
# ... of the harness's list, interleaved because the slow tests are
# spread over the whole list. Each shard records the tests it ran
# (BOOTSTRAP_TEST_MANIFEST); bootstrapper-test fails unless every need
# succeeded and, for every OS, shards 1..n together ran every test
# exactly once (bootstrap/check-shards.sh).

HARNESS="$HERE/test-bootstrap-project.sh"
CHECK_SHARDS="$HERE/check-shards.sh"

# run_harness <out> [NAME=value ...]: runs the harness with the given
# environment, stdout and stderr to <out>, and returns its exit code.
# Capped at 60 s (timeout, on the ubuntu runner): a harness that ignores
# list mode would otherwise run all of its tests here.
run_harness() {
  local out="$1" cap=""
  shift
  if command -v timeout >/dev/null 2>&1; then cap="timeout 60"; fi
  # shellcheck disable=SC2086 # the cap is a command and its argument, or nothing
  env "$@" $cap bash "$HARNESS" >"$out" 2>&1
}

# harness_tests: every test function the harness defines, sorted, read
# from its source independently of the harness's own list.
harness_tests() {
  grep -oE '^test_[A-Za-z0-9_]+\(\)' "$HARNESS" | sed 's/()$//' | LC_ALL=C sort
}

# harness_list <out> [shard]: the harness's list of the tests it would
# run (all, or one shard's), one name per line, nothing else in it.
harness_list() {
  local out="$1"
  if [ -n "${2:-}" ]; then
    run_harness "$out" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD="$2" || {
      head -n 5 "$out" >&2
      die "list mode failed for shard ${2}"
    }
  else
    run_harness "$out" BOOTSTRAP_TEST_LIST=1 || {
      head -n 5 "$out" >&2
      die "list mode failed"
    }
  fi
  ! grep -vE '^test_[A-Za-z0-9_]+$' "$out" | head -n 5 >&2 || die "list mode printed something other than test names (shard ${2:-all})"
}

test_harness_list_mode_lists_every_test_and_runs_none() {
  local got="$WORK/list" want="$WORK/want"
  harness_tests >"$want"
  [ "$(wc -l <"$want" | tr -d ' ')" -gt 100 ] || die "found too few tests in the harness source; this test checks nothing"
  harness_list "$got"
  LC_ALL=C sort "$got" | diff "$want" - >&2 || die "list mode does not list exactly the harness's tests (want, then got)"
}

test_harness_shards_together_run_every_test_exactly_once() {
  # For several shard counts, shards 1..n together list every test
  # once: none left out, none twice, and the shards differ in size by
  # at most one test.
  local want="$WORK/want" all="$WORK/all" n i sizes min max s
  harness_tests >"$want"
  for n in 1 2 3 4 5 7; do
    : >"$all"
    sizes=""
    i=1
    while [ "$i" -le "$n" ]; do
      harness_list "$WORK/shard.$n.$i" "$i/$n"
      cat "$WORK/shard.$n.$i" >>"$all"
      sizes="$sizes $(wc -l <"$WORK/shard.$n.$i" | tr -d ' ')"
      i=$((i + 1))
    done
    [ -z "$(LC_ALL=C sort "$all" | uniq -d)" ] || {
      LC_ALL=C sort "$all" | uniq -d | head >&2
      die "with $n shards, these tests run twice"
    }
    LC_ALL=C sort "$all" | diff "$want" - >&2 || die "with $n shards, the shards together do not run every test once (want, then got)"
    min=""
    max=""
    for s in $sizes; do
      if [ -z "$min" ] || [ "$s" -lt "$min" ]; then min="$s"; fi
      if [ -z "$max" ] || [ "$s" -gt "$max" ]; then max="$s"; fi
    done
    [ $((max - min)) -le 1 ] || die "with $n shards, the sizes are uneven:$sizes"
  done
}

test_harness_shards_interleave_by_index() {
  # Shard i of n holds the tests at index i-1, i-1+n, ... of the full
  # list, not a contiguous range: the slowest tests are spread over the
  # list, and contiguous ranges balanced worse (PBI-1.18).
  local full="$WORK/full" want="$WORK/want" i
  harness_list "$full"
  for i in 1 2 3 4; do
    awk -v i="$i" '(NR - 1) % 4 == i - 1' "$full" >"$want"
    harness_list "$WORK/got.$i" "$i/4"
    diff "$want" "$WORK/got.$i" >&2 || die "shard $i/4 is not every 4th test from index $((i - 1)) (want, then got)"
  done
}

test_harness_refuses_a_shard_setting_it_cannot_read() {
  local v out="$WORK/out" rc
  # The last ones overflow bash's integers (review of #178, B1): [ -gt ]
  # then errs inside an if, and the setting was taken.
  for v in 0/4 5/4 1/0 4 1/4/2 a/b 1/b -1/4 01/4 1/04 ' 1/4' '1 /4' 1/ \
    1/99999999999999999999 99999999999999999999/4 2/9223372036854775808 1/1000000; do
    set +e
    run_harness "$out" BOOTSTRAP_TEST_SHARD="$v"
    rc=$?
    set -e
    [ "$rc" -eq 2 ] || {
      head -n 5 "$out" >&2
      die "BOOTSTRAP_TEST_SHARD='$v': exit $rc, want 2"
    }
    grep -qF "BOOTSTRAP_TEST_SHARD" "$out" || {
      cat "$out" >&2
      die "BOOTSTRAP_TEST_SHARD='$v': the message does not name the setting"
    }
    ! grep -qE '^(ok|FAIL) ' "$out" || die "BOOTSTRAP_TEST_SHARD='$v': tests ran"
  done
}

test_harness_records_the_tests_it_ran() {
  # BOOTSTRAP_TEST_MANIFEST names a file (relative to where the harness
  # starts) that gets one line per test run. A shard count above the
  # number of tests leaves shard 1 with only the first test, so this
  # runs one real test.
  local d="$WORK/rec" first out="$WORK/out"
  harness_tests >"$WORK/tests"
  first="$(sed -n 1p "$WORK/tests")"
  mkdir -p "$d"
  (cd "$d" && run_harness "$out" BOOTSTRAP_TEST_SHARD=1/100000 BOOTSTRAP_TEST_MANIFEST=list/ran.txt) ||
    {
      tail -n 20 "$out" >&2
      die "the one-test shard failed"
    }
  [ -f "$d/list/ran.txt" ] || {
    cat "$out" >&2
    die "no manifest at list/ran.txt, relative to where the harness started"
  }
  [ "$(cat "$d/list/ran.txt")" = "$first" ] || {
    cat "$d/list/ran.txt" >&2
    die "the manifest is not the one test that ran ($first)"
  }
  grep -qxF "ok   $first" "$out" || {
    cat "$out" >&2
    die "$first did not run"
  }
  grep -qxF '1 passed, 0 failed' "$out" || {
    cat "$out" >&2
    die "not exactly one test ran"
  }
}

# ---------- the copies kept for the coverage run (PBI-1.41 c1) ----------
# Most tests run a copy of the script they test, and both harnesses
# delete their work folder at the end, before bashcov reads what it
# traced. With BOOTSTRAP_TEST_KEEP_COPIES=1 (only the coverage run sets
# it) each harness leaves its copies where the tests ran them and
# deletes everything else; without it, nothing changes.

# harness_one <dir> <test> [NAME=value ...]: runs only <test> of the
# setup script's harness, with its temp folder in <dir>/tmp and its
# output in <dir>/out: a weights file makes <test> the one heavy test,
# alone in shard 1 of 2 (another test weighs 1, so the median that every
# unlisted test weighs is 1).
harness_one() {
  local d="$1" t="$2" light
  shift 2
  harness_tests >"$WORK/tests"
  grep -qxF "$t" "$WORK/tests" || die "the harness has no test $t"
  light="$(grep -vxF "$t" "$WORK/tests" | sed -n 1p)"
  mkdir -p "$d/tmp"
  printf 'test a\n%s 100000\n%s 1\n' "$t" "$light" >"$d/w"
  # The setting only as given: the coverage run sets it for this harness
  # too.
  (
    unset BOOTSTRAP_TEST_KEEP_COPIES
    run_harness "$d/out" TMPDIR="$d/tmp" BOOTSTRAP_TEST_SHARD=1/2 BOOTSTRAP_TEST_WEIGHTS="$d/w:a" "$@"
  ) || {
    tail -n 20 "$d/out" >&2
    die "the run of $t failed"
  }
  { grep -qxF "ok   $t" "$d/out" && grep -qxF '1 passed, 0 failed' "$d/out"; } || {
    cat "$d/out" >&2
    die "not $t alone ran"
  }
}

test_harness_keeps_its_copies_of_the_setup_script_only_when_asked() {
  # One test that runs a copy of the template's script (whole: in
  # scripts/ of the harness's work folder) and one that runs the built,
  # stamped copy (use_built: built/ and the test's dl/). With the setting,
  # those copies are left, and only they; without it, nothing is left.
  local script="$REPO/bootstrap/stubs/bootstrap-project.sh" n t d f
  n="$(wc -l <"$script" | tr -d ' ')"
  t=test_again_without_a_saved_file_stops_with_a_plain_error_and_runs_nothing
  d="$WORK/keep.whole"
  harness_one "$d" "$t" BOOTSTRAP_TEST_KEEP_COPIES=1
  find "$d/tmp" ! -type d >"$d/left"
  ! grep -v '/bootstrap-project[.]sh$' "$d/left" >&2 || die "$t: more than the copies of the script was left"
  grep -q '/scripts/[^/]*/bootstrap-project[.]sh$' "$d/left" || {
    cat "$d/left" >&2
    die "$t: the copy it ran was not kept"
  }
  while IFS= read -r f; do
    cmp -s "$script" "$f" || die "$t: $f is not a copy of the script"
  done <"$d/left"
  t=test_the_plan_is_shown_after_the_checks_and_a_dry_run_creates_nothing
  d="$WORK/keep.built"
  harness_one "$d" "$t" BOOTSTRAP_TEST_KEEP_COPIES=1
  find "$d/tmp" ! -type d >"$d/left"
  ! grep -v '/bootstrap-project[.]sh$' "$d/left" >&2 || die "$t: more than the copies of the script was left"
  { grep -q '/built/bootstrap-project[.]sh$' "$d/left" && grep -q '/dl/bootstrap-project[.]sh$' "$d/left"; } || {
    cat "$d/left" >&2
    die "$t: the built copies it ran were not kept"
  }
  # Stamping substitutes in place: each copy has the script's lines.
  while IFS= read -r f; do
    [ "$(wc -l <"$f" | tr -d ' ')" = "$n" ] || die "$t: $f has not the script's $n lines"
  done <"$d/left"
  # Without the setting the work folder goes, as before.
  for t in test_again_without_a_saved_file_stops_with_a_plain_error_and_runs_nothing \
    test_the_plan_is_shown_after_the_checks_and_a_dry_run_creates_nothing; do
    d="$WORK/default.$t"
    harness_one "$d" "$t"
    [ -z "$(ls -A "$d/tmp")" ] || {
      find "$d/tmp" >&2
      die "$t: the harness left files behind without the setting"
    }
  done
}

test_harness_work_cleanup_keeps_the_build_copies_only_when_asked() {
  # This harness's own exit trap: clean_work, on a work folder like the
  # one its tests leave (fixtures with a copy of build.sh in bootstrap/,
  # built files, a read-only file, empty folders).
  local d
  grep -qxF "trap 'clean_work \"\$WORK\"' EXIT" "$HERE/test.sh" || die "the exit trap does not run clean_work on WORK"
  for d in "$WORK/keep" "$WORK/plain"; do
    mkdir -p "$d/fx a/bootstrap" "$d/fx b/bootstrap" "$d/out/stubs" "$d/empty/deeper"
    cp "$BUILD" "$d/fx a/bootstrap/build.sh"
    cp "$BUILD" "$d/fx b/bootstrap/build.sh"
    printf 'x\n' >"$d/fx a/bootstrap/publish.sh"
    printf 'x\n' >"$d/out/stubs/bootstrap-project.sh"
    printf 'x\n' >"$d/out/read-only"
    chmod a-w "$d/out/read-only"
  done
  (BOOTSTRAP_TEST_KEEP_COPIES=1 clean_work "$WORK/keep") || die "clean_work failed with the setting"
  (cd "$WORK/keep" && find . ! -type d | LC_ALL=C sort) >"$WORK/left"
  printf '%s\n' "./fx a/bootstrap/build.sh" "./fx b/bootstrap/build.sh" | diff - "$WORK/left" >&2 ||
    die "with the setting, not exactly the copies of build.sh were left (want, then got)"
  [ ! -e "$WORK/keep/empty" ] && [ ! -e "$WORK/keep/out" ] || die "with the setting, folders with no copy in them were left"
  cmp -s "$BUILD" "$WORK/keep/fx a/bootstrap/build.sh" || die "a kept copy changed"
  (
    unset BOOTSTRAP_TEST_KEEP_COPIES
    clean_work "$WORK/plain"
  ) || die "clean_work failed without the setting"
  [ ! -e "$WORK/plain" ] || die "without the setting, the work folder was left"
}

# harness_clean_work <suite file> <dir> [VALUE]: runs the clean_work that
# <suite file> (in bootstrap/) defines, on <dir>, with
# BOOTSTRAP_TEST_KEEP_COPIES set to VALUE, or unset when no VALUE is given
# (an empty VALUE sets it to the empty text).
harness_clean_work() {
  local file="$1" dir="$2" fn
  fn="$(sed -n '/^clean_work() {$/,/^}$/p' "$HERE/$file")"
  [ -n "$fn" ] || die "$file has no clean_work"
  shift 2
  (
    unset BOOTSTRAP_TEST_KEEP_COPIES
    if [ "$#" -gt 0 ]; then
      BOOTSTRAP_TEST_KEEP_COPIES="$1"
      export BOOTSTRAP_TEST_KEEP_COPIES
    fi
    eval "$fn"
    clean_work "$dir"
  )
}

# work_fixture <dir> <copy name>: a work folder like the ones a harness's
# tests leave: two fixtures with a copy of the script, other files, a
# read-only file and empty folders.
work_fixture() {
  local d="$1" copy="$2"
  mkdir -p "$d/fx a/bootstrap" "$d/fx b/bootstrap" "$d/out/stubs" "$d/empty/deeper"
  printf 'copy\n' >"$d/fx a/bootstrap/$copy"
  printf 'copy\n' >"$d/fx b/bootstrap/$copy"
  printf 'x\n' >"$d/fx a/bootstrap/other.sh"
  printf 'x\n' >"$d/out/read-only"
  chmod a-w "$d/out/read-only"
}

test_setup_harness_work_cleanup_keeps_the_setup_script_copies_only_when_asked() {
  # The exit trap of bootstrap/test-bootstrap-project.sh (PBI-1.41
  # follow-up (7)): with the setting it leaves the copies of the setup
  # script and deletes every other file and every folder left empty;
  # without it, the work folder goes.
  local d="$WORK/setup-harness"
  grep -qxF "trap 'clean_work \"\$WORK\"' EXIT" "$HERE/test-bootstrap-project.sh" ||
    die "the exit trap of the setup harness does not run clean_work on WORK"
  work_fixture "$d/keep" bootstrap-project.sh
  work_fixture "$d/plain" bootstrap-project.sh
  harness_clean_work test-bootstrap-project.sh "$d/keep" 1 || die "clean_work failed with the setting"
  (cd "$d/keep" && find . ! -type d | LC_ALL=C sort) >"$d/left"
  printf '%s\n' "./fx a/bootstrap/bootstrap-project.sh" "./fx b/bootstrap/bootstrap-project.sh" | diff - "$d/left" >&2 ||
    die "with the setting, not exactly the copies of the setup script were left (want, then got)"
  [ ! -e "$d/keep/empty" ] && [ ! -e "$d/keep/out" ] || die "with the setting, folders with no copy in them were left"
  harness_clean_work test-bootstrap-project.sh "$d/plain" || die "clean_work failed without the setting"
  [ ! -e "$d/plain" ] || die "without the setting, the work folder was left"
}

test_harness_work_cleanup_deletes_the_work_folder_for_any_value_but_1() {
  # PBI-1.41 follow-up (8), for both harnesses: only the value 1 keeps the
  # copies. A set but empty value, 0, 2, a longer number, words, and a 1
  # with a space before or after it all delete the work folder.
  local file copy v d n=0
  for file in test.sh test-bootstrap-project.sh; do
    case "$file" in
      test.sh) copy=build.sh ;;
      *) copy=bootstrap-project.sh ;;
    esac
    for v in "" 0 2 11 yes true " 1" "1 "; do
      n=$((n + 1))
      d="$WORK/any-value.$n"
      work_fixture "$d" "$copy"
      harness_clean_work "$file" "$d" "$v" || die "$file: clean_work failed with the value '$v'"
      [ ! -e "$d" ] || die "$file: with the value '$v', the work folder was left"
    done
  done
}

# ---------- line coverage of the template's scripts (PBI-1.41 c2) ----------
# bootstrap/coverage.sh: install (bashcov and simplecov, pinned), run (a
# suite under bashcov, its result mapped onto the counted scripts) and gate
# (the merged results, per script and in total, against a minimum). The
# counted scripts are every .sh in bootstrap/, tools/ and .github/scripts/
# whose name does not start with test. run maps a file bashcov traced
# outside the checkout onto the counted script of the same name only when
# it is a copy: as many lines, each the same or the script's line with
# its {{TEMPLATE_VERSION}} and {{TEMPLATE_COMMIT}} stamped.

COVERAGE="$HERE/coverage.sh"

# cov_repo <dir>: a checkout with four counted scripts (one with the two
# stamps, one in .github/scripts/) and a test that is not counted. The
# tests run this repository's coverage.sh on it (BOOTSTRAP_COVERAGE_ROOT),
# not a copy, so that the coverage run counts what they run of it.
cov_repo() {
  local d="$1"
  mkdir -p "$d/bootstrap/stubs" "$d/tools" "$d/.github/scripts"
  printf '%s\n' '#!/usr/bin/env bash' 'echo one' 'echo two' 'echo three' >"$d/bootstrap/a.sh"
  printf '%s\n' '#!/usr/bin/env bash' 'V="{{TEMPLATE_VERSION}}"' 'C="{{TEMPLATE_COMMIT}}"' 'echo "$V $C"' >"$d/bootstrap/stubs/s.sh"
  printf '%s\n' '#!/usr/bin/env bash' 'echo t' >"$d/tools/t.sh"
  printf '%s\n' '#!/usr/bin/env bash' 'echo g' >"$d/.github/scripts/g.sh"
  printf '%s\n' '#!/usr/bin/env bash' 'echo x' >"$d/bootstrap/test-a.sh"
}

# cov_fakes <dir>: in <dir>/bin a stand-in for bashcov, and <dir>/suite.sh.
# The stand-in logs its arguments and what the suite gets (folder,
# TMPDIR, BOOTSTRAP_TEST_KEEP_COPIES, BOOTSTRAP_COVERAGE_DIR) to
# <dir>/bashcov.log, runs the command after --, then writes <dir>/result
# (its @TMP@ and @ROOT@ replaced by the suite's TMPDIR and the --root) as
# $BOOTSTRAP_COVERAGE_DIR/.resultset.json, and exits as the command did.
# The suite makes, in its TMPDIR: x1/a.sh a copy of bootstrap/a.sh, x2/s.sh
# a stamped copy of bootstrap/stubs/s.sh, x3/a.sh bootstrap/a.sh with one
# line changed, x4/t.sh tools/t.sh with a line added; it exits
# $SUITE_RC (default 0).
cov_fakes() {
  local d="$1"
  mkdir -p "$d/bin"
  cat >"$d/bin/bashcov" <<'FAKE'
#!/usr/bin/env bash
log="${0%/bin/bashcov}/bashcov.log"
printf 'args:' >>"$log"
printf ' [%s]' "$@" >>"$log"
printf '\npwd=%s\nTMPDIR=%s\nKEEP=%s\nDIR=%s\n' "$PWD" "${TMPDIR-<unset>}" "${BOOTSTRAP_TEST_KEEP_COPIES-<unset>}" \
  "${BOOTSTRAP_COVERAGE_DIR-<unset>}" >>"$log"
[ "$1" = --root ] && [ "$3" = --command-name ] && [ "$5" = -- ] || { echo "fake bashcov: unexpected arguments" >&2; exit 64; }
root="$2"
shift 5
rc=0
"$@" || rc=$?
mkdir -p "$BOOTSTRAP_COVERAGE_DIR"
sed -e "s|@TMP@|$TMPDIR|g" -e "s|@ROOT@|$root|g" "${0%/bin/bashcov}/result" >"$BOOTSTRAP_COVERAGE_DIR/.resultset.json"
exit "$rc"
FAKE
  chmod +x "$d/bin/bashcov"
  cat >"$d/suite.sh" <<FAKE
#!/usr/bin/env bash
set -e
mkdir -p "\$TMPDIR/x1" "\$TMPDIR/x2" "\$TMPDIR/x3" "\$TMPDIR/x4"
cp "$d/repo/bootstrap/a.sh" "\$TMPDIR/x1/a.sh"
sed -e 's/{{TEMPLATE_VERSION}}/v1.2.3/' -e 's/{{TEMPLATE_COMMIT}}/0123456789abcdef0123456789abcdef01234567/' \
  "$d/repo/bootstrap/stubs/s.sh" >"\$TMPDIR/x2/s.sh"
sed 's/echo three/echo 3/' "$d/repo/bootstrap/a.sh" >"\$TMPDIR/x3/a.sh"
{ cat "$d/repo/tools/t.sh"; echo 'echo more'; } >"\$TMPDIR/x4/t.sh"
echo "suite ran in \$PWD"
exit "\${SUITE_RC:-0}"
FAKE
  chmod +x "$d/suite.sh"
  # What bashcov traced: the counted scripts in the checkout (one in the
  # array form older result sets use, with a line past the script's end,
  # as bashcov reports for bootstrap/build.sh), a test, the four files in
  # the suite's TMPDIR and a file named like a counted script that is
  # gone.
  cat >"$d/result" <<'JSON'
{"suite": {"coverage": {
  "@ROOT@/bootstrap/a.sh": {"lines": [null, 1, 0, 0]},
  "@ROOT@/bootstrap/stubs/s.sh": {"lines": [null, 0, 0, 0]},
  "@ROOT@/tools/t.sh": [null, 0, 7],
  "@ROOT@/.github/scripts/g.sh": {"lines": [null, 0]},
  "@ROOT@/bootstrap/test-a.sh": {"lines": [null, 1]},
  "@TMP@/x1/a.sh": {"lines": [null, 0, 2, 0]},
  "@TMP@/x2/s.sh": {"lines": [null, 1, 1]},
  "@TMP@/x3/a.sh": {"lines": [null, 0, 0, 5]},
  "@TMP@/x4/t.sh": {"lines": [null, 1, 1]},
  "/nowhere/gone/g.sh": {"lines": [null, 1]}
}, "timestamp": 1}}
JSON
}

# cov_run <dir> [NAME=value ...] : coverage.sh run of the fake suite, from
# the checkout <dir>/repo, results to <dir>/results, its TMPDIR under
# <dir>/tmp; output in <dir>/out, exit code in RC.
cov_run() {
  local d="$1"
  shift
  mkdir -p "$d/tmp"
  RC=0
  (
    unset BOOTSTRAP_TEST_KEEP_COPIES BOOTSTRAP_COVERAGE_DIR BASHCOV
    cd "$d/repo"
    env PATH="$d/bin:$PATH" TMPDIR="$d/tmp" BOOTSTRAP_COVERAGE_ROOT="$d/repo" "$@" bash "$COVERAGE" run "$d/results" suite "$d/suite.sh"
  ) >"$d/out" 2>&1 || RC=$?
}

# cov_gate <dir> <min> <name...>: coverage.sh gate of <dir>/results;
# output in <dir>/gate.out, exit code in RC.
cov_gate() {
  local d="$1" min="$2"
  shift 2
  RC=0
  (cd "$d/repo" && BOOTSTRAP_COVERAGE_ROOT="$d/repo" bash "$COVERAGE" gate "$min" "$d/results" "$@") >"$d/gate.out" 2>&1 || RC=$?
}

test_coverage_run_maps_only_true_copies_onto_their_scripts() {
  # The result of a suite: the counted scripts in the checkout, with the
  # traced copy and the stamped copy added line by line; the test, the
  # changed and the longer file named like a counted script, the one
  # that is gone, and the line past the end of tools/t.sh are left out.
  # The gate then reads it per script.
  local d="$WORK/cov"
  cov_repo "$d/repo"
  cov_fakes "$d"
  cov_run "$d"
  [ "$RC" -eq 0 ] || {
    cat "$d/out" >&2
    die "run failed (exit $RC)"
  }
  grep -qxF "suite ran in $d/repo" "$d/out" || die "the suite did not run from the checkout"
  grep -qF 'suite: 2 copies mapped onto their scripts, 3 files named like a counted script left out (not copies)' "$d/out" || {
    cat "$d/out" >&2
    die "run does not say what it mapped"
  }
  [ -s "$d/results/suite.json" ] || die "no result at results/suite.json"
  cov_gate "$d" 0 suite
  [ "$RC" -eq 0 ] || {
    cat "$d/gate.out" >&2
    die "gate failed (exit $RC)"
  }
  printf '%s\n' \
    '  0.0%     0/    1 .github/scripts/g.sh' \
    ' 66.7%     2/    3 bootstrap/a.sh' \
    ' 66.7%     2/    3 bootstrap/stubs/s.sh' \
    '  0.0%     0/    1 tools/t.sh' >"$d/want"
  grep -E '^ *[0-9.]+% ' "$d/gate.out" | diff "$d/want" - >&2 || die "the per-script figures differ (want, then got)"
}

test_coverage_run_maps_a_stamped_copy_only_for_the_stamps_build_sh_writes() {
  # build.sh stamps a version of the form vN.N.N and a commit of 40 hex
  # digits, in either case (its commit check accepts both). run maps a
  # stamped copy only when each stamp has exactly that form and the rest of
  # the line is the script's: a version without the v, with a part more or
  # less, a suffix or a letter, a commit one digit short or long or holding
  # a letter that is no digit, an empty stamp, and text before or after the
  # stamp on its line are no copies. One suite run per copy, so that the
  # run's own count says which way it went. tools/p.sh has its stamp at the
  # end of a line, which the start of the pattern must hold; tools/q.sh also
  # has no line break after it, so that the end of the pattern is held too
  # (the line break of every other script ends the pattern by itself). Its
  # copy is written by printf, not made by sed, which differs between
  # systems in what it does with a last line that has no line break.
  local d="$WORK/cov" want script v c lead after base n=0 lo hi mix
  lo=0123456789abcdef0123456789abcdef01234567
  hi=0123456789ABCDEF0123456789ABCDEF01234567
  mix=0123456789abcdefABCDEF0123456789abcdef01
  cov_repo "$d/repo"
  printf '%s\n' '#!/usr/bin/env bash' '# stamp: {{TEMPLATE_COMMIT}}' >"$d/repo/tools/p.sh"
  printf '%s\n%s' '#!/usr/bin/env bash' '# stamp: {{TEMPLATE_COMMIT}}' >"$d/repo/tools/q.sh"
  cov_fakes "$d"
  # want|script|version|commit|text put before the second line (s.sh and
  # p.sh, by sed) or after the stamp (q.sh, by printf %b, so \n is a line break)
  while IFS='|' read -r want script v c lead after; do
    [ -n "$want" ] || continue
    n=$((n + 1))
    base="$(basename "$script")"
    if [ "$script" = tools/q.sh ]; then
      cat >"$d/suite.sh" <<FAKE
#!/usr/bin/env bash
set -e
mkdir -p "\$TMPDIR/x1"
printf '%s\n%s%b' '#!/usr/bin/env bash' '# stamp: $c' '$after' >"\$TMPDIR/x1/$base"
FAKE
    else
      cat >"$d/suite.sh" <<FAKE
#!/usr/bin/env bash
set -e
mkdir -p "\$TMPDIR/x1"
sed -e 's/{{TEMPLATE_VERSION}}/$v/' -e 's/{{TEMPLATE_COMMIT}}/$c/' -e '2s/^/$lead/' "$d/repo/$script" >"\$TMPDIR/x1/$base"
FAKE
    fi
    printf '{"suite": {"coverage": {"@TMP@/x1/%s": {"lines": [null, 1, 1, 1]}}, "timestamp": 1}}\n' "$base" >"$d/result"
    rm -rf "$d/results" "$d/tmp"
    cov_run "$d"
    [ "$RC" -eq 0 ] || {
      cat "$d/out" >&2
      die "row $n ($script, version '$v', commit '$c', before '$lead', after '$after'): run failed (exit $RC)"
    }
    if [ "$want" = map ]; then
      got='suite: 1 copies mapped onto their scripts, 0 files named like a counted script left out (not copies)'
    else
      got='suite: 0 copies mapped onto their scripts, 1 files named like a counted script left out (not copies)'
    fi
    grep -qF "$got" "$d/out" || {
      cat "$d/out" >&2
      die "row $n ($script, version '$v', commit '$c', before '$lead', after '$after'): want it $want"
    }
  done <<ROWS
map|bootstrap/stubs/s.sh|v1.2.3|$lo|
map|bootstrap/stubs/s.sh|v10.20.30|$hi|
map|bootstrap/stubs/s.sh|v1.2.3|$mix|
drop|bootstrap/stubs/s.sh|v1.2|$lo|
drop|bootstrap/stubs/s.sh|1.2.3|$lo|
drop|bootstrap/stubs/s.sh|v1.2.3.4|$lo|
drop|bootstrap/stubs/s.sh|v1.2.3-rc1|$lo|
drop|bootstrap/stubs/s.sh|va.b.c|$lo|
drop|bootstrap/stubs/s.sh|v1..3|$lo|
drop|bootstrap/stubs/s.sh|v1.2.|$lo|
drop|bootstrap/stubs/s.sh||$lo|
drop|bootstrap/stubs/s.sh|v.2.3|$lo|
drop|bootstrap/stubs/s.sh|va.2.3|$lo|
drop|bootstrap/stubs/s.sh|v1.b.3|$lo|
drop|bootstrap/stubs/s.sh|v1.2.c|$lo|
drop|bootstrap/stubs/s.sh|v1x2.3|$lo|
drop|bootstrap/stubs/s.sh|v1.2x3|$lo|
drop|bootstrap/stubs/s.sh|V1.2.3|$lo|
drop|bootstrap/stubs/s.sh|v1.2.3|${lo%?}|
drop|bootstrap/stubs/s.sh|v1.2.3|${lo}8|
drop|bootstrap/stubs/s.sh|v1.2.3|g${lo#?}|
drop|bootstrap/stubs/s.sh|v1.2.3|G${lo#?}|
drop|bootstrap/stubs/s.sh|v1.2.3||
map|tools/p.sh||$lo|
drop|tools/p.sh||${lo}x|
drop|tools/p.sh||$lo|x
map|tools/q.sh||$lo||
drop|tools/q.sh||${lo}x||
drop|tools/q.sh||$lo||\n
ROWS
  [ "$n" -eq 29 ] || die "the table has $n rows, want 29"
}

test_coverage_run_gives_the_suite_its_own_tmpdir_and_removes_it() {
  # The suite runs with BOOTSTRAP_TEST_KEEP_COPIES=1 (its harness keeps
  # the copies) and a TMPDIR of its own, which run removes once the copies
  # are mapped, also when the suite failed; run then exits as the suite
  # did, with the result written. bashcov gets the checkout as --root and
  # the result folder in BOOTSTRAP_COVERAGE_DIR, outside the checkout.
  local d="$WORK/cov" t rc
  cov_repo "$d/repo"
  cov_fakes "$d"
  for rc in 0 3; do
    rm -rf "$d/results" "$d/tmp" "$d/bashcov.log"
    cov_run "$d" SUITE_RC="$rc"
    [ "$RC" -eq "$rc" ] || {
      cat "$d/out" >&2
      die "run exited $RC after a suite that exited $rc"
    }
    [ -s "$d/results/suite.json" ] || die "no result after a suite that exited $rc"
    grep -qxF "args: [--root] [$d/repo] [--command-name] [suite] [--] [$d/suite.sh]" "$d/bashcov.log" || {
      cat "$d/bashcov.log" >&2
      die "bashcov did not get the checkout as root, the name and the suite"
    }
    grep -qxF 'KEEP=1' "$d/bashcov.log" || die "the suite did not get BOOTSTRAP_TEST_KEEP_COPIES=1"
    t="$(sed -n 's/^TMPDIR=//p' "$d/bashcov.log")"
    case "$t" in "$d/tmp/"?*) ;; *) die "the suite's TMPDIR is not a folder of its own under the caller's: $t" ;; esac
    [ ! -e "$t" ] || die "the suite's TMPDIR was left (exit $rc): $t"
    case "$(sed -n 's/^DIR=//p' "$d/bashcov.log")" in "$d/repo"* | "<unset>" | "") die "bashcov's result folder is in the checkout or unset" ;; esac
    [ -z "$(ls -A "$d/tmp")" ] || {
      find "$d/tmp" >&2
      die "run left files in TMPDIR (exit $rc)"
    }
    [ -z "$(cd "$d/repo" && find . -newer "$d/result" ! -name . -print)" ] || die "run wrote into the checkout"
  done
}

test_coverage_run_removes_its_folder_and_stops_the_suite_when_interrupted() {
  # A run that gets SIGTERM or SIGHUP while the suite is still going (a
  # cancelled job, a closed terminal) leaves nothing in the caller's TMPDIR
  # and no suite behind, and exits 128 plus the signal's number.
  local d="$WORK/cov" pid sig want i n1 n2
  cov_repo "$d/repo"
  cov_fakes "$d"
  printf '%s\n' '#!/usr/bin/env bash' \
    "touch \"$d/started\"" \
    "while [ ! -e \"$d/stop\" ]; do echo beat >>\"$d/beat\"; sleep 0.1; done" >"$d/hang.sh"
  chmod +x "$d/hang.sh"
  for sig in TERM HUP; do
    case "$sig" in TERM) want=143 ;; HUP) want=129 ;; esac
    rm -rf "$d/results" "$d/tmp" "$d/started" "$d/stop" "$d/beat"
    mkdir -p "$d/tmp"
    (
      unset BOOTSTRAP_TEST_KEEP_COPIES BOOTSTRAP_COVERAGE_DIR BASHCOV
      cd "$d/repo"
      env PATH="$d/bin:$PATH" TMPDIR="$d/tmp" BOOTSTRAP_COVERAGE_ROOT="$d/repo" \
        bash "$COVERAGE" run "$d/results" suite "$d/hang.sh"
    ) >"$d/out" 2>&1 &
    pid=$!
    for ((i = 0; i < 100; i++)); do
      [ -e "$d/started" ] && break
      sleep 0.1
    done
    [ -e "$d/started" ] || {
      touch "$d/stop"
      die "the suite did not start"
    }
    kill -s "$sig" "$pid"
    for ((i = 0; i < 100; i++)); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
      touch "$d/stop"
      die "run did not stop on SIG$sig"
    fi
    RC=0
    wait "$pid" || RC=$?
    # The suite's own exit file (stop) is made only after the checks below,
    # so that a suite still running is found by its heartbeat.
    [ "$RC" -eq "$want" ] || {
      touch "$d/stop"
      die "run exited $RC on SIG$sig, not $want"
    }
    [ -z "$(ls -A "$d/tmp")" ] || {
      touch "$d/stop"
      find "$d/tmp" >&2
      die "run left files in TMPDIR after SIG$sig"
    }
    sleep 0.3
    n1="$(wc -c <"$d/beat")"
    sleep 0.3
    n2="$(wc -c <"$d/beat")"
    touch "$d/stop"
    [ "$n1" = "$n2" ] || die "the suite was still running after SIG$sig"
  done
}

test_coverage_run_keeps_monitor_mode_out_of_the_suite_when_the_shell_options_are_exported() {
  # Under bashcov, SHELLOPTS is exported, so an option that run switches on
  # for its own shell (set -m, for the suite's process group) would reach
  # every bash the suite starts, each in a process group of its own, out of
  # run_cleanup's reach (found by CI on #495). The suite must start without
  # monitor mode, whatever run's own shell has on.
  local d="$WORK/cov"
  cov_repo "$d/repo"
  cov_fakes "$d"
  printf '%s\n' '#!/usr/bin/env bash' \
    "case \"\$-\" in *m*) echo monitor >\"$d/flags\" ;; *) echo plain >\"$d/flags\" ;; esac" >"$d/flags.sh"
  chmod +x "$d/flags.sh"
  mkdir -p "$d/tmp"
  (
    unset BOOTSTRAP_TEST_KEEP_COPIES BOOTSTRAP_COVERAGE_DIR BASHCOV
    cd "$d/repo"
    env SHELLOPTS=braceexpand PATH="$d/bin:$PATH" TMPDIR="$d/tmp" BOOTSTRAP_COVERAGE_ROOT="$d/repo" \
      bash "$COVERAGE" run "$d/results" suite "$d/flags.sh"
  ) >"$d/out" 2>&1 || {
    cat "$d/out" >&2
    die "the run failed"
  }
  [ "$(cat "$d/flags")" = plain ] || die "the suite started in monitor mode"
}

test_coverage_run_refuses_bad_arguments_and_a_missing_result() {
  local d="$WORK/cov" n
  cov_repo "$d/repo"
  cov_fakes "$d"
  for n in "" "a b" "../x" "a/b" ".x"; do
    RC=0
    (cd "$d/repo" && PATH="$d/bin:$PATH" BOOTSTRAP_COVERAGE_ROOT="$d/repo" bash "$COVERAGE" run "$d/results" "$n" "$d/suite.sh") >"$d/out" 2>&1 || RC=$?
    [ "$RC" -eq 2 ] || die "run took the name '$n' (exit $RC)"
  done
  RC=0
  (cd "$d/repo" && BOOTSTRAP_COVERAGE_ROOT="$d/repo" bash "$COVERAGE" run "$d/results" suite) >"$d/out" 2>&1 || RC=$?
  [ "$RC" -eq 2 ] || die "run without a command did not exit 2 (exit $RC)"
  RC=0
  (cd "$d/repo" && bash "$COVERAGE" frobnicate) >"$d/out" 2>&1 || RC=$?
  { [ "$RC" -eq 2 ] && grep -qF 'usage' "$d/out"; } || die "an unknown subcommand did not exit 2 with the usage"
  # bashcov wrote no result set: run fails and says so.
  sed 's|^sed -e .*resultset[.]json"$|:|' "$d/bin/bashcov" >"$d/bin/bashcov.new"
  ! grep -qF 'resultset.json"' "$d/bin/bashcov.new" || die "fixture: the result set is still written"
  mv "$d/bin/bashcov.new" "$d/bin/bashcov"
  chmod +x "$d/bin/bashcov"
  cov_run "$d"
  [ "$RC" -eq 1 ] || die "run passed without a result set (exit $RC)"
  grep -qF 'bashcov wrote no result' "$d/out" || {
    cat "$d/out" >&2
    die "the missing result set is not named"
  }
  [ ! -e "$d/results/suite.json" ] || die "a result was written without a result set"
}

test_coverage_run_stops_when_two_counted_scripts_share_a_name() {
  # A copy is mapped by its file name, so two counted scripts of the same
  # name (here bootstrap/a.sh and tools/a.sh) cannot be told apart: run
  # stops (exit 1) and names the name, writes no result (a result left
  # from an earlier run is removed too) and leaves nothing in TMPDIR.
  local d="$WORK/cov"
  cov_repo "$d/repo"
  cp "$d/repo/bootstrap/a.sh" "$d/repo/tools/a.sh"
  cov_fakes "$d"
  mkdir -p "$d/results"
  printf '{"name": "suite", "files": {}}\n' >"$d/results/suite.json"
  cov_run "$d"
  [ "$RC" -eq 1 ] || {
    cat "$d/out" >&2
    die "run did not stop on two counted scripts named a.sh (exit $RC)"
  }
  grep -qF 'two counted scripts share a name, so a copy cannot be mapped: a.sh' "$d/out" || {
    cat "$d/out" >&2
    die "the shared name is not named"
  }
  grep -qF 'could not map the result of suite' "$d/out" || die "run does not say it could not map the result"
  [ ! -e "$d/results/suite.json" ] || die "a result is left after the mapping failed"
  [ -z "$(ls -A "$d/tmp")" ] || {
    find "$d/tmp" >&2
    die "run left files in TMPDIR after the mapping failed"
  }
}

# cov_results <dir> <name> <json>: writes the result <name> as run writes
# it, with the given files ({"path": [lines]}).
cov_results() {
  mkdir -p "$1/results"
  printf '{"name": "%s", "files": %s}\n' "$2" "$3" >"$1/results/$2.json"
}

test_coverage_gate_merges_the_results_and_fails_below_the_minimum() {
  # Two results: a line hit in either counts once; a line one result
  # does not have (null, or past its end) takes the other's. Merged:
  # a.sh 2 of 3, t.sh 1 of 1, g.sh 0 of 1, s.sh 3 of 3: 6 of 8 lines, 75%.
  local d="$WORK/gate" min
  cov_repo "$d/repo"
  cov_results "$d" one '{"bootstrap/a.sh": [null, 1, 0, 0], "tools/t.sh": [null, 0], ".github/scripts/g.sh": [null, 0], "bootstrap/stubs/s.sh": [null, 1, 1, 0]}'
  cov_results "$d" two '{"bootstrap/a.sh": [null, 0, 3], "tools/t.sh": [null, 2], "bootstrap/stubs/s.sh": [null, null, 0, 1]}'
  for min in 0 50 75; do
    cov_gate "$d" "$min" one two
    [ "$RC" -eq 0 ] || {
      cat "$d/gate.out" >&2
      die "the gate failed at 75% against $min (exit $RC)"
    }
    grep -qxF "Total: 75.0% (6 of 8 lines) of 4 scripts; the minimum is $min%." "$d/gate.out" || {
      cat "$d/gate.out" >&2
      die "no total line"
    }
  done
  printf '%s\n' \
    '  0.0%     0/    1 .github/scripts/g.sh' \
    ' 66.7%     2/    3 bootstrap/a.sh' \
    '100.0%     3/    3 bootstrap/stubs/s.sh' \
    '100.0%     1/    1 tools/t.sh' >"$d/want"
  grep -E '^ *[0-9.]+% ' "$d/gate.out" | diff "$d/want" - >&2 || die "the per-script figures differ (want, then got)"
  for min in 76 80 100; do
    cov_gate "$d" "$min" one two
    [ "$RC" -eq 1 ] || die "the gate did not fail at 75% against $min (exit $RC)"
    grep -qF "Line coverage is 75.0%, below the minimum of $min%" "$d/gate.out" || {
      cat "$d/gate.out" >&2
      die "the failure does not say the figure and the minimum"
    }
  done
  # Exactly the minimum passes: 4 of 5 lines against 80.
  d="$WORK/gate.exact"
  cov_repo "$d/repo"
  cov_results "$d" one '{"bootstrap/a.sh": [null, 1, 1, 1], "tools/t.sh": [null, 1], ".github/scripts/g.sh": [null, 0], "bootstrap/stubs/s.sh": []}'
  cov_gate "$d" 80 one
  [ "$RC" -eq 0 ] || {
    cat "$d/gate.out" >&2
    die "the gate failed at exactly 80% against 80 (exit $RC)"
  }
}

# expect_gate_refused <dir> <rc> <text> <min> <name...>
expect_gate_refused() {
  local d="$1" rc="$2" text="$3"
  shift 3
  cov_gate "$d" "$@"
  [ "$RC" -eq "$rc" ] || {
    cat "$d/gate.out" >&2
    die "the gate exited $RC, want $rc, for: $text"
  }
  grep -qF -- "$text" "$d/gate.out" || {
    cat "$d/gate.out" >&2
    die "the gate does not say: $text"
  }
}

test_coverage_gate_refuses_missing_extra_and_broken_results() {
  # Every result it is told to expect must be there, and no other; every
  # counted script must have a result; a result longer than its script
  # comes from another version of it; a result must be one run wrote.
  local d="$WORK/gate" all
  cov_repo "$d/repo"
  all='"bootstrap/a.sh": [null, 1], "tools/t.sh": [null, 1], ".github/scripts/g.sh": [null, 1], "bootstrap/stubs/s.sh": [null, 1]'
  cov_results "$d" one "{$all}"
  cov_gate "$d" 80 one
  [ "$RC" -eq 0 ] || {
    cat "$d/gate.out" >&2
    die "the complete result failed (exit $RC)"
  }
  expect_gate_refused "$d" 1 "no result two: there is no two.json in $d/results" 80 one two
  cov_results "$d" extra "{$all}"
  expect_gate_refused "$d" 1 "a result that was not expected: extra.json" 80 one
  rm "$d/results/extra.json"
  cov_results "$d" one '{"bootstrap/a.sh": [null, 1], "tools/t.sh": [null, 1], "bootstrap/stubs/s.sh": [null, 1]}'
  expect_gate_refused "$d" 1 "no result for .github/scripts/g.sh, a counted script" 80 one
  cov_results "$d" one "{${all/\"tools\/t.sh\": \[null, 1\]/\"tools/t.sh\": [null, 1, 1, 1, 1]}}"
  grep -qF '"tools/t.sh": [null, 1, 1, 1, 1]' "$d/results/one.json" || die "fixture: t.sh is not longer"
  expect_gate_refused "$d" 1 "the result for tools/t.sh has 5 lines, more than the script's 2" 80 one
  printf 'not json\n' >"$d/results/one.json"
  expect_gate_refused "$d" 1 "results/one.json is not a result of coverage.sh run" 80 one
  printf '{"name": "other", "files": {}}\n' >"$d/results/one.json"
  expect_gate_refused "$d" 1 "results/one.json is not a result of coverage.sh run" 80 one
  cov_results "$d" one "{$all}"
  expect_gate_refused "$d" 2 "the minimum must be a whole number from 0 to 100" 80.5 one
  expect_gate_refused "$d" 2 "the minimum must be a whole number from 0 to 100" 101 one
  expect_gate_refused "$d" 2 "usage" 80
}

test_coverage_install_checks_ruby_and_the_gems_before_installing() {
  # install needs Ruby 3.3 or later (simplecov 1.3.2 does): ruby on PATH,
  # else the newest in the runner's tool cache. Each gem's download is
  # checked against its pinned SHA-256 before anything is installed.
  local d="$WORK/inst" rc
  mkdir -p "$d/bin" "$d/cache/Ruby/3.3.9/x64/bin" "$d/cache/Ruby/3.1.7/x64/bin"
  # Fake rubies: the version check is the only call they answer.
  printf '%s\n' '#!/usr/bin/env bash' '[ "$1" = -e ] && exit 1' 'exit 64' >"$d/bin/ruby"
  printf '%s\n' '#!/usr/bin/env bash' '[ "$1" = -e ] && exit 1' 'exit 64' >"$d/cache/Ruby/3.1.7/x64/bin/ruby"
  printf '%s\n' '#!/usr/bin/env bash' '[ "$1" = -e ] && exit 0' 'echo "fake ruby: $*" >&2' 'exit 64' >"$d/cache/Ruby/3.3.9/x64/bin/ruby"
  printf '%s\n' '#!/usr/bin/env bash' 'while [ $# -gt 1 ]; do [ "$1" = -o ] && { echo "not the gem" >"$2"; }; shift; done' 'echo "$*" >>"${0%/bin/curl}/curl.log"' >"$d/bin/curl"
  chmod +x "$d/bin/ruby" "$d/cache/Ruby/3.3.9/x64/bin/ruby" "$d/cache/Ruby/3.1.7/x64/bin/ruby" "$d/bin/curl"
  rc=0
  PATH="$d/bin:$PATH" RUNNER_TOOL_CACHE="$d/cache" bash "$COVERAGE" install "$d/inst" >"$d/out" 2>&1 || rc=$?
  [ "$rc" -eq 1 ] || {
    cat "$d/out" >&2
    die "install passed with a download that is not the gem (exit $rc)"
  }
  grep -qF "Ruby: $d/cache/Ruby/3.3.9/x64/bin/ruby" "$d/out" || {
    cat "$d/out" >&2
    die "install did not take the tool cache's Ruby 3.3 when the one on PATH is older"
  }
  grep -qF 'does not have the pinned SHA-256' "$d/out" || {
    cat "$d/out" >&2
    die "the wrong download is not named"
  }
  [ ! -e "$d/inst/bin/bashcov" ] || die "bashcov was installed from a download that failed its check"
  # No Ruby new enough anywhere.
  rm -rf "$d/cache/Ruby/3.3.9"
  rc=0
  PATH="$d/bin:$PATH" RUNNER_TOOL_CACHE="$d/cache" bash "$COVERAGE" install "$d/inst2" >"$d/out" 2>&1 || rc=$?
  { [ "$rc" -eq 1 ] && grep -qF 'needs Ruby 3.3 or later' "$d/out"; } || {
    cat "$d/out" >&2
    die "install did not stop without a Ruby 3.3 (exit $rc)"
  }
  [ ! -e "$d/inst2/bin/bashcov" ] || die "bashcov was installed without a Ruby 3.3"
}

# cov_install_fakes <dir>: fakes for the whole of coverage.sh install: a
# sha256sum that accepts every file, a curl that writes a file in place of
# each gem, a ruby (on PATH, new enough) that answers the version check,
# says what bashcov and simplecov report (FAKE_BASHCOV_SAYS and
# FAKE_SIMPLECOV_SAYS, the pinned version when unset) and otherwise
# stops, and a gem next to it that logs its arguments and GEM_HOME.
cov_install_fakes() {
  local d="$1"
  mkdir -p "$d/bin"
  printf '%s\n' '#!/usr/bin/env bash' '[ "$1" = -c ] && { cat >/dev/null; exit 0; }' 'exit 64' >"$d/bin/sha256sum"
  printf '%s\n' '#!/usr/bin/env bash' 'while [ $# -gt 1 ]; do [ "$1" = -o ] && { echo "not the gem" >"$2"; }; shift; done' >"$d/bin/curl"
  # The fake ruby answers a version question only when it is asked with
  # the install folder's own gem home and path (and, for bashcov, with
  # the bashcov of that gem home): a wrapper or a check that points
  # elsewhere gets no answer.
  printf '%s\n' '#!/usr/bin/env bash' "GEMS=$d/inst/gems" "BV=$(sed -n 's/^BASHCOV_VERSION=//p' "$COVERAGE")" >"$d/bin/ruby"
  cat >>"$d/bin/ruby" <<'RUBY'
at_home() { [ "$GEM_HOME" = "$GEMS" ] && [ "$GEM_PATH" = "$GEMS" ]; }
case "$1" in
  -e)
    case "$2" in
      *RUBY_VERSION*) exit 0 ;;
      *SimpleCov::VERSION*)
        at_home || { echo "fake ruby: not the install's gem home: $GEM_HOME $GEM_PATH" >&2; exit 65; }
        v="$(printf '%s' "$2" | sed -n "s/.*'= \([0-9.]*\)'.*/\1/p")"
        printf '%s' "${FAKE_SIMPLECOV_SAYS:-$v}"
        exit 0
        ;;
    esac
    ;;
  "$GEMS"/bin/bashcov)
    if [ "$2" = --version ] && at_home; then
      echo "bashcov ${FAKE_BASHCOV_SAYS:-$BV}"
      exit 0
    fi
    ;;
esac
echo "fake ruby: $*" >&2
exit 64
RUBY
  printf '%s\n' '#!/usr/bin/env bash' 'echo "GEM_HOME=$GEM_HOME GEM_PATH=$GEM_PATH $*" >>"${0%/gem}/gem.log"' >"$d/bin/gem"
  chmod +x "$d/bin/sha256sum" "$d/bin/curl" "$d/bin/ruby" "$d/bin/gem"
}

test_coverage_install_installs_bashcov_with_the_pinned_gems_and_checks_what_it_installed() {
  # The whole of install, with fakes (no network): both gems are
  # downloaded and installed from the files, offline and with nothing
  # else, into the folder's own gems; bin/bashcov starts the installed
  # one with that gem home; what the two report is checked against the
  # pinned versions.
  local d="$WORK/inst.ok" rc=0 bv sv
  bv="$(sed -n 's/^BASHCOV_VERSION=//p' "$COVERAGE")"
  sv="$(sed -n 's/^SIMPLECOV_VERSION=//p' "$COVERAGE")"
  cov_install_fakes "$d"
  PATH="$d/bin:$PATH" bash "$COVERAGE" install "$d/inst" >"$d/out" 2>&1 || rc=$?
  [ "$rc" -eq 0 ] || {
    cat "$d/out" >&2
    die "install failed (exit $rc)"
  }
  grep -qxF "Installed bashcov $bv with simplecov $sv: $d/inst/bin/bashcov" "$d/out" || {
    cat "$d/out" >&2
    die "install did not say what it installed"
  }
  grep -qxF "GEM_HOME=$d/inst/gems GEM_PATH=$d/inst/gems install --local --no-document --ignore-dependencies $d/inst/download/simplecov-$sv.gem $d/inst/download/bashcov-$bv.gem" "$d/bin/gem.log" || {
    cat "$d/bin/gem.log" >&2
    die "the gems were not installed offline from the downloaded files, into the folder's gems"
  }
  [ -x "$d/inst/bin/bashcov" ] || die "no executable bin/bashcov"
  [ "$("$d/inst/bin/bashcov" --version)" = "bashcov $bv" ] || die "bin/bashcov does not start the installed bashcov"
}

test_coverage_install_stops_when_what_it_installed_is_not_the_pinned_version() {
  local d="$WORK/inst.ver" rc=0 bv sv
  bv="$(sed -n 's/^BASHCOV_VERSION=//p' "$COVERAGE")"
  sv="$(sed -n 's/^SIMPLECOV_VERSION=//p' "$COVERAGE")"
  cov_install_fakes "$d"
  PATH="$d/bin:$PATH" FAKE_BASHCOV_SAYS=0.0.1 bash "$COVERAGE" install "$d/inst" >"$d/out" 2>&1 || rc=$?
  { [ "$rc" -eq 1 ] && grep -qF "installed bashcov says 'bashcov 0.0.1', not bashcov $bv" "$d/out"; } || {
    cat "$d/out" >&2
    die "a bashcov of another version did not stop install (exit $rc)"
  }
  rc=0
  rm -rf "$d/inst"
  PATH="$d/bin:$PATH" FAKE_SIMPLECOV_SAYS=0.0.1 bash "$COVERAGE" install "$d/inst" >"$d/out" 2>&1 || rc=$?
  { [ "$rc" -eq 1 ] && grep -qF "installed simplecov says '0.0.1', not $sv" "$d/out"; } || {
    cat "$d/out" >&2
    die "a simplecov of another version did not stop install (exit $rc)"
  }
}

test_coverage_install_checks_a_download_with_shasum_where_there_is_no_sha256sum() {
  # sha256_ok, the function of coverage.sh itself: sha256sum -c where it
  # exists, shasum -a 256 -c where it does not (macOS). Run on a PATH of a
  # fake shasum alone, so that sha256sum cannot be found.
  local d="$WORK/shasum" fn rc
  fn="$(sed -n '/^sha256_ok() {$/,/^}$/p' "$COVERAGE")"
  [ -n "$fn" ] || die "coverage.sh has no sha256_ok"
  mkdir -p "$d/only"
  printf '%s\n' '#!/bin/sh' 'echo "$*" >"${0%/shasum}/args"' 'read -r line; echo "$line" >"${0%/shasum}/stdin"' 'exit "${FAKE_SHASUM_RC:-0}"' >"$d/only/shasum"
  chmod +x "$d/only/shasum"
  rc=0
  PATH="$d/only" "$BASH" -c "$fn"$'\n''sha256_ok abc123 some/file' || rc=$?
  [ "$rc" -eq 0 ] || die "sha256_ok failed with a shasum that accepts (exit $rc)"
  [ "$(cat "$d/only/args")" = "-a 256 -c -" ] || die "shasum was not called as -a 256 -c -: $(cat "$d/only/args")"
  [ "$(cat "$d/only/stdin")" = "abc123  some/file" ] || die "shasum was not given '<hash>  <file>': $(cat "$d/only/stdin")"
  rc=0
  PATH="$d/only" FAKE_SHASUM_RC=1 "$BASH" -c "$fn"$'\n''sha256_ok abc123 some/file' || rc=$?
  [ "$rc" -ne 0 ] || die "sha256_ok passed a file that shasum refused"
}

test_coverage_install_takes_the_first_ruby_without_a_broken_pipe() {
  # The first Ruby new enough ends the search; the candidates listed
  # after it must not make the search fail. Seen in CI (run 42354797208,
  # ubuntu-latest shard 3 of 4): with SIGPIPE ignored, the writer of the
  # list failed with "Broken pipe" once the search had stopped reading,
  # and install stopped without a word. A slow sort makes that writer late
  # every time here.
  local d="$WORK/inst" rc real_sort r
  real_sort="$(command -v sort)"
  mkdir -p "$d/bin" "$d/cache/Ruby/3.4.1/x64/bin" "$d/cache/Ruby/3.3.9/x64/bin"
  for r in "$d/bin/ruby" "$d/cache/Ruby/3.4.1/x64/bin/ruby" "$d/cache/Ruby/3.3.9/x64/bin/ruby"; do
    printf '%s\n' '#!/usr/bin/env bash' '[ "$1" = -e ] && exit 0' 'exit 64' >"$r"
    chmod +x "$r"
  done
  printf '#!/usr/bin/env bash\nsleep 1\nexec %q "$@"\n' "$real_sort" >"$d/bin/sort"
  printf '%s\n' '#!/usr/bin/env bash' 'while [ $# -gt 1 ]; do [ "$1" = -o ] && { echo "not the gem" >"$2"; }; shift; done' >"$d/bin/curl"
  chmod +x "$d/bin/sort" "$d/bin/curl"
  rc=0
  (
    trap '' PIPE
    PATH="$d/bin:$PATH" RUNNER_TOOL_CACHE="$d/cache" bash "$COVERAGE" install "$d/inst"
  ) >"$d/out" 2>&1 || rc=$?
  grep -qxF "Ruby: $d/bin/ruby" "$d/out" || {
    cat "$d/out" >&2
    die "install stopped before it named the Ruby on PATH (exit $rc)"
  }
  ! grep -qi 'broken pipe' "$d/out" || {
    cat "$d/out" >&2
    die "the search for Ruby broke a pipe"
  }
  grep -qF 'does not have the pinned SHA-256' "$d/out" || {
    cat "$d/out" >&2
    die "install did not go on to check the download (exit $rc)"
  }
}

test_simplecov_configuration_keeps_dot_folders_and_the_copies() {
  # simplecov leaves out files in folders whose names start with a dot
  # (.github/scripts/) and files outside the checkout (the copies), and
  # writes into the checkout; the committed configuration keeps every
  # file and writes where coverage.sh says.
  local f="$REPO/.simplecov"
  [ -f "$f" ] || die "no .simplecov at the root"
  grep -qxF 'SimpleCov.filters.clear' "$f" || die ".simplecov does not clear simplecov's filters"
  grep -qxF 'SimpleCov.coverage_dir(ENV["BOOTSTRAP_COVERAGE_DIR"]) if ENV["BOOTSTRAP_COVERAGE_DIR"]' "$f" ||
    die ".simplecov does not write where BOOTSTRAP_COVERAGE_DIR says"
  ! grep -E '^[[:space:]]*(SimpleCov\.)?(skip|add_filter|load_profile)' "$f" >&2 || die ".simplecov filters again"
}

# The coverage runs of the Bootstrapper workflow: each Ubuntu test job
# installs bashcov, runs its suites through coverage.sh run into
# $RUNNER_TEMP/coverage-results and uploads that folder; bootstrapper-test
# downloads them all and runs the gate at 80% on exactly those results.
COVERAGE_RUN_RE='^ *(run: )?bash bootstrap/coverage[.]sh run "[$]RUNNER_TEMP/coverage-results" ([^ ]+) ([^ ]+) *$'

# wf_coverage_runs <job>: "<name> <suite>" for each coverage run of the job.
wf_coverage_runs() { wf_job "$1" | sed -nE "s|$COVERAGE_RUN_RE|\\2 \\3|p"; }

# wf_has_line <step-or-job text> <line>: the text has that exact line.
wf_has_line() { grep -qxF -- "$2" <<<"$1"; }

test_workflow_scripts_test_runs_every_suite_under_coverage_and_uploads_the_results() {
  local job runs s install first
  job="$(wf_job scripts-test)"
  runs="$(wf_coverage_runs scripts-test)"
  for s in bootstrap/test.sh tools/test-require-test-change.sh tools/test-check-status.sh \
    tools/test-check-rules-edition.sh bootstrap/test-e2e-check.sh; do
    [ "$(awk -v s="$s" '$2 == s' <<<"$runs" | grep -c .)" = 1 ] || {
      printf '%s\n' "$runs" >&2
      die "scripts-test does not run $s under coverage, once"
    }
    ! grep -qE "^ *(run: )?bash $s *\$" <<<"$job" || die "scripts-test still runs $s without coverage"
  done
  [ -z "$(awk '{ print $1 }' <<<"$runs" | LC_ALL=C sort | uniq -d)" ] || die "two coverage runs of scripts-test share a name"
  install="$(grep -nE '^ +(run: )?bash bootstrap/coverage[.]sh install "[$]RUNNER_TEMP/bashcov"$' <<<"$job" | head -1 | cut -d: -f1)"
  first="$(grep -nE "$COVERAGE_RUN_RE" <<<"$job" | head -1 | cut -d: -f1)"
  [ -n "$install" ] && [ "$install" -lt "$first" ] || die "scripts-test does not install bashcov before its first coverage run"
  wf_has_line "$job" '          name: coverage-scripts-test' || die "scripts-test does not upload coverage-scripts-test"
  wf_has_line "$job" '          path: ${{ runner.temp }}/coverage-results/' || die "scripts-test does not upload the coverage results"
  [ "$(grep -cxF '          if-no-files-found: error' <<<"$job")" = 1 ] || die "the coverage upload of scripts-test does not fail without results"
}

test_workflow_only_the_ubuntu_shards_run_under_coverage() {
  # The ubuntu-latest leg's shards run the tests under coverage; the
  # Windows and bash 3.2 legs run them as before, without it.
  local j job s
  j="$(matrix_job)"
  job="$(wf_job "$j")"
  [ "$(wf_coverage_runs "$j")" = 'bootstrap-project-${{matrix.shard}}-of-${{matrix.of}} bootstrap/test-bootstrap-project.sh' ] || {
    wf_coverage_runs "$j" >&2
    die "$j does not run the tests under coverage, named by shard"
  }
  s="$(wf_step "$j" "$COVERAGE_RUN_RE")"
  wf_has_line "$s" "        if: matrix.leg == 'ubuntu-latest'" || die "the coverage run is not for the ubuntu-latest leg only"
  s="$(wf_step "$j" '^ +run: bash bootstrap/test-bootstrap-project[.]sh *$')"
  wf_has_line "$s" "        if: matrix.leg == 'windows-latest'" || die "the plain run of the tests is not for the Windows leg"
  s="$(wf_step "$j" 'bash bootstrap/coverage[.]sh install')"
  wf_has_line "$s" "        if: matrix.leg == 'ubuntu-latest'" || die "bashcov is not installed on the ubuntu-latest leg only"
  s="$(wf_step "$j" 'name: coverage-')"
  wf_has_line "$s" "        if: matrix.leg == 'ubuntu-latest'" || die "the coverage upload is not for the ubuntu-latest leg only"
  wf_has_line "$s" '          name: coverage-ubuntu-latest-${{ matrix.shard }}' || die "the coverage upload is not named by shard"
  wf_has_line "$s" '          path: ${{ runner.temp }}/coverage-results/' || die "the shards do not upload the coverage results"
  wf_has_line "$s" '          if-no-files-found: error' || die "a shard's coverage upload does not fail without results"
  # Every step of the job that names coverage is for that leg only.
  ! wf_job "$j" | awk '/^      - / { if (cov && !leg) bad = 1; cov = 0; leg = 0 }
      /coverage/ { cov = 1 } /^        if: matrix[.]leg == .ubuntu-latest.$/ { leg = 1 }
      END { if (cov && !leg) bad = 1; exit !bad }' || die "a step of $j about coverage runs on another leg too"
}

test_workflow_bootstrapper_test_gates_coverage_at_80_on_every_result() {
  local agg dl gate names want n i
  agg="$(wf_job bootstrapper-test)"
  dl="$(wf_step bootstrapper-test '^          pattern: coverage-[*]$')"
  [ -n "$dl" ] || die "bootstrapper-test does not download the coverage results"
  wf_has_line "$dl" '          path: coverage-results' || die "the coverage results are not downloaded to coverage-results"
  wf_has_line "$dl" '          merge-multiple: true' || die "the coverage results are not merged into one folder"
  # Also when a step before it failed, the shard check among them: without
  # always() the download is skipped and the gate reports every result
  # missing instead of the coverage (the review of #397). Not when the
  # tests were skipped.
  wf_has_line "$dl" "        if: always() && needs.changes.outputs.needed == 'true'" || die "the coverage download does not run exactly when the tests were needed, also after a failed step"
  gate="$(wf_step bootstrapper-test '^ *run: bash bootstrap/coverage[.]sh gate ')"
  [ -n "$gate" ] || die "bootstrapper-test has no coverage gate"
  # Also when the download failed (the gate then names what is missing),
  # but not when the changes job skipped the tests.
  wf_has_line "$gate" "        if: always() && needs.changes.outputs.needed == 'true'" || die "the gate does not run exactly when the tests were needed"
  names="$(sed -nE 's|^ *run: bash bootstrap/coverage[.]sh gate 80 coverage-results (.+)$|\1|p' <<<"$gate" | tr ' ' '\n' | grep . | LC_ALL=C sort)"
  [ -n "$names" ] || die "the gate is not at 80% on coverage-results"
  n="$(wf_legs | awk '$1 == "ubuntu-latest" { print $4 }' | sort -u)"
  want="$({
    wf_coverage_runs scripts-test | awk '{ print $1 }'
    i=1
    while [ "$i" -le "$n" ]; do
      echo "bootstrap-project-$i-of-$n"
      i=$((i + 1))
    done
  } | LC_ALL=C sort)"
  [ "$names" = "$want" ] || {
    printf 'want:\n%s\ngot:\n%s\n' "$want" "$names" >&2
    die "the gate does not expect exactly the results the jobs write"
  }
}

# ---------- shards split by measured duration (PBI-1.22, part 2) ----------
# With BOOTSTRAP_TEST_WEIGHTS=<file>:<column>, shard i of n holds the
# tests a greedy split by duration gives it: longest first, each to the
# shard with the least total so far (ties: the shard with fewer tests,
# then the lower one; equal weights keep the list's order). <file> has a
# header line "test <column names...>" and one line per test, its
# seconds in each column; a test the file does not list, or lists with
# 0, weighs the median (the lower middle one) of the column's other
# values. The split must still put every test in exactly one shard.

DURATIONS="$HERE/test-durations.txt"

# durations_has_column <name>: the durations file's header names that column.
durations_has_column() {
  awk -v c="$1" 'NR == 1 { for (k = 2; k <= NF; k++) if ($k == c) f = 1; exit } END { exit !f }' "$DURATIONS"
}

test_harness_shards_by_duration_together_run_every_test_exactly_once() {
  # The real durations file and each of its columns, for several shard
  # counts: none left out, none twice.
  local want="$WORK/want" all="$WORK/all" n i col
  harness_tests >"$want"
  [ -f "$DURATIONS" ] || die "no bootstrap/test-durations.txt"
  for col in ubuntu-latest macos-latest windows-latest ubuntu-bash32; do
    for n in 1 2 4 5; do
      : >"$all"
      i=1
      while [ "$i" -le "$n" ]; do
        run_harness "$WORK/s.$col.$n.$i" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD="$i/$n" \
          BOOTSTRAP_TEST_WEIGHTS="$DURATIONS:$col" || {
          head -n 5 "$WORK/s.$col.$n.$i" >&2
          die "list mode failed ($col, $i/$n)"
        }
        ! grep -vE '^test_[A-Za-z0-9_]+$' "$WORK/s.$col.$n.$i" | head -n 5 >&2 || die "list mode printed something other than test names"
        cat "$WORK/s.$col.$n.$i" >>"$all"
        i=$((i + 1))
      done
      [ -z "$(LC_ALL=C sort "$all" | uniq -d)" ] || {
        LC_ALL=C sort "$all" | uniq -d | head >&2
        die "$col, $n shards: tests run twice"
      }
      LC_ALL=C sort "$all" | diff "$want" - >&2 || die "$col, $n shards: not every test once (want, then got)"
    done
  done
}

test_harness_shards_by_duration_balance_the_measured_time() {
  # The greedy split by the durations file: for each column, the 4
  # shards' totals (by the same file) differ by at most the longest test.
  local col i tot max min longest
  for col in ubuntu-latest macos-latest windows-latest ubuntu-bash32; do
    max=""
    min=""
    for i in 1 2 3 4; do
      run_harness "$WORK/b.$col.$i" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD="$i/4" BOOTSTRAP_TEST_WEIGHTS="$DURATIONS:$col" ||
        die "list mode failed"
      tot="$(awk -v col="$col" 'NR == FNR { if (FNR == 1) { for (k = 2; k <= NF; k++) if ($k == col) c = k; next } w[$1] = $c * 100; next }
        { s += w[$1] } END { printf "%d\n", s }' "$DURATIONS" "$WORK/b.$col.$i")"
      if [ -z "$max" ] || [ "$tot" -gt "$max" ]; then max="$tot"; fi
      if [ -z "$min" ] || [ "$tot" -lt "$min" ]; then min="$tot"; fi
    done
    longest="$(awk -v col="$col" 'FNR == 1 { for (k = 2; k <= NF; k++) if ($k == col) c = k; next } $c * 100 > m { m = $c * 100 } END { printf "%d\n", m }' "$DURATIONS")"
    [ $((max - min)) -le "$longest" ] || die "$col: shard totals range ${min}..${max} (centiseconds), more than the longest test ($longest)"
  done
}

test_harness_shards_by_duration_follow_the_greedy_rule() {
  # A made-up weights file whose split is known: one test weighs 100000
  # seconds, one 1, and every unlisted test the median (here 1, the
  # middle of 1 and 100000 being taken as the lower one). Greedy puts the
  # heavy one alone in shard 1 and every other test in shard 2, whose
  # total never reaches 100000. An interleaved split would not.
  local w="$WORK/w" heavy light
  harness_tests >"$WORK/names"
  heavy="$(sed -n 5p "$WORK/names")"
  light="$(sed -n 9p "$WORK/names")"
  printf 'test a\n%s 100000\n%s 1\n' "$heavy" "$light" >"$w"
  run_harness "$WORK/g1" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD=1/2 BOOTSTRAP_TEST_WEIGHTS="$w:a" || {
    cat "$WORK/g1" >&2
    die "list mode failed"
  }
  run_harness "$WORK/g2" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD=2/2 BOOTSTRAP_TEST_WEIGHTS="$w:a" || {
    cat "$WORK/g2" >&2
    die "list mode failed"
  }
  [ "$(cat "$WORK/g1")" = "$heavy" ] || {
    cat "$WORK/g1" >&2
    die "shard 1 is not the heavy test alone"
  }
  grep -vxF "$heavy" "$WORK/names" | diff - "$WORK/g2" >&2 || die "shard 2 is not every other test, in the list's order (want, then got)"
}

# shard_of <weights> <column> <i> <n>: the harness's list of shard i of n.
shard_of() {
  run_harness "$WORK/one.$3" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD="$3/$4" BOOTSTRAP_TEST_WEIGHTS="$1:$2" ||
    {
      cat "$WORK/one.$3" >&2
      die "list mode failed for shard $3/$4"
    }
  cat "$WORK/one.$3"
}

# split_of <weights> <column> <n>: the harness's lists of shards 1..n,
# as "<shard> <test>" lines.
split_of() {
  local i=1
  while [ "$i" -le "$3" ]; do
    run_harness "$WORK/split.$i" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD="$i/$3" BOOTSTRAP_TEST_WEIGHTS="$1:$2" ||
      {
        cat "$WORK/split.$i" >&2
        die "list mode failed for shard $i/$3"
      }
    sed "s/^/$i /" "$WORK/split.$i"
    i=$((i + 1))
  done
}

test_harness_shards_by_duration_weigh_unlisted_and_zero_tests_as_the_lower_median() {
  # Four tests are listed with 10, 20, 30 and 0 seconds; the 0 counts as
  # not measured, so the measured ones are 10, 20 and 30 and their median
  # is 20, which every unlisted test and the 0 weigh too. With as many
  # shards as tests, each shard holds one test, in the order of the
  # split: the 30, then the 20s in list order (the 0-second test is the
  # first name, so it comes first among them), then the 10 last. A 0
  # weight for unlisted tests would put them last, the largest weight
  # first. Then 10, 20, 30 and 40 (an even count): the lower middle one,
  # 20, so the 40 and the 30 come first; the upper middle one (30) would
  # put an unlisted test next to the 30 in shard 2 (list order).
  local w="$WORK/w" n t10 t20 t30 t0 t40
  harness_tests >"$WORK/names"
  n="$(grep -c . "$WORK/names")"
  t0="$(sed -n 1p "$WORK/names")"
  t10="$(sed -n 3p "$WORK/names")"
  t20="$(sed -n 7p "$WORK/names")"
  t30="$(sed -n 11p "$WORK/names")"
  printf 'test a\n%s 10\n%s 20\n%s 30\n%s 0\n' "$t10" "$t20" "$t30" "$t0" >"$w"
  [ "$(shard_of "$w" a 1 "$n")" = "$t30" ] || die "shard 1 is not the 30-second test"
  [ "$(shard_of "$w" a 2 "$n")" = "$t0" ] || die "shard 2 is not the 0-second test (it should weigh the median, 20, and lead the 20s in list order)"
  [ "$(shard_of "$w" a "$n" "$n")" = "$t10" ] || die "the last shard is not the 10-second test (the unlisted tests should weigh the median, 20)"
  t40="$(sed -n 13p "$WORK/names")"
  printf 'test a\n%s 10\n%s 20\n%s 30\n%s 40\n' "$t10" "$t20" "$t30" "$t40" >"$w"
  [ "$(shard_of "$w" a 1 "$n")" = "$t40" ] || die "shard 1 is not the 40-second test"
  [ "$(shard_of "$w" a 2 "$n")" = "$t30" ] || die "shard 2 is not the 30-second test (the median of four is the lower middle one, 20)"
}

test_harness_shards_by_duration_break_ties_by_fewer_tests_then_lower_shard() {
  # Weights A=4, B=3, C=3 (in list order) and every other test 1, over
  # 2 shards. A goes to shard 1, B and C to shard 2 (6),
  # the next two 1s to shard 1 (6). The totals are equal, 6 and 6, with
  # 3 tests in shard 1 and 2 in shard 2: the next test goes to shard 2,
  # the one with fewer tests, although shard 1 is the lower. Then, all
  # weights equal: on equal totals and counts the lower shard, so the
  # tests alternate from shard 1 in list order.
  local w="$WORK/w" a b c rest4 rest5 got first second third
  harness_tests >"$WORK/names"
  a="$(sed -n 2p "$WORK/names")"
  b="$(sed -n 4p "$WORK/names")"
  c="$(sed -n 6p "$WORK/names")"
  {
    printf 'test x\n'
    awk -v a="$a" -v b="$b" -v c="$c" '{ print $0, ($0 == a) ? 4 : ($0 == b || $0 == c) ? 3 : 1 }' "$WORK/names"
  } >"$w"
  grep -vxF -e "$a" -e "$b" -e "$c" "$WORK/names" >"$WORK/rest"
  rest4="$(sed -n 1p "$WORK/rest")"
  rest5="$(sed -n 3p "$WORK/rest")"
  got="$(shard_of "$w" x 2 2)"
  # shellcheck disable=SC2015 # die is meant to run when either check fails
  grep -qxF "$b" <<<"$got" && grep -qxF "$c" <<<"$got" || die "the two 3-second tests are not in shard 2"
  grep -qxF "$rest4" <<<"$got" && die "the first 1-second test is in shard 2, want shard 1"
  grep -qxF "$rest5" <<<"$got" || die "on equal totals (6 and 6) the next test did not go to shard 2, the one with fewer tests"
  {
    printf 'test x\n'
    awk '{ print $0, 1 }' "$WORK/names"
  } >"$w"
  got="$(shard_of "$w" x 1 2)"
  first="$(sed -n 1p "$WORK/names")"
  second="$(sed -n 2p "$WORK/names")"
  third="$(sed -n 3p "$WORK/names")"
  # shellcheck disable=SC2015 # die is meant to run when either check fails
  grep -qxF "$first" <<<"$got" && ! grep -qxF "$second" <<<"$got" && grep -qxF "$third" <<<"$got" ||
    die "equal weights do not alternate from shard 1 in list order"
}

test_harness_fails_when_its_shard_by_duration_selects_no_test() {
  # A split by duration with more shards than tests leaves the last one
  # empty: that run fails, says no test ran and names the total, and runs
  # nothing.
  local w="$WORK/w" n out="$WORK/out" rc
  harness_tests >"$WORK/names"
  n="$(grep -c . "$WORK/names")"
  printf 'test x\n%s 1\n' "$(sed -n 1p "$WORK/names")" >"$w"
  set +e
  run_harness "$out" BOOTSTRAP_TEST_SHARD="$((n + 1))/$((n + 1))" BOOTSTRAP_TEST_WEIGHTS="$w:x"
  rc=$?
  set -e
  [ "$rc" -eq 1 ] || {
    cat "$out" >&2
    die "exit $rc, want 1"
  }
  ! grep -qE '^(ok|FAIL) ' "$out" || die "tests ran"
  grep -qF "shard $((n + 1)) of $((n + 1)) selects none of the $n tests" "$out" || {
    cat "$out" >&2
    die "the message does not name the shard and the $n tests"
  }
}

test_harness_reads_a_weights_file_with_windows_line_endings() {
  # A durations file saved with CR LF line ends gives the same split as
  # the LF one, also when the column is the last one.
  local lf="$WORK/lf" crlf="$WORK/crlf"
  printf 'test a b c\n' >"$lf"
  harness_tests | awk '{ printf "%s 1 2 %d\n", $0, (NR * 37) % 101 }' >>"$lf"
  awk '{ printf "%s\r\n", $0 }' "$lf" >"$crlf"
  split_of "$lf" c 3 >"$WORK/want"
  split_of "$crlf" c 3 >"$WORK/got"
  diff "$WORK/want" "$WORK/got" >&2 || die "CR LF gave another split (LF, then CR LF)"
}

test_harness_refuses_weights_it_cannot_read() {
  # A weights setting that does not name a readable file and one of its
  # columns, or a file whose numbers are not numbers, stops the harness
  # with exit 2 before any test runs: a shard would otherwise run a
  # wrong set of tests.
  local w="$WORK/w" v why out="$WORK/out" rc
  printf 'test a\ntest_x 1\n' >"$w"
  printf 'test a\ntest_x one\n' >"$WORK/bad-number"
  printf 'nothead a\ntest_x 1\n' >"$WORK/bad-head"
  : >"$WORK/empty"
  printf 'test a\n' >"$WORK/header-only"
  mkdir -p "$WORK/a-folder"
  for v in "$WORK/missing:a|no readable file" "$w|not <file>:<column>" "$w:|not <file>:<column>" \
    ":a|not <file>:<column>" "$w:b|no column b" "$WORK/bad-number:a|no number in column a" \
    "$WORK/bad-head:a|not a header" "$WORK/empty:a|it is empty" "$WORK/header-only:a|no line of times" \
    "$WORK/a-folder:a|no readable file"; do
    why="${v##*|}"
    v="${v%|*}"
    set +e
    run_harness "$out" BOOTSTRAP_TEST_SHARD=1/2 BOOTSTRAP_TEST_WEIGHTS="$v"
    rc=$?
    set -e
    [ "$rc" -eq 2 ] || {
      head -n 5 "$out" >&2
      die "BOOTSTRAP_TEST_WEIGHTS='$v': exit $rc, want 2"
    }
    grep -qF BOOTSTRAP_TEST_WEIGHTS "$out" || {
      cat "$out" >&2
      die "'$v': the message does not name the setting"
    }
    grep -qF -- "$why" "$out" || {
      cat "$out" >&2
      die "'$v': the message does not say '$why'"
    }
    ! grep -qE '^(ok|FAIL) ' "$out" || die "'$v': tests ran"
  done
}

test_durations_file_lists_every_test_with_a_time_for_each_os() {
  # The checked-in durations cover the harness's tests: a test missing
  # from it still runs (median weight), but a name the harness no longer
  # has is stale, and every leg has its column (PBI-1.36: the bash 3.2
  # leg has its own, after the three OS columns).
  local want="$WORK/want"
  harness_tests >"$want"
  [ -f "$DURATIONS" ] || die "no bootstrap/test-durations.txt"
  [ "$(sed -n 1p "$DURATIONS")" = 'test ubuntu-latest macos-latest windows-latest ubuntu-bash32' ] || die "unexpected header: $(sed -n 1p "$DURATIONS")"
  ! awk 'NR > 1 && (NF != 5 || $2 !~ /^[0-9]+(\.[0-9]+)?$/ || $3 !~ /^[0-9]+(\.[0-9]+)?$/ || $4 !~ /^[0-9]+(\.[0-9]+)?$/ || $5 !~ /^[0-9]+(\.[0-9]+)?$/)' "$DURATIONS" | grep . >&2 ||
    die "a line of the durations file is not a name and four numbers"
  awk 'NR > 1 { print $1 }' "$DURATIONS" | LC_ALL=C sort >"$WORK/listed"
  LC_ALL=C comm -13 "$want" "$WORK/listed" | grep . >&2 && die "the durations file lists tests the harness does not have"
  [ -z "$(awk 'NR > 1 { print $1 }' "$DURATIONS" | LC_ALL=C sort | uniq -d)" ] || die "a test is listed twice"
}

test_workflow_shards_split_by_the_durations_of_their_leg() {
  # The matrix job hands each shard the durations file and the column of
  # its own leg (PBI-1.36: the bash 3.2 leg runs on ubuntu-latest but is
  # weighed by its own times; every other leg is named as its OS).
  local job
  job="$(wf_job "$(matrix_job)")"
  grep -qxF '      BOOTSTRAP_TEST_WEIGHTS: bootstrap/test-durations.txt:${{ matrix.leg }}' <<<"$job" ||
    die "the shards are not split by bootstrap/test-durations.txt for their leg"
  # Each leg has its column in the file's header.
  local leg
  for leg in $(wf_legs | awk '{ print $1 }' | LC_ALL=C sort -u); do
    durations_has_column "$leg" || die "the durations file has no column $leg"
  done
}

test_durations_from_logs_reads_the_times_between_result_lines() {
  # bootstrap/durations-from-logs.sh <os>=<log>... prints the durations
  # file from Actions job logs: each test's time is its result line's
  # timestamp minus the result line before (the step start for the
  # first), the mean over the logs of one OS it appears in, in tenths.
  # The bash 3.2 leg (ubuntu-bash32) is a column of its own, last.
  local d="$WORK/logs" tool="$HERE/durations-from-logs.sh"
  [ -f "$tool" ] || die "no bootstrap/durations-from-logs.sh"
  mkdir -p "$d"
  printf '%s\n' '2026-10-26T22:22:16.1000000Z ##[group]Runner Image' \
    '2026-10-26T22:22:18.0000000Z ##[group]Run bash bootstrap/test-bootstrap-project.sh' \
    '2026-10-26T22:22:20.5000000Z ok   test_a' '2026-10-26T22:22:21.0000000Z      | detail' \
    '2026-10-26T22:22:30.0000000Z FAIL test_b' '2026-10-26T22:22:31.0000000Z 2 passed' >"$d/u1.log"
  printf '%s\n' '2026-10-26T22:00:00.0000000Z ##[group]Run /bin/bash bootstrap/test-bootstrap-project.sh' \
    '2026-10-26T22:00:04.0000000Z ok   test_c' >"$d/m1.log"
  printf '%s\r\n' '2026-10-26T22:00:00.0000000Z ##[group]Run bash bootstrap/test-bootstrap-project.sh' \
    '2026-10-26T22:01:00.0000000Z ok   test_a' '2026-10-26T22:01:01.0000000Z ok   test_c' \
    '2026-10-26T22:01:01.0400000Z ok   test_d' >"$d/w1.log"
  # A second macOS log (another run) where test_c took 6 s: the mean, 5.
  printf '%s\n' '2026-10-27T01:00:00.0000000Z ##[group]Run /bin/bash bootstrap/test-bootstrap-project.sh' \
    '2026-10-27T01:00:06.0000000Z ok   test_c' >"$d/m2.log"
  # A bash 3.2 shard: its test step's run block starts with a comment.
  printf '%s\n' '2026-11-04T00:22:00.0000000Z ##[group]Run # The tests start the script and build.sh with plain bash, so put' \
    '2026-11-04T00:22:01.0000000Z bash on PATH: /home/runner/work/_temp/bash32/bash, version 3.2' \
    '2026-11-04T00:22:07.0000000Z ok   test_a' '2026-11-04T00:22:10.0000000Z ok   test_d' >"$d/b1.log"
  bash "$tool" ubuntu-latest="$d/u1.log" macos-latest="$d/m1.log" windows-latest="$d/w1.log" macos-latest="$d/m2.log" \
    ubuntu-bash32="$d/b1.log" >"$d/out" 2>"$d/err" ||
    {
      cat "$d/err" >&2
      die "the tool failed"
    }
  printf '%s\n' 'test ubuntu-latest macos-latest windows-latest ubuntu-bash32' 'test_a 2.5 0 60.0 7.0' 'test_b 9.5 0 0 0' \
    'test_c 0 5.0 1.0 0' 'test_d 0 0 0.1 3.0' >"$d/want"
  diff "$d/want" "$d/out" >&2 || die "unexpected durations (want, then got)"
  # A log with no test step is refused: it would give every test 0.
  printf '%s\n' '2026-10-26T22:00:00.0000000Z ##[group]Run actions/checkout@v7' >"$d/empty.log"
  ! bash "$tool" ubuntu-latest="$d/empty.log" >/dev/null 2>&1 || die "a log with no test results was taken"
}

test_durations_from_logs_starts_the_first_test_at_the_test_step_not_at_an_earlier_one() {
  # PBI-1.37 item 4: a step that is not an action and runs before the test
  # step (the bash 3.2 build on a cache miss, a set-up) is not part of the
  # first test's time. The test step is the last such step before the first
  # result line.
  local d="$WORK/logs-step" tool="$HERE/durations-from-logs.sh"
  [ -f "$tool" ] || die "no bootstrap/durations-from-logs.sh"
  mkdir -p "$d"
  printf '%s\n' '2026-11-04T00:20:00.0000000Z ##[group]Run actions/checkout@v7' \
    '2026-11-04T00:20:01.0000000Z ##[group]Run bash bootstrap/changed-inputs.sh remove' \
    '2026-11-04T00:20:02.0000000Z ##[group]Run # build bash 3.2 on a cache miss' \
    '2026-11-04T00:21:02.0000000Z ##[group]Run actions/cache/save@v6' \
    '2026-11-04T00:21:03.0000000Z ##[group]Run # The tests start the script with plain bash' \
    '2026-11-04T00:21:09.0000000Z ok   test_a' '2026-11-04T00:21:12.0000000Z ok   test_b' >"$d/b.log"
  bash "$tool" ubuntu-bash32="$d/b.log" >"$d/out" 2>"$d/err" || {
    cat "$d/err" >&2
    die "the tool failed"
  }
  printf '%s\n' 'test ubuntu-latest macos-latest windows-latest ubuntu-bash32' 'test_a 0 0 0 6.0' 'test_b 0 0 0 3.0' >"$d/want"
  diff "$d/want" "$d/out" >&2 || die "the first test was timed from an earlier step (want, then got)"
}

test_durations_file_has_a_time_for_every_test_on_every_os() {
  # PBI-1.25: a test with no time (or a 0) is weighed at the median, which
  # unbalances the shards. Every test of the harness has a measured time
  # in the column of each leg of the matrix (PBI-1.36: the bash 3.2 leg
  # included, which is weighed by its own column). The macos-latest column is
  # kept for PBI-1.27's first split but not checked while macOS is out
  # (PBI-1.26): a test added later has 0 there.
  local want="$WORK/want" listed="$WORK/listed" cols c
  harness_tests >"$want"
  cols="$(wf_legs | awk '{ print $1 }' | LC_ALL=C sort -u | tr '\n' ' ')"
  [ "$cols" = "ubuntu-bash32 ubuntu-latest windows-latest " ] || die "the matrix has the legs '$cols'"
  for c in $cols; do durations_has_column "$c" || die "the durations file has no column $c"; done
  awk -v cols="$cols" 'NR == 1 { n = split(cols, w, " "); for (i = 2; i <= NF; i++) for (k = 1; k <= n; k++) if ($i == w[k]) use[i] = 1; next }
    { ok = 1; for (i in use) if (!($i > 0)) ok = 0; if (ok) print $1 }' "$DURATIONS" | LC_ALL=C sort >"$listed"
  LC_ALL=C comm -23 "$want" "$listed" | head -n 20 >&2
  [ -z "$(LC_ALL=C comm -23 "$want" "$listed")" ] || die "tests have no measured time on every leg (listed above, at most 20)"
  # And no stale entry: the file lists exactly the tests of the harness.
  awk 'NR > 1 { print $1 }' "$DURATIONS" | LC_ALL=C sort >"$WORK/listed-all"
  LC_ALL=C comm -13 "$want" "$WORK/listed-all" | head -n 20 >&2
  [ -z "$(LC_ALL=C comm -13 "$want" "$WORK/listed-all")" ] || die "the durations file lists tests the harness does not have (listed above, at most 20)"
}

test_workflow_shard_counts_keep_every_legs_slowest_shard_short() {
  # With each leg's own shard count and the durations file, no leg's
  # slowest shard (the sum of its tests' times) is above 11 min of test
  # time, and Windows, whose tests take the longest, has more shards than
  # ubuntu. Aim (PBI-1.25): about 12 min wall time with the set-up. Each
  # leg is split and weighed by its own column (PBI-1.36), so the bash 3.2
  # leg, which runs on ubuntu-latest, is held to the same limit by its
  # own times, and needs more shards when added tests push it above.
  local leg n i tot worst legs
  legs="$(wf_legs)"
  [ -n "$legs" ] || die "no matrix legs"
  # Every leg the workflow has, so a leg added later is held to the limit
  # too (PBI-1.37), and the three the test relies on are there.
  for leg in ubuntu-latest ubuntu-bash32 windows-latest; do
    printf '%s\n' "$legs" | awk -v leg="$leg" '$1 == leg { f = 1 } END { exit !f }' || die "$leg has no leg"
  done
  for leg in $(printf '%s\n' "$legs" | awk '{ print $1 }' | LC_ALL=C sort -u); do
    n="$(printf '%s\n' "$legs" | awk -v leg="$leg" '$1 == leg { print $4; exit }')"
    [ -n "$n" ] || die "$leg has no leg"
    # A leg is weighed by its own column.
    durations_has_column "$leg" || die "the durations file has no column $leg"
    worst=0
    i=1
    while [ "$i" -le "$n" ]; do
      run_harness "$WORK/w.$leg.$i" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD="$i/$n" BOOTSTRAP_TEST_WEIGHTS="$DURATIONS:$leg" ||
        die "list mode failed ($leg, $i/$n)"
      tot="$(awk -v col="$leg" 'NR == FNR { if (FNR == 1) { for (k = 2; k <= NF; k++) if ($k == col) c = k; next } w[$1] = $c; next }
        { s += w[$1] } END { printf "%d\n", s }' "$DURATIONS" "$WORK/w.$leg.$i")"
      [ "$tot" -le "$worst" ] || worst="$tot"
      i=$((i + 1))
    done
    [ "$worst" -le 660 ] || die "$leg with $n shards: the slowest shard is $worst s of tests, above 660"
  done
  [ "$(printf '%s\n' "$legs" | awk '$1 == "windows-latest" { print $4; exit }')" -gt "$(printf '%s\n' "$legs" | awk '$1 == "ubuntu-latest" { print $4; exit }')" ] ||
    die "Windows does not have more shards than ubuntu"
}

test_harness_fails_when_its_shard_selects_no_test() {
  # A valid setting can select nothing (shard i of n with i above the
  # number of tests). A run that ran no test fails, so it is never taken
  # for a green one; list mode just lists nothing.
  local out="$WORK/out" rc
  set +e
  run_harness "$out" BOOTSTRAP_TEST_SHARD=100000/100000
  rc=$?
  set -e
  [ "$rc" -ne 0 ] || {
    cat "$out" >&2
    die "a shard that ran no test exited 0"
  }
  [ "$rc" -ne 124 ] || die "timed out"
  grep -qF 'ran no test' "$out" || {
    cat "$out" >&2
    die "the failure does not say no test ran"
  }
  ! grep -qE '^(ok|FAIL) ' "$out" || die "tests ran"
  run_harness "$out" BOOTSTRAP_TEST_LIST=1 BOOTSTRAP_TEST_SHARD=100000/100000 || {
    cat "$out" >&2
    die "list mode of an empty shard failed"
  }
  [ ! -s "$out" ] || {
    cat "$out" >&2
    die "list mode of an empty shard printed something"
  }
}

# shard_fixture <dir> <n> <os>...: <dir>/all.txt lists 10 tests;
# <dir>/shards holds, for each os, the manifests of shards 1..n of n,
# interleaved, as the harness writes them.
shard_fixture() {
  local d="$1" n="$2" os i
  shift 2
  mkdir -p "$d/shards"
  printf 'test_%s\n' a b c d e f g h i j >"$d/all.txt"
  for os in "$@"; do
    i=1
    while [ "$i" -le "$n" ]; do
      awk -v i="$i" -v n="$n" '(NR - 1) % n == i - 1' "$d/all.txt" >"$d/shards/$os-$i-of-$n.txt"
      i=$((i + 1))
    done
  done
}

# check_shards <dir> <results> <os>...: runs check-shards.sh on the
# fixture; output in <dir>/out; returns its exit code.
check_shards() {
  local d="$1" r="$2"
  shift 2
  [ -f "$CHECK_SHARDS" ] || die "no bootstrap/check-shards.sh"
  # Capped at 20 s (timeout, on the ubuntu runner): a check that loops
  # over an absurd shard count fails here instead of hanging.
  if command -v timeout >/dev/null 2>&1; then
    RESULTS="$r" timeout 20 bash "$CHECK_SHARDS" "$d/shards" "$d/all.txt" "$@" >"$d/out" 2>&1
  else
    RESULTS="$r" bash "$CHECK_SHARDS" "$d/shards" "$d/all.txt" "$@" >"$d/out" 2>&1
  fi
}

# expect_shards_refused <dir> <results> <message> <os>...
expect_shards_refused() {
  local d="$1" r="$2" msg="$3"
  shift 3
  if check_shards "$d" "$r" "$@"; then
    cat "$d/out" >&2
    die "passed, want refused with: $msg"
  fi
  grep -qF -- "$msg" "$d/out" || {
    cat "$d/out" >&2
    die "refused, but without: $msg"
  }
  grep -qF '::error::' "$d/out" || {
    cat "$d/out" >&2
    die "no ::error:: line"
  }
}

test_check_shards_passes_when_every_need_succeeded_and_every_shard_ran_all_tests() {
  local d="$WORK/fx"
  shard_fixture "$d" 3 os-a os-b
  check_shards "$d" "success success" os-a os-b || {
    cat "$d/out" >&2
    die "refused a complete, green run"
  }
  # One shard per OS is a complete run too.
  d="$WORK/fx1"
  shard_fixture "$d" 1 os-a
  check_shards "$d" "success" os-a || {
    cat "$d/out" >&2
    die "refused one shard of one"
  }
}

test_check_shards_passes_with_a_shard_count_of_its_own_for_each_os() {
  # PBI-1.25: the OS legs have different shard counts. Each is judged by
  # its own count: complete passes, a missing shard of the larger one fails.
  local d="$WORK/fxm"
  shard_fixture "$d" 2 os-a
  shard_fixture "$WORK/fxm2" 5 os-b
  cp "$WORK/fxm2/shards/"os-b-* "$d/shards/"
  check_shards "$d" "success success" os-a os-b || {
    cat "$d/out" >&2
    die "refused a complete run with 2 shards for one OS and 5 for the other"
  }
  # shellcheck disable=SC2015 # die is meant to run when either check fails
  grep -qF 'os-a: 2 shards ran all' "$d/out" && grep -qF 'os-b: 5 shards ran all' "$d/out" || {
    cat "$d/out" >&2
    die "each OS is not judged by its own count"
  }
  rm "$d/shards/os-b-5-of-5.txt"
  expect_shards_refused "$d" "success success" "os-b: shard 5 of 5 did not report" os-a os-b
}

test_check_shards_fails_unless_every_need_succeeded() {
  local d="$WORK/fx" r
  shard_fixture "$d" 2 os-a
  for r in "" "failure" "success failure" "failure success" "skipped success" \
    "success skipped" "success cancelled" "cancelled" "success  success failure"; do
    if check_shards "$d" "$r" os-a; then die "passed on results: '$r'"; fi
    grep -qF '::error::' "$d/out" || {
      cat "$d/out" >&2
      die "no ::error:: on results: '$r'"
    }
  done
}

test_check_shards_fails_when_a_shard_is_missing() {
  local d="$WORK/fx"
  shard_fixture "$d" 4 os-a os-b
  rm "$d/shards/os-b-3-of-4.txt"
  expect_shards_refused "$d" "success success" "os-b: shard 3 of 4 did not report" os-a os-b
  # The last shard missing, too: nothing else says there were 4.
  d="$WORK/fx2"
  shard_fixture "$d" 4 os-a
  rm "$d/shards/os-a-4-of-4.txt"
  expect_shards_refused "$d" "success" "os-a: shard 4 of 4 did not report" os-a
}

test_check_shards_fails_when_an_os_did_not_report() {
  local d="$WORK/fx"
  shard_fixture "$d" 2 os-a
  expect_shards_refused "$d" "success success" "os-b: no shard reported" os-a os-b
}

test_check_shards_fails_when_a_test_ran_twice_or_not_at_all() {
  local d="$WORK/fx"
  shard_fixture "$d" 2 os-a
  echo test_c >>"$d/shards/os-a-2-of-2.txt"
  expect_shards_refused "$d" "success" "os-a: ran more than once: test_c" os-a
  d="$WORK/fx2"
  shard_fixture "$d" 2 os-a
  grep -vxF test_e "$d/shards/os-a-1-of-2.txt" >"$d/x" && mv "$d/x" "$d/shards/os-a-1-of-2.txt"
  expect_shards_refused "$d" "success" "os-a: did not run: test_e" os-a
  d="$WORK/fx3"
  shard_fixture "$d" 2 os-a
  echo test_zzz >>"$d/shards/os-a-2-of-2.txt"
  expect_shards_refused "$d" "success" "os-a: not in the list of tests: test_zzz" os-a
}

test_check_shards_fails_when_shards_disagree_on_their_count() {
  local d="$WORK/fx"
  shard_fixture "$d" 2 os-a
  cp "$d/shards/os-a-2-of-2.txt" "$d/shards/os-a-3-of-3.txt"
  expect_shards_refused "$d" "success" "os-a: shards disagree on their count" os-a
}

test_check_shards_refuses_a_shard_count_above_a_matrix_at_once() {
  # A GitHub matrix has at most 256 jobs, so a manifest named with a
  # larger count is refused at once, not looped over (review of #178).
  local d="$WORK/fx" n
  for n in 257 9223372036854775807 99999999999999999999; do
    d="$WORK/fx.$n"
    shard_fixture "$d" 1 os-a
    mv "$d/shards/os-a-1-of-1.txt" "$d/shards/os-a-1-of-$n.txt"
    expect_shards_refused "$d" "success" "os-a: shard count $n is above 256" os-a
  done
  # 256 itself is a count a matrix can have.
  d="$WORK/fx.256"
  shard_fixture "$d" 1 os-a
  mv "$d/shards/os-a-1-of-1.txt" "$d/shards/os-a-1-of-256.txt"
  expect_shards_refused "$d" "success" "os-a: shard 2 of 256 did not report" os-a
}

test_check_shards_fails_on_a_file_it_does_not_expect() {
  local d="$WORK/fx"
  shard_fixture "$d" 2 os-a
  : >"$d/shards/os-c-1-of-1.txt"
  expect_shards_refused "$d" "success" "unexpected file: os-c-1-of-1.txt" os-a
  d="$WORK/fx2"
  shard_fixture "$d" 2 os-a
  : >"$d/shards/notes.txt"
  expect_shards_refused "$d" "success" "unexpected file: notes.txt" os-a
}

test_check_shards_fails_on_an_empty_test_list_or_no_manifests() {
  local d="$WORK/fx"
  shard_fixture "$d" 1 os-a
  : >"$d/all.txt"
  expect_shards_refused "$d" "success" "the list of tests is empty" os-a
  d="$WORK/fx2"
  shard_fixture "$d" 1 os-a
  rm -rf "$d/shards"
  expect_shards_refused "$d" "success" "no shard reported" os-a
  d="$WORK/fx3"
  shard_fixture "$d" 1 os-a
  if RESULTS=success bash "$CHECK_SHARDS" "$d/shards" "$d/all.txt" >/dev/null 2>&1; then
    die "passed with no OS to check"
  fi
}

test_check_shards_reads_manifests_with_windows_line_ends() {
  local d="$WORK/fx"
  shard_fixture "$d" 2 os-a
  awk '{ printf "%s\r\n", $0 }' "$d/shards/os-a-1-of-2.txt" >"$d/x" && mv "$d/x" "$d/shards/os-a-1-of-2.txt"
  check_shards "$d" "success" os-a || {
    cat "$d/out" >&2
    die "refused manifests with CRLF line ends"
  }
}

# gate_fixture <dir>: a checkout for the aggregate step's script: a stub
# harness whose list mode lists 5 tests (it fails if run otherwise), the
# real check-shards.sh, and the manifests of 4 shards for each OS leg
# in shard-list/, where the step downloads them.
gate_fixture() {
  local d="$1" os i
  mkdir -p "$d/bootstrap" "$d/shard-list"
  cat >"$d/bootstrap/test-bootstrap-project.sh" <<'STUB'
if [ "${BOOTSTRAP_TEST_LIST:-}" = 1 ]; then printf 'test_%s\n' one two three four five; exit 0; fi
echo "stub harness: only list mode is emulated" >&2; exit 64
STUB
  [ -f "$CHECK_SHARDS" ] || die "no bootstrap/check-shards.sh"
  cp "$CHECK_SHARDS" "$d/bootstrap/check-shards.sh"
  for os in ubuntu-latest ubuntu-bash32 windows-latest; do
    for i in 1 2 3 4; do
      printf 'test_%s\n' one two three four five | awk -v i="$i" '(NR - 1) % 4 == i - 1' >"$d/shard-list/$os-$i-of-4.txt"
    done
  done
}

# run_gate <checkout> <results> <script>: runs the aggregate step's script
# in the checkout with the env GitHub gives it in a run whose test jobs
# were needed: RESULTS as given, and the changes job's result and output
# and the test jobs' results set, as GitHub always sets them. Left unset,
# they stop the step at its first line whenever nounset reaches it: under
# coverage tracing, bashcov exports SHELLOPTS, which hands this harness's
# set -u to every bash it starts (PBI-1.41 c).
run_gate() {
  (cd "$1" && RESULTS="$2" CHANGES_RESULT=success TESTS_NEEDED=true TEST_RESULTS="success success" bash "$3")
}

test_workflow_bootstrapper_test_fails_unless_every_need_succeeded() {
  # Runs the aggregate job's script, in a checkout with every shard's
  # manifest, with the results GitHub would pass.
  local step script r d
  step="$(wf_step bootstrapper-test '^ *run: [|]')"
  [ -n "$step" ] || die "bootstrapper-test has no run: | step"
  [ "$(printf '%s\n' "$step" | grep -cE '^ *run:')" = 1 ] || die "expected one run step in bootstrapper-test"
  # Every need's result, by construction: a need added later is covered.
  grep -qxF "          RESULTS: \${{ join(needs.*.result, ' ') }}" <<<"$step" ||
    die "the step does not get every need's result in RESULTS"
  script="$WORK/gate.$RANDOM.sh"
  printf '%s\n' "$step" | wf_run_block >"$script"
  [ -s "$script" ] || die "empty run script"
  d="$WORK/gate"
  gate_fixture "$d"
  for r in "success" "success success" "success success success"; do
    run_gate "$d" "$r" "$script" >"$WORK/out" 2>&1 || {
      cat "$WORK/out" >&2
      die "failed on results: $r"
    }
  done
  for r in "" "failure" "success failure" "failure success" "skipped success" \
    "success skipped" "success cancelled" "cancelled" "success  success failure"; do
    ! run_gate "$d" "$r" "$script" >/dev/null 2>&1 || die "passed on results: '$r'"
  done
}

test_workflow_bootstrapper_test_fails_when_a_shard_or_leg_did_not_report() {
  # All needs green, but one shard's manifest is missing (its upload did
  # not happen, or the matrix lost the shard), or a whole OS leg's: the
  # required check fails.
  local step script d f
  step="$(wf_step bootstrapper-test '^ *run: [|]')"
  script="$WORK/gate.$RANDOM.sh"
  printf '%s\n' "$step" | wf_run_block >"$script"
  for f in windows-latest-2-of-4.txt ubuntu-latest-1-of-4.txt ubuntu-bash32-3-of-4.txt; do
    d="$WORK/gate.$f"
    gate_fixture "$d"
    rm "$d/shard-list/$f"
    if run_gate "$d" "success success" "$script" >"$WORK/out" 2>&1; then
      die "passed with $f missing"
    fi
    grep -qF 'did not report' "$WORK/out" || {
      cat "$WORK/out" >&2
      die "failed with $f missing, but not for that reason"
    }
  done
  d="$WORK/gate.leg"
  gate_fixture "$d"
  rm "$d/shard-list/windows-latest-"*
  if run_gate "$d" "success success" "$script" >"$WORK/out" 2>&1; then
    die "passed with the Windows leg missing"
  fi
  grep -qF 'windows-latest: no shard reported' "$WORK/out" || {
    cat "$WORK/out" >&2
    die "the missing Windows leg is not named"
  }
  d="$WORK/gate.bash32"
  gate_fixture "$d"
  rm "$d/shard-list/ubuntu-bash32-"*
  if run_gate "$d" "success success" "$script" >"$WORK/out" 2>&1; then
    die "passed with the bash 3.2 leg missing"
  fi
  grep -qF 'ubuntu-bash32: no shard reported' "$WORK/out" || {
    cat "$WORK/out" >&2
    die "the missing bash 3.2 leg is not named"
  }
  # The call names the bash 3.2 leg, so a gate that was not told to
  # expect it cannot pass without it.
  grep -qE 'bash bootstrap/check-shards[.]sh shard-list all-tests[.]txt .*ubuntu-bash32' <<<"$step" || die "the gate call does not name ubuntu-bash32"
}

test_workflow_every_os_leg_is_sharded_and_records_what_it_ran() {
  # The matrix job runs shards 1..n of every OS, n being the OS's own
  # count (PBI-1.25), each recording the tests it ran into shard-list/
  # and uploading that; bootstrapper-test downloads them all into
  # shard-list/ before its step runs.
  local j job os n legs agg
  j="$(matrix_job)"
  job="$(wf_job "$j")"
  legs="$(wf_legs)"
  [ -n "$legs" ] || die "$j has no matrix legs (- { leg: <leg>, os: <os>, shard: <i>, of: <n> })"
  for os in ubuntu-latest ubuntu-bash32 windows-latest; do
    n="$(printf '%s\n' "$legs" | awk -v os="$os" '$1 == os { print $4 }' | sort -u)"
    [ "$(printf '%s\n' "$n" | grep -c .)" = 1 ] || die "$os: its legs do not agree on one shard count: $n"
    [ "$n" -ge 2 ] || die "$os is not sharded (n = $n)"
    [ "$(printf '%s\n' "$legs" | awk -v os="$os" '$1 == os { print $3 }' | paste -sd, -)" = "$(seq -s, 1 "$n")" ] ||
      die "$os: its shards are not 1..$n, each once"
  done
  # Every entry under include: is in the one-line form wf_legs reads, so
  # none can hide from these tests.
  printf '%s\n' "$job" | awk '/^        include:[[:space:]]*$/ { p = 1; next } p && /^          / { print; next } p && !/^[[:space:]]*(#|$)/ { p = 0 }' >"$WORK/include-lines"
  [ -s "$WORK/include-lines" ] || die "$j has no include: entries"
  ! grep -vE '^          - \{ leg: [a-z0-9-]+, os: [a-z0-9-]+, shard: [0-9]+, of: [0-9]+ \}[[:space:]]*$' "$WORK/include-lines" >&2 ||
    die "an include: entry is not in the form - { leg: <leg>, os: <os>, shard: <i>, of: <n> } (listed above)"
  [ "$(wc -l <"$WORK/include-lines" | tr -d ' ')" = "$(printf '%s\n' "$legs" | grep -c .)" ] || die "wf_legs does not read every include: entry"
  grep -qxF '      BOOTSTRAP_TEST_SHARD: ${{ matrix.shard }}/${{ matrix.of }}' <<<"$job" ||
    die "the shard setting is not matrix.shard/matrix.of"
  grep -qxF '      BOOTSTRAP_TEST_MANIFEST: shard-list/${{ matrix.leg }}-${{ matrix.shard }}-of-${{ matrix.of }}.txt' <<<"$job" ||
    die "the shards do not record what they ran as shard-list/<leg>-<i>-of-<n>.txt"
  grep -qE '^        uses: actions/upload-artifact@v[0-9]+$|^      - uses: actions/upload-artifact@v[0-9]+$' <<<"$job" ||
    die "the shards do not upload what they ran"
  grep -qxF '          name: bootstrap-tests-${{ matrix.leg }}-${{ matrix.shard }}' <<<"$job" || die "unexpected artifact name"
  grep -qxF '          path: shard-list/' <<<"$job" || die "the upload is not shard-list/"
  grep -qxF '          if-no-files-found: error' <<<"$job" || die "an upload with no manifest does not fail"
  agg="$(wf_job bootstrapper-test)"
  grep -qE 'uses: actions/download-artifact@v[0-9]+$' <<<"$agg" || die "bootstrapper-test does not download the manifests"
  grep -qxF '          pattern: bootstrap-tests-*' <<<"$agg" || die "the download pattern is not bootstrap-tests-*"
  grep -qxF '          path: shard-list' <<<"$agg" || die "the manifests are not downloaded to shard-list"
  grep -qxF '          merge-multiple: true' <<<"$agg" || die "the manifests are not merged into one folder"
  # The gate runs even when the download fails (no artifact at all).
  wf_step bootstrapper-test '^ *run: [|]' | grep -xF '        if: always()' >/dev/null || die "the gate step does not run when the download fails"
}

test_workflow_bootstrapper_test_gates_the_build_and_publish_tests() {
  # bootstrap/test.sh stays on ubuntu only (spec): build.sh and
  # publish.sh run only in the ubuntu release job.
  local job
  assert_gated bootstrap/test.sh
  job="$(wf_jobs_running bootstrap/test.sh)"
  wf_job "$job" | grep -xE '    runs-on: ubuntu-latest' >/dev/null || die "$job does not run on ubuntu-latest only"
}

test_workflow_bootstrapper_test_gates_the_require_test_change_tests() {
  # The check's own tests run in a job the required bootstrapper-test
  # check needs, from the first PR that adds them.
  assert_gated tools/test-require-test-change.sh
}

test_workflow_bootstrapper_test_gates_the_check_status_tests() {
  # The STATUS.md format check runs in ci.yml's build job; its own tests
  # run in a job the required bootstrapper-test check needs.
  assert_gated tools/test-check-status.sh
}

test_workflow_bootstrapper_test_gates_the_rules_edition_check_tests() {
  # The Rules edition check runs in ci.yml's build job; its own tests run
  # in a job the required bootstrapper-test check needs.
  [ -f "$REPO/tools/test-check-rules-edition.sh" ] || die "no tools/test-check-rules-edition.sh"
  assert_gated tools/test-check-rules-edition.sh
}

test_workflow_bootstrapper_test_gates_the_bootstrap_project_tests() {
  [ -f "$HERE/test-bootstrap-project.sh" ] || die "no bootstrap/test-bootstrap-project.sh"
  assert_gated bootstrap/test-bootstrap-project.sh
}

test_workflow_bootstrapper_test_gates_the_e2e_check_tests() {
  # The tests of the end-to-end checker run in a job the required
  # bootstrapper-test check needs, on ubuntu (they need jq, which the
  # ubuntu runner image has).
  local job
  [ -f "$HERE/test-e2e-check.sh" ] || die "no bootstrap/test-e2e-check.sh"
  assert_gated bootstrap/test-e2e-check.sh
  job="$(wf_jobs_running bootstrap/test-e2e-check.sh)"
  wf_job "$job" | grep -xE '    runs-on: ubuntu-latest' >/dev/null || die "$job does not run on ubuntu-latest"
}

test_workflow_bootstrap_project_tests_run_on_ubuntu_bash32_and_windows() {
  local j job oses
  j="$(matrix_job)"
  job="$(wf_job "$j")"
  grep -qxF '    runs-on: ${{ matrix.os }}' <<<"$job" || die "$j does not run on matrix.os"
  oses="$(wf_legs | awk '{ print $1 }' | LC_ALL=C sort -u | tr '\n' ' ')"
  [ "$oses" = "ubuntu-bash32 ubuntu-latest windows-latest " ] || die "matrix legs are '$oses'"
  # macOS is not supported for now (PBI-1.26): no leg for it, no step for
  # it. PBI-1.27 puts both back.
  ! grep -qiE 'macos' <<<"$job" || {
    grep -niE 'macos' <<<"$job" >&2
    die "$j still mentions macOS"
  }
  # (Comments may name it: the header says the durations file keeps its column.)
  ! grep -vE '^[[:space:]]*#' "$BWF" | grep -F 'macos-latest' >&2 || die "bootstrapper.yml still names macos-latest outside comments"
  # The Windows leg runs the tests with plain bash, the ubuntu-latest leg
  # under coverage (PBI-1.41 c2); the bash 3.2 leg has its own step.
  local plain
  plain="$(wf_step "$j" "^        if: matrix[.]leg == 'windows-latest'\$")"
  grep -qE '^ +run: bash bootstrap/test-bootstrap-project\.sh *$' <<<"$plain" || die "no step runs the tests with bash on the Windows leg"
  plain="$(wf_step "$j" "^        if: matrix[.]leg == 'ubuntu-latest'\$")"
  grep -qE '^ +run: bash bootstrap/coverage[.]sh run "[$]RUNNER_TEMP/coverage-results" [^ ]+ bootstrap/test-bootstrap-project\.sh *$' <<<"$plain" ||
    die "no step runs the tests under coverage on the ubuntu-latest leg"
  # The bash 3.2 leg runs on Linux (PBI-1.26).
  [ "$(wf_legs | awk '$1 == "ubuntu-bash32" { print $2 }' | sort -u)" = ubuntu-latest ] || die "the ubuntu-bash32 leg does not run on ubuntu-latest"
  # All three results show, even when one leg fails first.
  grep -qxF '      fail-fast: false' <<<"$job" || die "$j does not set fail-fast: false"
}

test_workflow_windows_leg_runs_the_tests_in_git_bash() {
  # shell: bash on a Windows runner is Git for Windows' bash.
  local j
  j="$(matrix_job)"
  wf_job "$j" | awk '/^    defaults:$/ { d = 1; next } d && /^      run:$/ { r = 1; next }
                     d && r && /^        shell: bash$/ { ok = 1 } /^    [A-Za-z]/ { d = 0; r = 0 }
                     END { exit !ok }' || die "$j does not default to shell: bash"
}

# ---------- the bash 3.2 leg on Linux (PBI-1.26, PR 1) ----------

CACHEWF="$REPO/.github/workflows/bash32-cache.yml"
BASH32="$HERE/bash32.sh"
BASH32_SHA256_PINNED="3fa9daf85ebf35068f090ce51283ddeeb3c75eb5bc70b1a4a7cb05868bfe06a4"
BASH32_KEY='bash-3.2.57-'"$BASH32_SHA256_PINNED"'-${{ runner.os }}-${{ steps.image.outputs.image }}-gcc${{ steps.image.outputs.gcc }}'

# wf_file_step <file> <regex>: like wf_step, for the steps of another
# workflow file (steps start at "      - ").
wf_file_step() {
  awk -v re="$2" '
    /^      - / { if (hit) printf "%s", buf; buf = ""; hit = 0; instep = 1 }
    /^    [A-Za-z]/ { if (hit) printf "%s", buf; buf = ""; hit = 0; instep = 0 }
    instep { buf = buf $0 "\n"; if ($0 ~ re) hit = 1 }
    END { if (hit) printf "%s", buf }' "$1"
}

# step_line <file> <name-regex>: the line number of the first step whose
# "- name:" line matches, so the order of steps can be checked.
step_line() {
  grep -nE "^      - name: $2" "$1" | head -n 1 | cut -d: -f1
}

# b32_test_step: the bash 3.2 leg's test step in the matrix job.
b32_test_step() {
  wf_step "$(matrix_job)" "^        if: matrix[.]leg == 'ubuntu-bash32'\$" | awk '/^      - name: Test /,0'
}

test_workflow_bash32_leg_gets_bash_3_2_before_it_runs_the_tests_with_it() {
  local j get restore image test_step a b c d
  j="$(matrix_job)"
  image="$(wf_step "$j" '^        id: image$')"
  [ -n "$image" ] || die "no step with id: image in $j"
  grep -qxF "        if: matrix.leg == 'ubuntu-bash32'" <<<"$image" || die "the image step is not for the bash 3.2 leg only"
  restore="$(wf_step "$j" '^        uses: actions/cache/restore@v[0-9]+$')"
  [ -n "$restore" ] || die "no step restores the bash 3.2 cache"
  grep -qxF "        if: matrix.leg == 'ubuntu-bash32'" <<<"$restore" || die "the restore is not for the bash 3.2 leg only"
  grep -qxF "        id: cache" <<<"$restore" || die "the restore step has no id: cache"
  grep -qxF '          path: ${{ runner.temp }}/bash32' <<<"$restore" || die "the restored path is not RUNNER_TEMP/bash32"
  grep -qxF "          key: $BASH32_KEY" <<<"$restore" || die "the restore key is not $BASH32_KEY"
  get="$(wf_step "$j" '^      - name: Get bash 3[.]2$')"
  [ -n "$get" ] || die "no step named Get bash 3.2 in $j"
  grep -qxF "        if: matrix.leg == 'ubuntu-bash32' && steps.cache.outputs.cache-hit != 'true'" <<<"$get" ||
    die "Get bash 3.2 does not run only on a cache miss of the bash 3.2 leg"
  grep -qE '^ +run: bash bootstrap/bash32[.]sh "[$]RUNNER_TEMP/bash32" *$' <<<"$get" ||
    die "Get bash 3.2 does not run bootstrap/bash32.sh into RUNNER_TEMP/bash32"
  test_step="$(b32_test_step)"
  [ -n "$test_step" ] || die "no test step for the bash 3.2 leg"
  grep -qE '^ +bash bootstrap/test-bootstrap-project\.sh *$' <<<"$test_step" ||
    die "the bash 3.2 step does not run the tests with the bash on PATH"
  grep -qF 'PATH="$RUNNER_TEMP/bash32:$PATH"' <<<"$test_step" || die "the bash 3.2 step does not put RUNNER_TEMP/bash32 first on PATH"
  # shellcheck disable=SC2015 # die is meant to run when either check fails
  grep -qF 'BASH_VERSINFO' <<<"$test_step" && grep -qF '3.2' <<<"$test_step" || die "the bash 3.2 step does not check that bash is 3.2"
  # Order: the image, the restore, the build, then the tests.
  a="$(step_line "$BWF" 'Identify the runner image')"
  b="$(step_line "$BWF" 'Restore bash 3[.]2')"
  c="$(step_line "$BWF" 'Get bash 3[.]2')"
  d="$(step_line "$BWF" 'Test bootstrap-project[.]sh with bash 3[.]2')"
  [ -n "$a" ] && [ -n "$b" ] && [ -n "$c" ] && [ -n "$d" ] || die "a bash 3.2 step is missing ($a $b $c $d)"
  [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] && [ "$c" -lt "$d" ] || die "the bash 3.2 steps are out of order ($a $b $c $d)"
}

test_workflow_bash32_step_checks_for_bash_3_2_and_runs_the_tests_with_it() {
  # Runs the test step's actual script with a fake bash in RUNNER_TEMP/bash32
  # and a stub test file: 3.2 passes and runs the tests, 5.2 fails.
  local step script d v out rc
  step="$(b32_test_step)"
  [ -n "$step" ] || die "no test step for the bash 3.2 leg"
  script="$WORK/b32step.$RANDOM.sh"
  printf '%s\n' "$step" | wf_run_block >"$script"
  [ -s "$script" ] || die "empty run script"
  for v in 3.2.57 5.2.21; do
    d="$WORK/b32step.$v.$RANDOM"
    mkdir -p "$d/bootstrap" "$d/tmp/bash32"
    printf 'echo STUB TESTS RAN\n' >"$d/bootstrap/test-bootstrap-project.sh"
    cat >"$d/tmp/bash32/bash" <<'FB'
#!/bin/sh
case "$1" in
  --version) echo "GNU bash, version $FAKE_BASH_VERSION(1)-release"; exit 0 ;;
  -c) case "$2" in *BASH_VERSINFO*) echo "$FAKE_BASH_VERSION" | cut -d. -f1-2; exit 0 ;; esac ;;
esac
exec "$REAL_BASH" "$@"
FB
    chmod +x "$d/tmp/bash32/bash"
    set +e
    out="$(cd "$d" && RUNNER_TEMP="$d/tmp" REAL_BASH="$BASH" FAKE_BASH_VERSION="$v" \
      "$BASH" --noprofile --norc -eo pipefail "$script" 2>&1)"
    rc=$?
    set -e
    case "$v" in
      3.2.*)
        [ "$rc" -eq 0 ] || {
          printf '%s\n' "$out" >&2
          die "check failed on bash $v"
        }
        grep -qxF 'STUB TESTS RAN' <<<"$out" || {
          printf '%s\n' "$out" >&2
          die "tests not run on bash $v"
        }
        ;;
      *)
        [ "$rc" -ne 0 ] || {
          printf '%s\n' "$out" >&2
          die "check passed on bash $v"
        }
        grep -qF '::error::' <<<"$out" || {
          printf '%s\n' "$out" >&2
          die "no ::error:: on bash $v"
        }
        ! grep -qxF 'STUB TESTS RAN' <<<"$out" || die "tests ran on bash $v"
        ;;
    esac
  done
}

test_workflow_main_saves_the_bash32_cache_under_the_key_the_shards_restore() {
  local save restore get
  [ -f "$CACHEWF" ] || die "no .github/workflows/bash32-cache.yml"
  # Runs on pushes to main and by hand, nothing else.
  [ "$(awk '/^on:/ { p = 1; next } /^[^ #]/ { p = 0 } p' "$CACHEWF" | grep -vE '^[[:space:]]*(#|$)' | tr -d ' \n')" = 'push:branches:[main]workflow_dispatch:' ] ||
    die "bash32-cache.yml does not run on pushes to main and workflow_dispatch only"
  restore="$(wf_file_step "$CACHEWF" '^        uses: actions/cache/restore@v[0-9]+$')"
  save="$(wf_file_step "$CACHEWF" '^        uses: actions/cache/save@v[0-9]+$')"
  [ -n "$restore" ] || die "bash32-cache.yml restores nothing"
  [ -n "$save" ] || die "bash32-cache.yml saves nothing"
  # The same key and the same path as the shards (the cache version is made from the path).
  grep -qxF "          key: $BASH32_KEY" <<<"$save" || die "the save key is not $BASH32_KEY"
  grep -qxF "          key: $BASH32_KEY" <<<"$restore" || die "the restore key in bash32-cache.yml is not $BASH32_KEY"
  grep -qxF '          path: ${{ runner.temp }}/bash32' <<<"$save" || die "the saved path is not RUNNER_TEMP/bash32"
  grep -qxF '          path: ${{ runner.temp }}/bash32' <<<"$restore" || die "the restored path is not RUNNER_TEMP/bash32"
  # It builds only on a miss, and saves only what it built.
  grep -qxF "        id: cache" <<<"$restore" || die "the restore step has no id: cache"
  grep -qxF "        if: steps.cache.outputs.cache-hit != 'true'" <<<"$save" || die "the save is not only on a miss"
  get="$(wf_file_step "$CACHEWF" '^      - name: Get bash 3[.]2$')"
  grep -qE '^ +run: bash bootstrap/bash32[.]sh "[$]RUNNER_TEMP/bash32" *$' <<<"$get" ||
    die "bash32-cache.yml does not build with bootstrap/bash32.sh into RUNNER_TEMP/bash32"
  # The pinned hash in the key is the one the script checks.
  grep -qF "$BASH32_SHA256_PINNED" "$BASH32" || die "bash32.sh does not pin $BASH32_SHA256_PINNED"
  # As a plain assignment, so that it cannot be overridden under any
  # variable name (PBI-1.37; PBI-1.36 forbids any replacement of the hash).
  grep -qxF "SHA256=$BASH32_SHA256_PINNED" "$BASH32" || die "bash32.sh does not hold the line SHA256=$BASH32_SHA256_PINNED"
  # And only once: a later assignment from another variable would
  # override the pin while the literal line stays.
  [ "$(grep -c '^SHA256=' "$BASH32")" = 1 ] || die "bash32.sh assigns SHA256 more than once"
}

test_workflow_bash32_key_comes_from_an_image_step_not_the_env_context() {
  # ImageOS is inherited by the runner, not set by the workflow, so
  # ${{ env.ImageOS }} is empty; a step reads it in the shell instead.
  local f a b step
  for f in "$BWF" "$CACHEWF"; do
    [ -f "$f" ] || die "no $f"
    ! grep -qF 'env.ImageOS' "$f" || die "$f uses env.ImageOS"
    # shellcheck disable=SC2015 # die is meant to run when either check fails
    grep -qF 'steps.image.outputs.image' "$f" && grep -qF 'steps.image.outputs.gcc' "$f" || die "$f does not use the image step's outputs"
    a="$(step_line "$f" 'Identify the runner image')"
    b="$(grep -nE '^        uses: actions/cache/restore@' "$f" | head -n 1 | cut -d: -f1)"
    [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ] || die "$f: the image step does not come before the cache step"
    step="$(wf_file_step "$f" '^        id: image$')"
    grep -qE '^ +run: [|]' <<<"$step" || die "$f: the step with id: image has no run block"
  done
}

test_workflow_image_step_fails_without_imageos_or_gcc_and_writes_both_outputs() {
  local f step script fake d out rc
  for f in "$BWF" "$CACHEWF"; do
    step="$(wf_file_step "$f" '^        id: image$')"
    [ -n "$step" ] || die "$f has no step with id: image"
    script="$WORK/image.$RANDOM.sh"
    printf '%s\n' "$step" | wf_run_block >"$script"
    [ -s "$script" ] || die "$f: empty image run script"
    fake="$WORK/fakegcc.$RANDOM"
    mkdir -p "$fake"
    printf '#!/bin/sh\nif [ "$1" = -dumpfullversion ]; then printf "%%s\\n" "$FAKE_GCC"; fi\nexit 0\n' >"$fake/gcc"
    chmod +x "$fake/gcc"
    d="$WORK/image.d.$RANDOM"
    mkdir -p "$d"
    # ImageOS unset.
    : >"$d/out1"
    set +e
    out="$(cd "$d" && env -u ImageOS PATH="$fake:$PATH" FAKE_GCC=13.3.0 GITHUB_OUTPUT="$d/out1" "$BASH" --noprofile --norc -eo pipefail "$script" 2>&1)"
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || die "$f: the image step passed without ImageOS"
    grep -qF '::error::' <<<"$out" || die "$f: no ::error:: without ImageOS"
    # gcc prints nothing.
    : >"$d/out2"
    set +e
    out="$(cd "$d" && ImageOS=ubuntu24 PATH="$fake:$PATH" FAKE_GCC='' GITHUB_OUTPUT="$d/out2" "$BASH" --noprofile --norc -eo pipefail "$script" 2>&1)"
    rc=$?
    set -e
    [ "$rc" -ne 0 ] || die "$f: the image step passed with no gcc version"
    grep -qF '::error::' <<<"$out" || die "$f: no ::error:: without a gcc version"
    # Both set.
    : >"$d/out3"
    (cd "$d" && ImageOS=ubuntu24 PATH="$fake:$PATH" FAKE_GCC=13.3.0 GITHUB_OUTPUT="$d/out3" "$BASH" --noprofile --norc -eo pipefail "$script") >/dev/null 2>&1 ||
      die "$f: the image step failed with both set"
    grep -qxF 'image=ubuntu24' "$d/out3" || {
      cat "$d/out3" >&2
      die "$f: no image=ubuntu24 output"
    }
    grep -qxF 'gcc=13.3.0' "$d/out3" || {
      cat "$d/out3" >&2
      die "$f: no gcc=13.3.0 output"
    }
  done
}

# b32_fixture <dir> <bash version the fake build makes>: a fake curl and a
# tarball whose configure and make "build" a bash that reports the
# version, so bootstrap/bash32.sh runs in a second.
b32_fixture() {
  local d="$1" ver="$2"
  mkdir -p "$d/fake" "$d/src/bash-3.2.57" "$d/out"
  cat >"$d/src/bash-3.2.57/fakebash" <<FB
#!/bin/sh
case "\$1" in
  --version) echo "GNU bash, version $ver(1)-release" ;;
  -c) echo "$(printf '%s' "$ver" | cut -d. -f1-2)" ;;
esac
FB
  chmod +x "$d/src/bash-3.2.57/fakebash"
  cat >"$d/src/bash-3.2.57/configure" <<'CFG'
#!/bin/sh
echo "CC=$CC CFLAGS=$CFLAGS ARGS=$*" >>"$FAKE_CONFIGURE_LOG"
printf 'bash:\n\tcp fakebash bash\n' >Makefile
CFG
  chmod +x "$d/src/bash-3.2.57/configure"
  (cd "$d/src" && tar -czf "$d/fake.tar.gz" bash-3.2.57)
  # A fake curl: records the URL; fails for URLs containing FAKE_CURL_FAIL.
  cat >"$d/fake/curl" <<'CURL'
#!/bin/sh
for a in "$@"; do url="$a"; done
prev=
for a in "$@"; do if [ "$prev" = -o ]; then dest="$a"; fi; prev="$a"; done
echo "$url" >>"$FAKE_CURL_LOG"
# All its arguments, on one line, when the test asks for them.
[ -z "$FAKE_CURL_ARGS_LOG" ] || echo "$*" >>"$FAKE_CURL_ARGS_LOG"
if [ -n "$FAKE_CURL_FAIL" ]; then case "$url" in *"$FAKE_CURL_FAIL"*) exit 22 ;; esac; fi
cp "$FAKE_TARBALL" "$dest"
CURL
  chmod +x "$d/fake/curl"
}

# b32_run <dir> <hash-mode> [VAR=value...]: runs bootstrap/bash32.sh into
# <dir>/out/bash32 with the fakes first on PATH. hash-mode is "fake" (a
# fake sha256sum and shasum, first on PATH, report the pinned hash for the
# download, so the fake tarball passes the script's own check) or
# "pinned" (the real hashers: the fake tarball is not the pinned file) or
# "failing" (fake hashers that fail with a message of their own).
# The script has no way to be told another hash (PBI-1.36), so the tests
# fake the hasher, as they fake curl. Sets rc and out.
b32_run() {
  local d="$1" mode="$2" h
  shift 2
  set +e
  if [ "$mode" = fake ] || [ "$mode" = failing ]; then
    mkdir -p "$d/fakehash"
    for h in sha256sum shasum; do
      if [ "$mode" = failing ]; then
        printf '#!/bin/sh\necho "%s: the hasher itself failed" >&2\nexit 1\n' "$h" >"$d/fakehash/$h"
      else
        # Prints "<pinned hash>  <last argument>", as both tools do.
        printf '#!/bin/sh
for a in "$@"; do f="$a"; done
printf "%%s  %%s\\n" "%s" "$f"
' "$BASH32_SHA256_PINNED" >"$d/fakehash/$h"
      fi
      chmod +x "$d/fakehash/$h"
    done
    out="$(cd "$d" && env PATH="$d/fakehash:$d/fake:$PATH" FAKE_TARBALL="$d/fake.tar.gz" FAKE_CURL_LOG="$d/curl.log" \
      FAKE_CONFIGURE_LOG="$d/configure.log" "$@" "$BASH" "$BASH32" "$d/out/bash32" 2>&1)"
  else
    out="$(cd "$d" && env PATH="$d/fake:$PATH" FAKE_TARBALL="$d/fake.tar.gz" FAKE_CURL_LOG="$d/curl.log" \
      FAKE_CONFIGURE_LOG="$d/configure.log" "$@" "$BASH" "$BASH32" "$d/out/bash32" 2>&1)"
  fi
  rc=$?
  set -e
}

cksum_sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

test_bash32_script_builds_and_installs_a_bash_that_reports_3_2() {
  local d="$WORK/b32.ok" out rc
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 3.2.57
  b32_run "$d" fake FAKE_CURL_FAIL=
  [ "$rc" -eq 0 ] || {
    printf '%s\n' "$out" >&2
    die "failed with a bash 3.2 build"
  }
  [ -x "$d/out/bash32/bash" ] || die "no bash installed in the folder"
  [ "$("$d/out/bash32/bash" -c x)" = 3.2 ] || die "the installed bash is not the built one"
  grep -qF -- '--without-bash-malloc' "$d/configure.log" || {
    cat "$d/configure.log" >&2
    die "configure without --without-bash-malloc"
  }
  grep -qF -- '-std=gnu89' "$d/configure.log" || {
    cat "$d/configure.log" >&2
    die "configure without -std=gnu89"
  }
  # In the compiler command itself, not only CFLAGS: bash's build tools
  # (support/bashversion.c) are compiled with CC_FOR_BUILD and no CFLAGS,
  # and fail under the default C standard of gcc 15 (seen on ubuntu-26.04,
  # run 41729021082).
  grep -qE '(^|[[:space:]])CC=gcc -std=gnu89([[:space:]]|$)' "$d/configure.log" || {
    cat "$d/configure.log" >&2
    die "configure without CC=\"gcc -std=gnu89\""
  }
  [ "$(head -n 1 "$d/curl.log")" = 'https://ftp.gnu.org/gnu/bash/bash-3.2.57.tar.gz' ] ||
    die "the first download is not from ftp.gnu.org: $(head -n 1 "$d/curl.log")"
}

test_bash32_script_uses_the_mirror_when_the_first_server_fails() {
  local d="$WORK/b32.mirror" out rc
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 3.2.57
  b32_run "$d" fake FAKE_CURL_FAIL=ftp.gnu.org
  [ "$rc" -eq 0 ] || {
    printf '%s\n' "$out" >&2
    die "failed although the mirror works"
  }
  [ -x "$d/out/bash32/bash" ] || die "no bash installed"
  grep -qxF 'https://ftpmirror.gnu.org/gnu/bash/bash-3.2.57.tar.gz' "$d/curl.log" || {
    cat "$d/curl.log" >&2
    die "the mirror was not tried"
  }
}

test_bash32_script_names_the_download_when_neither_server_answers() {
  local d="$WORK/b32.nodl" out rc err
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 3.2.57
  b32_run "$d" fake FAKE_CURL_FAIL=gnu.org
  [ "$rc" -ne 0 ] || die "passed with no download"
  err="$(grep -F '::error::' <<<"$out" || true)"
  grep -qi 'download' <<<"$err" || {
    printf '%s\n' "$out" >&2
    die "no ::error:: line naming the download"
  }
  [ ! -e "$d/out/bash32/bash" ] || die "a bash was left in the folder"
  [ ! -e "$d/configure.log" ] || die "a build ran without a download"
}

test_bash32_script_refuses_a_file_with_another_hash_and_leaves_no_bash() {
  local d="$WORK/b32.hash" out rc err
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 3.2.57
  # No hash override: the fake file is not the pinned one.
  b32_run "$d" pinned FAKE_CURL_FAIL=
  [ "$rc" -ne 0 ] || die "accepted a file with another hash"
  err="$(grep -F '::error::' <<<"$out" || true)"
  grep -q 'SHA-256' <<<"$err" || {
    printf '%s\n' "$out" >&2
    die "no ::error:: line naming the hash"
  }
  [ ! -e "$d/out/bash32/bash" ] || die "a bash was left in the folder"
  [ ! -e "$d/configure.log" ] || die "the refused file was built"
}

test_bash32_script_takes_no_hash_from_the_environment() {
  # PBI-1.36: no environment variable replaces the pinned hash. With
  # BASH32_SHA256 set to the fake tarball's real hash (the old test
  # hook), the file is still refused and nothing is built; and neither
  # the script nor a workflow names that variable.
  local d="$WORK/b32.env" out rc err hash f
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 3.2.57
  hash="$(cd "$d" && cksum_sha256 fake.tar.gz)"
  [ "$hash" != "$BASH32_SHA256_PINNED" ] || die "the fake tarball has the pinned hash"
  b32_run "$d" pinned FAKE_CURL_FAIL= BASH32_SHA256="$hash"
  [ "$rc" -ne 0 ] || die "BASH32_SHA256 replaced the pinned hash: the fake file was accepted"
  err="$(grep -F '::error::' <<<"$out" || true)"
  grep -qF "$BASH32_SHA256_PINNED" <<<"$err" || {
    printf '%s\n' "$out" >&2
    die "the refusal does not name the pinned hash"
  }
  [ ! -e "$d/out/bash32/bash" ] || die "a bash was left in the folder"
  [ ! -e "$d/configure.log" ] || die "the refused file was built"
  for f in "$BASH32" "$BWF" "$CACHEWF"; do
    # A missing file is an error of grep, which the ! below would take for
    # "does not name it" (PBI-1.37, #349 N4).
    [ -f "$f" ] || die "no $f"
    ! grep -nF 'BASH32_SHA256' "$f" >&2 || die "$f names BASH32_SHA256"
  done
}

test_bash32_script_says_which_hasher_failed() {
  # PBI-1.37 (#349 N3): a hasher that fails stops the script with an
  # ::error:: line that names it, like every other failure, not silently.
  local d="$WORK/b32.hasher" out rc err
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 3.2.57
  b32_run "$d" failing FAKE_CURL_FAIL=
  [ "$rc" -eq 1 ] || {
    printf '%s\n' "$out" >&2
    die "exit $rc with a failing hasher, not 1"
  }
  err="$(grep -F '::error::' <<<"$out" || true)"
  # Both fakes fail and sha256sum is the one the script uses where it
  # exists, so the line must name sha256sum, and not shasum.
  grep -qE '^::error::sha256sum failed on the downloaded' <<<"$err" || {
    printf '%s\n' "$out" >&2
    die "no ::error:: line saying that sha256sum failed"
  }
  ! grep -qF 'shasum failed' <<<"$err" || die "the ::error:: line names shasum, which was not the hasher in use"
  [ ! -e "$d/out/bash32/bash" ] || die "a bash was left in the folder"
}

test_bash32_script_fails_when_the_built_bash_is_not_3_2() {
  local d="$WORK/b32.v52" out rc err
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 5.2.21
  b32_run "$d" fake FAKE_CURL_FAIL=
  [ "$rc" -ne 0 ] || die "passed with a bash 5.2 build"
  err="$(grep -F '::error::' <<<"$out" || true)"
  grep -q '5[.]2' <<<"$err" || {
    printf '%s\n' "$out" >&2
    die "no ::error:: line naming the version"
  }
  [ ! -e "$d/out/bash32/bash" ] || die "a bash 5.2 was left in the folder"
}

test_bash32_script_fails_naming_the_build_when_configure_fails() {
  local d="$WORK/b32.build" out rc err
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 3.2.57
  printf '#!/bin/sh\nexit 1\n' >"$d/src/bash-3.2.57/configure"
  (cd "$d/src" && tar -czf "$d/fake.tar.gz" bash-3.2.57)
  b32_run "$d" fake FAKE_CURL_FAIL=
  [ "$rc" -ne 0 ] || die "passed although configure failed"
  err="$(grep -F '::error::' <<<"$out" || true)"
  grep -qi 'build' <<<"$err" || {
    printf '%s\n' "$out" >&2
    die "no ::error:: line naming the build"
  }
  [ ! -e "$d/out/bash32/bash" ] || die "a bash was left in the folder"
}

test_bash32_script_limits_the_time_of_each_download() {
  # PBI-1.36: a stalled download cannot hold a shard. Every curl call has
  # --max-time, a whole number of seconds from 30 to 600, next to its
  # --connect-timeout; checked on both servers' calls.
  local d="$WORK/b32.maxtime" out rc line n calls=0
  [ -f "$BASH32" ] || die "no bootstrap/bash32.sh"
  b32_fixture "$d" 3.2.57
  b32_run "$d" fake FAKE_CURL_FAIL=ftp.gnu.org FAKE_CURL_ARGS_LOG="$d/curl-args.log"
  [ "$rc" -eq 0 ] || {
    printf '%s\n' "$out" >&2
    die "failed although the mirror works"
  }
  [ -s "$d/curl-args.log" ] || die "curl was not called"
  while IFS= read -r line; do
    calls=$((calls + 1))
    n="$(printf '%s\n' "$line" | sed -nE 's/(^|.* )--max-time ([^ ]+)( .*|$)/\2/p')"
    [ -n "$n" ] || die "a download has no --max-time: curl $line"
    case "$n" in "" | *[!0-9]*) die "--max-time is not a whole number of seconds: $n" ;; esac
    [ "$n" -ge 30 ] && [ "$n" -le 600 ] || die "--max-time $n is not from 30 to 600 seconds"
    case " $line " in *" --connect-timeout "*) ;; *) die "a download has no --connect-timeout: curl $line" ;; esac
  done <"$d/curl-args.log"
  [ "$calls" -eq 2 ] || {
    cat "$d/curl-args.log" >&2
    die "want 2 downloads (the first server fails, then the mirror), got $calls"
  }
}

# timeout_of <text> <indent>: the value of the timeout-minutes: line at
# exactly that indent in the text (a job's or a step's own), or nothing.
timeout_of() {
  printf '%s\n' "$1" | sed -nE "s/^$2timeout-minutes: ([^ #]+)[[:space:]]*(#.*)?\$/\1/p" | head -n 1
}

test_workflow_getting_bash_3_2_and_its_jobs_have_time_limits() {
  # PBI-1.36: GitHub's default job limit is 6 hours. "Get bash 3.2" has a
  # limit of its own (at most 30 min: a download and a build take about
  # 2), and so do the jobs that run it (at most 60 min, above the step's),
  # in both workflows.
  local f job step s j
  for f in "$BWF" "$CACHEWF"; do
    [ -f "$f" ] || die "no $f"
    step="$(wf_file_step "$f" '^      - name: Get bash 3[.]2$')"
    [ -n "$step" ] || die "$f: no step named Get bash 3.2"
    s="$(timeout_of "$step" '        ')"
    [ -n "$s" ] || die "$f: Get bash 3.2 has no timeout-minutes"
    case "$s" in *[!0-9]*) die "$f: Get bash 3.2 timeout-minutes is not a whole number: $s" ;; esac
    [ "$s" -ge 1 ] && [ "$s" -le 30 ] || die "$f: Get bash 3.2 timeout-minutes $s is not from 1 to 30"
    if [ "$f" = "$BWF" ]; then
      job="$(wf_job "$(matrix_job)")"
    else
      job="$(awk '/^[^ #]/ { injobs = ($0 ~ /^jobs:/); inj = 0; next }
        injobs && /^  [A-Za-z0-9_-]+:/ { inj = ($0 ~ /^  bash32-cache:[[:space:]]*$/) } inj { print }' "$f")"
    fi
    [ -n "$job" ] || die "$f: the job that gets bash 3.2 is not found"
    j="$(timeout_of "$job" '    ')"
    [ -n "$j" ] || die "$f: the job that gets bash 3.2 has no timeout-minutes"
    case "$j" in *[!0-9]*) die "$f: the job's timeout-minutes is not a whole number: $j" ;; esac
    [ "$j" -gt "$s" ] && [ "$j" -le 60 ] || die "$f: the job's timeout-minutes $j is not above the step's $s and at most 60"
  done
}

test_real_build_does_not_ship_the_bootstrap_project_tests() {
  # The harness and its stub gh are template-only: bootstrap/ is not in
  # the manifest, and no test file of the script ships next to it.
  local out="$WORK/real.$RANDOM"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -z "$(cd "$out" && find . -name 'test-bootstrap-project*')" ] || die "the script's tests shipped"
  ! grep -vE '^[[:space:]]*(#|$)' "$REPO/bootstrap/manifest.txt" | grep -E '^bootstrap(/|$)' >/dev/null ||
    die "bootstrap/ is listed in the manifest"
}

test_real_build_does_not_ship_the_e2e_checker() {
  # bootstrap/e2e-check.sh is template-only (spec: "A template-only
  # bootstrap/e2e-check.sh"): not in the manifest, and not in the output.
  local out="$WORK/real.$RANDOM"
  [ -f "$HERE/e2e-check.sh" ] || die "no bootstrap/e2e-check.sh"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -z "$(cd "$out" && find . -name '*e2e-check*')" ] || die "the end-to-end checker or its tests shipped"
  ! grep -vE '^[[:space:]]*(#|$)' "$REPO/bootstrap/manifest.txt" | grep -E '(^|/)(test-)?e2e-check\.sh$' >/dev/null ||
    die "the end-to-end checker is listed in the manifest"
}

test_real_build_ships_the_require_test_change_script() {
  # The shared check ships byte for byte, through the manifest. The
  # tools/ folder that holds its tests does not.
  local out="$WORK/real.$RANDOM" f=".github/scripts/require-test-change.sh"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -f "$out/$f" ] || die "$f not shipped"
  cmp -s "$REPO/$f" "$out/$f" || die "$f shipped altered"
  [ ! -e "$out/tools" ] || die "tools/ shipped"
}

test_real_build_ships_every_script_a_project_ci_runs() {
  # A project's CI (the stub ci.yml, then its pack's) runs scripts from
  # .github/scripts/; each one ships byte for byte and executable, through
  # the manifest. The Rules edition check is named on its own as well, so
  # this does not pass because no ci.yml names it.
  local out="$WORK/real.$RANDOM" f n=0
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  while IFS= read -r f; do
    n=$((n + 1))
    [ -f "$out/$f" ] || die "$f is run by a project's CI but not shipped (bootstrap/manifest.txt)"
    [ -x "$out/$f" ] || die "$f shipped without its executable bit"
    cmp -s "$REPO/$f" "$out/$f" || die "$f shipped altered"
  done < <({
    echo .github/scripts/check-rules-edition.sh
    grep -ohE '\.github/scripts/[A-Za-z0-9._-]+' "$REPO/bootstrap/stubs/.github/workflows/ci.yml" "$REPO"/languages/*/ci.yml
  } | LC_ALL=C sort -u)
  [ "$n" -ge 2 ] || die "found only $n scripts; the parser is broken"
  grep -qxF .github/scripts/check-rules-edition.sh "$REPO/bootstrap/manifest.txt" ||
    die "bootstrap/manifest.txt does not list .github/scripts/check-rules-edition.sh by name"
}

# ---------- bootstrap-project.sh (shipped as a stub) ----------
# The source is bootstrap/stubs/bootstrap-project.sh; stubs mirror the
# output, so it ships at the bootstrapper root, where packs are under
# languages/.

PROJECT_SCRIPT="$HERE/stubs/bootstrap-project.sh"

test_build_preserves_the_executable_bit_of_a_stub() {
  local fx out
  fx="$(make_fixture)"
  out="$WORK/out.$RANDOM"
  printf '#!/usr/bin/env bash\necho hi\n' >"$fx/bootstrap/stubs/run.sh"
  chmod 755 "$fx/bootstrap/stubs/run.sh"
  build_ok "$fx" "$out" v1.2.3 "$SHA"
  [ -x "$out/run.sh" ] || die "build dropped the executable bit of a stub"
}

test_real_build_ships_the_project_script_stamped() {
  local out="$WORK/real.$RANDOM" f
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  f="$out/bootstrap-project.sh"
  grep -qxF "SCRIPT_VERSION='v2.1.0'" "$f" || die "shipped script lacks the version stamp"
  grep -qxF "SCRIPT_COMMIT='$SHA'" "$f" || die "shipped script lacks the commit stamp"
  ! grep -qF '{{TEMPLATE_' "$f" || die "placeholder left in the shipped script"
  [ -x "$f" ] || die "shipped script is not executable after stamping"
  ! grep -q $'\r' "$f" || die "shipped script has CR line endings"
}

test_real_build_project_script_reports_its_stamp_with_version() {
  # --version prints the stamped version and commit, exits 0, and calls
  # no gh (BOOTSTRAP_GH is a stand-in that logs every call).
  local out="$WORK/real.$RANDOM" f got rc=0 gh="$WORK/gh.$RANDOM"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  f="$out/bootstrap-project.sh"
  printf '#!/usr/bin/env bash\necho "$*" >>"%s.log"\n' "$gh" >"$gh"
  chmod +x "$gh"
  got="$(BOOTSTRAP_GH="$gh" bash "$f" --version </dev/null)" || rc=$?
  [ "$rc" -eq 0 ] || die "--version: exit $rc, want 0"
  [ "$got" = "bootstrap-project.sh v2.1.0, built from factoincognito/ai-project-template-v2@$SHA" ] ||
    die "--version printed: $got"
  [ ! -e "$gh.log" ] || {
    cat "$gh.log" >&2
    die "--version called gh"
  }
}

test_project_script_holds_only_the_two_placeholder_assignments() {
  # The build fails on any {{TEMPLATE_ left in the output, and stamps
  # every one in this file. So the two assignments are the only place
  # the placeholders may appear: later code compares against
  # SCRIPT_VERSION, never against a literal placeholder.
  local f="$PROJECT_SCRIPT"
  [ -f "$f" ] || die "no $f"
  grep -qxF "SCRIPT_VERSION='{{TEMPLATE_VERSION}}'" "$f" || die "no SCRIPT_VERSION placeholder assignment"
  grep -qxF "SCRIPT_COMMIT='{{TEMPLATE_COMMIT}}'" "$f" || die "no SCRIPT_COMMIT placeholder assignment"
  [ "$(grep -oF '{{TEMPLATE_' "$f" | wc -l | tr -d ' ')" -eq 2 ] ||
    {
      grep -nF '{{TEMPLATE_' "$f" >&2
      die "placeholder outside the two assignments"
    }
}

test_unstamped_project_script_still_lays_out() {
  # In the template the script is never stamped (tools/layout-pack.sh
  # and packs.yml run it from bootstrap/stubs/), so the placeholder
  # values must not break it.
  local a="$WORK/unstamped.$RANDOM" b="$WORK/wrapper.$RANDOM"
  grep -qF '{{TEMPLATE_VERSION}}' "$PROJECT_SCRIPT" || die "the stub is not unstamped; this test checks nothing"
  PACKS_DIR="$REPO/languages" bash "$PROJECT_SCRIPT" layout-pack node "$a" >/dev/null ||
    die "unstamped script layout-pack failed"
  (
    unset PACKS_DIR
    bash "$REPO/tools/layout-pack.sh" node "$b"
  ) >/dev/null || die "wrapper failed"
  diff -r "$a" "$b" >&2 || die "unstamped script and wrapper lay out different trees"
}

test_project_script_is_committed_executable_and_lf() {
  # .gitattributes cannot set the mode, so the index must hold 100755,
  # and the eol attribute must be lf.
  local mode eol
  git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "needs a git checkout"
  mode="$(git -C "$REPO" ls-files -s -- bootstrap/stubs/bootstrap-project.sh | cut -d' ' -f1)"
  [ "$mode" = 100755 ] || die "bootstrap/stubs/bootstrap-project.sh has mode '$mode' in the index, want 100755"
  eol="$(git -C "$REPO" check-attr eol -- bootstrap/stubs/bootstrap-project.sh | sed 's/.*: //')"
  [ "$eol" = lf ] || die "eol attribute is '$eol', want lf"
}

test_real_build_ships_the_project_script_at_the_root() {
  local out="$WORK/real.$RANDOM" f="bootstrap-project.sh"
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -f "$out/$f" ] || die "$f not shipped at the root"
  [ -x "$out/$f" ] || die "$f shipped without the executable bit"
  ! grep -q $'\r' "$out/$f" || die "$f has CR line endings"
  head -n1 "$out/$f" | grep -xF '#!/usr/bin/env bash' >/dev/null || die "$f has no bash shebang"
}

test_shipped_project_script_lays_out_from_its_own_languages_dir() {
  # At the bootstrapper root the script finds the packs in languages/
  # with no PACKS_DIR, and lays out what the template's wrapper does.
  local out="$WORK/real.$RANDOM" p a b
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  for p in node web python react-native csharp; do
    a="$WORK/shipped.$p.$RANDOM"
    b="$WORK/wrapper.$p.$RANDOM"
    (
      unset PACKS_DIR
      cd "$WORK" && bash "$out/bootstrap-project.sh" layout-pack "$p" "$a"
    ) >/dev/null ||
      die "shipped script layout-pack $p failed"
    (
      unset PACKS_DIR
      bash "$REPO/tools/layout-pack.sh" "$p" "$b"
    ) >/dev/null || die "wrapper $p failed"
    diff -r "$a" "$b" >&2 || die "$p: shipped script and wrapper lay out different trees"
  done
}

# packs_of <script>: the packs a script's own PACKS line lists, one per
# line. The line is the only one that starts with PACKS= and has the
# list in double quotes, in both scripts the guard below reads. The
# caller reads it into a variable first, so a refusal here (exit 1) stops
# the test.
packs_of() {
  local line
  [ "$(grep -c '^PACKS="[a-z -]*"$' "$1")" -eq 1 ] || {
    echo "$1 has not exactly one PACKS=\"...\" line" >&2
    return 1
  }
  line="$(grep '^PACKS="[a-z -]*"$' "$1")"
  line="${line#PACKS=\"}"
  line="${line%\"}"
  # shellcheck disable=SC2086 # one pack name per word
  printf '%s\n' $line
}

test_every_language_pack_folder_is_in_packs_of_the_setup_and_of_the_e2e_checker() {
  # PBI-1.23 part 2: a pack added to languages/ and left out of the PACKS
  # of one of the two scripts is not offered by the setup (and its section
  # of docs/DEV_INFRASTRUCTURE.md is not removed), or is not checked by the
  # end-to-end checker. This guard fails for the next pack too, until both
  # lists name it.
  local d name n=0 script list
  for script in "$PROJECT_SCRIPT" "$HERE/e2e-check.sh"; do
    list="$(packs_of "$script")"
    n=0
    for d in "$REPO"/languages/*/; do
      name="$(basename "$d")"
      n=$((n + 1))
      grep -qxF -- "$name" <<<"$list" || die "the pack folder languages/$name is not in PACKS of ${script#"$REPO/"}"
    done
    [ "$n" -ge 5 ] || die "found only $n pack folders in languages/ (the guard is broken)"
    # The reverse: a name in PACKS that has no folder.
    for name in $list; do
      [ -d "$REPO/languages/$name" ] || die "PACKS of ${script#"$REPO/"} names $name, which has no folder in languages/"
    done
  done
}

test_the_pack_list_reader_of_the_guard_lists_the_packs_and_refuses_no_line_or_two() {
  # The guard above is only as good as its reader: it lists what a PACKS
  # line holds, and refuses a file with no such line or with two.
  local d="$WORK/guard" got
  mkdir -p "$d"
  printf '%s\n' 'PACKS="a b-c d"' 'PACKS_DIR="x y"' >"$d/one"
  got="$(packs_of "$d/one" | tr '\n' ' ')"
  [ "$got" = "a b-c d " ] || die "the reader listed '$got', want 'a b-c d '"
  printf '%s\n' 'echo no list here' >"$d/none"
  ! packs_of "$d/none" >/dev/null 2>&1 || die "the reader accepted a file with no PACKS line"
  printf '%s\n' 'PACKS="a b"' 'PACKS="c d"' >"$d/two"
  ! packs_of "$d/two" >/dev/null 2>&1 || die "the reader accepted a file with two PACKS lines"
}

test_shipped_project_script_ignores_the_users_cdpath() {
  # The script finds itself with cd. A CDPATH in the user's environment
  # must not change where it looks (a decoy folder of the same name) or
  # make cd print the folder into the captured path, when it is called
  # by a relative path.
  local out="$WORK/real.$RANDOM" parent name decoy a b
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  parent="$(dirname "$out")"
  name="$(basename "$out")"
  decoy="$WORK/decoy.$RANDOM"
  mkdir -p "$decoy/$name"
  b="$WORK/wrapper.$RANDOM"
  (
    unset PACKS_DIR
    bash "$REPO/tools/layout-pack.sh" node "$b"
  ) >/dev/null || die "wrapper failed"
  # CDPATH holding the script's own parent: cd would print the folder.
  a="$WORK/cdp1.$RANDOM"
  (
    unset PACKS_DIR
    cd "$parent" && CDPATH="$parent" bash "$name/bootstrap-project.sh" layout-pack node "$a"
  ) \
    >/dev/null || die "layout-pack failed with CDPATH set to the script's parent"
  diff -r "$a" "$b" >&2 || die "CDPATH (script's parent) changed the layout"
  # CDPATH holding a decoy folder with the same name: cd would go there.
  a="$WORK/cdp2.$RANDOM"
  (
    unset PACKS_DIR
    cd "$parent" && CDPATH="$decoy" bash "$name/bootstrap-project.sh" layout-pack node "$a"
  ) \
    >/dev/null || die "layout-pack failed with CDPATH set to a decoy"
  diff -r "$a" "$b" >&2 || die "CDPATH (decoy) changed the layout"
}

test_project_script_avoids_listed_bash4_constructs() {
  assert_no_listed_bash4_constructs "$PROJECT_SCRIPT"
}

# The Rules edition check ships too, and may run on a Mac's bash 3.2.
test_rules_edition_check_avoids_listed_bash4_constructs() {
  assert_no_listed_bash4_constructs "$REPO/.github/scripts/check-rules-edition.sh"
}

# assert_no_listed_bash4_constructs <file>
assert_no_listed_bash4_constructs() {
  # A partial static scan, not a proof of bash 3.2 compatibility (macOS
  # /bin/bash is 3.2). It refuses the bash 4+ constructs listed below in
  # every line that is not a full-line comment, plus `bash -n`. Anything
  # not listed passes; a real run on bash 3.2 comes with the OS matrix.
  # Each pattern comes with a sample it must match, so a broken pattern
  # fails the test instead of passing.
  local f="$1" code="$WORK/code.$RANDOM" i
  local pats=() samples=()
  [ -f "$f" ] || die "no $f"
  bash -n "$f" || die "syntax error in $f"
  pats+=('(declare|local|typeset|readonly)[[:space:]]+-[a-zA-Z]*[Anlu]')
  samples+=('local -A map')
  pats+=('(declare|typeset)[[:space:]]+-[a-zA-Z]*g')
  samples+=('declare -g x=1')
  pats+=('\[\[?[[:space:]]+(!+[[:space:]]+)?-[vR][[:space:]]')
  samples+=('[ -v x ] && :')
  pats+=('\{[A-Za-z_][A-Za-z0-9_]*\}[<>]')
  samples+=('exec {fd}>/dev/null')
  pats+=('BASHPID|BASH_COMPAT|BASH_LOADABLES_PATH|READLINE_|COPROC|SRANDOM')
  samples+=('echo "$BASHPID"')
  pats+=('%-?[0-9]*\([^)]*\)T')
  samples+=("printf '%(%F)T' -1")
  pats+=('(declare|typeset|local)[[:space:]]+-[a-zA-Z]*I')
  samples+=('local -I x')
  pats+=('shopt[[:space:]]+-s[[:space:]]+(checkjobs|direxpand|globasciiranges|inherit_errexit|localvar_inherit|assoc_expand_once)')
  samples+=('shopt -s inherit_errexit')
  pats+=('\$\{[A-Za-z_][A-Za-z0-9_]*:[0-9]+:-[0-9]+\}')
  samples+=('y="${x:2:-1}"')
  pats+=('read[[:space:]]+(-[a-zA-Z]+[[:space:]]+)*-[a-zA-Z]*N[[:space:]]')
  samples+=('read -N 3 x')
  pats+=('\$\{[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?(,,?|\^\^?)')
  samples+=('y="${x,,}"')
  pats+=('\$\{[A-Za-z_][A-Za-z0-9_]*@[QEPAaKkUuL]\}')
  samples+=('y="${x@Q}"')
  pats+=('(^|[^A-Za-z0-9_])(mapfile|readarray|coproc)([^A-Za-z0-9_]|$)')
  samples+=('mapfile -t lines')
  pats+=('&>>')
  samples+=('cmd &>>log')
  pats+=('\|&')
  samples+=('cmd |& tee log')
  pats+=(';;&|;&$|;&[[:space:]]')
  samples+=('a) x ;;&')
  pats+=('shopt[[:space:]]+-s[[:space:]]+(globstar|lastpipe|autocd)')
  samples+=('shopt -s globstar')
  pats+=('wait[[:space:]]+-n')
  samples+=('wait -n')
  pats+=('read[[:space:]]+(-[a-zA-Z]+[[:space:]]+)*-[a-zA-Z]*i')
  samples+=('read -e -i default x')
  pats+=('\$\{[A-Za-z_][A-Za-z0-9_]*\[-[0-9]+\]\}')
  samples+=('y="${a[-1]}"')
  pats+=('EPOCHSECONDS|EPOCHREALTIME|BASH_ARGV0')
  samples+=('t=$EPOCHSECONDS')
  pats+=('\{[0-9]+\.\.[0-9]+\.\.[0-9]+\}')
  samples+=('for i in {1..9..2}')
  grep -nvE '^[[:space:]]*#' "$f" >"$code" || true
  [ "$(wc -l <"$code")" -ge 20 ] || die "found almost no code lines; the filter is broken"
  for i in "${!pats[@]}"; do
    grep -qE -- "${pats[$i]}" <<<"${samples[$i]}" ||
      die "pattern ${pats[$i]} misses its sample: ${samples[$i]}"
    ! grep -E -- "${pats[$i]}" "$code" >&2 || die "bash 4+ construct (${pats[$i]}) in $f"
  done
}

# A pipe that ends in grep -q fails at random under pipefail: grep -q
# exits at the first match, the command writing into the pipe can then
# die of SIGPIPE, and pipefail reports that as the result of the pipe
# although the text matched (seen once in four runs of this file on a
# loaded machine, 2026-10-26). Give grep -q a here-string or a file
# instead, or drop -q and send grep's output to /dev/null: then grep
# reads all of its input and the writer finishes.
test_no_grep_q_at_the_end_of_a_pipe() {
  local f g=grep code="$WORK/code.$RANDOM" big="$WORK/big.$RANDOM" s hits=""
  local pat='(^|[^|])\|[[:space:]]*grep[[:space:]]+(-[A-Za-z]+[[:space:]]+)*(-[A-Za-z]*q|--quiet|--silent)'
  # The pattern catches every form and leaves the safe ones alone.
  for s in "x | $g -q y" "x |$g -qxF y" "x | $g -F -vq y" "! x | $g --quiet y"; do
    grep -qE -- "$pat" <<<"$s" || die "the pattern misses: $s"
  done
  for s in "x || $g -q y" "$g -q y <<<\"\$x\"" "x | $g -xF y >/dev/null" "$g -q y file"; do
    ! grep -qE -- "$pat" <<<"$s" || die "the pattern flags the safe form: $s"
  done
  # The /dev/null form is safe only if grep then reads all of its input.
  awk 'BEGIN { print "match"; for (i = 0; i < 200000; i++) print "filler line" }' >"$big"
  cat "$big" | grep -xF match >/dev/null ||
    die "with its output to /dev/null, grep stopped reading at the first match: the /dev/null form is not safe"
  for f in bootstrap/test.sh bootstrap/test-bootstrap-project.sh bootstrap/test-e2e-check.sh \
    tools/test-layout-pack.sh bootstrap/check-shards.sh bootstrap/e2e-check.sh \
    tools/test-require-test-change.sh tools/check-status.sh tools/test-check-status.sh \
    .github/scripts/check-rules-edition.sh tools/test-check-rules-edition.sh; do
    [ -f "$REPO/$f" ] || die "no $f"
    grep -q 'pipefail' "$REPO/$f" || die "$f no longer sets pipefail; update this test"
    grep -nvE '^[[:space:]]*#' "$REPO/$f" >"$code" || true
    if grep -E -- "$pat" "$code" | sed "s|^|$f:|" >&2; then hits="$hits $f"; fi
  done
  [ -z "$hits" ] || die "grep -q at the end of a pipe in:$hits (lines above)"
}

test_real_build_points_to_the_rules_not_to_rule_files_that_no_longer_ship() {
  # What ships points to the Rules edition (rules/, RULES.md, the
  # Processes by number), never to the template's rule files that stopped
  # shipping or to sections of the old CLAUDE.md.
  local out="$WORK/real.$RANDOM" hits f
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  hits="$(cd "$out" && grep -rnE 'memory/roles\.md|memory/standards\.md|CROG_ONBOARDING\.md|ROUTINES\.md|0001-rebuild-workflow|\.\.wrap|Change execution model|session-start routine|"Session end"' . |
    sed 's|^\./||' | grep -v '^rules/' || true)"
  [ -z "$hits" ] || {
    printf '%s\n' "$hits" >&2
    die "these shipped lines point to rule files or CLAUDE.md sections that no longer ship"
  }
  # The shipped CLAUDE.md is the slim entry point and has no sections, so
  # any pointer to a section of it is stale, whatever the section's name:
  # a quoted name after it, a "Heading: text" name after it, a "... routine"
  # or "... section" of it, or a section said to be in it.
  local sect='CLAUDE\.md`?[,:]? +"|CLAUDE\.md`?, +[A-Z][^,.)`]*:|CLAUDE\.md`?(.s)? +[A-Za-z-]+ (routine|section)|sections? [^.]*(of|in) `?CLAUDE\.md'
  # The pattern catches every form and leaves plain mentions alone.
  for f in '(see `CLAUDE.md`, "Review process")' '(see `CLAUDE.md`, Both agents: test first)' \
    'in `CLAUDE.md`: "Session end"' '(see `CLAUDE.md` session-start routine)' 'the PIN section of `CLAUDE.md`'; do
    grep -qE -- "$sect" <<<"$f" || die "the section pattern misses: $f"
  done
  for f in '`CLAUDE.md`, `RULES.md` and the Rules in `rules/`' '(the file `CLAUDE.md`, which points to the Rules' \
    '`CLAUDE.md` loads from the repo.' 'The file CLAUDE.md in the project tells Claude the rest.'; do
    ! grep -qE -- "$sect" <<<"$f" || die "the section pattern flags a plain mention: $f"
  done
  hits="$(cd "$out" && grep -rnE -- "$sect" . | sed 's|^\./||' | grep -v '^rules/' || true)"
  [ -z "$hits" ] || {
    printf '%s\n' "$hits" >&2
    die "these shipped lines point to a section of CLAUDE.md, which has none"
  }
  for f in README.md memory/context.md memory/decisions.md docs/NEXT_SESSION.md docs/DEV_INFRASTRUCTURE.md; do
    grep -qE '`rules/|`RULES\.md`|Process P-[0-9]+' "$out/$f" || die "$f does not point to the Rules"
  done
  # DEV_INFRASTRUCTURE.md, Part 1: the rules are Process P-11's, cited by
  # number; Part 2 (the packs' how-to) keeps no rule of its own.
  sed '/^## Part 2/,$d' "$out/docs/DEV_INFRASTRUCTURE.md" >"$WORK/part1"
  for f in 1 2 3 4 6; do
    grep -qF "Process P-11 § $f" "$WORK/part1" || die "DEV_INFRASTRUCTURE.md Part 1 does not point to Process P-11 § $f"
  done
}

test_real_build_cites_only_paragraphs_the_rules_edition_has() {
  # Every "P-n § m" and every bare "§ n" in a shipped file outside rules/
  # names a paragraph of the edition that ships with it, so a pointer
  # cannot go stale unseen when a newer edition is taken.
  local out="$WORK/real.$RANDOM" c n m f
  bash "$BUILD" "$out" v2.1.0 "$SHA" >/dev/null || die "real build failed"
  [ -f "$out/rules/RULES.md" ] || die "no rules/RULES.md in the build"
  (cd "$out" && grep -rhoE 'P-[0-9]+ § [0-9]+' --exclude-dir=rules . || true) | LC_ALL=C sort -u >"$WORK/cites"
  [ -s "$WORK/cites" ] || die "no shipped file cites a Process paragraph (the parser is broken)"
  while IFS= read -r c; do
    n="${c%% *}"
    m="${c##* }"
    # shellcheck disable=SC2010 # the names are the edition's own, plain ones
    f="$(cd "$out/rules/processes" && ls | grep -E "^$n-[a-z0-9-]+\.md$" || true)"
    [ -n "$f" ] || die "cited $c: no Process $n in rules/processes"
    grep -qE "^$n § $m( \(C\))? " "$out/rules/processes/$f" || die "cited $c: no such paragraph in rules/processes/$f"
  done <"$WORK/cites"
  (cd "$out" && grep -rhoE '([A-Za-z0-9-]+ )?§ [0-9]+' --exclude-dir=rules . || true) |
    grep -vE '^(P-[0-9]+|L) ' | sed 's/^.*§ //' | LC_ALL=C sort -u >"$WORK/bare"
  [ -s "$WORK/bare" ] || die "no shipped file cites a paragraph of the Rules (the parser is broken)"
  while IFS= read -r m; do
    grep -qE "^§ $m( \(C\))? " "$out/rules/RULES.md" || die "cited § $m: no such paragraph in rules/RULES.md"
  done <"$WORK/bare"
}

test_packs_code_standards_point_to_process_p11_for_the_shared_rules() {
  # The rules every pack shares (Process P-11 § 5 (2): no hardcoded
  # values, lint and format clean before a push, 80% line coverage) are
  # cited, not restated; each pack keeps its own tools and commands.
  local f p n=0
  for f in "$REPO"/languages/*/code-standards.md; do
    n=$((n + 1))
    p="${f#"$REPO/"}"
    grep -qF 'Process P-11 § 5 (2)' "$f" || die "$p does not point to Process P-11 § 5 (2)"
    ! grep -nE 'must be clean before pushing|minimum 80% line coverage|No hardcoded values\*\* —' "$f" >&2 ||
      die "$p restates Process P-11 § 5 (2) (lines above)"
  done
  [ "$n" -ge 5 ] || die "found only $n packs' code-standards.md"
}

test_project_script_mentions_no_template_only_path() {
  # It ships to the bootstrapper and then to projects, where tools/,
  # bootstrap/ and the template-only workflows do not exist.
  local f="$PROJECT_SCRIPT"
  [ -f "$f" ] || die "no $f"
  ! grep -nE '(^|[^A-Za-z0-9_.-])(tools|bootstrap|stubs)/' "$f" >&2 || die "template-only folder named in $f"
  ! grep -nE 'packs\.yml|bootstrapper\.yml|manifest\.txt|test-layout-pack|layout-pack\.sh' "$f" >&2 ||
    die "template-only file named in $f"
}

test_project_script_passes_the_forbidden_string_checks() {
  local f="$PROJECT_SCRIPT"
  [ -f "$f" ] || die "no $f"
  ! grep -nE 'trig_|PBI-[0-9]|open question [0-9]' "$f" >&2 || die "forbidden pattern in $f"
  ! grep -nF '(PR #' "$f" >&2 || die "(PR # in $f"
  grep -qE 'https://github\.com/factoincognito/ai-project-template-v2/blob/main/docs/BACKLOG-DONE\.md' "$f" ||
    die "$f header does not link the spec by URL"
}

# ---------- ci.yml: the lint step (PBI-1.41 part (a)) ----------
# The build job lints the template's own scripts with shellcheck, pinned
# to one release (P-11 § 2 (5)): the official archive from GitHub, its
# SHA-256 checked before it is unpacked. The hash is the one shellcheck-py
# 0.11.0.1 records for the same archive.

CIWF="$REPO/.github/workflows/ci.yml"
SHELLCHECK_VERSION_PINNED="0.11.0"
SHELLCHECK_SHA256_PINNED="8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198"
LINT_STEP_NAME="Lint the scripts with shellcheck"
LINT_SELECTION="git ls-files -z 'bootstrap/*.sh' 'tools/*.sh' '.github/scripts/*'"

# ci_build_step <regex>: like wf_step, for the build job of ci.yml.
ci_build_step() {
  awk '/^[^ #]/ { injobs = ($0 ~ /^jobs:/); inj = 0; next }
       injobs && /^  [A-Za-z0-9_-]+:/ { inj = ($0 ~ /^  build:[[:space:]]*$/) }
       inj { print }' "$CIWF" | awk -v re="$1" '
    /^      - / { if (hit) printf "%s", buf; buf = ""; hit = 0; instep = 1 }
    /^    [A-Za-z]/ { if (hit) printf "%s", buf; buf = ""; hit = 0; instep = 0 }
    instep { buf = buf $0 "\n"; if ($0 ~ re) hit = 1 }
    END { if (hit) printf "%s", buf }'
}

lint_step() { ci_build_step "^      - name: $LINT_STEP_NAME\$"; }

test_ci_build_lints_every_script_with_shellcheck_pinned_to_0_11_0() {
  local step script
  step="$(lint_step)"
  [ -n "$step" ] || die "the build job of ci.yml has no step named '$LINT_STEP_NAME'"
  grep -qxF "          SHELLCHECK_VERSION: $SHELLCHECK_VERSION_PINNED" <<<"$step" ||
    die "the lint step does not pin shellcheck $SHELLCHECK_VERSION_PINNED exactly"
  grep -qxF "          SHELLCHECK_SHA256: $SHELLCHECK_SHA256_PINNED" <<<"$step" ||
    die "the lint step does not pin the archive's SHA-256 $SHELLCHECK_SHA256_PINNED"
  # Nothing lets the step pass on a finding.
  ! grep -nE '^        (if|continue-on-error):' <<<"$step" >&2 || die "the lint step can be skipped or let fail (line above)"
  # GitHub's default shell runs the script with bash -e; a shell: key can
  # drop the -e, so the step keeps the default (PBI-1.41 follow-up (4)).
  ! grep -nE '^        shell:' <<<"$step" >&2 || die "the lint step sets its own shell (line above)"
  script="$(printf '%s\n' "$step" | wf_run_block)"
  [ -n "$script" ] || die "the lint step has no run: | script"
  # The script stops on its own at the first failure, whatever runs it.
  [ "$(head -n 1 <<<"$script")" = 'set -euo pipefail' ] || die "the lint step's script does not start with set -euo pipefail"
  grep -qxF 'url="https://github.com/koalaman/shellcheck/releases/download/v$SHELLCHECK_VERSION/shellcheck-v$SHELLCHECK_VERSION.linux.x86_64.tar.xz"' <<<"$script" ||
    die "the lint step does not download the official release archive"
  ! grep -nE '\|\| *(true|:)|--severity|(^| )-S|(^| )-e ' <<<"$script" >&2 || die "the lint step loosens shellcheck or ignores its result (line above)"
  # Every script: the same selection, run with the downloaded shellcheck.
  grep -qxF "$LINT_SELECTION | xargs -0 \"\$dir/shellcheck\"" <<<"$script" ||
    die "the lint step does not run the downloaded shellcheck on: $LINT_SELECTION"
}

test_ci_lint_selection_holds_every_script_in_the_three_folders() {
  # Every tracked file in bootstrap/, tools/ and .github/scripts/ that is a
  # shell script (named *.sh, or starting with #!) is in the selection,
  # and nothing else is: a new script cannot be missed.
  local want got f
  git -C "$REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "needs a git checkout"
  want="$(git -C "$REPO" ls-files -- bootstrap tools .github/scripts | while IFS= read -r f; do
    case "$f" in
      *.sh) echo "$f" ;;
      *) [ "$(head -c 2 "$REPO/$f")" != '#!' ] || echo "$f" ;;
    esac
  done | LC_ALL=C sort)"
  got="$(cd "$REPO" && eval "$LINT_SELECTION" | tr '\0' '\n' | LC_ALL=C sort)"
  [ -n "$want" ] || die "found no scripts (test is stale)"
  [ "$got" = "$want" ] || die "the selection differs from the scripts: $(diff <(printf '%s\n' "$want") <(printf '%s\n' "$got") | tr '\n' ' ')"
}

test_shellcheck_turns_off_the_subshell_checks_in_the_test_files_only() {
  # SC2030 and SC2031 are off because each test sets what it needs inside
  # ( ... ) (PBI-1.41 follow-up (1)). Only the three suites that do that
  # carry the directive, before their first command; .shellcheckrc turns
  # nothing off for the other scripts, so those are still checked for them.
  local want='# shellcheck disable=SC2030,SC2031' f
  ! grep -nE '^[[:space:]]*disable=.*SC203[01]' "$REPO/.shellcheckrc" >&2 ||
    die ".shellcheckrc turns off SC2030 or SC2031 for every script (line above)"
  for f in bootstrap/test.sh bootstrap/test-bootstrap-project.sh bootstrap/test-e2e-check.sh; do
    # the directive is among the comment lines before the first command
    awk -v want="$want" '/^[[:space:]]*$/ { next } /^#/ { if ($0 == want) found = 1; next } { exit } END { exit !found }' "$REPO/$f" ||
      die "$f has no '$want' line before its first command"
  done
  while IFS= read -r f; do
    case "$f" in
      bootstrap/test.sh | bootstrap/test-bootstrap-project.sh | bootstrap/test-e2e-check.sh) ;;
      *) ! grep -qF "$want" "$REPO/$f" || die "$f turns off SC2030 and SC2031, but is not a suite that needs them" ;;
    esac
  done < <(git -C "$REPO" ls-files -- 'bootstrap/*.sh' 'tools/*.sh' '.github/scripts/*')
}

# lint_fakes <dir> <archive version>: a fake curl that serves an archive
# holding a fake shellcheck, which reports <archive version>, logs the
# files it is given to <dir>/args and fails when FAKE_FINDING is set.
lint_fakes() {
  local d="$1" v="$2"
  mkdir -p "$d/bin" "$d/tmp" "$d/pkg/shellcheck-v$SHELLCHECK_VERSION_PINNED"
  cat >"$d/pkg/shellcheck-v$SHELLCHECK_VERSION_PINNED/shellcheck" <<FS
#!/bin/sh
if [ "\$1" = --version ]; then printf 'ShellCheck - shell script analysis tool\nversion: $v\n'; exit 0; fi
printf '%s\n' "\$@" >>"$d/args"
if [ -n "\${FAKE_FINDING:-}" ]; then echo "x.sh:1:1: warning: a finding [SC2034]"; exit 1; fi
exit 0
FS
  chmod +x "$d/pkg/shellcheck-v$SHELLCHECK_VERSION_PINNED/shellcheck"
  tar -cJf "$d/archive.tar.xz" -C "$d/pkg" "shellcheck-v$SHELLCHECK_VERSION_PINNED"
  cat >"$d/bin/curl" <<FC
#!/bin/sh
while [ "\$#" -gt 1 ]; do
  case "\$1" in -o) out="\$2"; shift ;; esac
  shift
done
printf '%s\n' "\$1" >"$d/url"
cp "$d/archive.tar.xz" "\$out"
FC
  chmod +x "$d/bin/curl"
}

# run_lint_step <dir> <sha256>: runs the lint step's script in the
# repository with the fakes and the given pinned hash. It runs with plain
# bash, without the -e of GitHub's default shell, so only the script's
# own set line can stop it at a failure (PBI-1.41 follow-up (4)).
run_lint_step() {
  local d="$1" sha="$2" script="$1/step.sh" rc
  lint_step | wf_run_block >"$script"
  [ -s "$script" ] || die "empty lint script"
  set +e
  LINT_OUT="$(cd "$REPO" && PATH="$d/bin:$PATH" RUNNER_TEMP="$d/tmp" \
    SHELLCHECK_VERSION="$SHELLCHECK_VERSION_PINNED" SHELLCHECK_SHA256="$sha" FAKE_FINDING="${FAKE_FINDING:-}" \
    "$BASH" --noprofile --norc "$script" 2>&1)"
  rc=$?
  set -e
  return "$rc"
}

test_ci_lint_step_passes_clean_scripts_and_fails_on_a_finding_or_a_bad_download() {
  local d sha f n
  # Clean: the step passes and shellcheck gets every selected script.
  d="$WORK/clean"
  lint_fakes "$d" "$SHELLCHECK_VERSION_PINNED"
  sha="$(sha256sum "$d/archive.tar.xz" | cut -d' ' -f1)"
  run_lint_step "$d" "$sha" || {
    printf '%s\n' "$LINT_OUT" >&2
    die "the step failed on clean scripts"
  }
  [ "$(cat "$d/url")" = "https://github.com/koalaman/shellcheck/releases/download/v$SHELLCHECK_VERSION_PINNED/shellcheck-v$SHELLCHECK_VERSION_PINNED.linux.x86_64.tar.xz" ] ||
    die "the step downloaded $(cat "$d/url")"
  n=0
  while IFS= read -r f; do
    n=$((n + 1))
    grep -qxF "$f" "$d/args" || die "shellcheck was not given $f"
  done < <(cd "$REPO" && eval "$LINT_SELECTION" | tr '\0' '\n')
  [ "$n" -gt 0 ] || die "the selection is empty"
  [ "$(wc -l <"$d/args" | tr -d ' ')" -eq "$n" ] || die "shellcheck was given $(wc -l <"$d/args" | tr -d ' ') files, want $n"
  # A finding fails the step.
  d="$WORK/finding"
  lint_fakes "$d" "$SHELLCHECK_VERSION_PINNED"
  sha="$(sha256sum "$d/archive.tar.xz" | cut -d' ' -f1)"
  ! FAKE_FINDING=1 run_lint_step "$d" "$sha" || die "the step passed on a finding"
  # An archive with another hash fails before anything is run from it.
  d="$WORK/hash"
  lint_fakes "$d" "$SHELLCHECK_VERSION_PINNED"
  ! run_lint_step "$d" "$SHELLCHECK_SHA256_PINNED" || die "the step passed with an archive of another hash"
  [ ! -e "$d/args" ] || die "shellcheck ran from an archive of another hash"
  # A shellcheck that reports another version fails before the lint.
  d="$WORK/version"
  lint_fakes "$d" 0.9.0
  sha="$(sha256sum "$d/archive.tar.xz" | cut -d' ' -f1)"
  ! run_lint_step "$d" "$sha" || die "the step passed with shellcheck 0.9.0"
  [ ! -e "$d/args" ] || die "shellcheck 0.9.0 was run on the scripts"
}

# ---------- ci.yml: the format step (PBI-1.41 part (b)) ----------
# The build job checks the format of the same scripts the lint step lints
# with shfmt, pinned to one release (P-11 § 2 (5)): the official Linux
# amd64 binary from GitHub, its SHA-256 checked before it is run. The hash
# is the one GitHub publishes as the release asset's digest (the release
# has no checksums file).

SHFMT_VERSION_PINNED="3.14.1"
SHFMT_SHA256_PINNED="76e77641faa025814b77f153b29796b8e6fa2fca03e0c76a691608b86c7ea7bf"
FORMAT_STEP_NAME="Check the script format with shfmt"
SHFMT_FLAGS="-i 2 -ci -d"

format_step() { ci_build_step "^      - name: $FORMAT_STEP_NAME\$"; }

test_ci_build_checks_the_script_format_with_shfmt_pinned_to_3_14_1() {
  local step script names
  step="$(format_step)"
  [ -n "$step" ] || die "the build job of ci.yml has no step named '$FORMAT_STEP_NAME'"
  grep -qxF "          SHFMT_VERSION: $SHFMT_VERSION_PINNED" <<<"$step" ||
    die "the format step does not pin shfmt $SHFMT_VERSION_PINNED exactly"
  grep -qxF "          SHFMT_SHA256: $SHFMT_SHA256_PINNED" <<<"$step" ||
    die "the format step does not pin the binary's SHA-256 $SHFMT_SHA256_PINNED"
  # Nothing lets the step pass on a difference.
  ! grep -nE '^        (if|continue-on-error):' <<<"$step" >&2 || die "the format step can be skipped or let fail (line above)"
  # As in the lint step: no shell: key, and a script that stops on its own.
  ! grep -nE '^        shell:' <<<"$step" >&2 || die "the format step sets its own shell (line above)"
  script="$(printf '%s\n' "$step" | wf_run_block)"
  [ -n "$script" ] || die "the format step has no run: | script"
  [ "$(head -n 1 <<<"$script")" = 'set -euo pipefail' ] || die "the format step's script does not start with set -euo pipefail"
  grep -qxF 'url="https://github.com/mvdan/sh/releases/download/v$SHFMT_VERSION/shfmt_v${SHFMT_VERSION}_linux_amd64"' <<<"$script" ||
    die "the format step does not download the official release binary"
  ! grep -nE '\|\| *(true|:)' <<<"$script" >&2 || die "the format step ignores a result (line above)"
  # The lint step's selection, checked by shfmt with the spec's flags.
  grep -qxF "$LINT_SELECTION >\"\$dir/files\"" <<<"$script" ||
    die "the format step does not select: $LINT_SELECTION"
  grep -qxF "xargs -0 \"\$dir/shfmt\" $SHFMT_FLAGS <\"\$dir/files\"" <<<"$script" ||
    die "the format step does not run the downloaded shfmt $SHFMT_FLAGS on the selection"
  # It comes after the lint step.
  names="$(ci_build_step '.' | sed -n 's/^      - name: //p')"
  grep -qxF "$LINT_STEP_NAME" <<<"$names" || die "no lint step to come after"
  [ "$(grep -xF -A1 "$LINT_STEP_NAME" <<<"$names" | sed -n 2p)" = "$FORMAT_STEP_NAME" ] ||
    die "the format step does not come right after the lint step: $(tr '\n' '|' <<<"$names")"
}

# format_fakes <dir> <reported version>: a fake curl that serves a fake
# shfmt binary, which logs every call, --version included, to <dir>/ran,
# reports <reported version>, fails unless its first arguments are the
# spec's flags, logs the files it is given to <dir>/args and prints a
# difference and fails when FAKE_DIFF is set.
format_fakes() {
  local d="$1" v="$2"
  mkdir -p "$d/bin" "$d/tmp"
  cat >"$d/shfmt" <<FS
#!/bin/sh
printf '%s\n' "\$*" >>"$d/ran"
if [ "\$1" = --version ]; then printf 'v%s\n' '$v'; exit 0; fi
[ "\$1 \$2 \$3 \$4" = '$SHFMT_FLAGS' ] || { echo "fake shfmt: wrong flags: \$*"; exit 2; }
shift 4
[ "\$#" -gt 0 ] || { echo "fake shfmt: no files"; exit 0; }
printf '%s\n' "\$@" >>"$d/args"
if [ -n "\${FAKE_DIFF:-}" ]; then printf -- '--- x.sh.orig\n+++ x.sh\n@@ -1 +1 @@\n-f() { :; }\n+f() {\n' ; exit 1; fi
exit 0
FS
  # Served as a download is: not executable.
  chmod 644 "$d/shfmt"
  cat >"$d/bin/curl" <<FC
#!/bin/sh
while [ "\$#" -gt 1 ]; do
  case "\$1" in -o) out="\$2"; shift ;; esac
  shift
done
printf '%s\n' "\$1" >"$d/url"
cat "$d/shfmt" >"\$out"
FC
  chmod +x "$d/bin/curl"
}

# run_format_step <dir> <sha256> [<repo>]: runs the format step's script
# in <repo> (default: this repository) with the fakes and the given
# pinned hash. Like run_lint_step, with plain bash, without -e.
run_format_step() {
  local d="$1" sha="$2" repo="${3:-$REPO}" script="$1/step.sh" rc
  format_step | wf_run_block >"$script"
  [ -s "$script" ] || die "empty format script"
  set +e
  FORMAT_OUT="$(cd "$repo" && PATH="$d/bin:$PATH" RUNNER_TEMP="$d/tmp" \
    SHFMT_VERSION="$SHFMT_VERSION_PINNED" SHFMT_SHA256="$sha" FAKE_DIFF="${FAKE_DIFF:-}" \
    "$BASH" --noprofile --norc "$script" 2>&1)"
  rc=$?
  set -e
  return "$rc"
}

test_ci_format_step_passes_formatted_scripts_and_fails_on_a_difference_a_bad_download_or_no_scripts() {
  local d sha f n empty
  # Formatted: the step passes and shfmt gets every selected script.
  d="$WORK/clean"
  format_fakes "$d" "$SHFMT_VERSION_PINNED"
  sha="$(sha256sum "$d/shfmt" | cut -d' ' -f1)"
  run_format_step "$d" "$sha" || {
    printf '%s\n' "$FORMAT_OUT" >&2
    die "the step failed on formatted scripts"
  }
  [ "$(cat "$d/url")" = "https://github.com/mvdan/sh/releases/download/v$SHFMT_VERSION_PINNED/shfmt_v${SHFMT_VERSION_PINNED}_linux_amd64" ] ||
    die "the step downloaded $(cat "$d/url")"
  n=0
  while IFS= read -r f; do
    n=$((n + 1))
    grep -qxF "$f" "$d/args" || die "shfmt was not given $f"
  done < <(cd "$REPO" && eval "$LINT_SELECTION" | tr '\0' '\n')
  [ "$n" -gt 0 ] || die "the selection is empty"
  [ "$(wc -l <"$d/args" | tr -d ' ')" -eq "$n" ] || die "shfmt was given $(wc -l <"$d/args" | tr -d ' ') files, want $n"
  # A difference fails the step, and the difference is shown.
  d="$WORK/diff"
  format_fakes "$d" "$SHFMT_VERSION_PINNED"
  sha="$(sha256sum "$d/shfmt" | cut -d' ' -f1)"
  ! FAKE_DIFF=1 run_format_step "$d" "$sha" || die "the step passed on a difference"
  grep -qxF '+++ x.sh' <<<"$FORMAT_OUT" || die "the step did not show the difference: $FORMAT_OUT"
  # A binary with another hash fails before it is run.
  d="$WORK/hash"
  format_fakes "$d" "$SHFMT_VERSION_PINNED"
  ! run_format_step "$d" "$SHFMT_SHA256_PINNED" || die "the step passed with a binary of another hash"
  [ ! -e "$d/ran" ] || die "shfmt ran from a binary of another hash: $(cat "$d/ran")"
  # A shfmt that reports another version fails before the check.
  d="$WORK/version"
  format_fakes "$d" 3.13.0
  sha="$(sha256sum "$d/shfmt" | cut -d' ' -f1)"
  ! run_format_step "$d" "$sha" || die "the step passed with shfmt 3.13.0"
  [ ! -e "$d/args" ] || die "shfmt 3.13.0 was run on the scripts"
  # No scripts selected: the step fails rather than check nothing.
  d="$WORK/empty"
  format_fakes "$d" "$SHFMT_VERSION_PINNED"
  sha="$(sha256sum "$d/shfmt" | cut -d' ' -f1)"
  empty="$WORK/empty-repo"
  mkdir -p "$empty"
  git -C "$empty" init -q
  ! run_format_step "$d" "$sha" "$empty" || die "the step passed with no scripts selected"
  [ ! -e "$d/args" ] || die "shfmt was given files in a repository with no scripts"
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
