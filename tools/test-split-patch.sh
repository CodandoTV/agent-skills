#!/usr/bin/env bash
# Fixture tests for the patch splitter shipped by cdtv-human-code-review.
#
#     bash tools/test-split-patch.sh
#
# The splitter is skills/cdtv-human-code-review/scripts/split-patch.sh. Every case
# feeds a canned git-style diff through it and asserts the per-file rows and
# the added-line anchors. No network, no gh, no repository state.
#
# Exit 0 when every case passes, 1 otherwise.

set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPT=$REPO_ROOT/skills/cdtv-human-code-review/scripts/split-patch.sh
TMP=$(mktemp -d "${TMPDIR:-/tmp}/test-split-patch.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

failures=0

ok() {
  printf 'ok   %s\n' "$1"
}

fail() { # <name> <expected> <actual>
  printf 'FAIL %s\n     expected: %s\n     actual:   %s\n' "$1" "$2" "$3"
  failures=$((failures + 1))
}

check() { # <name> <expected> <actual>
  if [ "$2" = "$3" ]; then
    ok "$1"
  else
    fail "$1" "$2" "$3"
  fi
}

split() { # <patch-file> <out-dir> -> exit code in SPLIT_STATUS
  local patch=$1 out=$2
  if "$SCRIPT" "$patch" "$out" 2>"$out.err"; then
    SPLIT_STATUS=0
  else
    SPLIT_STATUS=$?
  fi
}

expect_files() { # <out-dir> <expected-files.tsv>
  local actual
  actual=$(<"$1/files.tsv")
  check "files.tsv" "$2" "$actual"
}

expect_anchors() { # <out-dir> <expected-anchors.tsv>
  local actual
  actual=$(<"$1/anchors.tsv")
  check "anchors.tsv" "$2" "$actual"
}

if bash -n "$SCRIPT"; then
  ok "split-patch.sh parses"
else
  fail "split-patch.sh does not parse" "exit 0" "exit $?"
fi

# --- a modified file: context, one deletion, two additions -------------------
OUT=$TMP/modified
cat > "$TMP/modified.patch" <<'PATCH'
diff --git a/src/app.ts b/src/app.ts
index 1111111..2222222 100644
--- a/src/app.ts
+++ b/src/app.ts
@@ -1,5 +1,6 @@
 line one
-line two
+line two changed
+added line
 line three
 line four
 line five
PATCH
split "$TMP/modified.patch" "$OUT"
check "modified exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tmodified\t2\t1\t0\tsrc/app.ts\t\tsections/0001.patch')"
expect_anchors "$OUT" "$(printf '1\tsrc/app.ts\t2\n1\tsrc/app.ts\t3')"
check "modified section keeps its header" \
  "diff --git a/src/app.ts b/src/app.ts" "$(head -n 1 "$OUT/sections/0001.patch")"
check "modified section keeps the hunk" \
  "3" "$(grep -c '^+' "$OUT/sections/0001.patch")"

# --- an added file -----------------------------------------------------------
OUT=$TMP/added
cat > "$TMP/added.patch" <<'PATCH'
diff --git a/new.ts b/new.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/new.ts
@@ -0,0 +1,2 @@
+hello
+world
PATCH
split "$TMP/added.patch" "$OUT"
check "added exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tadded\t2\t0\t0\tnew.ts\t\tsections/0001.patch')"
expect_anchors "$OUT" "$(printf '1\tnew.ts\t1\n1\tnew.ts\t2')"

# --- a deleted file ----------------------------------------------------------
OUT=$TMP/deleted
cat > "$TMP/deleted.patch" <<'PATCH'
diff --git a/gone.ts b/gone.ts
deleted file mode 100644
index 1111111..0000000
--- a/gone.ts
+++ /dev/null
@@ -1,2 +0,0 @@
-bye
-bye
PATCH
split "$TMP/deleted.patch" "$OUT"
check "deleted exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tdeleted\t0\t2\t0\tgone.ts\tgone.ts\tsections/0001.patch')"
expect_anchors "$OUT" ""

# --- an empty deleted file: no ---/+++ and no hunks --------------------------
OUT=$TMP/deleted-empty
cat > "$TMP/deleted-empty.patch" <<'PATCH'
diff --git a/empty.txt b/empty.txt
deleted file mode 100644
index e69de29..0000000
PATCH
split "$TMP/deleted-empty.patch" "$OUT"
check "empty-deleted exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tdeleted\t0\t0\t0\tempty.txt\tempty.txt\tsections/0001.patch')"
expect_anchors "$OUT" ""

# --- a pure rename: no ---/+++ and no hunks ----------------------------------
OUT=$TMP/rename-only
cat > "$TMP/rename-only.patch" <<'PATCH'
diff --git a/old.ts b/new.ts
similarity index 100%
rename from old.ts
rename to new.ts
PATCH
split "$TMP/rename-only.patch" "$OUT"
check "rename-only exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\trenamed\t0\t0\t0\tnew.ts\told.ts\tsections/0001.patch')"
expect_anchors "$OUT" ""

# --- a rename with an edit ---------------------------------------------------
OUT=$TMP/rename-edit
cat > "$TMP/rename-edit.patch" <<'PATCH'
diff --git a/old.ts b/new.ts
similarity index 90%
rename from old.ts
rename to new.ts
index 1111111..2222222 100644
--- a/old.ts
+++ b/new.ts
@@ -1,2 +1,2 @@
 keep
-old
+new
PATCH
split "$TMP/rename-edit.patch" "$OUT"
check "rename-with-edit exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\trenamed\t1\t1\t0\tnew.ts\told.ts\tsections/0001.patch')"
expect_anchors "$OUT" "$(printf '1\tnew.ts\t2')"

# --- a binary file -----------------------------------------------------------
OUT=$TMP/binary
cat > "$TMP/binary.patch" <<'PATCH'
diff --git a/logo.png b/logo.png
index 1111111..2222222 100644
Binary files a/logo.png and b/logo.png differ
PATCH
split "$TMP/binary.patch" "$OUT"
check "binary exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tmodified\t0\t0\t1\tlogo.png\t\tsections/0001.patch')"
expect_anchors "$OUT" ""

# --- a binary file in GIT binary patch form ----------------------------------
OUT=$TMP/binary-git
cat > "$TMP/binary-git.patch" <<'PATCH'
diff --git a/img.bin b/img.bin
index 1111111..2222222 100644
GIT binary patch
literal 4
LcmZQzU|?Vb0000
PATCH
split "$TMP/binary-git.patch" "$OUT"
check "GIT binary patch exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tmodified\t0\t0\t1\timg.bin\t\tsections/0001.patch')"
expect_anchors "$OUT" ""

# --- a path with spaces ------------------------------------------------------
OUT=$TMP/spaces
cat > "$TMP/spaces.patch" <<'PATCH'
diff --git a/src/with space.ts b/src/with space.ts
index 1111111..2222222 100644
--- a/src/with space.ts
+++ b/src/with space.ts
@@ -1 +1 @@
-old
+new
PATCH
split "$TMP/spaces.patch" "$OUT"
check "path-with-spaces exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tmodified\t1\t1\t0\tsrc/with space.ts\t\tsections/0001.patch')"
expect_anchors "$OUT" "$(printf '1\tsrc/with space.ts\t1')"

# --- content lines that look like file headers -------------------------------
OUT=$TMP/tricky
cat > "$TMP/tricky.patch" <<'PATCH'
diff --git a/tricky.txt b/tricky.txt
index 1111111..2222222 100644
--- a/tricky.txt
+++ b/tricky.txt
@@ -1,3 +1,4 @@
 keep
---not a header
+++not a header
+real addition
 last
PATCH
split "$TMP/tricky.patch" "$OUT"
check "tricky-content exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tmodified\t2\t1\t0\ttricky.txt\t\tsections/0001.patch')"
expect_anchors "$OUT" "$(printf '1\ttricky.txt\t2\n1\ttricky.txt\t3')"

# --- a mode-only change: no ---/+++, path from the diff --git line -----------
OUT=$TMP/mode-only
cat > "$TMP/mode-only.patch" <<'PATCH'
diff --git a/script.sh b/script.sh
old mode 100644
new mode 100755
PATCH
split "$TMP/mode-only.patch" "$OUT"
check "mode-only exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tmodified\t0\t0\t0\tscript.sh\t\tsections/0001.patch')"
expect_anchors "$OUT" ""

# --- two files, a no-newline marker, and section order -----------------------
OUT=$TMP/multi
cat > "$TMP/multi.patch" <<'PATCH'
diff --git a/a.txt b/a.txt
index 1111111..2222222 100644
--- a/a.txt
+++ b/a.txt
@@ -1 +1 @@
-old
+new
\ No newline at end of file
diff --git a/b.txt b/b.txt
index 3333333..4444444 100644
--- a/b.txt
+++ b/b.txt
@@ -1 +1,2 @@
 keep
+added
PATCH
split "$TMP/multi.patch" "$OUT"
check "multi-file exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tmodified\t1\t1\t0\ta.txt\t\tsections/0001.patch\n2\tmodified\t1\t0\t0\tb.txt\t\tsections/0002.patch')"
expect_anchors "$OUT" "$(printf '1\ta.txt\t1\n2\tb.txt\t2')"
check "section order is preserved" \
  "diff --git a/b.txt b/b.txt" "$(head -n 1 "$OUT/sections/0002.patch")"
check "no-newline marker is kept" \
  "1" "$(grep -c 'No newline at end of file' "$OUT/sections/0001.patch")"

# --- a re-run clears stale sections -----------------------------------------
OUT=$TMP/rerun
split "$TMP/multi.patch" "$OUT"
split "$TMP/added.patch" "$OUT"
check "re-run keeps only the new section" \
  "1" "$(find "$OUT/sections" -name '*.patch' | wc -l | tr -d ' ')"
expect_files "$OUT" "$(printf '1\tadded\t2\t0\t0\tnew.ts\t\tsections/0001.patch')"

# --- input with no sections --------------------------------------------------
OUT=$TMP/none
mkdir -p "$OUT"
printf 'not a diff\n' > "$TMP/none.patch"
split "$TMP/none.patch" "$OUT"
check "no sections exits 2" 2 "$SPLIT_STATUS"
check "no sections writes no rows" "" "$(<"$OUT/files.tsv")"

# --- missing input -----------------------------------------------------------
split "$TMP/does-not-exist.patch" "$TMP/missing"
check "missing input exits 2" 2 "$SPLIT_STATUS"

if [ "$failures" -ne 0 ]; then
  printf '\n%d check(s) failed\n' "$failures"
  exit 1
fi
printf '\nall checks passed\n'
