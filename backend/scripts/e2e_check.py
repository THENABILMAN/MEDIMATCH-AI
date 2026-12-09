"""End-to-end check of the whole product journey against a running server.

Uses real tokens, the real embedding provider and index, and the real LLM, against the database in
the environment. It signs in as a temporary admin it creates, and removes every account, file and
vector it made when it stops, even after a failure. Audit entries stay, because they are append-only.

Usage:
    python backend/scripts/e2e_check.py --api http://127.0.0.1:8010
    python backend/scripts/e2e_check.py --api https://your-api.example.com --allow-remote
"""

import argparse
import concurrent.futures
import sys
import time
import uuid
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit

import httpx

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

backend_dir = Path(__file__).resolve().parent.parent
if str(backend_dir) not in sys.path:
    sys.path.insert(0, str(backend_dir))

from app.core.config import settings
from app.core.supabase import get_supabase_admin_client
from app.search.vector_store import get_vector_store

PASSWORD = "e2e-long-password-1"
SUSPENDED_DOCTOR = "d2000000-0000-0000-0000-000000000009"
NEUROLOGY = "11111111-0000-0000-0000-000000000001"
PDF = b"%PDF-1.4 end to end test document"


class Journey:
    def __init__(self, api: str) -> None:
        self.http = httpx.Client(base_url=api, timeout=90)
        self.failures = 0
        self.user_ids: list[str] = []

    def step(self, label: str, passed: bool, detail: Any = "") -> None:
        print(f"[{'PASS' if passed else 'FAIL'}] {label} {detail}")
        self.failures += 0 if passed else 1

    def sign_in(self, email: str, password: str) -> dict[str, str]:
        res = self.http.post("/auth/login", json={"email": email, "password": password})
        res.raise_for_status()
        return {"Authorization": f"Bearer {res.json()['access_token']}"}

    def register(self, kind: str, **extra: Any) -> dict[str, Any]:
        email = f"e2e-{kind}-{uuid.uuid4().hex[:10]}@example.com"
        body = {"email": email, "password": PASSWORD, "full_name": f"E2E {kind.title()}", **extra}
        res = self.http.post(f"/auth/register-{kind}", json=body)
        self.step(f"register {kind}", res.status_code == 201, res.status_code)
        res.raise_for_status()
        self.user_ids.append(res.json()["user_id"])
        return {
            "id": res.json()["user_id"],
            "email": email,
            "headers": self.sign_in(email, PASSWORD),
        }

    def temporary_admin(self) -> dict[str, str]:
        admin_client = get_supabase_admin_client()
        email = f"e2e-admin-{uuid.uuid4().hex[:10]}@example.com"
        created = admin_client.auth.admin.create_user(
            {"email": email, "password": PASSWORD, "email_confirm": True}
        )
        user_id = str(created.user.id)
        self.user_ids.append(user_id)
        admin_client.table("profiles").update({"role": "admin"}).eq("id", user_id).execute()
        return self.sign_in(email, PASSWORD)


def remove_accounts(user_ids: list[str], doctor_ids: list[str]) -> None:
    """Removes what the run created. Appointments go first, since they protect their accounts."""
    client = get_supabase_admin_client()
    for doctor_id in doctor_ids:
        client.table("appointments").delete().eq("doctor_id", doctor_id).execute()
    for user_id in user_ids:
        client.table("appointments").delete().eq("patient_id", user_id).execute()
        files = client.storage.from_("doctor-credentials").list(user_id)
        if files:
            paths = [f"{user_id}/{item['name']}" for item in files]
            client.storage.from_("doctor-credentials").remove(paths)
        client.auth.admin.delete_user(user_id)


def wait_for(condition: Any, seconds: float = 45) -> bool:
    deadline = time.time() + seconds
    while time.time() < deadline:
        if condition():
            return True
        time.sleep(1)
    return False


def vector_exists(doctor_id: str) -> bool:
    return bool(get_vector_store().exists(doctor_id))


def run(api: str) -> int:
    j = Journey(api)
    created: list[str] = []
    try:
        return journey(j, created)
    finally:
        # A run that stops early must not leave its doctor in the index or its accounts behind
        if created:
            get_vector_store().delete(ids=created)
        remove_accounts(j.user_ids, created)
        print(f"Removed {len(j.user_ids)} test account(s).")


def journey(j: Journey, created: list[str]) -> int:
    admin = j.temporary_admin()

    # Doctor signs up, completes a profile and uploads a credential
    doctor = j.register("doctor", city="Dhaka", specialty_ids=[NEUROLOGY])
    res = j.http.put(
        "/doctors/me/profile",
        headers=doctor["headers"],
        json={
            "bio": "Consultant neurologist treating migraine, headache, seizures and nerve pain.",
            "qualifications": ["MBBS", "FCPS (Neurology)"],
            "years_experience": 14,
            "consultation_fee": 1200,
            "clinic_name": "E2E Clinic",
            "city": "Dhaka",
            "specialty_ids": [NEUROLOGY],
        },
    )
    j.step("doctor saves profile", res.status_code == 200, res.status_code)
    doctor_id = res.json()["id"]
    created.append(doctor_id)

    res = j.http.post(
        "/doctors/me/credentials",
        headers=doctor["headers"],
        data={"document_type": "bmdc_license"},
        files={"file": ("licence.pdf", PDF, "application/pdf")},
    )
    j.step("doctor uploads credential", res.status_code == 200, res.status_code)
    credential = res.json()["id"]

    j.step("pending doctor is not public", j.http.get(f"/doctors/{doctor_id}").status_code == 404)

    # Admin reviews the file and approves
    link = j.http.get(f"/doctors/credentials/{credential}/url", headers=admin)
    j.step("admin gets a signed link", link.status_code == 200, link.status_code)
    url = link.json()["url"]
    if url.startswith("/"):
        url = settings.SUPABASE_URL + "/storage/v1" + url
    j.step("signed link opens the file", httpx.get(url).content == PDF)

    res = j.http.post(f"/admin/doctors/{doctor_id}/approve", headers=admin, json={})
    j.step("admin approves doctor", res.status_code == 200, res.status_code)
    j.step("approved doctor is public", j.http.get(f"/doctors/{doctor_id}").status_code == 200)
    j.step("vector appears in MongoDB", wait_for(lambda: vector_exists(doctor_id)))

    # Doctor sits every day from 4:00 PM and gives serials
    res = j.http.put(
        "/doctors/me/schedule",
        headers=doctor["headers"],
        json={"days": [{"weekday": d, "start_time": "16:00", "max_serials": 30} for d in range(7)]},
    )
    j.step("doctor sets a chamber plan", res.status_code == 200, res.status_code)
    visit_day = time.strftime("%Y-%m-%d", time.gmtime(time.time() + 86400 * 3))

    # Patient chats and gets recommendations
    patient = j.register("patient")
    chat = j.http.post("/chat/conversations", headers=patient["headers"], json={}).json()["id"]
    url_chat = f"/chat/conversations/{chat}/messages"
    refused = j.http.post(url_chat, headers=patient["headers"], json={"content": "headache"})
    j.step("chat refused before consent", refused.status_code == 403, refused.status_code)

    j.http.patch("/me", headers=patient["headers"], json={"ai_consent": True})
    reply: dict[str, Any] = {}
    for text in (
        "I have had a throbbing headache on one side",
        "for about two weeks",
        "I am in Dhaka",
        "moderate",
    ):
        reply = j.http.post(url_chat, headers=patient["headers"], json={"content": text}).json()
        print(f"       step={reply.get('current_step')} followup={reply.get('followup_field')}")
        if reply.get("current_step") == "completed":
            break
    j.step("assistant reaches recommendations", reply.get("current_step") == "completed")

    recommended = [r["id"] for r in reply.get("recommendations") or []]
    j.step("recommendations returned", bool(recommended), f"{len(recommended)} doctors")
    j.step("suspended doctor absent", SUSPENDED_DOCTOR not in recommended)
    res = j.http.post(
        "/recommendations",
        headers=patient["headers"],
        json={
            "candidate_specialties": ["Neurology"],
            "city": "Dhaka",
            "keywords": ["migraine"],
            "top_k": 10,
        },
    )
    direct = res.json()
    j.step("search used vectors", direct["retrieval_mode"] == "hybrid", direct["retrieval_mode"])
    ids = [r["id"] for r in direct["recommendations"]]
    j.step("new doctor is recommended", doctor_id in ids)
    j.step("suspended doctor absent from direct search", SUSPENDED_DOCTOR not in ids)

    emergency = j.http.post(
        url_chat, headers=patient["headers"], json={"content": "my chest hurts and I can't breathe"}
    ).json()
    j.step(
        "emergency gets the alert and no doctors",
        emergency.get("is_emergency") is True and not emergency.get("recommendations"),
    )

    # Taking a serial, and asking for the same day ten times at once
    booking = {"doctor_id": doctor_id, "visit_date": visit_day}
    res = j.http.post("/appointments", headers=patient["headers"], json=booking)
    j.step("patient takes serial 1", res.status_code == 201 and res.json()["serial_no"] == 1)
    appointment = res.json()["id"]

    rival = j.register("patient")
    with concurrent.futures.ThreadPoolExecutor(10) as pool:
        codes = sorted(
            pool.map(
                lambda _: (
                    j.http.post("/appointments", headers=rival["headers"], json=booking).status_code
                ),
                range(10),
            )
        )
    j.step("one serial a patient a day", codes == [201] + [409] * 9, codes)

    # Patient removes their data
    res = j.http.post(f"/appointments/{appointment}/cancel", headers=patient["headers"], json={})
    j.step("patient cancels", res.status_code == 200, res.status_code)
    res = j.http.delete("/me/conversations", headers=patient["headers"])
    j.step("chat history erased", res.status_code == 200, res.json())
    res = j.http.get(f"/chat/conversations/{chat}", headers=patient["headers"])
    j.step("messages are gone", res.status_code == 404, res.status_code)
    res = j.http.delete("/me", headers=patient["headers"])
    j.step("account closed", res.status_code == 200, res.status_code)
    res = j.http.post("/auth/login", json={"email": patient["email"], "password": PASSWORD})
    j.step("closed account cannot sign in", res.status_code == 401, res.status_code)

    # Suspension removes the doctor everywhere
    res = j.http.post(
        f"/admin/doctors/{doctor_id}/suspend", headers=admin, json={"reason": "E2E end"}
    )
    j.step("admin suspends doctor", res.status_code == 200, res.status_code)
    j.step("suspended doctor is not public", j.http.get(f"/doctors/{doctor_id}").status_code == 404)
    j.step("vector removed from MongoDB", wait_for(lambda: not vector_exists(doctor_id)))

    res = j.http.get("/admin/audit-logs?limit=100", headers=admin).json()
    actions = {item["action"] for item in res["items"]}
    expected = {"APPROVE_DOCTOR", "SUSPEND_DOCTOR", "VIEW_CREDENTIAL", "APPOINTMENT_BOOKED"}
    j.step("admin actions are audited", expected <= actions, sorted(expected - actions))

    print(f"\n{j.failures} failure(s)")
    return 1 if j.failures else 0


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="End-to-end product check")
    parser.add_argument("--api", default="http://127.0.0.1:8010")
    parser.add_argument("--allow-remote", action="store_true", help="Run against a hosted API")
    arguments = parser.parse_args()

    is_local = urlsplit(arguments.api).hostname in {"127.0.0.1", "localhost"}
    if not is_local and not arguments.allow_remote:
        sys.exit(
            "This creates and deletes accounts. Pass --allow-remote to run it on a hosted API."
        )
    sys.exit(run(arguments.api))
