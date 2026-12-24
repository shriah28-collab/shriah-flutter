#!/usr/bin/env bash
# Proves that a backup can really be restored: fills an EMPTY database from it and compares every table and rule.
#   RESTORE_URL='postgresql://… empty test database …' BACKUP_PASS='…' tools/restore_check.sh full-….tar.enc
# Never give it a database with data: it stops when public has any table.
set -euo pipefail
: "${RESTORE_URL:?set RESTORE_URL}" "${BACKUP_PASS:?set BACKUP_PASS}"
file=${1:?backup file}; tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
[ "$(psql "$RESTORE_URL" -Atc "select count(*) from pg_tables where schemaname='public'")" = 0 ] || { echo "The target is not empty. Nothing was done." >&2; exit 2; }
[ -f "$file.sha256" ] && [ "$(sha256sum < "$file" | cut -d' ' -f1)" != "$(cut -d' ' -f1 < "$file.sha256")" ] && { echo "The file is damaged." >&2; exit 2; }
openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass env:BACKUP_PASS -in "$file" | tar -C "$tmp" -xf -
P() { psql "$RESTORE_URL" -qAt -v ON_ERROR_STOP=1 "$@"; }
P -c "do \$\$ declare r text; begin foreach r in array array['anon','authenticated','service_role'] loop if not exists (select 1 from pg_roles where rolname=r) then execute 'create role '||r||' nologin'; end if; end loop; end \$\$;"
while read -r ext schema; do
  psql "$RESTORE_URL" -qAt -c "create schema if not exists \"$schema\"; create extension if not exists \"$ext\" schema \"$schema\"" 2>/dev/null || echo "extension $ext is not available here (fine for a check, needed on the real server)"
done < "$tmp/extensions.txt"
if [ "$(P -c "select to_regnamespace('auth') is null")" = t ] && [ -f "$tmp/frame.dump" ]; then
  pg_restore -d "$RESTORE_URL" --no-owner --section=pre-data "$tmp/frame.dump" 2> "$tmp/err0" || true
  plain=1
fi
# Rules first, then rows with triggers asleep, so nothing is counted a second time.
pg_restore -d "$RESTORE_URL" --no-owner --section=pre-data "$tmp/app.dump" 2> "$tmp/err1" || true
pg_restore -d "$RESTORE_URL" --no-owner --data-only --disable-triggers "$tmp/logins.dump" 2> "$tmp/err2" || true
pg_restore -d "$RESTORE_URL" --no-owner --section=data --disable-triggers "$tmp/app.dump" 2> "$tmp/err3" || true
frame() { [ -f "$tmp/frame.dump" ] || return 0; pg_restore -l "$tmp/frame.dump" --section=post-data | grep -E "$1" "${@:3}" > "$tmp/list" || true; pg_restore -d "$RESTORE_URL" --no-owner -L "$tmp/list" "$tmp/frame.dump" 2> "$tmp/$2" || true; }
ours=' (POLICY|TRIGGER|ROW SECURITY) '
[ -z "${plain:-}" ] || frame "$ours" err5 -v # keys of the login tables, which our tables point to
pg_restore -d "$RESTORE_URL" --no-owner --section=post-data "$tmp/app.dump" 2> "$tmp/err4" || true
# Our own rules on the login and storage tables use functions of the app, so they come last.
frame "$ours" err6
grep -h 'error:' "$tmp"/err? | grep -v 'schema "public" already exists\|errors ignored' | sort | uniq -c | sort -rn | head -20 || true
{ echo 'begin;'; cat "$(dirname "$0")/backup_manifest.sql"; echo 'commit;'; } | P | sort > "$tmp/now.txt"
if diff "$tmp/manifest.txt" "$tmp/now.txt" > "$tmp/diff.txt"; then
  echo "RESTORE OK: $(grep -c '^table ' "$tmp/now.txt") tables, $(awk '/^table /{n+=$3} END{print n}' "$tmp/now.txt") rows, functions, policies (storage too), triggers and rights are the same."
else
  echo "RESTORE DIFFERS:"; head -40 "$tmp/diff.txt"; exit 1
fi
