#!/bin/sh
# BangBang trên Linux: dùng Python của hệ thống (3.11 trở lên), không cần pip.
# Đổi trình thông dịch: PYTHON=python3.12 ./Choi_Ngay.sh
cd "$(dirname "$0")" || exit 1
PYTHON=${PYTHON:-python3}
if ! command -v "$PYTHON" >/dev/null 2>&1; then
  echo "Không tìm thấy $PYTHON. Cài Python 3.11 trở lên rồi chạy lại." >&2
  exit 1
fi
exec "$PYTHON" -I -B -X utf8 server/portable_launcher.py "$@"
