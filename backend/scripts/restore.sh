#!/usr/bin/env bash
# استعادة نسخة احتياطية: قاعدة البيانات + ملفات المحاضرات.
# تحذير: تستبدل البيانات الحالية بالكامل. توقف الـ API أثناء الاستعادة.
#
# الاستخدام على السيرفر:
#   ./scripts/restore.sh backups/almashreq-db-20261221-021500.sql.gz \
#                        backups/almashreq-documents-20261221-021500.tar.gz
#   ./scripts/restore.sh --yes <db.sql.gz> <documents.tar.gz>   # بلا سؤال تأكيد
set -euo pipefail
cd "$(dirname "$0")/.."

COMPOSE_FILE="${COMPOSE_FILE:-docker-compose.prod.yml}"
ENV_FILE="${ENV_FILE:-.env.production}"

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  sed -n '2,10p' "$0"
  exit 0
fi

ASSUME_YES=0
if [[ "${1:-}" == "--yes" ]]; then
  ASSUME_YES=1
  shift
fi

DB_FILE="${1:-}"
DOCS_FILE="${2:-}"
if [[ -z "$DB_FILE" || -z "$DOCS_FILE" ]]; then
  echo "الاستخدام: $0 [--yes] <almashreq-db-*.sql.gz> <almashreq-documents-*.tar.gz>" >&2
  exit 1
fi
[[ -f "$DB_FILE" ]] || { echo "ملف قاعدة البيانات غير موجود: $DB_FILE" >&2; exit 1; }
[[ -f "$DOCS_FILE" ]] || { echo "ملف المستندات غير موجود: $DOCS_FILE" >&2; exit 1; }
gzip -t "$DB_FILE"
tar -tzf "$DOCS_FILE" > /dev/null

if [[ "$ASSUME_YES" -ne 1 ]]; then
  echo "تحذير: ستُستبدل قاعدة البيانات وملفات المحاضرات الحالية بالنسخة:"
  echo "  $DB_FILE"
  echo "  $DOCS_FILE"
  read -r -p "اكتب RESTORE للتأكيد: " answer
  [[ "$answer" == "RESTORE" ]] || { echo "أُلغيت الاستعادة."; exit 1; }
fi

compose() {
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"
}

echo "إيقاف الـ API أثناء الاستعادة..."
compose stop api

echo "استعادة قاعدة البيانات..."
gunzip -c "$DB_FILE" | compose exec -T db psql -U almashreq -d almashreq \
  -v ON_ERROR_STOP=1 > /dev/null

echo "استعادة ملفات المحاضرات..."
# الـ API متوقف؛ نشغّل حاوية مؤقتة من صورته على نفس الـ volume
compose run --rm --no-deps -T api sh -c \
  'rm -rf /app/data/documents && mkdir -p /app/data && tar -xzf - -C /app/data' \
  < "$DOCS_FILE"

echo "تشغيل الـ API وانتظار صحته..."
compose up -d api caddy
for _ in $(seq 1 30); do
  if compose exec -T api python -c \
      "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health', timeout=3)" \
      2>/dev/null; then
    echo "اكتملت الاستعادة والـ API سليم (/health)."
    exit 0
  fi
  sleep 2
done
echo "تحذير: الاستعادة تمت لكن /health لم يرد خلال 60 ثانية — افحص: docker compose logs api" >&2
exit 1
