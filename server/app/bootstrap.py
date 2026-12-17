"""Подготовка базы при запуске: таблицы, недостающие колонки, служебный пользователь."""
import secrets
from sqlalchemy import inspect, select, text
from sqlalchemy.orm import Session
from .db import Base, engine
from . import models  # noqa: F401  (регистрирует таблицы)
from .models import User, Account
from .security import hash_password
from .services import SYSTEM_USERNAME, new_account_number


def ensure_schema() -> None:
    """Создаёт недостающие таблицы и добавляет новые колонки в старую базу версии 1.3.x."""
    Base.metadata.create_all(bind=engine)
    cols = {c["name"] for c in inspect(engine).get_columns("users")}
    ts = "TIMESTAMP WITH TIME ZONE" if engine.dialect.name == "postgresql" else "DATETIME"
    wanted = [
        ("token_version", "INTEGER NOT NULL DEFAULT 0"),
        ("avatar_version", "INTEGER NOT NULL DEFAULT 0"),
        ("last_login_at", f"{ts} NULL"),
    ]
    with engine.begin() as conn:
        for name, ddl in wanted:
            if name not in cols:
                conn.execute(text(f"ALTER TABLE users ADD COLUMN {name} {ddl}"))


def ensure_system_user(db: Session) -> None:
    """Служебный пользователь FBANK: с него начисляются баллы, чтобы в журнале всё сходилось."""
    if db.scalar(select(User.id).where(User.role == "system")):
        return
    user = User(username=SYSTEM_USERNAME, display_name="FBANK", password_hash="!", role="system")
    db.add(user)
    db.flush()
    db.add(Account(user_id=user.id, account_number="FB-SYSTEM", currency="FB", balance_minor=0))
    db.commit()


def create_owner(db: Session, username: str, password: str, display_name: str = "Owner") -> User:
    username = username.strip().lower()
    existing = db.scalar(select(User).where(User.username == username))
    if existing:
        raise ValueError(f"Пользователь «{username}» уже существует")
    user = User(username=username, display_name=display_name, password_hash=hash_password(password), role="owner")
    db.add(user)
    db.flush()
    db.add(Account(user_id=user.id, account_number=new_account_number(), currency="FB", balance_minor=0))
    db.commit()
    return user


def init_database() -> None:
    from .db import SessionLocal
    ensure_schema()
    with SessionLocal() as db:
        ensure_system_user(db)
