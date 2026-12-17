"""Запуск сервера FBANK одной командой:  python run.py

При первом запуске сам создаст файл настроек .env (с секретным ключом)
и спросит логин/пароль владельца.
"""
import getpass
import os
import secrets
import sys
import socket
import threading
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent
os.chdir(ROOT)
sys.path.insert(0, str(ROOT))
ENV_FILE = ROOT / ".env"


def first_run_setup() -> bool:
    if ENV_FILE.exists():
        return False
    print("=" * 60)
    print(" Первый запуск FBANK — создаём настройки")
    print("=" * 60)
    template = (ROOT / ".env.example").read_text(encoding="utf-8")
    template = template.replace("REPLACE_WITH_A_LONG_RANDOM_SECRET", secrets.token_urlsafe(48))
    ENV_FILE.write_text(template, encoding="utf-8")
    print("Файл .env создан, секретный ключ сгенерирован автоматически.\n")
    return True


def ensure_owner() -> None:
    from sqlalchemy import select
    from app.bootstrap import init_database, create_owner
    from app.db import SessionLocal
    from app.models import User
    init_database()
    with SessionLocal() as db:
        if db.scalar(select(User.id).where(User.role == "owner")):
            return
        print("В базе ещё нет владельца. Создадим его — этим логином и паролем вы войдёте в админ-панель.\n")
        username = input("Логин владельца [owner]: ").strip() or "owner"
        while True:
            pw = getpass.getpass("Пароль (минимум 10 символов, при вводе символы не видны): ")
            if len(pw) < 10:
                print("Слишком короткий пароль.")
                continue
            if pw != getpass.getpass("Повторите пароль: "):
                print("Пароли не совпали.")
                continue
            break
        create_owner(db, username, pw, "Owner")
        print(f"\nВладелец «{username}» создан.\n")



def get_lan_ip(client_ip: str) -> str:
    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        probe.connect((client_ip, 37020))
        return probe.getsockname()[0]
    except OSError:
        return client_ip
    finally:
        probe.close()


def start_lan_discovery(port: int) -> None:
    """Respond to FBANK UDP broadcast discovery requests on the local network."""
    def worker() -> None:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        try:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            sock.bind(("0.0.0.0", 37020))
            while True:
                data, addr = sock.recvfrom(256)
                if data.strip() != b"FBANK_DISCOVER_V1":
                    continue
                reply = json.dumps({
                    "service": "FBANK",
                    "ip": get_lan_ip(addr[0]),
                    "port": port,
                }).encode("utf-8")
                sock.sendto(reply, addr)
        except OSError as exc:
            print(f"[LAN discovery] UDP 37020 недоступен: {exc}")
        finally:
            sock.close()

    threading.Thread(target=worker, name="fbank-lan-discovery", daemon=True).start()


def main() -> None:
    first_run_setup()
    from dotenv import load_dotenv
    load_dotenv(ENV_FILE)
    ensure_owner()
    import uvicorn
    host, port = os.getenv("HOST", "0.0.0.0"), int(os.getenv("PORT", "8000"))
    print(f"Сервер запускается. Админ-панель:  http://127.0.0.1:{port}/admin/")
    start_lan_discovery(port)
    print(f"LAN discovery: UDP 37020; API слушает {host}:{port}")
    print("Остановить: Ctrl+C\n")
    uvicorn.run("app.main:app", host=host, port=port, proxy_headers=True,
                forwarded_allow_ips=os.getenv("FORWARDED_ALLOW_IPS", "127.0.0.1"))


if __name__ == "__main__":
    main()
