from django.urls import path
from core_views import index, healthz

urlpatterns = [
    path("", index),
    path("healthz", healthz),
]
