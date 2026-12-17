from sqlalchemy import create_engine, event
from sqlalchemy.orm import DeclarativeBase, sessionmaker
from .config import settings, BASE_DIR

(BASE_DIR / "data").mkdir(exist_ok=True)  # папка для файла базы

_is_sqlite = settings.database_url.startswith("sqlite")
_kwargs = {"connect_args": {"check_same_thread": False, "timeout": 30}} if _is_sqlite else {"pool_pre_ping": True}
engine = create_engine(settings.database_url, **_kwargs)

if _is_sqlite:
    @event.listens_for(engine, "connect")
    def _sqlite_pragmas(dbapi_connection, _record):
        cur = dbapi_connection.cursor()
        cur.execute("PRAGMA foreign_keys=ON")
        cur.execute("PRAGMA journal_mode=WAL")
        cur.execute("PRAGMA synchronous=NORMAL")
        cur.close()

SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)


class Base(DeclarativeBase):
    pass


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
