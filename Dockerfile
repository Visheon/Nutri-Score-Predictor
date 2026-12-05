FROM python:3.14-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

# CPU-only build of torch. The default Linux wheel on PyPI pulls in several GB
# of CUDA libraries we have no use for in this image. Own layer so changing
# requirements.txt doesn't re-download it.
RUN pip install torch==2.15.0 --index-url https://download.pytorch.org/whl/cpu

COPY requirements.txt .
RUN pip install -r requirements.txt

RUN useradd --create-home appuser

COPY python/api.py python/test_api.py python/
COPY models/ models/

USER appuser

EXPOSE 8000

CMD ["uvicorn", "api:app", "--app-dir", "python", "--host", "0.0.0.0", "--port", "8000"]