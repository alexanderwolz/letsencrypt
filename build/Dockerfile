ARG CERTBOT_VERSION="v5.12.1"

FROM certbot/certbot:${CERTBOT_VERSION}
LABEL maintainer="mail@alexanderwolz.de"

ARG CERTBOT_VERSION

RUN apk add --no-cache bash docker-cli openssl \
    && addgroup -S -g 1000 letsencrypt \
    && adduser -S -u 1000 letsencrypt -G letsencrypt \
    && chown letsencrypt:letsencrypt /home/letsencrypt \
    && addgroup -S -g 998 docker \
    && adduser letsencrypt docker

WORKDIR /
COPY --chown=letsencrypt:letsencrypt config config
COPY --chown=letsencrypt:letsencrypt entrypoint.sh entrypoint.sh
RUN chmod +x /entrypoint.sh

WORKDIR /home/letsencrypt
COPY --chown=letsencrypt:letsencrypt create.sh create.sh
COPY --chown=letsencrypt:letsencrypt init.sh init.sh
COPY --chown=letsencrypt:letsencrypt renew.sh renew.sh

ENV CERTBOT_VERSION=${CERTBOT_VERSION}
ENV CRON_PATTERN="0 3 * * *"
ENV WEBROOT="/var/www/certbot"
ENV STANDALONE=false
ENV DATA_VOLUME=""
ENV DATA_VOLUME_SUBFOLDER=""
# certificate key: "ecdsa" (default) or "rsa"
ENV KEY_TYPE="ecdsa"
# only for rsa, e.g. 2048 (default), 3072 or 4096
ENV RSA_KEY_SIZE=""
# only for ecdsa, e.g. secp256r1 or secp384r1 (default: certbot's default)
ENV ELLIPTIC_CURVE=""
ENV CERTBOT_ARGS=""
ENV DOCKER_RUN_ARGS=""

CMD [ "/bin/bash" ]
ENTRYPOINT ["/entrypoint.sh"]
