from contextlib import asynccontextmanager
from pathlib import Path
from fastapi import FastAPI, Request
from fastapi.responses import RedirectResponse
from fastapi.staticfiles import StaticFiles
from . import APP_VERSION
from .bootstrap import init_database
from .config import settings, BASE_DIR
from .routes_admin import router as admin_router
from .routes_user import router as user_router


@asynccontextmanager
async def lifespan(_app: FastAPI):
    init_database()
    yield


app = FastAPI(title="FBANK API", version=APP_VERSION, description="Internal F-Bucks community points API",
              lifespan=lifespan,
              docs_url="/docs" if settings.enable_docs else None,
              redoc_url=None, openapi_url="/openapi.json" if settings.enable_docs else None)
app.include_router(user_router)
app.include_router(admin_router)

ADMIN_DIR = Path(BASE_DIR) / "admin"
ADMIN_CSP = ("default-src 'self'; img-src 'self' data: blob:; style-src 'self' 'unsafe-inline'; "
             "script-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")


@app.middleware("http")
async def security_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers.setdefault("X-Content-Type-Options", "nosniff")
    response.headers.setdefault("Referrer-Policy", "no-referrer")
    if request.url.path.startswith("/admin"):
        response.headers["Content-Security-Policy"] = ADMIN_CSP
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Cache-Control"] = "no-cache"
    return response


@app.get("/", include_in_schema=False)
def root():
    return RedirectResponse("/admin/")


if ADMIN_DIR.exists():
    app.mount("/admin", StaticFiles(directory=str(ADMIN_DIR), html=True), name="admin")
