import uuid
from fastapi import Depends, HTTPException
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
import jwt
from sqlalchemy.orm import Session
from .db import get_db
from .models import User
from .security import decode_token

bearer = HTTPBearer(auto_error=False)
ADMIN_ROLES = ("administrator", "owner")


def current_user(creds: HTTPAuthorizationCredentials | None = Depends(bearer), db: Session = Depends(get_db)) -> User:
    if creds is None:
        raise HTTPException(401, "Invalid or expired session")
    try:
        payload = decode_token(creds.credentials)
        user_id = uuid.UUID(str(payload.get("sub")))
        token_version = int(payload.get("tv", 0))
    except (jwt.PyJWTError, ValueError):
        raise HTTPException(401, "Invalid or expired session")
    user = db.get(User, user_id)
    if not user or not user.is_active or user.role == "system" or user.token_version != token_version:
        raise HTTPException(401, "Account unavailable")
    return user


def require_admin(user: User = Depends(current_user)) -> User:
    if user.role not in ADMIN_ROLES:
        raise HTTPException(403, "Permission denied")
    return user


def require_owner(user: User = Depends(current_user)) -> User:
    if user.role != "owner":
        raise HTTPException(403, "Owner only")
    return user
