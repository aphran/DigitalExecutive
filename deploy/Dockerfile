FROM node:24-trixie-slim

ARG DEBIAN_FRONTEND=noninteractive
ARG APP_PORT=3002

ENV NODE_ENV=production \
    VOICE_FINGERPRINTS=speechbrain \
    VOICE_FINGERPRINT_PYTHON=/opt/venv-voices/bin/python \
    VOICE_FINGERPRINT_MODEL_DIR=/opt/models/ecapa \
    HF_HOME=/opt/models/hf \
    TORCH_HOME=/opt/models/torch \
    XDG_CACHE_HOME=/home/node/.cache \
    MPLCONFIGDIR=/home/node/.cache/matplotlib \
    DATA_DIR=/data \
    HOST=0.0.0.0 \
    PORT=${APP_PORT} \
    TLS_CERT_FILE=/etc/digital-executive/tls/cert.pem \
    TLS_KEY_FILE=/run/secrets/tls_key

RUN apt-get update \
 && apt-get install -y --no-install-recommends python3.13 python3.13-venv ca-certificates libstdc++6 \
 && rm -rf /var/lib/apt/lists/*

COPY deploy/config/build-ca.pem /tmp/build-ca.pem
RUN if [ -s /tmp/build-ca.pem ]; then \
            cp /tmp/build-ca.pem /usr/local/share/ca-certificates/build-ca.crt \
            && update-ca-certificates; \
        fi \
 && rm /tmp/build-ca.pem

WORKDIR /app

# CPU-only torch wheels keep the image several GB smaller than the CUDA default.
COPY requirements-voices.txt ./
RUN python3.13 -m venv /opt/venv-voices \
 && /opt/venv-voices/bin/pip install --no-cache-dir \
      --extra-index-url https://download.pytorch.org/whl/cpu -r requirements-voices.txt

RUN mkdir -p /opt/models \
 && HF_HUB_DISABLE_XET=1 REQUESTS_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt /opt/venv-voices/bin/python -c "from speechbrain.inference.classifiers import EncoderClassifier; from silero_vad import load_silero_vad; load_silero_vad(); EncoderClassifier.from_hparams(source='speechbrain/spkrec-ecapa-voxceleb', savedir='/opt/models/ecapa', run_opts={'device': 'cpu'})" \
 && chown -R node:node /opt/models

COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

COPY . .
COPY deploy/config/tls/cert.pem /etc/digital-executive/tls/cert.pem

RUN mkdir -p /data /home/node/.cache && chown node:node /data /home/node/.cache

# The model is baked in; never reach the hub at runtime.
ENV HF_HUB_OFFLINE=1

USER node
VOLUME ["/data"]
EXPOSE ${APP_PORT}
CMD ["node", "server.js"]