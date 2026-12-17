import base64
import hashlib
from datetime import datetime, timedelta, timezone
import bcrypt
import jwt
from .config import settings

ALGORITHM = "HS256"
_PREFIX = "b2$"
# Заготовка, чтобы проверка пароля у несуществующего пользователя занимала столько же времени
_DUMMY_HASH = bcrypt.hashpw(b"dummy", bcrypt.gensalt(rounds=12)).decode()


def _prehash(password: str) -> bytes:
    # bcrypt читает только первые 72 байта; кириллица занимает по 2 байта.
    # Поэтому сначала берём SHA-256, и длина пароля уже не важна.
    return base64.b64encode(hashlib.sha256(password.encode("utf-8")).digest())


def hash_password(password: str) -> str:
    return _PREFIX + bcrypt.hashpw(_prehash(password), bcrypt.gensalt(rounds=12)).decode()


def verify_password(password: str, password_hash: str | None) -> bool:
    if not password_hash:
        return False
    try:
        if password_hash.startswith(_PREFIX):
            return bcrypt.checkpw(_prehash(password), password_hash[len(_PREFIX):].encode())
        if password_hash.startswith("$2"):  # старые хеши из версии 1.3.x
            return bcrypt.checkpw(password.encode("utf-8")[:72], password_hash.encode())
    except ValueError:
        return False
    return False


def fake_verify(password: str) -> None:
    verify_password(password, _PREFIX + _DUMMY_HASH)


def issue_token(user_id: str, token_version: int = 0) -> str:
    now = datetime.now(timezone.utc)
    payload = {"sub": user_id, "tv": token_version, "iat": now,
               "exp": now + timedelta(minutes=settings.access_token_minutes)}
    return jwt.encode(payload, settings.jwt_secret, algorithm=ALGORITHM)


def decode_token(token: str) -> dict:
    return jwt.decode(token, settings.jwt_secret, algorithms=[ALGORITHM])
