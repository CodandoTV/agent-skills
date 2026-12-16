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

split_with_attr() { # <attr-file> <patch-file> <out-dir> -> exit code in SPLIT_STATUS
  local attr=$1 patch=$2 out=$3
  if "$SCRIPT" --gitattributes "$attr" "$patch" "$out" 2>"$out.err"; then
    SPLIT_STATUS=0
  else
    SPLIT_STATUS=$?
  fi
}

expect_ignored() { # <out-dir> <expected-ignored.tsv>
  local actual
  actual=$(<"$1/ignored.tsv")
  check "ignored.tsv" "$2" "$actual"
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

# --- missing gitattributes file ----------------------------------------------
split_with_attr "$TMP/no-such-gitattributes" "$TMP/modified.patch" "$TMP/missing-attr"
check "missing gitattributes exits 2" 2 "$SPLIT_STATUS"

# --- built-in generated path patterns re-index kept files & keep lockfiles ---
OUT=$TMP/builtin-gen
cat > "$TMP/builtin-gen.patch" <<'PATCH'
diff --git a/lib/user.g.dart b/lib/user.g.dart
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/lib/user.g.dart
@@ -0,0 +1,2 @@
+part of 'user.dart';
+class _$User {}
diff --git a/lib/user.dart b/lib/user.dart
new file mode 100644
index 0000000..2222222
--- /dev/null
+++ b/lib/user.dart
@@ -0,0 +1,2 @@
+class User {}
+final ok = true;
diff --git a/api/service.pb.go b/api/service.pb.go
index 1111111..2222222 100644
--- a/api/service.pb.go
+++ b/api/service.pb.go
@@ -1 +1,2 @@
 package api
+type Msg struct{}
diff --git a/package-lock.json b/package-lock.json
index 3333333..4444444 100644
--- a/package-lock.json
+++ b/package-lock.json
@@ -1 +1 @@
-"lockfileVersion": 2
+"lockfileVersion": 3
diff --git a/web/app.min.js b/web/app.min.js
new file mode 100644
index 0000000..5555555
--- /dev/null
+++ b/web/app.min.js
@@ -0,0 +1 @@
+!function(){console.log(1)}();
diff --git a/dist/bundle.js b/dist/bundle.js
new file mode 100644
index 0000000..6666666
--- /dev/null
+++ b/dist/bundle.js
@@ -0,0 +1 @@
+export default 1;
diff --git a/src/__generated__/types.ts b/src/__generated__/types.ts
new file mode 100644
index 0000000..7777777
--- /dev/null
+++ b/src/__generated__/types.ts
@@ -0,0 +1 @@
+export type Q = string;
PATCH
split "$TMP/builtin-gen.patch" "$OUT"
check "builtin-gen exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tadded\t2\t0\t0\tlib/user.dart\t\tsections/0001.patch\n2\tmodified\t1\t1\t0\tpackage-lock.json\t\tsections/0002.patch')"
expect_anchors "$OUT" "$(printf '1\tlib/user.dart\t1\n1\tlib/user.dart\t2\n2\tpackage-lock.json\t1')"
expect_ignored "$OUT" "$(printf 'lib/user.g.dart\tadded\t2\t0\tgenerated\napi/service.pb.go\tmodified\t1\t0\tgenerated\nweb/app.min.js\tadded\t1\t0\tgenerated\ndist/bundle.js\tadded\t1\t0\tgenerated\nsrc/__generated__/types.ts\tadded\t1\t0\tgenerated')"
check "builtin-gen keeps only 2 section files" \
  "2" "$(find "$OUT/sections" -name '*.patch' | wc -l | tr -d ' ')"
check "builtin-gen section 0002 is package-lock.json" \
  "diff --git a/package-lock.json b/package-lock.json" "$(head -n 1 "$OUT/sections/0002.patch")"

# --- codegen suffixes followed by multi-dot extensions -----------------------
OUT=$TMP/multi-dot-gen
cat > "$TMP/multi-dot-gen.patch" <<'PATCH'
diff --git a/src/types.generated.d.ts b/src/types.generated.d.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/types.generated.d.ts
@@ -0,0 +1 @@
+export type A = string;
diff --git a/src/api.gen.d.ts b/src/api.gen.d.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/api.gen.d.ts
@@ -0,0 +1 @@
+export type B = string;
diff --git a/src/schema_generated.graphql.ts b/src/schema_generated.graphql.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/schema_generated.graphql.ts
@@ -0,0 +1 @@
+export type C = string;
diff --git a/src/types.d.ts b/src/types.d.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/types.d.ts
@@ -0,0 +1 @@
+export type D = string;
PATCH
split "$TMP/multi-dot-gen.patch" "$OUT"
check "multi-dot-gen exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tadded\t1\t0\t0\tsrc/types.d.ts\t\tsections/0001.patch')"
expect_ignored "$OUT" "$(printf 'src/types.generated.d.ts\tadded\t1\t0\tgenerated\nsrc/api.gen.d.ts\tadded\t1\t0\tgenerated\nsrc/schema_generated.graphql.ts\tadded\t1\t0\tgenerated')"

# --- top-of-file generated headers vs generator code / removed headers -------
OUT=$TMP/markers
cat > "$TMP/markers.patch" <<'PATCH'
diff --git a/src/schema.ts b/src/schema.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/schema.ts
@@ -0,0 +1,3 @@
+/* @generated by graphql-codegen */
+export interface Node { id: string }
+export type ID = string;
diff --git a/internal/db/models.go b/internal/db/models.go
deleted file mode 100644
index 1111111..0000000
--- a/internal/db/models.go
+++ /dev/null
@@ -1,3 +0,0 @@
-// Code generated by sqlc. DO NOT EDIT.
-package db
-type Row struct{}
diff --git a/tools/codegen.py b/tools/codegen.py
new file mode 100644
index 0000000..2222222
--- /dev/null
+++ b/tools/codegen.py
@@ -0,0 +1,4 @@
+# Generator script that emits "`@generated`" files.
+def emit():
+    return "// @generated"
+
diff --git a/src/late_comment.ts b/src/late_comment.ts
index 3333333..4444444 100644
--- a/src/late_comment.ts
+++ b/src/late_comment.ts
@@ -45,2 +45,3 @@
 const x = 1;
+// @generated past line 30 is not a file banner
 export default x;
diff --git a/src/hand_maintained.ts b/src/hand_maintained.ts
index 5555555..6666666 100644
--- a/src/hand_maintained.ts
+++ b/src/hand_maintained.ts
@@ -1,2 +1,2 @@
-// @generated
+// Now hand-maintained
 export const v = 2;
PATCH
split "$TMP/markers.patch" "$OUT"
check "markers exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tadded\t4\t0\t0\ttools/codegen.py\t\tsections/0001.patch\n2\tmodified\t1\t0\t0\tsrc/late_comment.ts\t\tsections/0002.patch\n3\tmodified\t1\t1\t0\tsrc/hand_maintained.ts\t\tsections/0003.patch')"
expect_ignored "$OUT" "$(printf 'src/schema.ts\tadded\t3\t0\tgenerated\ninternal/db/models.go\tdeleted\t0\t3\tgenerated')"

# --- .gitattributes linguist-generated, overrides, globs, and self-guard -----
OUT=$TMP/gitattr
cat > "$TMP/gitattributes" <<'ATTR'
# Ignore lockfiles and docs snapshots
*.lock linguist-generated
package-lock.json linguist-generated=true
docs/api/** linguist-generated=true
snapshots/ linguist-generated
"generated dir/*.txt" linguist-generated

# Un-ignore a specific generated file so reviewers see it
lib/keep.g.dart -linguist-generated
src/unignored.pb.go linguist-generated=false

# Reset one path back to built-in heuristics
lib/reset.g.dart -linguist-generated
lib/reset.g.dart !linguist-generated

# Even a catch-all rule cannot hide .gitattributes itself
.gitattributes linguist-generated=true
ATTR

cat > "$TMP/gitattr.patch" <<'PATCH'
diff --git a/.gitattributes b/.gitattributes
index 1111111..2222222 100644
--- a/.gitattributes
+++ b/.gitattributes
@@ -1 +1,2 @@
 *.lock linguist-generated
+package-lock.json linguist-generated=true
diff --git a/yarn.lock b/yarn.lock
index 1111111..2222222 100644
--- a/yarn.lock
+++ b/yarn.lock
@@ -1 +1 @@
-v1
+v2
diff --git a/package-lock.json b/package-lock.json
index 1111111..2222222 100644
--- a/package-lock.json
+++ b/package-lock.json
@@ -1 +1 @@
-2
+3
diff --git a/docs/api/v1/index.html b/docs/api/v1/index.html
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/docs/api/v1/index.html
@@ -0,0 +1 @@
+<html></html>
diff --git a/snapshots/home.snap b/snapshots/home.snap
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/snapshots/home.snap
@@ -0,0 +1 @@
+snap
diff --git a/generated dir/out.txt b/generated dir/out.txt
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/generated dir/out.txt
@@ -0,0 +1 @@
+hello
diff --git a/lib/keep.g.dart b/lib/keep.g.dart
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/lib/keep.g.dart
@@ -0,0 +1,2 @@
+// GENERATED CODE - DO NOT MODIFY BY HAND
+class Keep {}
diff --git a/src/unignored.pb.go b/src/unignored.pb.go
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/unignored.pb.go
@@ -0,0 +1 @@
+package src
diff --git a/lib/reset.g.dart b/lib/reset.g.dart
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/lib/reset.g.dart
@@ -0,0 +1 @@
+class Reset {}
PATCH
split_with_attr "$TMP/gitattributes" "$TMP/gitattr.patch" "$OUT"
check "gitattributes exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tmodified\t1\t0\t0\t.gitattributes\t\tsections/0001.patch\n2\tadded\t2\t0\t0\tlib/keep.g.dart\t\tsections/0002.patch\n3\tadded\t1\t0\t0\tsrc/unignored.pb.go\t\tsections/0003.patch')"
expect_anchors "$OUT" "$(printf '1\t.gitattributes\t2\n2\tlib/keep.g.dart\t1\n2\tlib/keep.g.dart\t2\n3\tsrc/unignored.pb.go\t1')"
expect_ignored "$OUT" "$(printf 'yarn.lock\tmodified\t1\t1\tgitattributes\npackage-lock.json\tmodified\t1\t1\tgitattributes\ndocs/api/v1/index.html\tadded\t1\t0\tgitattributes\nsnapshots/home.snap\tadded\t1\t0\tgitattributes\ngenerated dir/out.txt\tadded\t1\t0\tgitattributes\nlib/reset.g.dart\tadded\t1\t0\tgenerated')"

# --- negated bracket globs in .gitattributes never match "/" -----------------
OUT=$TMP/gitattr-negated
cat > "$TMP/gitattributes-negated" <<'ATTR'
src/foo[!a]bar.ts linguist-generated
src/baz[^]a]qux.ts linguist-generated
ATTR

cat > "$TMP/gitattr-negated.patch" <<'PATCH'
diff --git a/src/foo/bar.ts b/src/foo/bar.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/foo/bar.ts
@@ -0,0 +1 @@
+export const a = 1;
diff --git a/src/fooxbar.ts b/src/fooxbar.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/fooxbar.ts
@@ -0,0 +1 @@
+export const b = 1;
diff --git a/src/baz/qux.ts b/src/baz/qux.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/baz/qux.ts
@@ -0,0 +1 @@
+export const c = 1;
diff --git a/src/bazxqux.ts b/src/bazxqux.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/bazxqux.ts
@@ -0,0 +1 @@
+export const d = 1;
PATCH
split_with_attr "$TMP/gitattributes-negated" "$TMP/gitattr-negated.patch" "$OUT"
check "gitattributes negated class exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" "$(printf '1\tadded\t1\t0\t0\tsrc/foo/bar.ts\t\tsections/0001.patch\n2\tadded\t1\t0\t0\tsrc/baz/qux.ts\t\tsections/0002.patch')"
expect_ignored "$OUT" "$(printf 'src/fooxbar.ts\tadded\t1\t0\tgitattributes\nsrc/bazxqux.ts\tadded\t1\t0\tgitattributes')"

# --- a PR where every file is generated exits 0 with empty files.tsv ---------
OUT=$TMP/all-generated
cat > "$TMP/all-generated.patch" <<'PATCH'
diff --git a/lib/a.g.dart b/lib/a.g.dart
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/lib/a.g.dart
@@ -0,0 +1 @@
+class _$A {}
diff --git a/lib/b.freezed.dart b/lib/b.freezed.dart
new file mode 100644
index 0000000..2222222
--- /dev/null
+++ b/lib/b.freezed.dart
@@ -0,0 +1 @@
+class _$B {}
PATCH
split "$TMP/all-generated.patch" "$OUT"
check "all-generated exits 0" 0 "$SPLIT_STATUS"
expect_files "$OUT" ""
expect_anchors "$OUT" ""
expect_ignored "$OUT" "$(printf 'lib/a.g.dart\tadded\t1\t0\tgenerated\nlib/b.freezed.dart\tadded\t1\t0\tgenerated')"
check "all-generated leaves 0 section files" \
  "0" "$(find "$OUT/sections" -name '*.patch' | wc -l | tr -d ' ')"

if [ "$failures" -ne 0 ]; then
  printf '\n%d check(s) failed\n' "$failures"
  exit 1
fi
printf '\nall checks passed\n'
