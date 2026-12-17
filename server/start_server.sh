#!/usr/bin/env bash
# Запуск FBANK на Linux/macOS: ./start_server.sh
set -e
cd "$(dirname "$0")"
if [ ! -x .venv/bin/python ]; then
  echo "Первый запуск: создаём окружение Python..."
  python3 -m venv .venv
fi
. .venv/bin/activate
pip install -q --upgrade pip
pip install -q -r requirements.txt
exec python run.py
