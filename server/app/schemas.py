from typing import Literal
from pydantic import BaseModel, Field
from uuid import UUID

USERNAME_PATTERN = r"^[a-zA-Z0-9_.-]+$"


class LoginIn(BaseModel):
    username: str = Field(min_length=1, max_length=32)
    password: str = Field(min_length=1, max_length=128)


class RegisterIn(BaseModel):
    username: str = Field(min_length=3, max_length=32, pattern=USERNAME_PATTERN)
    display_name: str = Field(min_length=1, max_length=60)
    password: str = Field(min_length=10, max_length=128)
    invite_code: str | None = Field(default=None, max_length=64)
    message: str = Field(default="", max_length=200)  # для заявки: «кто ты и откуда»


class ChangePasswordIn(BaseModel):
    old_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=10, max_length=128)


class ProfileUpdateIn(BaseModel):
    display_name: str = Field(min_length=1, max_length=60)


class AvatarIn(BaseModel):
    image_base64: str = Field(min_length=20, max_length=6_000_000)


class TransferIn(BaseModel):
    recipient_account_id: UUID | None = None
    recipient_user_id: UUID | None = None
    recipient_account_number: str | None = Field(default=None, min_length=4, max_length=24)
    amount_minor: int = Field(gt=0, le=100_000_000)
    comment: str = Field(default="", max_length=240)


# ---- администрирование ----
class AdminCreateUserIn(BaseModel):
    username: str = Field(min_length=3, max_length=32, pattern=USERNAME_PATTERN)
    display_name: str = Field(min_length=1, max_length=60)
    password: str = Field(min_length=10, max_length=128)
    role: Literal["user", "administrator"] = "user"
    initial_balance_minor: int = Field(default=0, ge=0, le=100_000_000)


class AdminUpdateUserIn(BaseModel):
    display_name: str | None = Field(default=None, min_length=1, max_length=60)
    role: Literal["user", "administrator", "owner"] | None = None
    is_active: bool | None = None


class AdminPasswordIn(BaseModel):
    new_password: str = Field(min_length=10, max_length=128)


class AdminBalanceIn(BaseModel):
    amount_minor: int = Field(ge=-100_000_000, le=100_000_000)
    reason: str = Field(min_length=1, max_length=160)


class InviteCreateIn(BaseModel):
    count: int = Field(default=1, ge=1, le=50)
    max_uses: int = Field(default=1, ge=1, le=1000)
    expires_in_days: int = Field(default=7, ge=1, le=365)
    initial_balance_minor: int = Field(default=0, ge=0, le=100_000_000)
    note: str = Field(default="", max_length=120)


class LegacyInviteIn(BaseModel):
    expires_in_days: int = Field(default=7, ge=1, le=30)


class ApproveIn(BaseModel):
    initial_balance_minor: int | None = Field(default=None, ge=0, le=100_000_000)


class SettingsIn(BaseModel):
    registration_mode: Literal["invite", "approval", "closed"] | None = None
    registration_bonus_minor: int | None = Field(default=None, ge=0, le=100_000_000)
