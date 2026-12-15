from fastapi import APIRouter

from app.api.v1 import (
    admin,
    appointments,
    auth,
    billing,
    chamber,
    chat,
    desk,
    doctors,
    health,
    pharmacy,
    recommendations,
    records,
    users,
)

api_router = APIRouter()
api_router.include_router(health.router)
api_router.include_router(auth.router)
api_router.include_router(users.router)
api_router.include_router(doctors.router)
api_router.include_router(appointments.router)
api_router.include_router(admin.router)
api_router.include_router(billing.router)
api_router.include_router(chat.router)
api_router.include_router(recommendations.router)
api_router.include_router(records.router)
api_router.include_router(chamber.router)
api_router.include_router(chamber.assistant_router)
api_router.include_router(desk.router)
api_router.include_router(pharmacy.prescriptions_router)
api_router.include_router(pharmacy.cart_router)
api_router.include_router(pharmacy.orders_router)
api_router.include_router(pharmacy.catalogue_router)
api_router.include_router(pharmacy.router)
api_router.include_router(pharmacy.admin_router)
