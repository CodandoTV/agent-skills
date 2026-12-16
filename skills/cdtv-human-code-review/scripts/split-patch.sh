#!/usr/bin/env bash
# Split a git-style unified diff into per-file sections, filter generated files,
# and map added lines for inline review anchors.
#
# Usage:
#   split-patch.sh [--gitattributes <attr-file>] <diff-file> <out-dir>
#
# Output under <out-dir>:
#   sections/0001.patch   one complete file section per reviewable file, in diff order
#   files.tsv             index, status, added, deleted, binary, path, old_path, section
#   anchors.tsv           index, path, new-side line number for every added line
#   ignored.tsv           path, status, added, deleted, reason (gitattributes | generated)
#
# All TSVs are tab-separated and headerless. Status is one of added, deleted,
# renamed, copied, or modified. old_path is set for renamed, copied, and deleted
# files and empty otherwise. Binary files have no anchors.
#
# Generated files are excluded from sections/, files.tsv, and anchors.tsv and
# recorded in ignored.tsv instead; remaining reviewable files are numbered
# contiguously 1..N_FILES. Precedence matches GitHub Linguist:
#   1. .gitattributes linguist-generated rules (last matching rule wins;
#      -linguist-generated or linguist-generated=false keeps a file reviewable;
#      !linguist-generated resets to built-in rules). .gitattributes itself is
#      never ignored.
#   2. Built-in codegen, build, and minified/sourcemap path patterns (lockfiles
#      remain reviewable unless marked linguist-generated in .gitattributes).
#   3. Top-of-file (lines 1..30) comment banners carrying @generated or a
#      "generated ... do not edit/modify" notice.
#
# The input is expected to be the output of `gh pr diff` (a git-style unified
# diff starting with "diff --git"). Do not pass --patch: that emits an
# email-format patch with one section per commit. This script never reads a git
# repository, so it works for a fork PR and outside any clone.
#
# Limitation: git quotes paths containing tabs, newlines, backslashes, or
# non-ASCII characters. The outer quotes are stripped but the C-style escapes are
# not decoded; an anchor or publish comment on such a path falls back to
# file-level. Paths with spaces are handled.
#
# Exit codes: 0 on success (including when every changed file is generated),
# 2 on usage/input/no diff sections, 3 on an unwritable output directory or a
# file section whose path cannot be parsed.

set -euo pipefail

usage() {
  printf 'usage: %s [--gitattributes <attr-file>] <diff-file> <out-dir>\n' "$(basename "$0")" >&2
}

ATTR_FILE=""
if [ "$#" -ge 1 ] && [ "$1" = "--gitattributes" ]; then
  if [ "$#" -ne 4 ]; then
    usage
    exit 2
  fi
  ATTR_FILE=$2
  shift 2
fi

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

if [ -n "$ATTR_FILE" ] && [ ! -f "$ATTR_FILE" ]; then
  printf 'gitattributes file not found: %s\n' "$ATTR_FILE" >&2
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

# Only clear sections and temporary artifacts from a previous run of this
# script; leave anything else in the scratch directory alone.
rm -f "$OUT"/sections/*.patch "$OUT"/sections/.raw_*.patch \
      "$OUT/.raw_anchors.tsv" "$OUT/.index_map.tsv" "$OUT/.renames.tsv"
: > "$OUT/files.tsv"
: > "$OUT/anchors.tsv"
: > "$OUT/ignored.tsv"
: > "$OUT/.raw_anchors.tsv"
: > "$OUT/.index_map.tsv"
: > "$OUT/.renames.tsv"

awk \
  -v out="$OUT" \
  -v attr_file="$ATTR_FILE" \
  -v files_tsv="$OUT/files.tsv" \
  -v ignored_tsv="$OUT/ignored.tsv" \
  -v raw_anchors_tsv="$OUT/.raw_anchors.tsv" \
  -v index_map_tsv="$OUT/.index_map.tsv" \
  -v renames_tsv="$OUT/.renames.tsv" '
BEGIN {
  raw_index = 0
  kept_index = 0
  path = ""
  old_path = ""
  old_header = ""
  status = ""
  added = 0
  deleted = 0
  binary = 0
  in_hunk = 0
  expect_header = 0
  old_line = 0
  new_line = 0
  has_gen_marker = 0
  has_deleted_gen_marker = 0
  diff_old = ""
  diff_new = ""
  raw_section_rel = ""
  raw_section_file = ""

  attr_count = 0
  if (attr_file != "") {
    while ((getline aline < attr_file) > 0) {
      parse_gitattributes_line(aline)
    }
    close(attr_file)
  }
}

function strip_cr(s) {
  sub(/\r$/, "", s)
  return s
}

function basename_of(p,    slash, tmp) {
  tmp = p
  while ((slash = index(tmp, "/")) > 0) {
    tmp = substr(tmp, slash + 1)
  }
  return tmp
}

function is_ere_meta(ch) {
  return (ch == "." || ch == "+" || ch == "*" || ch == "?" || \
          ch == "(" || ch == ")" || ch == "[" || ch == "]" || \
          ch == "{" || ch == "}" || ch == "^" || ch == "$" || \
          ch == "|" || ch == "\\")
}

# Translate a gitattributes glob pattern into an anchored POSIX ERE.
function glob_to_ere(pat,    re, i, n, c, nc, j, cls) {
  while (gsub(/\/\*\*\/\*\*/, "/**", pat) > 0) {}
  n = length(pat)
  re = "^"
  i = 1
  while (i <= n) {
    c = substr(pat, i, 1)

    if (i == 1 && substr(pat, 1, 3) == "**/") {
      re = re "(.+/)?"
      i += 3
      continue
    }

    if (c == "/" && substr(pat, i, 4) == "/**/") {
      re = re "(/|/.+/)"
      i += 4
      continue
    }

    if (c == "/" && substr(pat, i) == "/**") {
      re = re "/.*"
      break
    }

    if (c == "*" && substr(pat, i, 2) == "**") {
      re = re ".*"
      i += 2
      continue
    }

    if (c == "*") {
      re = re "[^/]*"
      i++
      continue
    }

    if (c == "?") {
      re = re "[^/]"
      i++
      continue
    }

    if (c == "[") {
      j = i + 1
      if (j <= n && (substr(pat, j, 1) == "!" || substr(pat, j, 1) == "^")) j++
      if (j <= n && substr(pat, j, 1) == "]") j++
      while (j <= n && substr(pat, j, 1) != "]") j++
      if (j <= n) {
        cls = substr(pat, i + 1, j - i - 1)
        # Git matching (FNM_PATHNAME) never lets a bracket class match "/", but a
        # negated ERE class does, so exclude it explicitly. A leading "]"
        # must stay first to remain a literal.
        if (substr(cls, 1, 1) == "!" || substr(cls, 1, 1) == "^") {
          cls = substr(cls, 2)
          if (substr(cls, 1, 1) == "]") {
            cls = "^]/" substr(cls, 2)
          } else {
            cls = "^/" cls
          }
        }
        re = re "[" cls "]"
        i = j + 1
        continue
      }
      re = re "\\["
      i++
      continue
    }

    if (c == "\\" && i < n) {
      i++
      nc = substr(pat, i, 1)
      if (is_ere_meta(nc)) {
        re = re "\\" nc
      } else {
        re = re nc
      }
      i++
      continue
    }

    if (is_ere_meta(c)) {
      re = re "\\" c
    } else {
      re = re c
    }
    i++
  }
  return re "$"
}

function parse_gitattributes_line(line,    k, len, ch, raw_pat, rest, n_tok, toks, t, tok, state, has_slash, pat) {
  line = strip_cr(line)
  sub(/^[ \t]+/, "", line)
  if (line == "" || substr(line, 1, 1) == "#") return

  raw_pat = ""
  rest = ""
  len = length(line)

  if (substr(line, 1, 1) == "\042") {
    k = 2
    while (k <= len) {
      ch = substr(line, k, 1)
      if (ch == "\\" && k < len) {
        raw_pat = raw_pat substr(line, k, 2)
        k += 2
        continue
      }
      if (ch == "\042") {
        break
      }
      raw_pat = raw_pat ch
      k++
    }
    if (k > len) return
    rest = substr(line, k + 1)
  } else {
    k = 1
    while (k <= len) {
      ch = substr(line, k, 1)
      if (ch == "\\" && k < len) {
        raw_pat = raw_pat substr(line, k, 2)
        k += 2
        continue
      }
      if (ch == " " || ch == "\t") {
        break
      }
      raw_pat = raw_pat ch
      k++
    }
    rest = substr(line, k)
  }

  if (raw_pat == "") return

  n_tok = split(rest, toks, /[ \t]+/)
  state = ""
  for (t = 1; t <= n_tok; t++) {
    tok = toks[t]
    if (tok == "") continue
    if (tok == "linguist-generated" || tok == "linguist-generated=true") {
      state = "true"
    } else if (tok == "-linguist-generated" || tok == "linguist-generated=false") {
      state = "false"
    } else if (tok == "!linguist-generated") {
      state = "unspecified"
    }
  }
  if (state == "") return

  has_slash = (index(raw_pat, "/") > 0 ? 1 : 0)
  pat = raw_pat
  if (has_slash) {
    sub(/^\/+/, "", pat)
  }
  if (pat ~ /\/$/) {
    sub(/\/+$/, "", pat)
    if (pat != "") {
      pat = pat "/**"
    } else {
      pat = "**"
    }
  }
  if (pat == "") return

  attr_count++
  attr_has_slash[attr_count] = has_slash
  attr_re[attr_count] = glob_to_ere(pat)
  attr_state[attr_count] = state
}

function eval_gitattributes(p,    base, state, k, target) {
  base = basename_of(p)
  state = "unspecified"
  for (k = 1; k <= attr_count; k++) {
    target = (attr_has_slash[k] ? p : base)
    if (target ~ attr_re[k]) {
      state = attr_state[k]
    }
  }
  return state
}

function is_generated_path(p,    base) {
  base = basename_of(p)

  # Generated / build output directories.
  if (p ~ /(^|\/)(__generated__|generated)\//) return 1
  if (p ~ /(^|\/)dist\//) return 1
  if (p ~ /^build\// || p ~ /\/build\/generated\//) return 1

  # Dart / Flutter codegen.
  if (base ~ /\.(g|freezed|gr|mocks|config|chopper|pb|pbenum|pbjson|pbserver)\.dart$/) return 1

  # Protobuf / gRPC codegen.
  if (base ~ /(\.pb|_pb|\.pb\.gw|_grpc\.pb)\.go$/) return 1
  if (base ~ /(_pb2|_pb2_grpc)\.py$/ || base ~ /_pb2\.pyi$/) return 1
  if (base ~ /\.pb\.(ts|js|d\.ts|cc|h|swift)$/ || base ~ /\.grpc\.swift$/) return 1

  # Common codegen suffixes across languages.
  if (base ~ /\.(generated|gen)\.[^.]+$/) return 1
  if (base ~ /_generated\.[^.]+$/ || base ~ /_gen\.go$/) return 1
  if (base ~ /\.(designer|g|g\.i)\.cs$/) return 1

  # Minified assets and sourcemaps.
  if (base ~ /\.min\.(js|mjs|cjs|css)$/) return 1
  if (base ~ /\.(js|mjs|cjs|css|d\.ts)\.map$/) return 1

  return 0
}

function is_generated_header_line(content,    trimmed, pos, prev_ch, next_ch, low) {
  content = strip_cr(content)
  trimmed = content
  sub(/^[ \t]+/, "", trimmed)
  if (trimmed !~ /^(\/\/|\/\*|\*|#|--|<!--|;|%)/) {
    return 0
  }

  pos = index(trimmed, "@generated")
  if (pos > 0) {
    prev_ch = (pos > 1 ? substr(trimmed, pos - 1, 1) : "")
    next_ch = substr(trimmed, pos + 10, 1)
    if (prev_ch !~ /[\042\047\140A-Za-z0-9_-]/ && next_ch !~ /[\042\047\140A-Za-z0-9_-]/) {
      return 1
    }
  }

  low = tolower(trimmed)
  if (low ~ /(code generated|generated code|auto-?generated|automatically generated|generated (file|by )).*(do not|should not|don\047t) (be )?(edit|modify|edited|modified)/) {
    return 1
  }
  if (low ~ /(do not|should not|don\047t) (be )?(edit|modify|edited|modified)[^a-z0-9]+.*(code generated|generated code|auto-?generated|automatically generated|generated (file|by ))/) {
    return 1
  }
  return 0
}

function classify_file(p, marker_hit,    attr) {
  # Never ignore .gitattributes itself so a PR editing linguist-generated rules
  # always surfaces its .gitattributes diff to the reviewer.
  if (p == ".gitattributes" || p ~ /\/\.gitattributes$/) {
    return ""
  }

  attr = eval_gitattributes(p)
  if (attr == "true") return "gitattributes"
  if (attr == "false") return ""

  if (is_generated_path(p)) return "generated"
  if (marker_hit) return "generated"
  return ""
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
  raw_index++
  raw_section_rel = sprintf("sections/.raw_%04d.patch", raw_index)
  raw_section_file = out "/" raw_section_rel
  printf "" > raw_section_file
  close(raw_section_file)
  path = ""
  old_path = ""
  old_header = ""
  status = ""
  added = 0
  deleted = 0
  binary = 0
  in_hunk = 0
  expect_header = 0
  old_line = 0
  new_line = 0
  has_gen_marker = 0
  has_deleted_gen_marker = 0
  diff_old = ""
  diff_new = ""
}

function finalize_section(    eff_marker, reason, final_rel) {
  if (raw_index == 0) return
  close(raw_section_file)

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
    printf "split-patch: cannot parse the path of section %d (%s)\n", raw_index, raw_section_rel > "/dev/stderr"
    exit 3
  }

  if (old_path == "" && (status == "renamed" || status == "copied" || status == "deleted")) {
    old_path = diff_old
  }
  if (status == "") {
    status = "modified"
  }

  eff_marker = (status == "deleted" ? has_deleted_gen_marker : has_gen_marker)
  reason = classify_file(path, eff_marker)

  if (reason != "") {
    printf "%s\t%s\t%d\t%d\t%s\n", path, status, added, deleted, reason >> ignored_tsv
    printf "%s\t\n", raw_section_rel >> renames_tsv
    return
  }

  kept_index++
  final_rel = sprintf("sections/%04d.patch", kept_index)
  printf "%d\t%d\n", raw_index, kept_index >> index_map_tsv
  printf "%s\t%s\n", raw_section_rel, final_rel >> renames_tsv
  printf "%d\t%s\t%d\t%d\t%d\t%s\t%s\t%s\n", \
    kept_index, status, added, deleted, binary, path, old_path, final_rel >> files_tsv
}

/^diff --git / {
  finalize_section()
  start_section()
  print $0 >> raw_section_file
  parse_diff_git($0)
  next
}

# Ignore any preamble before the first section.
raw_index == 0 { next }

{ print $0 >> raw_section_file }

# A hunk header starts a new hunk and ends the previous one.
/^@@ / {
  old_line = 0
  if (match($0, /-[0-9]+(,[0-9]+)?/)) {
    ospec = substr($0, RSTART + 1, RLENGTH - 1)
    split(ospec, oparts, ",")
    old_line = oparts[1] + 0
  }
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
    if (new_line >= 1 && new_line <= 30 && is_generated_header_line(substr($0, 2))) {
      has_gen_marker = 1
    }
    if (path != "") {
      printf "%d\t%s\t%d\n", raw_index, path, new_line >> raw_anchors_tsv
    }
    added++
    new_line++
    next
  }

  if (first == "-") {
    if (old_line >= 1 && old_line <= 30 && is_generated_header_line(substr($0, 2))) {
      has_deleted_gen_marker = 1
    }
    deleted++
    old_line++
    next
  }

  if (first == "\\") {
    next
  }

  if (first == " " || $0 == "") {
    if (new_line >= 1 && new_line <= 30 && is_generated_header_line(substr($0, 2))) {
      has_gen_marker = 1
    }
    old_line++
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
  if (raw_index == 0) {
    printf "split-patch: no diff --git sections found\n" > "/dev/stderr"
    exit 2
  }
  finalize_section()
}
' "$DIFF"

# Materialize final section files for kept entries and delete ignored ones.
while IFS=$'\t' read -r src dst; do
  [ -n "$src" ] || continue
  if [ -n "$dst" ]; then
    mv "$OUT/$src" "$OUT/$dst"
  else
    rm -f "$OUT/$src"
  fi
done < "$OUT/.renames.tsv"

# Remap anchors from raw section indices to kept reviewable indices 1..N_FILES.
if [ -s "$OUT/.index_map.tsv" ] && [ -s "$OUT/.raw_anchors.tsv" ]; then
  awk -F'\t' '
    NR == FNR { map[$1] = $2; next }
    ($1 in map) { printf "%d\t%s\t%s\n", map[$1], $2, $3 }
  ' "$OUT/.index_map.tsv" "$OUT/.raw_anchors.tsv" > "$OUT/anchors.tsv"
fi

rm -f "$OUT/.raw_anchors.tsv" "$OUT/.index_map.tsv" "$OUT/.renames.tsv"
