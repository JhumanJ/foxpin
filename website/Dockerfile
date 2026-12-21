ARG RELEASE_URL=https://github.com/JhumanJ/foxpin/releases/latest/download/Foxpin.dmg
FROM node:22-alpine AS build
WORKDIR /site
COPY assets ./assets
COPY locales ./locales
COPY build.mjs page.mjs context.mjs icons.mjs ./
ENV FOXPIN_SITE_URL=https://getfoxpin.com
ARG RELEASE_URL
RUN node build.mjs && mv dist source \
    && FOXPIN_DOWNLOAD_URL="$RELEASE_URL" node build.mjs && mv dist release \
    && test -z "$(find source release -name '*.dmg' -print)"

FROM nginx:stable-alpine
ARG RELEASE_URL
ENV FOXPIN_RELEASE_URL=$RELEASE_URL
COPY --from=build /site/source /srv/source
COPY --from=build /site/release /srv/release
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --chmod=755 enable-download.sh /docker-entrypoint.d/40-enable-download.sh
RUN command -v curl && ln -s /srv/source /srv/current && nginx -t
EXPOSE 80
