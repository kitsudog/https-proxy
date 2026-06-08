FROM nginx:1.25-alpine
RUN apk add dnsdist
COPY dnsdist.conf /etc/dnsdist.conf
COPY nginx.conf /etc/nginx/nginx.conf.template
COPY generate-conf.sh /generate-conf.sh
COPY start.sh /start.sh
RUN chmod +x /generate-conf.sh /start.sh
CMD ["/start.sh"]
