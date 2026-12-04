#!/usr/bin/env bash
set -Eeuo pipefail

# psql variables quote the password as a SQL literal, not shell-generated SQL.
psql --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" \
  --set=ON_ERROR_STOP=1 --set=n8n_password="$N8N_DB_PASSWORD" <<'SQL'
CREATE ROLE n8n WITH LOGIN PASSWORD :'n8n_password';
ALTER DATABASE n8n OWNER TO n8n;
GRANT ALL ON SCHEMA public TO n8n;
SQL

