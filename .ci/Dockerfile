FROM nginx:1.25-alpine
RUN apk add dnsdist
COPY dnsdist.conf /etc/dnsdist.conf
COPY nginx.conf /etc/nginx/nginx.conf
COPY domain_map.conf /etc/nginx/domain_map.conf
COPY start.sh /start.sh
CMD /start.sh
