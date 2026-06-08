#!/bin/sh
set -e

# 启动前根据环境变量拼出最终生效的域名转发表
/generate-conf.sh /etc/nginx/domain_map.conf

dnsdist --supervised &
nginx -g "daemon off;"
