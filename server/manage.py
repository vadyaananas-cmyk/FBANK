"""Служебные команды FBANK. Запускать из папки server/ (с активированным venv).

  python manage.py create-owner            создать владельца
  python manage.py reset-password ЛОГИН    сменить пароль (если забыли)
  python manage.py list-users              показать всех пользователей
"""
import argparse
import getpass
import sys
from dotenv import load_dotenv

load_dotenv()

from sqlalchemy import select, func  # noqa: E402
from app.bootstrap import init_database, create_owner  # noqa: E402
from app.db import SessionLocal  # noqa: E402
from app.models import User  # noqa: E402
from app.security import hash_password  # noqa: E402


def ask_password(prompt: str = "Новый пароль (минимум 10 символов): ") -> str:
    while True:
        pw = getpass.getpass(prompt)
        if len(pw) < 10:
            print("Слишком короткий пароль — нужно минимум 10 символов.")
            continue
        if pw != getpass.getpass("Повторите пароль: "):
            print("Пароли не совпали, попробуйте ещё раз.")
            continue
        return pw


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("create-owner")
    c.add_argument("--username", default=None)
    r = sub.add_parser("reset-password")
    r.add_argument("username")
    sub.add_parser("list-users")
    args = parser.parse_args()

    init_database()
    with SessionLocal() as db:
        if args.cmd == "create-owner":
            username = args.username or input("Логин владельца [owner]: ").strip() or "owner"
            user = create_owner(db, username, ask_password("Пароль владельца (минимум 10 символов): "), "Owner")
            print(f"Готово: владелец «{user.username}» создан.")
        elif args.cmd == "reset-password":
            user = db.scalar(select(User).where(func.lower(User.username) == args.username.lower()))
            if not user:
                sys.exit(f"Пользователь «{args.username}» не найден.")
            user.password_hash = hash_password(ask_password())
            user.token_version += 1
            db.commit()
            print(f"Пароль для «{user.username}» изменён, старые сессии закрыты.")
        elif args.cmd == "list-users":
            for u in db.scalars(select(User).where(User.role != "system").order_by(User.created_at)):
                print(f"{u.username:20} {u.role:14} {'активен' if u.is_active else 'отключён'}")


if __name__ == "__main__":
    main()
