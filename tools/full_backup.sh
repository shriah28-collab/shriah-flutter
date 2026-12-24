#!/usr/bin/env bash
# Full database backup: rows, functions, rules (policies), triggers, logins and the list of pictures, all from one moment.
#   DB_URL='postgresql://…' BACKUP_PASS='…' tools/full_backup.sh /path/outside/the/repo
# Only reads the database. The result is one encrypted file; without BACKUP_PASS nobody can open it.
set -euo pipefail
: "${DB_URL:?set DB_URL}" "${BACKUP_PASS:?set BACKUP_PASS}"
out=$(realpath -m "${1:?folder for the backup}")
here=$(cd "$(dirname "$0")/.." && pwd)
case "$out/" in "$here"/*) echo "This repository is public: choose a folder outside it." >&2; exit 2 ;; esac
export PGOPTIONS='-c default_transaction_read_only=on'
server=$(psql "$DB_URL" -Atc 'show server_version_num'); client=$(pg_dump --version | grep -oE '[0-9]+' | head -1)
[ "$client" -ge $((server / 10000)) ] || { echo "pg_dump $client is older than the server ($((server / 10000)))" >&2; exit 2; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
sql="$(dirname "$0")/backup_manifest.sql"
# Every part sees the same moment: one transaction stays open and lends its snapshot.
coproc KEEP { psql "$DB_URL" -qAt; }
echo "begin isolation level repeatable read read only; select pg_export_snapshot();" >&"${KEEP[1]}"
read -r snap <&"${KEEP[0]}"
pg_dump "$DB_URL" --snapshot="$snap" --format=custom --no-owner --schema=public -f "$tmp/app.dump"
have() { psql "$DB_URL" -Atc "select to_regclass('$1') is not null"; }
logins=(); for t in auth.users auth.identities storage.buckets storage.objects; do [ "$(have $t)" = t ] && logins+=("--table=$t"); done
pg_dump "$DB_URL" --snapshot="$snap" --format=custom --data-only --no-owner "${logins[@]}" -f "$tmp/logins.dump"
# The frame around it (login and storage tables, without rows): only for a check on a plain server, a Supabase project has it.
frame=(); for s in auth storage; do frame+=("--schema=$s"); done
pg_dump "$DB_URL" --snapshot="$snap" --format=custom --schema-only --no-owner "${frame[@]}" -f "$tmp/frame.dump" || echo "no frame: the check then needs a Supabase project" >&2
psql "$DB_URL" -Atc "select extname||' '||nspname from pg_extension e join pg_namespace n on n.oid=extnamespace where extname<>'plpgsql' order by 1" > "$tmp/extensions.txt"
[ "$(have cron.job)" = t ] && psql "$DB_URL" -Atc "select jsonb_agg(to_jsonb(j)) from cron.job j" > "$tmp/cron.json"
{ echo "set transaction snapshot '$snap';"; cat "$sql"; } > "$tmp/m.sql"
{ echo 'begin isolation level repeatable read read only;'; cat "$tmp/m.sql"; echo 'commit;'; } | psql "$DB_URL" -qAt -v ON_ERROR_STOP=1 | sort > "$tmp/manifest.txt"
rm "$tmp/m.sql"; echo 'commit; \q' >&"${KEEP[1]}"
mkdir -p "$out"; file="$out/full-$(date -u +%Y%m%d-%H%M).tar.enc"
tar -C "$tmp" -cf - . | openssl enc -aes-256-cbc -pbkdf2 -iter 200000 -salt -pass env:BACKUP_PASS -out "$file"
sha256sum "$file" | tee "$file.sha256"
echo "tables: $(grep -c '^table ' "$tmp/manifest.txt"), rows: $(awk '/^table /{n+=$3} END{print n}' "$tmp/manifest.txt")"
