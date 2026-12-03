# Versión web de Fino: se compila con Flutter y se sirve con nginx.
ARG FLUTTER_VERSION=3.38.5

FROM ghcr.io/cirruslabs/flutter:${FLUTTER_VERSION} AS build
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY . .
# CanvasKit va incluido en el sitio en lugar de cargarse de gstatic.com.
RUN flutter build web --release --no-web-resources-cdn
# Cloudflare guarda en el navegador los .js hasta 4 horas aunque nginx diga
# no-cache, y sus nombres no cambian entre versiones. Una marca por versión en
# la URL hace que cada publicación se descargue de nuevo; index.html sí se
# revisa siempre. El service worker ignora ?v= al buscar en su caché.
RUN v=$(md5sum build/web/main.dart.js | cut -c1-12) \
 && sed -i "s|\"mainJsPath\":\"main.dart.js\"|\"mainJsPath\":\"main.dart.js?v=$v\"|" build/web/flutter_bootstrap.js \
 && sed -i "s|src=\"flutter_bootstrap.js\"|src=\"flutter_bootstrap.js?v=$v\"|" build/web/index.html \
 && grep -q "main.dart.js?v=$v" build/web/flutter_bootstrap.js \
 && grep -q "flutter_bootstrap.js?v=$v" build/web/index.html

FROM nginx:1.27-alpine
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/build/web /usr/share/nginx/html
