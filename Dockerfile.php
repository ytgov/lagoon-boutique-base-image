ARG CLI_IMAGE=cli
FROM ${CLI_IMAGE} AS cli

FROM uselagoon/php-8.4-fpm:26.11.6

COPY --from=cli /app /app
