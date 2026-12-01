# Entorno simulado de Smart Tax System: NASM + binutils + GCC + Python + PHP (SQLite y MySQL)
FROM ubuntu:24.04
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        nasm binutils gcc libc6-dev make python3 php-cli php-sqlite3 php-mysql \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
# Si una prueba falla, la imagen no se construye
RUN make test
# Por omision: captura e importacion (SQLite si no se define DB_DSN)
CMD ["php", "php/importar.php", "datos/declaraciones.csv"]
