# shellcheck shell=bash
# Incremental static archive builder for Bloodshot's macOS Obj-C/Metal runtime.
# Compiles src/mac/sources.list into src/.maclib/libbsmac.a with -MMD
# header/#embed dependency tracking and -Wall -Wextra -Werror so Blood's
# stage=link skips re-scanning 139 Objective-C translation units and SDK headers
# on every film rebuild.
# Sourced by scripts/bloodshot.

_bs_mac_parse_deps() {
  LC_ALL=C awk '
    function flush_buf(   i, n, toks) {
      if (buf == "") return
      sub(/^[^:]*:[[:space:]]*/, "", buf)
      n = split(buf, toks, /[[:space:]]+/)
      for (i = 1; i <= n; i++) {
        if (toks[i] != "") print toks[i]
      }
      buf = ""
    }
    {
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /\\$/) {
        sub(/\\$/, "", line)
        buf = buf " " line
        next
      }
      buf = buf " " line
      flush_buf()
    }
    END { flush_buf() }
  ' "$@"
}

# Single-pass nanosecond-precision staleness check across existing .o/.d pairs.
# Emits each stale manifest entry (e.g. mac/pathtrace_oidn_mac.m), one per line.
_bs_mac_find_stale() {
  local root="$1" obj_dir="$2"
  shift 2
  local -a rels=("$@")
  (( ${#rels[@]} > 0 )) || return 0

  local map_file stat_file
  map_file="$(mktemp "${TMPDIR:-/tmp}/bs-mac-map.XXXXXX")"
  stat_file="$(mktemp "${TMPDIR:-/tmp}/bs-mac-stat.XXXXXX")"
  trap 'rm -f "$map_file" "$stat_file"; trap - RETURN' RETURN

  local -a dep_files=() stat_paths=()
  local rel base obj dep src
  for rel in "${rels[@]}"; do
    base="${rel#mac/}"
    obj="$obj_dir/${base}.o"
    dep="$obj_dir/${base}.d"
    src="$root/src/$rel"
    printf '%s\t%s\t%s\t%s\n' "$dep" "$rel" "$obj" "$src" >> "$map_file"
    dep_files+=("$dep")
    stat_paths+=("$obj" "$src")
  done

  local p
  while IFS= read -r p; do
    [[ -n "$p" ]] && stat_paths+=("$p")
  done < <(_bs_mac_parse_deps "${dep_files[@]}" | LC_ALL=C sort -u)

  # Missing paths are omitted by stat and flagged stale by awk.
  printf '%s\0' "${stat_paths[@]}" | xargs -0 stat -f '%Fm %Fc %N' 2>/dev/null > "$stat_file" || true

  LC_ALL=C awk -v stat_file="$stat_file" -v map_file="$map_file" '
    function split_ts(ts, out,   k) {
      k = index(ts, ".")
      if (k > 0) {
        out[1] = substr(ts, 1, k - 1) + 0
        out[2] = substr(ts, k + 1) + 0
      } else {
        out[1] = ts + 0
        out[2] = 0
      }
    }
    function ts_gt(s1, n1, s2, n2) {
      return (s1 > s2) || (s1 == s2 && n1 > n2)
    }
    function dep_newer_than_obj(d, o) {
      if (!(d in seen) || !(o in seen)) return 1
      return ts_gt(ms[d], mn[d], ms[o], mn[o]) || ts_gt(cs[d], cn[d], cs[o], cn[o])
    }
    function mark_stale(f) {
      if (!(f in stale)) {
        stale[f] = 1
        print rel_of[f]
      }
    }
    function flush_buf(f,   i, n, toks, o) {
      if (buf == "") return
      sub(/^[^:]*:[[:space:]]*/, "", buf)
      n = split(buf, toks, /[[:space:]]+/)
      o = obj_of[f]
      for (i = 1; i <= n; i++) {
        if (toks[i] == "") continue
        dep_cnt[f]++
        if (!(f in stale) && dep_newer_than_obj(toks[i], o)) mark_stale(f)
      }
      buf = ""
    }
    BEGIN {
      while ((getline line < stat_file) > 0) {
        sp1 = index(line, " ")
        if (sp1 == 0) continue
        m = substr(line, 1, sp1 - 1)
        rest = substr(line, sp1 + 1)
        sp2 = index(rest, " ")
        if (sp2 == 0) continue
        c = substr(rest, 1, sp2 - 1)
        path = substr(rest, sp2 + 1)
        split_ts(m, mt)
        split_ts(c, ct)
        seen[path] = 1
        ms[path] = mt[1]; mn[path] = mt[2]
        cs[path] = ct[1]; cn[path] = ct[2]
      }
      close(stat_file)
      FS = "\t"
      while ((getline < map_file) > 0) {
        dep_order[++nd] = $1
        rel_of[$1] = $2
        obj_of[$1] = $3
        src_of[$1] = $4
        if (dep_newer_than_obj($4, $3)) mark_stale($1)
      }
      close(map_file)
      cur = ""; buf = ""
    }
    FNR == 1 {
      if (cur != "") flush_buf(cur)
      cur = FILENAME
      buf = ""
    }
    {
      if (cur in stale) next
      line = $0
      sub(/\r$/, "", line)
      if (line ~ /\\$/) {
        sub(/\\$/, "", line)
        buf = buf " " line
        next
      }
      buf = buf " " line
      flush_buf(cur)
    }
    END {
      if (cur != "") flush_buf(cur)
      for (i = 1; i <= nd; i++) {
        f = dep_order[i]
        if (!(f in stale) && dep_cnt[f] == 0) mark_stale(f)
      }
    }
  ' "${dep_files[@]}"
}

ensure_mac_archive() {
  [[ ${OSTYPE:-} == darwin* ]] || return 0
  local manifest="$ROOT/src/mac/sources.list"
  [[ -f "$manifest" ]] || return 0

  local mac_dir="$ROOT/src/.maclib"
  local obj_dir="$mac_dir/objs"
  local lib="$mac_dir/libbsmac.a"
  local flags_stamp="$mac_dir/flags.stamp"
  local list_stamp="$mac_dir/list.stamp"
  local deps_list="$mac_dir/deps.list"
  local cc
  cc="$(resolve_tool "${BLOOD_CC:-${CC:-}}" clang)"

  local cc_ver flags_sig list_sig
  cc_ver="$("$cc" --version 2>/dev/null | head -n 1 || echo unknown)"
  flags_sig="v2|${cc}|${cc_ver}|--target=arm64-apple-macosx15.0|-O3|-std=c23|-fobjc-arc|-Wall|-Wextra|-Werror|-mcpu=apple-m1"
  list_sig="$(shasum -a 256 "$manifest" | awk '{ print $1 }')"

  # Fast path: archive exists, compiler/flags/list match, and every -MMD dependency
  # recorded at archive build time (all .m, .h, .inc, and #embed inputs) is unchanged.
  if [[ -f "$lib" && -f "$flags_stamp" && -f "$list_stamp" && -f "$deps_list" ]] &&
     [[ "$(cat "$flags_stamp" 2>/dev/null)" == "$flags_sig" ]] &&
     [[ "$(cat "$list_stamp" 2>/dev/null)" == "$list_sig" ]]; then
    local -a tracked=()
    local dep_path
    while IFS= read -r dep_path; do
      [[ -n "$dep_path" ]] && tracked+=("$dep_path")
    done < "$deps_list"
    if (( ${#tracked[@]} > 0 )); then
      local hit rc=0
      hit="$(find "${tracked[@]}" -maxdepth 0 \( -newer "$lib" -o -cnewer "$lib" \) -print -quit 2>/dev/null)" || rc=$?
      if (( rc == 0 )) && [[ -z "$hit" ]]; then
        return 0
      fi
    fi
  fi

  mkdir -p "$ROOT/target" "$obj_dir"
  (
    exec 8>>"$ROOT/target/.mac_archive.lock"
    lockf 8

    local full_rebuild=0
    if [[ ! -f "$flags_stamp" ]] || [[ "$(cat "$flags_stamp" 2>/dev/null)" != "$flags_sig" ]]; then
      rm -rf "$obj_dir"
      mkdir -p "$obj_dir"
      full_rebuild=1
    fi

    local -a stale=() check_rels=() all_objs=() all_deps=()
    local rel base obj dep
    while IFS= read -r rel; do
      [[ -n "$rel" && "$rel" != \#* ]] || continue
      base="${rel#mac/}"
      obj="$obj_dir/${base}.o"
      dep="$obj_dir/${base}.d"
      all_objs+=("$obj")
      all_deps+=("$dep")
      if (( full_rebuild == 1 )) || [[ ! -f "$obj" || ! -f "$dep" ]]; then
        stale+=("$rel")
      else
        check_rels+=("$rel")
      fi
    done < "$manifest"

    if (( ${#check_rels[@]} > 0 )); then
      while IFS= read -r rel; do
        [[ -n "$rel" ]] && stale+=("$rel")
      done < <(_bs_mac_find_stale "$ROOT" "$obj_dir" "${check_rels[@]}")
    fi

    # Remove orphan objects/depfiles if a source file was removed from sources.list.
    local pruned=0 existing keep
    for existing in "$obj_dir"/*.o; do
      [[ -f "$existing" ]] || continue
      keep=0
      for obj in "${all_objs[@]}"; do
        if [[ "$existing" == "$obj" ]]; then keep=1; break; fi
      done
      if (( keep == 0 )); then
        rm -f "$existing" "${existing%.o}.d"
        pruned=1
      fi
    done

    if (( ${#stale[@]} > 0 )); then
      local ncpu
      ncpu="$(sysctl -n hw.ncpu 2>/dev/null || echo 8)"
      printf '%s\0' "${stale[@]}" \
        | xargs -0 -P "$ncpu" -I{} bash -euo pipefail -c '
            cc="$1"; root="$2"; obj_dir="$3"; rel="$4"
            src="$root/src/$rel"
            base="${rel#mac/}"
            obj="$obj_dir/${base}.o"
            dep="$obj_dir/${base}.d"
            tmp_obj="${obj}.tmp.$$"
            tmp_dep="${dep}.tmp.$$"
            trap "rm -f \"$tmp_obj\" \"$tmp_dep\"" EXIT
            "$cc" -c --target=arm64-apple-macosx15.0 -O3 \
              -std=c23 -fobjc-arc -Wall -Wextra -Werror -mcpu=apple-m1 \
              -MMD -MF "$tmp_dep" \
              -I"$root/src" -I"$root/src/mac" -I"$root/pkg/ui" \
              -o "$tmp_obj" "$src"
            mv -f "$tmp_dep" "$dep"
            mv -f "$tmp_obj" "$obj"
            trap - EXIT
          ' _ "$cc" "$ROOT" "$obj_dir" {}
    fi

    local rebuilt=0
    if (( ${#stale[@]} > 0 || pruned == 1 )) || [[ ! -f "$lib" ]]; then
      local tmp_lib="$mac_dir/libbsmac.a.tmp.$$"
      rm -f "$tmp_lib"
      /usr/bin/ar rcs "$tmp_lib" "${all_objs[@]}"
      mv -f "$tmp_lib" "$lib"
      rebuilt=1
    fi

    if (( rebuilt == 1 )) || [[ ! -f "$deps_list" ]]; then
      local tmp_deps="$deps_list.tmp.$$"
      _bs_mac_parse_deps "${all_deps[@]}" | LC_ALL=C sort -u > "$tmp_deps"
      mv -f "$tmp_deps" "$deps_list"
    fi

    if [[ ! -f "$flags_stamp" ]] || [[ "$(cat "$flags_stamp" 2>/dev/null)" != "$flags_sig" ]]; then
      printf '%s\n' "$flags_sig" > "$flags_stamp.tmp.$$" && mv -f "$flags_stamp.tmp.$$" "$flags_stamp"
    fi
    if [[ ! -f "$list_stamp" ]] || [[ "$(cat "$list_stamp" 2>/dev/null)" != "$list_sig" ]]; then
      printf '%s\n' "$list_sig" > "$list_stamp.tmp.$$" && mv -f "$list_stamp.tmp.$$" "$list_stamp"
    fi
  )
}
