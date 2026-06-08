#!/bin/sh
set -e

CONF=/etc/nginx/nginx.conf
MARK_FILE=/run/domain_map.lines
export MARK_FILE

# 1) 从环境变量生成最终生效的 nginx.conf（单文件、无 include）
/generate-conf.sh "$CONF"

# 带行号 + 来源前缀打印整份配置：
#   [ENV] 该行由环境变量(FORWARD*/DEFAULT_TARGET)生成的转发规则
#   [CFG] 该行来自静态模板 nginx.conf.template
dump_conf() {
    title="$1"
    env_start=0; env_end=-1
    if [ -f "$MARK_FILE" ]; then
        read -r env_start env_end < "$MARK_FILE" || true
    fi
    echo "==================== $title ($CONF) ===================="
    awk -v s="$env_start" -v e="$env_end" '
        { tag = (NR >= s && NR <= e) ? "ENV" : "CFG";
          printf "[%s] %4d | %s\n", tag, NR, $0 }
    ' "$CONF"
    echo "============================================================"
}

# 2) 启动前完整打印生效配置
dump_conf "生效配置"

# 3) 语法校验；失败时再次打印配置（带行号，便于对照 nginx 报的行号）后退出
if ! nginx -t; then
    echo "generate-conf: nginx 配置校验失败，以下为生成的完整配置（含行号）：" >&2
    dump_conf "校验失败的配置" >&2
    exit 1
fi

# 4) 一切正常，启动服务
dnsdist --supervised &
nginx -g "daemon off;"
