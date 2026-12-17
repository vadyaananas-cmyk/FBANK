import base64
import io
from PIL import Image
from conftest import login


def png_b64(color=(200, 30, 30), size=(300, 180)):
    buf = io.BytesIO()
    Image.new("RGB", size, color).save(buf, "PNG")
    return base64.b64encode(buf.getvalue()).decode()


def mk_user(client, owner, name, balance=0, pw="Password12345"):
    r = client.post("/v1/admin/users", headers=owner, json={
        "username": name, "display_name": name.title(), "password": pw, "initial_balance_minor": balance})
    assert r.status_code == 200, r.text
    return r.json()


def test_status_open(client):
    r = client.get("/v1/system/status")
    assert r.status_code == 200
    j = r.json()
    assert j["status"] == "online" and j["registration_mode"] == "invite" and "server_time" in j


def test_admin_site_served(client):
    r = client.get("/admin/", follow_redirects=True)
    assert r.status_code in (200, 404)  # 404 пока нет index.html
    assert client.get("/", follow_redirects=False).status_code in (302, 307)


def test_auth_required(client):
    assert client.get("/v1/users/me").status_code == 401
    assert client.get("/v1/admin/users").status_code == 401


def test_login_and_wrong_password(client):
    assert client.post("/v1/auth/login", json={"username": "owner", "password": "bad"}).status_code == 401
    h = login(client, "OWNER", "OwnerPassword123")  # логин без учёта регистра
    me = client.get("/v1/users/me", headers=h).json()
    assert me["role"] == "owner" and me["last_login_at"]


def test_system_user_hidden_and_cannot_login(client, owner):
    names = [u["username"] for u in client.get("/v1/users", headers=owner).json()]
    assert "fbank-system" not in names
    assert client.post("/v1/auth/login", json={"username": "fbank-system", "password": "!"}).status_code == 401
    names = [u["username"] for u in client.get("/v1/admin/users", headers=owner).json()]
    assert "fbank-system" not in names


def test_admin_create_user_with_balance_ledger(client, owner):
    u = mk_user(client, owner, "alice", 10000)
    assert u["balance_minor"] == 10000
    h = login(client, "alice", "Password12345")
    tx = client.get("/v1/transactions", headers=h).json()
    assert len(tx) == 1 and tx[0]["direction"] == "in" and tx[0]["counterparty"]["system"] is True
    ov = client.get("/v1/admin/overview", headers=owner).json()
    assert ov["points"]["issued_minor"] >= 10000
    assert ov["points"]["in_circulation_minor"] == ov["points"]["issued_minor"]  # деньги сходятся


def test_transfer_flow_idempotency_and_limits(client, owner):
    mk_user(client, owner, "bob", 0)
    ha = login(client, "alice", "Password12345")
    hb = login(client, "bob", "Password12345")
    bob = next(u for u in client.get("/v1/users", headers=ha).json() if u["username"] == "bob")
    body = {"recipient_user_id": bob["id"], "amount_minor": 2500, "comment": "кофе"}
    r = client.post("/v1/transfers", headers={**ha, "Idempotency-Key": "key-aaaaaaaaaaaa"}, json=body)
    assert r.status_code == 200 and r.json()["sender_balance_minor"] == 7500
    r2 = client.post("/v1/transfers", headers={**ha, "Idempotency-Key": "key-aaaaaaaaaaaa"}, json=body)
    assert r2.json().get("replayed") is True
    assert client.get("/v1/accounts", headers=hb).json()[0]["balance_minor"] == 2500
    # недостаточно средств
    r3 = client.post("/v1/transfers", headers={**ha, "Idempotency-Key": "key-bbbbbbbbbbbb"},
                     json={**body, "amount_minor": 999999})
    assert r3.status_code == 409
    # самому себе / системному счёту
    me = client.get("/v1/users/me", headers=ha).json()
    r4 = client.post("/v1/transfers", headers={**ha, "Idempotency-Key": "key-cccccccccccc"},
                     json={"recipient_user_id": me["id"], "amount_minor": 1})
    assert r4.status_code == 400
    r5 = client.post("/v1/transfers", headers={**ha, "Idempotency-Key": "key-dddddddddddd"},
                     json={"recipient_account_number": "FB-SYSTEM", "amount_minor": 1})
    assert r5.status_code == 404
    # у получателя видна история с именем отправителя
    tx = client.get("/v1/transactions", headers=hb).json()
    assert tx[0]["direction"] == "in" and tx[0]["counterparty"]["username"] == "alice" and tx[0]["comment"] == "кофе"


def test_avatar_upload_visible_to_others(client, owner):
    ha = login(client, "alice", "Password12345")
    hb = login(client, "bob", "Password12345")
    assert client.get("/v1/users/me", headers=ha).json()["avatar_version"] == 0
    r = client.put("/v1/users/me/avatar", headers=ha, json={"image_base64": png_b64()})
    assert r.status_code == 200 and r.json()["avatar_version"] > 0
    ver = r.json()["avatar_version"]
    alice = next(u for u in client.get("/v1/users", headers=hb).json() if u["username"] == "alice")
    assert alice["avatar_version"] == ver
    img = client.get(f"/v1/users/{alice['id']}/avatar", headers=hb)  # Bob видит аватар Alice
    assert img.status_code == 200 and img.headers["content-type"] == "image/webp"
    im = Image.open(io.BytesIO(img.content))
    assert im.size == (256, 256) and im.format == "WEBP"
    # мусор вместо картинки
    bad = client.put("/v1/users/me/avatar", headers=ha, json={"image_base64": base64.b64encode(b"not an image at all!!").decode()})
    assert bad.status_code == 400
    # без токена нельзя
    assert client.get(f"/v1/users/{alice['id']}/avatar").status_code == 401
    # удаление
    assert client.delete("/v1/users/me/avatar", headers=ha).json()["avatar_version"] == 0
    import time; time.sleep(1.1)  # версия = секунды; в одну секунду повтор даст ту же
    r2 = client.put("/v1/users/me/avatar", headers=ha, json={"image_base64": png_b64((10, 90, 200))})
    assert r2.json()["avatar_version"] > ver  # новая версия строго больше старой
    client.delete("/v1/users/me/avatar", headers=ha)
    assert client.get(f"/v1/users/{alice['id']}/avatar", headers=hb).status_code == 404


def test_change_password_revokes_old_sessions(client, owner):
    mk_user(client, owner, "carol")
    h1 = login(client, "carol", "Password12345")
    r = client.post("/v1/users/me/password", headers=h1, json={"old_password": "wrong", "new_password": "NewPassword999"})
    assert r.status_code == 400
    r = client.post("/v1/users/me/password", headers=h1, json={"old_password": "Password12345", "new_password": "NewPassword999"})
    assert r.status_code == 200
    assert client.get("/v1/users/me", headers=h1).status_code == 401  # старый токен умер
    new = {"Authorization": "Bearer " + r.json()["access_token"]}
    assert client.get("/v1/users/me", headers=new).status_code == 200
    login(client, "carol", "NewPassword999")


def test_cyrillic_long_password(client, owner):
    pw = "очень-длинный-пароль-" * 5  # > 72 байт
    mk_user(client, owner, "dima", pw=pw)
    login(client, "dima", pw)


def test_registration_invite_mode(client, owner):
    base = {"username": "newbie", "display_name": "Newbie", "password": "Password12345"}
    assert client.post("/v1/auth/register", json=base).status_code == 400  # код обязателен
    inv = client.post("/v1/admin/invites", headers=owner, json={
        "max_uses": 2, "expires_in_days": 3, "initial_balance_minor": 5000, "note": "тест"}).json()[0]
    assert inv["code"].startswith("VINC-") and inv["state"] == "active"
    code_lower_nodash = inv["code"].replace("-", "").lower()
    r = client.post("/v1/auth/register", json={**base, "invite_code": code_lower_nodash})
    assert r.status_code == 200 and r.json()["status"] == "active"
    h = login(client, "newbie", "Password12345")
    assert client.get("/v1/accounts", headers=h).json()[0]["balance_minor"] == 5000
    # занятый логин и зарезервированный
    assert client.post("/v1/auth/register", json={**base, "invite_code": inv["code"]}).status_code == 409
    assert client.post("/v1/auth/register", json={**base, "username": "admin", "invite_code": inv["code"]}).status_code == 409
    # второе использование — ок, третье — нет
    assert client.post("/v1/auth/register", json={**base, "username": "newbie2", "invite_code": inv["code"]}).status_code == 200
    r = client.post("/v1/auth/register", json={**base, "username": "newbie3", "invite_code": inv["code"]})
    assert r.status_code == 400
    # отозванный код
    inv2 = client.post("/v1/admin/invites", headers=owner, json={}).json()[0]
    client.post(f"/v1/admin/invites/{inv2['id']}/revoke", headers=owner)
    assert client.post("/v1/auth/register", json={**base, "username": "x" * 5, "invite_code": inv2["code"]}).status_code == 400


def test_registration_approval_and_closed_modes(client, owner):
    assert client.put("/v1/admin/settings", headers=owner, json={"registration_mode": "approval", "registration_bonus_minor": 700}).status_code == 200
    assert client.get("/v1/system/status").json()["registration_mode"] == "approval"
    body = {"username": "pending1", "display_name": "Pending", "password": "Password12345", "message": "я друг Vinc"}
    assert client.post("/v1/auth/register", json=body).json()["status"] == "pending"
    assert client.post("/v1/auth/register", json=body).status_code == 409  # дубль заявки
    r = client.post("/v1/auth/login", json={"username": "pending1", "password": "Password12345"})
    assert r.status_code == 403 and "pending" in r.json()["detail"]
    reqs = client.get("/v1/admin/requests", headers=owner).json()
    rid = next(x["id"] for x in reqs if x["username"] == "pending1")
    assert client.get("/v1/admin/overview", headers=owner).json()["pending_requests"] >= 1
    assert client.post(f"/v1/admin/requests/{rid}/approve", headers=owner, json={}).status_code == 200
    h = login(client, "pending1", "Password12345")
    assert client.get("/v1/accounts", headers=h).json()[0]["balance_minor"] == 700  # бонус из настроек
    # отклонение
    client.post("/v1/auth/register", json={**body, "username": "pending2"})
    rid2 = next(x["id"] for x in client.get("/v1/admin/requests", headers=owner).json() if x["username"] == "pending2")
    client.post(f"/v1/admin/requests/{rid2}/reject", headers=owner)
    assert client.post("/v1/auth/login", json={"username": "pending2", "password": "Password12345"}).status_code == 403
    # закрытый режим
    client.put("/v1/admin/settings", headers=owner, json={"registration_mode": "closed"})
    assert client.post("/v1/auth/register", json={**body, "username": "late"}).status_code == 403
    client.put("/v1/admin/settings", headers=owner, json={"registration_mode": "invite"})


def test_permissions(client, owner):
    mk_user(client, owner, "mod1")
    # обычный пользователь не админ
    hu = login(client, "alice", "Password12345")
    assert client.get("/v1/admin/users", headers=hu).status_code == 403
    # владелец повышает mod1 до администратора
    users = client.get("/v1/admin/users", headers=owner).json()
    mod = next(u for u in users if u["username"] == "mod1")
    alice = next(u for u in users if u["username"] == "alice")
    owner_row = next(u for u in users if u["username"] == "owner")
    assert client.patch(f"/v1/admin/users/{mod['id']}", headers=owner, json={"role": "administrator"}).status_code == 200
    hm = login(client, "mod1", "Password12345")
    assert client.get("/v1/admin/users", headers=hm).status_code == 200
    # администратор: не может менять роли, трогать владельца, создавать админов, скачивать бэкап
    assert client.patch(f"/v1/admin/users/{alice['id']}", headers=hm, json={"role": "administrator"}).status_code == 403
    assert client.post(f"/v1/admin/users/{owner_row['id']}/password", headers=hm, json={"new_password": "HackedPassword1"}).status_code == 403
    assert client.patch(f"/v1/admin/users/{owner_row['id']}", headers=hm, json={"is_active": False}).status_code == 403
    assert client.post("/v1/admin/users", headers=hm, json={"username": "evil1", "display_name": "E", "password": "Password12345", "role": "administrator"}).status_code == 403
    assert client.get("/v1/admin/backup", headers=hm).status_code == 403
    # но обычными пользователями управляет
    assert client.patch(f"/v1/admin/users/{alice['id']}", headers=hm, json={"display_name": "Алиса"}).json()["display_name"] == "Алиса"
    # нельзя деактивировать/разжаловать себя
    assert client.patch(f"/v1/admin/users/{owner_row['id']}", headers=owner, json={"is_active": False}).status_code == 400
    assert client.patch(f"/v1/admin/users/{owner_row['id']}", headers=owner, json={"role": "user"}).status_code == 400


def test_deactivate_blocks_and_balance_adjust(client, owner):
    users = client.get("/v1/admin/users", headers=owner).json()
    carol = next(u for u in users if u["username"] == "carol")
    h = login(client, "carol", "NewPassword999")
    r = client.post(f"/v1/admin/users/{carol['id']}/balance", headers=owner, json={"amount_minor": 1234, "reason": "конкурс"})
    assert r.json()["balance_minor"] == 1234
    r = client.post(f"/v1/admin/users/{carol['id']}/balance", headers=owner, json={"amount_minor": -234, "reason": "штраф"})
    assert r.json()["balance_minor"] == 1000
    assert client.post(f"/v1/admin/users/{carol['id']}/balance", headers=owner, json={"amount_minor": -99999, "reason": "x"}).status_code == 409
    client.patch(f"/v1/admin/users/{carol['id']}", headers=owner, json={"is_active": False})
    assert client.get("/v1/users/me", headers=h).status_code == 401
    assert client.post("/v1/auth/login", json={"username": "carol", "password": "NewPassword999"}).status_code == 403
    assert "carol" not in [u["username"] for u in client.get("/v1/users", headers=owner).json()]
    # админ-сброс пароля закрывает сессии
    client.patch(f"/v1/admin/users/{carol['id']}", headers=owner, json={"is_active": True})
    assert client.post(f"/v1/admin/users/{carol['id']}/password", headers=owner, json={"new_password": "ResetPassword11"}).status_code == 200
    login(client, "carol", "ResetPassword11")
    ov = client.get("/v1/admin/overview", headers=owner).json()
    assert ov["points"]["in_circulation_minor"] == ov["points"]["issued_minor"]  # баланс системы сходится


def test_admin_lists_and_audit_and_backup(client, owner):
    assert len(client.get("/v1/admin/transactions", headers=owner).json()) > 3
    tx = client.get("/v1/admin/transactions", headers=owner).json()[0]
    assert {"sender", "recipient", "amount_minor"} <= set(tx)
    audit = client.get("/v1/admin/audit", headers=owner).json()
    assert any(a["action"] == "user_created" for a in audit)
    assert all(a["actor"] for a in audit)
    r = client.get("/v1/admin/backup", headers=owner)
    assert r.status_code == 200 and r.content[:15] == b"SQLite format 3"
    q = client.get("/v1/admin/users?q=ali", headers=owner).json()
    assert [u["username"] for u in q] == ["alice"]


def test_login_rate_limit(client):
    codes = [client.post("/v1/auth/login", json={"username": "ratelimit-me", "password": "x"}).status_code for _ in range(10)]
    assert codes[:8] == [401] * 8 and 429 in codes[8:]
