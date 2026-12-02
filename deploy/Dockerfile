# Versión web de Fino: se compila con Flutter y se sirve con nginx.
ARG FLUTTER_VERSION=3.38.5

FROM ghcr.io/cirruslabs/flutter:${FLUTTER_VERSION} AS build
WORKDIR /app
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY . .
# CanvasKit va incluido en el sitio en lugar de cargarse de gstatic.com.
RUN flutter build web --release --no-web-resources-cdn

FROM nginx:1.27-alpine
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /app/build/web /usr/share/nginx/html
