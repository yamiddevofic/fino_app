# Versión web de Fino: se compila con Flutter y se sirve con nginx.
ARG FLUTTER_VERSION=3.38.5

FROM ghcr.io/cirruslabs/flutter:${FLUTTER_VERSION} AS build
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY . .
# CanvasKit va incluido en el sitio en lugar de cargarse de gstatic.com.
RUN flutter build web --release --no-web-resources-cdn
# Los archivos de Flutter web no cambian de nombre entre versiones, y
# Cloudflare deja que el navegador guarde los .js hasta 4 horas aunque nginx
# diga no-cache. Cada versión se sirve con URLs propias: main.dart.js y
# flutter_bootstrap.js llevan ?v=, y assets/ (con la fuente de íconos, que se
# recorta a los íconos usados en cada versión) y canvaskit/ se copian a
# /v<marca>/, que se puede guardar para siempre. index.html se revisa
# siempre. El service worker ignora ?v= y no conoce /v<marca>/, así que no
# sirve nada viejo.
RUN cd build/web \
 && v=$(md5sum main.dart.js | cut -c1-12) \
 && mkdir "v$v" && cp -r assets canvaskit "v$v/" \
 && sed -i "s|\"mainJsPath\":\"main.dart.js\"|\"mainJsPath\":\"main.dart.js?v=$v\"|" flutter_bootstrap.js \
 && sed -i "s|_flutter.loader.load({|_flutter.loader.load({ config: { assetBase: \"/v$v/\", canvasKitBaseUrl: \"/v$v/canvaskit/\" },|" flutter_bootstrap.js \
 && sed -i "s|src=\"flutter_bootstrap.js\"|src=\"flutter_bootstrap.js?v=$v\"|" index.html \
 && grep -q "main.dart.js?v=$v" flutter_bootstrap.js \
 && grep -q "assetBase: \"/v$v/\"" flutter_bootstrap.js \
 && grep -q "flutter_bootstrap.js?v=$v" index.html

FROM nginx:1.27-alpine
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/build/web /usr/share/nginx/html
