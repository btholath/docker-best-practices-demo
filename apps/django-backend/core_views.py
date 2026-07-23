from django.http import JsonResponse


def index(request):
    return JsonResponse({"service": "django-backend", "message": "Postgres + Redis wired in"})


def healthz(request):
    return JsonResponse({"status": "ok"})
