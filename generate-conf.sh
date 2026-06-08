#!/bin/sh
# ----------------------------------------------------------------------
# 从环境变量拼出最终生效的 nginx 域名转发表 (domain_map.conf)。
#
# 注入方式（env），两种写法可混用：
#
#   1) 编号变量，每个一条规则（推荐，单行最省事）：
#        FORWARD_1=xxx1.com=>1.2.3.4:443
#        FORWARD_2=xxx2.com=>5.6.7.8:8443
#
#   2) 单变量，逗号分隔多条规则：
#        FORWARD=xxx1.com=>1.2.3.4:443,xxx2.com=>5.6.7.8:8443
#
#   每条规则形如  "<SNI域名> <目标host:port>"，域名与目标之间用
#   '=>' / '->' / '=' / 空格 分隔均可。左侧以 '.' 开头可通配子域，
#   例如 .example.com 匹配 a.b.example.com。
#
#   DEFAULT_TARGET    未命中任何规则时的默认目标。
#                     缺省为 $ssl_preread_server_name:443（原样透传到 443）。
# ----------------------------------------------------------------------
set -eu

OUT="${1:-/etc/nginx/domain_map.conf}"
DEFAULT_TARGET="${DEFAULT_TARGET:-\$ssl_preread_server_name:443}"

# 写出单条规则到 $OUT；非法规则跳过并告警。
# 注意：纯参数展开实现，不调用 awk/sed 等会读 stdin 的命令，
#       以免在 `while read` 管道里吞掉后续输入。
emit_rule() {
    raw="$1"
    # 把分隔符 '=>' '->' '=' 统一替换成空格
    rule=$raw
    while case "$rule" in *'=>'*) ;; *) false;; esac; do rule="${rule%%'=>'*} ${rule#*'=>'}"; done
    while case "$rule" in *'->'*) ;; *) false;; esac; do rule="${rule%%'->'*} ${rule#*'->'}"; done
    while case "$rule" in *'='*)  ;; *) false;; esac; do rule="${rule%%'='*} ${rule#*'='}";   done

    # 用 word splitting 切出域名与目标（依赖默认 IFS）
    # shellcheck disable=SC2086
    set -- $rule
    domain="${1:-}"
    target="${2:-}"

    [ -z "$domain" ] && return 0

    if [ -z "$target" ]; then
        echo "generate-conf: 规则缺少目标 host:port，已跳过 -> '$raw'" >&2
        return 0
    fi
    case "$target" in
        *:*) ;;  # 必须包含端口
        *)
            echo "generate-conf: 目标缺少端口，已跳过 -> '$raw'" >&2
            return 0
            ;;
    esac

    printf '%-32s%s;\n' "$domain" "$target" >> "$OUT"
}

{
    echo "# 本文件由 generate-conf.sh 在容器启动时根据环境变量自动生成，请勿手工编辑。"
    echo "default                         ${DEFAULT_TARGET};"
} > "$OUT"

# 1) 编号变量 FORWARD_1 / FORWARD_2 / ...（顺序无关，存在即生效）
for name in $(env | sed -n 's/^\(FORWARD_[0-9][0-9]*\)=.*/\1/p' | sort -t_ -k2 -n); do
    eval "val=\${$name}"
    emit_rule "$val"
done

# 2) 单变量 FORWARD，逗号分隔多条
if [ -n "${FORWARD:-}" ]; then
    OLDIFS="$IFS"
    IFS=','
    # shellcheck disable=SC2086
    set -- $FORWARD
    IFS="$OLDIFS"
    for r in "$@"; do
        emit_rule "$r"
    done
fi

echo "generate-conf: 已生成 $OUT" >&2
