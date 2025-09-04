#!/usr/bin/env sh
set -e

echo "[external-kb] Installing requirements..."
if [ -f /app/requirements.txt ]; then
  pip install --no-cache-dir -r /app/requirements.txt || exit 1
fi

echo "[external-kb] Verifying oracledb import..."
python - <<'PY'
import sys
try:
    import oracledb
    print("oracledb version:", getattr(oracledb, "__version__", "unknown"))
except Exception as e:
    print("Failed to import oracledb:", e)
    sys.exit(1)
PY

echo "[external-kb] Starting API..."
exec python /app/api.py

