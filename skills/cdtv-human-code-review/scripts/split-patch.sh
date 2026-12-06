#!/usr/bin/env bash
# Split a git-style unified diff into per-file sections and map added lines.
#
# Usage:
#   split-patch.sh <diff-file> <out-dir>
#
# Output under <out-dir>:
#   sections/0001.patch   one complete file section per changed file, in diff order
#   files.tsv             index, status, added, deleted, binary, path, old_path, section
#   anchors.tsv           index, path, new-side line number for every added line
#
# Both TSVs are tab-separated and headerless. Status is one of added, deleted,
# renamed, copied, or modified. old_path is set for renamed, copied, and deleted
# files and empty otherwise. Binary files have no anchors.
#
# The input is expected to be the output of `gh pr diff` (a git-style unified
# diff starting with "diff --git"). Do not pass --patch: that emits an
# email-format patch with one section per commit. This script never reads the
# repository, so it works for a fork PR and outside any clone.
#
# Limitation: git quotes paths containing tabs, newlines, backslashes, or
# non-ASCII characters. The outer quotes are stripped but the C-style escapes are
# not decoded; an anchor or publish comment on such a path falls back to
# file-level. Paths with spaces are handled.
#
# Exit codes: 0 on success, 2 on usage/input/no sections, 3 on an unwritable
# output directory or a file section whose path cannot be parsed.

set -euo pipefail

usage() {
  printf 'usage: %s <diff-file> <out-dir>\n' "$(basename "$0")" >&2
}

if [ "$#" -ne 2 ]; then
  usage
  exit 2
fi

DIFF=$1
OUT=$2

if [ ! -f "$DIFF" ]; then
  printf 'diff file not found: %s\n' "$DIFF" >&2
  exit 2
fi

if [ -z "$OUT" ] || [ "$OUT" = "/" ]; then
  printf 'refusing output directory: %s\n' "$OUT" >&2
  exit 2
fi

mkdir -p "$OUT/sections" || {
  printf 'cannot create output directory: %s\n' "$OUT" >&2
  exit 3
}

# Only clear sections from a previous run of this script; leave anything else
# in the scratch directory alone.
rm -f "$OUT"/sections/*.patch
: > "$OUT/files.tsv"
: > "$OUT/anchors.tsv"

awk \
  -v out="$OUT" \
  -v files_tsv="$OUT/files.tsv" \
  -v anchors_tsv="$OUT/anchors.tsv" '
BEGIN {
  file_index = 0
  path = ""
  old_path = ""
  old_header = ""
  status = ""
  added = 0
  deleted = 0
  binary = 0
  in_hunk = 0
  expect_header = 0
  new_line = 0
  diff_old = ""
  diff_new = ""
  section_rel = ""
  section_file = ""
}

function strip_cr(s) {
  sub(/\r$/, "", s)
  return s
}

# Strip the outer quotes git adds around unusual paths. C-style escapes inside
# are left alone; see the limitation at the top of the script.
function unquote(s) {
  s = strip_cr(s)
  if (s ~ /^".*"$/) {
    s = substr(s, 2, length(s) - 2)
  }
  return s
}

function header_old(s) {
  s = unquote(s)
  if (s == "/dev/null") return ""
  sub(/^a\//, "", s)
  return s
}

function header_new(s) {
  s = unquote(s)
  if (s == "/dev/null") return ""
  sub(/^b\//, "", s)
  return s
}

# Fallback for sections with no ---/+++ lines (mode-only changes). The diff
# line is "diff --git a/<path> b/<path>"; find the last " b/" so a path that
# itself contains " b/" still splits correctly.
function parse_diff_git(line) {
  line = substr(line, 12)
  if (line ~ /^"/) return
  idx = 0
  for (i = length(line) - 2; i >= 1; i--) {
    if (substr(line, i, 3) == " b/") {
      idx = i
      break
    }
  }
  if (idx > 0) {
    diff_old = substr(line, 3, idx - 3)
    diff_new = substr(line, idx + 3)
  }
}

function start_section() {
  file_index++
  section_rel = sprintf("sections/%04d.patch", file_index)
  section_file = out "/" section_rel
  printf "" > section_file
  close(section_file)
  path = ""
  old_path = ""
  old_header = ""
  status = ""
  added = 0
  deleted = 0
  binary = 0
  in_hunk = 0
  expect_header = 0
  new_line = 0
  diff_old = ""
  diff_new = ""
}

function finalize_section() {
  if (file_index == 0) return
  close(section_file)

  if (path == "") {
    if (status == "deleted" && old_header != "") {
      path = old_header
    } else if (diff_new != "") {
      path = diff_new
    } else if (old_path != "") {
      path = old_path
    } else if (diff_old != "") {
      path = diff_old
    }
  }

  if (path == "") {
    printf "split-patch: cannot parse the path of section %d (%s)\n", file_index, section_rel > "/dev/stderr"
    exit 3
  }

  if (old_path == "" && (status == "renamed" || status == "copied" || status == "deleted")) {
    old_path = diff_old
  }
  if (status == "") {
    status = "modified"
  }

  printf "%d\t%s\t%d\t%d\t%d\t%s\t%s\t%s\n", \
    file_index, status, added, deleted, binary, path, old_path, section_rel >> files_tsv
}

/^diff --git / {
  finalize_section()
  start_section()
  print $0 >> section_file
  parse_diff_git($0)
  next
}

# Ignore any preamble before the first section.
file_index == 0 { next }

{ print $0 >> section_file }

# A hunk header starts a new hunk and ends the previous one.
/^@@ / {
  if (match($0, /\+[0-9]+(,[0-9]+)?/)) {
    spec = substr($0, RSTART + 1, RLENGTH - 1)
    split(spec, parts, ",")
    new_line = parts[1] + 0
    in_hunk = 1
    expect_header = 0
  } else {
    in_hunk = 0
  }
  next
}

# Content inside a hunk. A line beginning with "+++" or "---" here is content,
# not a file header.
in_hunk {
  first = substr($0, 1, 1)

  if (first == "+") {
    if (path != "") {
      printf "%d\t%s\t%d\n", file_index, path, new_line >> anchors_tsv
    }
    added++
    new_line++
    next
  }

  if (first == "-") {
    deleted++
    next
  }

  if (first == "\\") {
    next
  }

  if (first == " " || $0 == "") {
    new_line++
    next
  }

  # Anything else ends the hunk; fall through so a following header is parsed.
  in_hunk = 0
}

/^new file mode / {
  status = "added"
  next
}

/^deleted file mode / {
  status = "deleted"
  next
}

/^rename from / {
  old_path = unquote(substr($0, 13))
  status = "renamed"
  next
}

/^rename to / {
  path = unquote(substr($0, 11))
  status = "renamed"
  next
}

/^copy from / {
  old_path = unquote(substr($0, 11))
  status = "copied"
  next
}

/^copy to / {
  path = unquote(substr($0, 9))
  status = "copied"
  next
}

/^Binary files / {
  binary = 1
  in_hunk = 0
  next
}

/^GIT binary patch/ {
  binary = 1
  in_hunk = 0
  next
}

/^--- / {
  if (!in_hunk) {
    old_header = header_old(substr($0, 5))
    expect_header = 1
  }
  next
}

/^\+\+\+ / {
  if (expect_header) {
    new_header = header_new(substr($0, 5))
    if (new_header == "") {
      status = "deleted"
      path = old_header
      old_path = old_header
    } else {
      path = new_header
    }
    expect_header = 0
  }
  next
}

END {
  if (file_index == 0) {
    printf "split-patch: no diff --git sections found\n" > "/dev/stderr"
    exit 2
  }
  finalize_section()
}
' "$DIFF"
