FROM php:8.3-fpm-alpine
RUN apk add --no-cache $PHPIZE_DEPS linux-headers icu-dev libzip-dev git \
 && pecl install pcov \
 && docker-php-ext-install -j4 intl zip
RUN wget -q -O /tmp/c.bin 'https://speed.cloudflare.com/__down?bytes=50000000' && rm /tmp/c.bin
