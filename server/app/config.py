from pathlib import Path
from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BASE_DIR = Path(__file__).resolve().parent.parent  # папка server/


class Settings(BaseSettings):
    # extra="ignore": лишние строки в .env не должны ронять сервер
    model_config = SettingsConfigDict(env_file=str(BASE_DIR / ".env"), extra="ignore")

    database_url: str = f"sqlite:///{(BASE_DIR / 'data' / 'fbank.db').as_posix()}"
    jwt_secret: str
    access_token_minutes: int = 240
    enable_docs: bool = True

    @field_validator("jwt_secret")
    @classmethod
    def _secret_ok(cls, v: str) -> str:
        if len(v) < 24 or v.startswith("REPLACE_WITH"):
            raise ValueError("JWT_SECRET слишком короткий или не задан. Запустите run.py — он создаст .env сам.")
        return v

    @field_validator("database_url")
    @classmethod
    def _db_url(cls, v: str) -> str:
        # Относительный путь SQLite считаем от папки server/, а не от того, откуда запустили команду
        if v.startswith("sqlite:///") and not v.startswith("sqlite:////") and ":" not in v[10:12]:
            rel = v[len("sqlite:///"):]
            return f"sqlite:///{(BASE_DIR / rel).as_posix()}"
        return v


settings = Settings()
