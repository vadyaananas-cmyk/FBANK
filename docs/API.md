# FBANK API v1.4.0

Базовый адрес: `https://ВАШ-ДОМЕН/v1`. Интерактивная документация (если `ENABLE_DOCS=true`): `/docs`.
Авторизация: заголовок `Authorization: Bearer <access_token>`. Суммы — целые «минорные» единицы (100 = 1.00 FB).

## Открытые
| Метод | Путь | Описание |
|---|---|---|
| GET | `/system/status` | `status`, `api_version`, `registration_mode`, `server_time` — для проверки связи |
| POST | `/auth/login` | `{username,password}` → `access_token`, `user` |
| POST | `/auth/register` | `{username,display_name,password,invite_code?,message?}` → `status: active \| pending` |

## Пользователь
| Метод | Путь | Описание |
|---|---|---|
| GET/PATCH | `/users/me` | профиль / смена `display_name` |
| POST | `/users/me/password` | `{old_password,new_password}`; возвращает новый токен, старые сессии закрываются |
| PUT | `/users/me/avatar` | `{image_base64}` (PNG/JPEG/WebP до 4 МБ) → `avatar_version` |
| DELETE | `/users/me/avatar` | убрать аватарку (`avatar_version` = 0) |
| GET | `/users/{id}/avatar` | картинка `image/webp` (нужен токен) |
| GET | `/users?q=` | каталог участников (+`avatar_version`) |
| GET | `/accounts`, `/transactions` | счета; история (`direction`, `counterparty`) |
| POST | `/transfers` | заголовок `Idempotency-Key`; `{recipient_user_id \| recipient_account_number, amount_minor, comment}` |

## Администратор (`administrator` / `owner`)
`GET /admin/overview` · `GET|POST /admin/users` · `GET|PATCH /admin/users/{id}` · `POST /admin/users/{id}/password` ·
`POST /admin/users/{id}/balance` · `DELETE /admin/users/{id}/avatar` · `GET|POST /admin/invites` · `POST /admin/invites/{id}/revoke` ·
`GET /admin/requests` · `POST /admin/requests/{id}/approve|reject` · `GET /admin/transactions` · `GET /admin/audit` ·
`GET|PUT /admin/settings` · `GET /admin/backup` (только owner, SQLite).

Права: владелец управляет всеми и меняет роли; администратор — только обычными участниками.
Ошибки: JSON `{"detail": "..."}`; 401 — сессия недействительна; 429 — слишком много попыток.
