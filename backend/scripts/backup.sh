#!/usr/bin/env bash
# نسخ احتياطي: قاعدة PostgreSQL (pg_dump مضغوط) + ملفات المحاضرات (tar.gz)
# مع طابع زمني وتنظيف النسخ الأقدم من BACKUP_RETENTION_DAYS (افتراضي 14).
#
# الاستخدام على السيرفر:
#   ./scripts/backup.sh
# متغيرات اختيارية: BACKUP_DIR (افتراضي ./backups)،
#   BACKUP_RETENTION_DAYS، COMPOSE_FILE، ENV_FILE
# جدولة يومية مثال (crontab -e):
#   15 2 * * * cd /opt/almashreq/backend && ./scripts/backup.sh >> backups/backup.log 2>&1
set -euo pipefail
cd "$(dirname "$0")/.."

COMPOSE_FILE="${COMPOSE_FILE:-docker-compose.prod.yml}"
ENV_FILE="${ENV_FILE:-.env.production}"
BACKUP_DIR="${BACKUP_DIR:-backups}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-14}"

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  sed -n '2,12p' "$0"
  exit 0
fi

mkdir -p "$BACKUP_DIR"
STAMP="$(date +%Y%m%d-%H%M%S)"
DB_FILE="$BACKUP_DIR/almashreq-db-$STAMP.sql.gz"
DOCS_FILE="$BACKUP_DIR/almashreq-documents-$STAMP.tar.gz"

compose() {
  docker compose --env-file "$ENV_FILE" -f "$COMPOSE_FILE" "$@"
}

echo "نسخ قاعدة البيانات -> $DB_FILE"
# --clean --if-exists: الاستعادة تستبدل الجداول الحالية بالنسخة
compose exec -T db pg_dump -U almashreq -d almashreq --clean --if-exists \
  | gzip > "$DB_FILE.tmp"
mv "$DB_FILE.tmp" "$DB_FILE"

echo "نسخ ملفات المحاضرات -> $DOCS_FILE"
compose exec -T api tar -czf - -C /app/data documents > "$DOCS_FILE.tmp"
mv "$DOCS_FILE.tmp" "$DOCS_FILE"

# التحقق أن الملفين غير فارغين وسليما الضغط
gzip -t "$DB_FILE"
tar -tzf "$DOCS_FILE" > /dev/null

echo "تنظيف النسخ الأقدم من $RETENTION_DAYS يوماً"
find "$BACKUP_DIR" -maxdepth 1 -type f \
  \( -name 'almashreq-db-*.sql.gz' -o -name 'almashreq-documents-*.tar.gz' \) \
  -mtime "+$RETENTION_DAYS" -print -delete

ls -lh "$DB_FILE" "$DOCS_FILE"
echo "اكتمل النسخ الاحتياطي. انسخ الملفين خارج السيرفر دورياً (تخزين جامعي/سحابي)."
